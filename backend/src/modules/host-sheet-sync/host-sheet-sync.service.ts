import crypto from "node:crypto";
import { Op } from "sequelize";

import { ApiError } from "../../common/api-error";
import { buildActiveBookingStatusWhere } from "../bookings/booking-availability";
import { getTodayInVietnamDateString } from "../../common/date-time";
import { getEnv } from "../../config/env";
import { logger } from "../../config/logger";
import AvailabilityCalendar from "../../models/availability-calendar";
import Booking, { BookingDocument } from "../../models/booking";
import HostSheetCellSnapshot, { HostSheetLockSource } from "../../models/host-sheet-cell-snapshot";
import HostSheetChangeLog from "../../models/host-sheet-change-log";
import HostSheetIntegration, {
    HostSheetIntegrationDocument,
    HostSheetIntegrationStatus,
} from "../../models/host-sheet-integration";
import HostSheetSyncConflict, {
    HostSheetConflictSeverity,
    HostSheetConflictType,
} from "../../models/host-sheet-sync-conflict";
import HostSheetSyncJob, { HostSheetSyncJobType } from "../../models/host-sheet-sync-job";
import Listing, { ListingDocument } from "../../models/listing";
// CONFLICT-RESOLVED: Trỏ import về đường dẫn module đã chuẩn hóa (`audit-log.service`, `../bookings/booking-date-lock.service`, `../listings/listing-mappers`) đồng thời giữ hàm `getDefaultDailyPrice` từ `origin/develop`.
import { writeAuditLog } from "../../services/audit-log.service";
import { buildReservedDates } from "../bookings/booking-date-lock.service";
import { getDefaultDailyPrice } from "../listings/listing-mappers";
import {
    buildCalendarCellWriteData,
    classifySheetCalendarCell,
    extractCellRawText,
    getConfiguredServiceAccountEmail,
    getGoogleSheetsTransport,
    GoogleSheetsClientError,
    isPriceOrNumericText,
    parseAndValidateSpreadsheetInput,
    parsePriceFromSheetText,
    RawSheetCell,
    RawSheetTab,
    rgbToHex,
    sanitizeSheetTextValue,
    SHEET_COLORS,
    SHEET_FONT_FAMILY,
    SheetRgbColor,
    verifySpreadsheetEditorAccess,
} from "./google-sheets.client";
import {
    buildDirectoryTabRequests,
    buildMonthTabA1Range,
    buildMonthTabHeaderRequests,
    buildRollingMonthSpecs,
    DIRECTORY_TAB_TITLE,
    escapeSheetTitleForA1,
    ExtractedSheetListingRow,
    extractMonthSheetStructure,
    formatIsoDate,
    isMonthTabCheckboxConfirmed,
    monthTabKeyFromIsoDate,
    parsePositiveListingId,
    resolveDirectorySheetTab,
    resolveMonthSheetTab,
    RollingMonthSpec,
    SHEET_CALENDAR_START_ROW_INDEX,
    SHEET_DAY_COLUMN_OFFSET,
    SHEET_GUIDE_ROW_COUNT,
    SHEET_HEADER_ROW_COUNT,
    SHEET_METADATA_KEYS,
    SHEET_TOTAL_COLUMNS,
} from "./host-sheet-sync.layout";

const LEASE_DURATION_MS = 90_000;
const STANDARD_SPREADSHEET_TITLE = "Lịch Quản Lý Đặt Phòng - The Palm Villa";

/**
 * Kiểm tra tiêu đề bảng tính có đang rỗng hoặc mang tên mặc định chưa đặt tên (`Untitled` / `Chưa có tiêu đề`) hay không.
 */
const isUntitledSpreadsheetTitle = (rawTitle: string | undefined | null): boolean => {
    const trimmed = rawTitle?.trim() ?? "";
    if (!trimmed) {
        return true;
    }
    const lower = trimmed.toLowerCase();
    return lower.includes("untitled") || lower.includes("chưa có tiêu đề");
};

/**
 * Chuẩn hóa tiêu đề bảng tính, tự động thay thế tiêu đề rỗng/mặc định bằng tiêu đề chuẩn của hệ thống.
 */
const normalizeSpreadsheetTitle = (rawTitle: string | undefined | null): string => {
    return isUntitledSpreadsheetTitle(rawTitle) ? STANDARD_SPREADSHEET_TITLE : rawTitle!.trim();
};

/**
 * Xác định trạng thái bật/tắt thời gian chạy của phân hệ đồng bộ Google Sheets;
 * mặc định ngắt trong môi trường `test` trừ khi có cờ `HOST_SHEET_SYNC_TEST_ENABLED=true`.
 */
export const isHostSheetSyncRuntimeActive = (): boolean => {
    if (process.env.NODE_ENV === "test") {
        return process.env.HOST_SHEET_SYNC_TEST_ENABLED === "true";
    }
    const rawFlag = process.env.GOOGLE_SHEETS_SYNC_ENABLED ?? process.env.HOST_SHEET_SYNC_ENABLED ?? "true";
    return rawFlag.trim().toLowerCase() !== "false";
};

export type ConnectHostSheetInput = {
    spreadsheetUrlOrId: string;
    hostEditorEmail?: string | null;
    autoSyncEnabled?: boolean;
    strictBookingPrecheck?: boolean;
    initializeImmediately?: boolean;
};

export type UpdateHostSheetSettingsInput = {
    hostEditorEmail?: string | null;
    autoSyncEnabled?: boolean;
    strictBookingPrecheck?: boolean;
};

export type ResolveConflictAction =
    | "keep_locked"
    | "unlock_if_safe"
    | "undo_bulk_change"
    | "repair_structure";

/**
 * Ánh xạ loại tác vụ đồng bộ sang mức độ ưu tiên số học (số càng nhỏ ưu tiên xử lý càng cao:
 * khởi tạo lịch/đồng bộ tay/biến động đơn đặt = `10`, cấu trúc & danh mục căn = `25`, cập nhật lịch = `35`, quét định kỳ = `80`).
 */
const getDefaultPriorityForJobType = (jobType: HostSheetSyncJobType): number => {
    switch (jobType) {
        case "init_standard_calendar":
        case "manual_sync":
        case "booking_changed":
            return 10;
        case "listing_created":
        case "listing_archived":
        case "listing_restored":
        case "listing_transferred":
        case "structure_repair":
            return 25;
        case "listing_updated":
        case "app_calendar_updated":
            return 35;
        case "periodic_poll":
        default:
            return 80;
    }
};

/**
 * Giải thuật xếp hàng công việc đồng bộ bền vững vào cơ sở dữ liệu có khử trùng lặp và nâng cấp độ ưu tiên:
 * - Bỏ qua nếu chủ nhà chưa kết nối, đã ngắt kết nối hoặc đang tạm dừng `autoSyncEnabled` đối với tác vụ `periodic_poll`.
 * - Tạo khóa khử trùng `dedupeKey = host:<hostUserId>:<jobType>:<listingId>:<bookingId>`. Nếu đã có công việc `pending`
 *   trùng khóa, tái sử dụng bản ghi hiện hữu và nâng cấp độ ưu tiên (`priority` nhỏ hơn) kèm kéo `availableAt` về hiện tại.
 */
export const enqueueHostSheetSyncJob = async (params: {
    hostUserId: number;
    jobType: HostSheetSyncJobType;
    listingId?: number | null;
    bookingId?: number | null;
    priority?: number;
    payloadJson?: Record<string, unknown> | null;
    forceEvenIfPaused?: boolean;
}) => {
    const integration = await HostSheetIntegration.findOne({
        where: {
            hostUserId: params.hostUserId,
        },
    });

    if (!integration || integration.status === "disconnected") {
        return null;
    }

    if (!params.forceEvenIfPaused && !integration.autoSyncEnabled && params.jobType === "periodic_poll") {
        return null;
    }

    const dedupeKey = `host:${params.hostUserId}:${params.jobType}:${params.listingId ?? "all"}:${params.bookingId ?? "none"}`;
    const existingPending = await HostSheetSyncJob.findOne({
        where: {
            hostUserId: params.hostUserId,
            dedupeKey,
            status: "pending",
        },
    });

    const requestedPriority = params.priority ?? getDefaultPriorityForJobType(params.jobType);

    if (existingPending) {
        if (requestedPriority < existingPending.priority) {
            existingPending.priority = requestedPriority;
            existingPending.availableAt = new Date();
            await existingPending.save();
        }
        return existingPending;
    }

    return HostSheetSyncJob.create({
        hostUserId: params.hostUserId,
        integrationId: integration.integrationId,
        listingId: params.listingId ?? null,
        bookingId: params.bookingId ?? null,
        jobType: params.jobType,
        priority: requestedPriority,
        dedupeKey,
        payloadJson: params.payloadJson ?? null,
        status: "pending",
        availableAt: new Date(),
    });
};

/**
 * Hàm bọc kích hoạt xếp hàng đồng bộ bất đồng bộ không chặn luồng (`Fire-and-Forget`),
 * tự động bắt và ghi log mọi lỗi phát sinh để bảo vệ an toàn cho các giao dịch nghiệp vụ chính.
 */
export const enqueueHostSheetSyncJobSafe = (params: {
    hostUserId: number;
    jobType: HostSheetSyncJobType;
    listingId?: number | null;
    bookingId?: number | null;
    payloadJson?: Record<string, unknown> | null;
}): void => {
    if (!isHostSheetSyncRuntimeActive()) {
        return;
    }

    void enqueueHostSheetSyncJob(params).catch((error: unknown) => {
        logger.warn("Failed to enqueue host sheet sync job", {
            hostUserId: params.hostUserId,
            jobType: params.jobType,
            listingId: params.listingId ?? null,
            bookingId: params.bookingId ?? null,
            errorMessage: error instanceof Error ? error.message : String(error),
        });
    });
};

/**
 * Giải thuật giành khóa thuê bao phân tán nguyên tử (`Distributed Lease Lock`) trên bản ghi tích hợp của Chủ nhà:
 * - Sinh mã thông báo ngẫu nhiên mật mã 128-bit (`token`) với thời hạn `LEASE_DURATION_MS` (`90s`).
 * - Chỉ cập nhật thành công khi khóa hiện tại đang `null` hoặc đã hết hạn (`syncLockExpiresAt < now`),
 *   đảm bảo loại trừ tương hỗ tuyệt đối giữa worker nền và thao tác đồng bộ thủ công trên cùng một bảng tính.
 */
const acquireHostSyncLease = async (
    integration: HostSheetIntegrationDocument,
): Promise<string | null> => {
    const now = new Date();
    if (
        integration.syncLockToken &&
        integration.syncLockExpiresAt &&
        new Date(integration.syncLockExpiresAt).getTime() > now.getTime()
    ) {
        return null;
    }

    const token = crypto.randomBytes(16).toString("hex");
    const expiresAt = new Date(now.getTime() + LEASE_DURATION_MS);

    const [updatedCount] = await HostSheetIntegration.update(
        {
            syncLockToken: token,
            syncLockExpiresAt: expiresAt,
        },
        {
            where: {
                integrationId: integration.integrationId,
                [Op.or]: [
                    { syncLockExpiresAt: null },
                    { syncLockExpiresAt: { [Op.lt]: now } },
                ],
            },
        },
    );

    if (updatedCount === 0) {
        return null;
    }

    integration.syncLockToken = token;
    integration.syncLockExpiresAt = expiresAt;
    return token;
};

/**
 * Giải phóng khóa thuê bao đồng bộ nguyên tử bằng cách đối sánh đúng cặp `(integrationId, syncLockToken)`,
 * ngăn tiến trình quá hạn vô tình giải phóng nhầm khóa mới của tiến trình kế nhiệm.
 */
const releaseHostSyncLease = async (integrationId: number, token: string): Promise<void> => {
    await HostSheetIntegration.update(
        {
            syncLockToken: null,
            syncLockExpiresAt: null,
        },
        {
            where: {
                integrationId,
                syncLockToken: token,
            },
        },
    ).catch(() => undefined);
};

/**
 * Giải thuật ghi nhận cảnh báo xung đột đồng bộ (`HostSheetSyncConflict`) có khử trùng lặp:
 * chỉ tạo mới khi chưa tồn tại bản ghi `open` trùng khớp cùng chủ nhà, căn hộ, ngày, tab tháng và loại xung đột.
 */
const recordConflictIfNotOpen = async (params: {
    hostUserId: number;
    integrationId: number;
    listingId?: number | null;
    bookingId?: number | null;
    conflictDate?: string | null;
    monthTab?: string | null;
    conflictType: HostSheetConflictType;
    severity?: HostSheetConflictSeverity;
    status?: "open" | "auto_repaired";
    description: string;
    detailsJson?: Record<string, unknown> | null;
}) => {
    const existing = await HostSheetSyncConflict.findOne({
        where: {
            hostUserId: params.hostUserId,
            integrationId: params.integrationId,
            listingId: params.listingId ?? null,
            conflictDate: params.conflictDate ?? null,
            monthTab: params.monthTab ?? null,
            conflictType: params.conflictType,
            status: "open",
        },
    });

    if (existing) {
        return existing;
    }

    return HostSheetSyncConflict.create({
        hostUserId: params.hostUserId,
        integrationId: params.integrationId,
        listingId: params.listingId ?? null,
        bookingId: params.bookingId ?? null,
        conflictDate: params.conflictDate ?? null,
        monthTab: params.monthTab ?? null,
        conflictType: params.conflictType,
        severity: params.severity ?? "high",
        status: params.status ?? "open",
        description: params.description.slice(0, 500),
        detailsJson: params.detailsJson ?? null,
    });
};

type AuthoritativeBookingStatus = "pending_hold" | "booked";

/**
 * Giải thuật xác định đơn đặt phòng có thẩm quyền cao nhất (`Authoritative Booking`) chiếm giữ ngày `isoDate`
 * (thỏa khoảng lưu trú nửa mở `checkInDate <= isoDate < checkOutDate`):
 * 1. Ưu tiên cao nhất: Đơn đã thanh toán/xác nhận/nhận phòng (`paid`, `confirmed`, `checked_in`) -> `booked`.
 * 2. Ưu tiên thứ hai: Đơn đã hoàn tất (`completed`) hoặc đã trả phòng (`checked_out` cho ngày quá khứ hoặc còn trong hạn lưu trú) -> `booked`.
 * 3. Ưu tiên thứ ba: Đơn giữ chỗ chờ thanh toán còn hạn khóa (`pending_payment` với `lockedUntil > now`) -> `pending_hold`.
 */
const findAuthoritativeBookingForDate = (
    bookings: BookingDocument[],
    isoDate: string,
    todayVN: string,
    now: Date,
): { booking: BookingDocument; category: AuthoritativeBookingStatus } | null => {
    const matching = bookings.filter(
        (b) => b.checkInDate <= isoDate && isoDate < b.checkOutDate,
    );

    if (matching.length === 0) {
        return null;
    }

    // Paid / confirmed / checked_in always take top precedence
    const paidOrConfirmed = matching.find((b) =>
        ["paid", "confirmed", "checked_in"].includes(b.status),
    );
    if (paidOrConfirmed) {
        return { booking: paidOrConfirmed, category: "booked" };
    }

    // Historical or ongoing checked_out / completed stays keep history on Sheet and block active stay dates
    const completedOrCheckedOut = matching.find(
        (b) =>
            b.status === "completed" ||
            (b.status === "checked_out" && (isoDate < todayVN || b.checkOutDate > todayVN)),
    );
    if (completedOrCheckedOut) {
        return { booking: completedOrCheckedOut, category: "booked" };
    }

    // Active unexpired pending_payment hold
    const activeHold = matching.find(
        (b) =>
            b.status === "pending_payment" &&
            b.lockedUntil !== null &&
            new Date(b.lockedUntil).getTime() > now.getTime(),
    );
    if (activeHold) {
        return { booking: activeHold, category: "pending_hold" };
    }

    return null;
};

/**
 * Giải thuật kiểm tra tương đương hiển thị giữa ô hiện tại trên Sheet và trạng thái kết xuất mong muốn
 * (đối sánh văn bản đã cắt khoảng trắng và mã màu nền Hex `#RRGGBB`, quy ước nền mặc định là `#FFFFFF`),
 * giúp loại bỏ các yêu cầu cập nhật dư thừa khi xuất dữ liệu ra Google Sheets.
 */
const isCellDisplayEqual = (
    existingCell: RawSheetCell | undefined,
    desiredText: string,
    desiredColor: SheetRgbColor,
    desiredNumberValue?: number,
): boolean => {
    const desiredHex = rgbToHex(desiredColor);
    const currentStyleRgb =
        existingCell?.userEnteredFormat?.backgroundColorStyle?.rgbColor ??
        existingCell?.userEnteredFormat?.backgroundColor;
    const currentHex = currentStyleRgb ? rgbToHex(currentStyleRgb) : "#FFFFFF";

    if (currentHex !== desiredHex) {
        return false;
    }

    if (desiredNumberValue !== undefined) {
        const num = existingCell?.userEnteredValue?.numberValue;
        if (num !== undefined && Math.round(Number(num)) === Math.round(desiredNumberValue)) {
            return true;
        }
        const raw = extractCellRawText(existingCell).replace(/[^\d]/g, "");
        if (raw !== "" && Number(raw) === Math.round(desiredNumberValue)) {
            return true;
        }
        return false;
    }

    const currentText = extractCellRawText(existingCell);
    return currentText === desiredText;
};

/**
 * Ánh xạ ngoại lệ từ tầng khách Google Sheets sang trạng thái sức khỏe của bản ghi `HostSheetIntegration`
 * (`permission_error`, `structure_error`, `quota_limited`, `sync_error`) phục vụ theo dõi và cảnh báo.
 */
const mapSheetsErrorToIntegrationStatus = (
    error: unknown,
): { status: HostSheetIntegrationStatus; code: string; message: string } => {
    if (error instanceof GoogleSheetsClientError) {
        switch (error.code) {
            case "PERMISSION_DENIED":
                return {
                    status: "permission_error",
                    code: error.code,
                    message: error.message,
                };
            case "SPREADSHEET_NOT_FOUND":
                return {
                    status: "structure_error",
                    code: error.code,
                    message: error.message,
                };
            case "QUOTA_EXCEEDED":
                return {
                    status: "quota_limited",
                    code: error.code,
                    message: error.message,
                };
            default:
                return {
                    status: "sync_error",
                    code: error.code,
                    message: error.message,
                };
        }
    }

    return {
        status: "sync_error",
        code: "SYNC_RUNTIME_ERROR",
        message: error instanceof Error ? error.message : "Lỗi đồng bộ Google Sheets",
    };
};

export type SyncCycleResult = {
    skippedBecauseLocked?: boolean;
    importedBlocksCount: number;
    importedUnblocksCount: number;
    exportedCellsCount: number;
    appendedListingRowsCount: number;
    conflictsDetectedCount: number;
    syncedAt: string;
};

/**
 * Giải thuật điều phối chu kỳ đồng bộ 2 chiều Google Sheets theo mô hình đối chiếu 3 chiều (`3-Way Diff`
 * giữa Trạng thái DB hiện tại, Trạng thái ô trên Google Sheets và Ảnh chụp lần đồng bộ trước `HostSheetCellSnapshot`):
 * 1. Khóa thuê bao & Dựng cửa sổ lịch: Giành khóa phân tán qua `acquireHostSyncLease` chống chạy chồng chéo;
 *    xác định ngày hiện tại theo múi giờ Việt Nam và sinh cửa sổ cuốn chiếu 6 tháng liên tiếp.
 * 2. Tải trạng thái chuẩn từ DB: Đọc danh sách chỗ nghỉ của chủ nhà, toàn bộ đơn đặt phòng hiệu lực, bảng
 *    `AvailabilityCalendar` và bảng ảnh chụp `HostSheetCellSnapshot`, lập chỉ mục tra cứu `O(1)` theo `<listingId>:<date>`.
 * 3. Tự phục hồi cấu trúc bảng tính & Đọc lưới đa vùng: Tự động đặt tên bảng tính, tạo bù tab `DANH MỤC CĂN`
 *    cùng các tab tháng bị thiếu (ghi nhận `missing_month_tab` nếu bị xóa ngoài ý muốn), dọn tab `Sheet1` rỗng,
 *    sau đó đọc toàn bộ lưới 6 tháng trong một lệnh `spreadsheets.get` duy nhất (loại trừ `effectiveFormat`).
 * 4. Pha A - Nhập thay đổi Sheet -> App qua đối chiếu 3 chiều (`3-Way Diff`):
 *    - Kiểm tra toàn vẹn cột căn hộ: khóa nhập tạm thời nếu căn bị nhân bản nhiều cột (`duplicate_listing_row`);
 *      ghi nhận khôi phục nếu mất cột (`missing_listing_row`, không mở trống ngày do mất cột).
 *    - Bảo vệ tuyệt đối ngày có đơn đặt phòng thật: Nếu `findAuthoritativeBookingForDate` trả về đơn đặt/giữ chỗ
 *      hợp lệ, DB luôn thắng; nếu chủ nhà sửa đè thành khóa trên Sheet, tạo cảnh báo `booking_vs_sheet_edit`.
 *    - Đối chiếu biến đổi 3 chiều trên các ngày tương lai/hiện tại không bị Admin/bảo trì khóa:
 *      So sánh `appChanged` (DB so với Snapshot) và `sheetChanged` (Sheet so với Snapshot):
 *      + Nếu cả hai phía cùng đổi ngược chiều nhau (`appBlocked !== sheetWantsBlock`), kích hoạt cơ chế an toàn
 *        chủ động (`Fail-Safe Lock`) khóa ngày trên DB và ghi nhận xung đột `app_vs_sheet_concurrent`.
 *      + Nếu chỉ Sheet đổi sang khóa hoặc mở khóa, cập nhật `AvailabilityCalendar` và lưu nhật ký `HostSheetChangeLog`.
 *      + Nếu số ngày mới bị khóa trong tháng đạt ngưỡng `googleSheetsBulkChangeWarnThreshold`, lưu ảnh chụp trạng thái
 *        cũ vào xung đột `bulk_row_block_warning` để hỗ trợ hoàn tác 1 chạm.
 * 5. Pha B - Xuất trạng thái chuẩn App -> Sheet theo lô & Cập nhật Snapshot:
 *    - Kết xuất bảng danh mục căn, tiêu đề tháng, đồng bộ `DeveloperMetadata` cột, bảo toàn lịch sử căn lưu trữ,
 *      và tính trạng thái hiển thị chuẩn từng ngày (Cam `G #<id>`, Xanh lá `Đ #<id>`, Đỏ `K`/ghi chú Host, hoặc Trắng).
 *    - Lọc chỉ đẩy `updateCells` cho các cột có khác biệt hiển thị (`!isCellDisplayEqual`) qua một lệnh `batchUpdate`
 *      duy nhất, lưu mới toàn bộ `HostSheetCellSnapshot` bằng `bulkCreate` và giải phóng khóa trong khối `finally`.
 */
export const runHostSheetSyncCycle = async (
    hostUserId: number,
    options: {
        mode?: "initialize" | "bidirectional";
        trigger?: string;
        forceConfirm?: boolean;
    } = {},
): Promise<SyncCycleResult> => {
    const env = getEnv();
    const integration = await HostSheetIntegration.findOne({
        where: { hostUserId },
    });

    if (!integration || integration.status === "disconnected") {
        throw new ApiError(404, "Chủ nhà chưa kết nối Google Sheets");
    }

    const leaseToken = await acquireHostSyncLease(integration);
    if (!leaseToken) {
        return {
            skippedBecauseLocked: true,
            importedBlocksCount: 0,
            importedUnblocksCount: 0,
            exportedCellsCount: 0,
            appendedListingRowsCount: 0,
            conflictsDetectedCount: 0,
            syncedAt: (integration.lastSyncedAt ?? new Date()).toISOString(),
        };
    }

    try {
        const transport = getGoogleSheetsTransport();
        const now = new Date();
        const todayVN = getTodayInVietnamDateString(now);
        const rollingMonths = buildRollingMonthSpecs(todayVN, 6);
        const firstRollingDate = rollingMonths[0].firstDate;
        const lastRollingDate = rollingMonths[rollingMonths.length - 1].lastDate;

        // 1. Read authoritative DB state for this Host
        const hostListings = await Listing.findAll({
            where: {
                hostId: hostUserId,
            },
            order: [["listingId", "ASC"]],
        });

        const activeOrManagedListings = hostListings.filter((item) => !item.deletedAt);
        const allListingIds = hostListings.map((item) => item.listingId);

        const [bookings, calendarRows, snapshotRows] =
            allListingIds.length === 0
                ? [[], [], []]
                : await Promise.all([
                      Booking.findAll({
                          where: {
                              listingId: { [Op.in]: allListingIds },
                              checkInDate: { [Op.lte]: lastRollingDate },
                              checkOutDate: { [Op.gt]: firstRollingDate },
                              status: {
                                  [Op.in]: [
                                      "pending_payment",
                                      "paid",
                                      "confirmed",
                                      "checked_in",
                                      "checked_out",
                                      "completed",
                                  ],
                              },
                          },
                          order: [["bookingId", "DESC"]],
                      }),
                      AvailabilityCalendar.findAll({
                          where: {
                              listingId: { [Op.in]: allListingIds },
                              date: { [Op.between]: [firstRollingDate, lastRollingDate] },
                          },
                      }),
                      HostSheetCellSnapshot.findAll({
                          where: {
                              listingId: { [Op.in]: allListingIds },
                              date: { [Op.between]: [firstRollingDate, lastRollingDate] },
                          },
                      }),
                  ]);

        const bookingsByListing = new Map<number, BookingDocument[]>();
        for (const b of bookings) {
            const list = bookingsByListing.get(b.listingId) ?? [];
            list.push(b);
            bookingsByListing.set(b.listingId, list);
        }

        const calendarMap = new Map<string, AvailabilityCalendar>();
        for (const row of calendarRows) {
            calendarMap.set(`${row.listingId}:${row.date}`, row);
        }

        const snapshotMap = new Map<string, HostSheetCellSnapshot>();
        for (const snap of snapshotRows) {
            snapshotMap.set(`${snap.listingId}:${snap.date}`, snap);
        }

        // 2. Read Spreadsheet tabs & create any missing tabs (idempotently!)
        let metaSpreadsheet = await transport.getSpreadsheet({
            spreadsheetId: integration.spreadsheetId,
            includeGridData: false,
            fields: "spreadsheetId,properties.title,sheets(properties(sheetId,title,index,gridProperties),developerMetadata,protectedRanges)",
        });

        let sheetsList = metaSpreadsheet.sheets ?? [];
        const createTabRequests: Array<Record<string, unknown>> = [];
        let conflictsDetectedCount = 0;

        // Auto-rename untitled spreadsheet to standard title
        const currentSpreadsheetTitle = metaSpreadsheet.properties?.title?.trim() ?? "";
        if (isUntitledSpreadsheetTitle(currentSpreadsheetTitle)) {
            createTabRequests.push({
                updateSpreadsheetProperties: {
                    properties: {
                        title: STANDARD_SPREADSHEET_TITLE,
                    },
                    fields: "title",
                },
            });
            integration.spreadsheetTitle = STANDARD_SPREADSHEET_TITLE;
        }

        if (!resolveDirectorySheetTab(sheetsList)) {
            createTabRequests.push({
                addSheet: {
                    properties: {
                        title: DIRECTORY_TAB_TITLE,
                        index: 0,
                        gridProperties: {
                            rowCount: Math.max(200, hostListings.length + 30),
                            columnCount: 8,
                            frozenRowCount: 2,
                            frozenColumnCount: 1,
                        },
                    },
                },
            });
        }

        const mutatedListingIds = new Set<number>();

        for (const monthSpec of rollingMonths) {
            if (!resolveMonthSheetTab(sheetsList, monthSpec.tabKey)) {
                if (integration.lastSyncedAt && options.mode !== "initialize" && monthSpec.tabKey === rollingMonths[0].tabKey) {
                    conflictsDetectedCount += 1;
                    await recordConflictIfNotOpen({
                        hostUserId,
                        integrationId: integration.integrationId,
                        monthTab: monthSpec.tabKey,
                        conflictType: "missing_month_tab",
                        severity: "medium",
                        status: "auto_repaired",
                        description: `Phát hiện thiếu tab tháng ${monthSpec.tabKey} trên Google Sheets — hệ thống đã tự động khôi phục từ dữ liệu gốc.`,
                    });
                }

                createTabRequests.push({
                    addSheet: {
                        properties: {
                            title: monthSpec.tabKey,
                            gridProperties: {
                                rowCount: Math.max(70, SHEET_HEADER_ROW_COUNT + monthSpec.daysInMonth + 15),
                                columnCount: Math.max(SHEET_TOTAL_COLUMNS, activeOrManagedListings.length + 5),
                                frozenRowCount: SHEET_HEADER_ROW_COUNT,
                                frozenColumnCount: 1,
                            },
                        },
                    },
                });
            }
        }

        // Auto-delete empty default "Sheet1" tab ONLY when verified completely empty and other valid tabs exist
        const defaultUnusedTabs = sheetsList.filter((s) => {
            const title = s.properties.title.trim().toLowerCase();
            const isDefaultName =
                title === "sheet1" ||
                title === "sheet 1" ||
                title === "trang tính 1" ||
                title === "trang tính1" ||
                title === "trangtinh1";
            const hasNoDevMetadata = !s.developerMetadata || s.developerMetadata.length === 0;
            const hasNoProtectedRanges = !s.protectedRanges || s.protectedRanges.length === 0;
            return isDefaultName && hasNoDevMetadata && hasNoProtectedRanges;
        });

        if (
            defaultUnusedTabs.length > 0 &&
            (sheetsList.length > defaultUnusedTabs.length || createTabRequests.some((r) => r.addSheet))
        ) {
            const defaultCheckRanges = defaultUnusedTabs.map(
                (t) => `${escapeSheetTitleForA1(t.properties.title)}!A1:Z50`,
            );
            const defaultGridCheck = await transport.getSpreadsheet({
                spreadsheetId: integration.spreadsheetId,
                ranges: defaultCheckRanges,
                includeGridData: true,
                fields: "sheets(properties(sheetId,title),data(rowData.values(userEnteredValue)))",
            });
            const nonEmptyDefaultSheetIds = new Set<number>();
            for (const checkedSheet of defaultGridCheck.sheets ?? []) {
                const hasAnyCellContent = (checkedSheet.data ?? []).some((grid) =>
                    (grid.rowData ?? []).some((row) =>
                        (row.values ?? []).some((cell) => extractCellRawText(cell) !== ""),
                    ),
                );
                if (hasAnyCellContent) {
                    nonEmptyDefaultSheetIds.add(checkedSheet.properties.sheetId);
                }
            }

            for (const unusedTab of defaultUnusedTabs) {
                if (!nonEmptyDefaultSheetIds.has(unusedTab.properties.sheetId)) {
                    createTabRequests.push({
                        deleteSheet: {
                            sheetId: unusedTab.properties.sheetId,
                        },
                    });
                }
            }
        }

        if (createTabRequests.length > 0) {
            await transport.batchUpdate({
                spreadsheetId: integration.spreadsheetId,
                requests: createTabRequests,
            });

            metaSpreadsheet = await transport.getSpreadsheet({
                spreadsheetId: integration.spreadsheetId,
                includeGridData: false,
                fields: "spreadsheetId,properties.title,sheets(properties(sheetId,title,index,gridProperties),developerMetadata,protectedRanges)",
            });
            sheetsList = metaSpreadsheet.sheets ?? [];
        }

        const resolvedMonthTabs = new Map<string, RawSheetTab>();
        const gridRanges: string[] = [];

        for (const monthSpec of rollingMonths) {
            const tab = resolveMonthSheetTab(sheetsList, monthSpec.tabKey);
            if (tab) {
                resolvedMonthTabs.set(monthSpec.tabKey, tab);
                gridRanges.push(buildMonthTabA1Range(tab, hostListings.length));
            }
        }

        // Single multi-range GET request with narrow fields mask (NEVER requesting effectiveFormat!)
        const gridResponse = await transport.getSpreadsheet({
            spreadsheetId: integration.spreadsheetId,
            ranges: gridRanges,
            includeGridData: true,
            fields: "spreadsheetId,properties.title,sheets(properties(sheetId,title,gridProperties),developerMetadata,protectedRanges,data(startRow,startColumn,rowMetadata.developerMetadata,columnMetadata.developerMetadata,rowData.values(userEnteredValue,userEnteredFormat(backgroundColorStyle,backgroundColor),note)))",
        });

        const gridSheets = gridResponse.sheets ?? [];

        for (const monthSpec of rollingMonths) {
            const tab = resolveMonthSheetTab(gridSheets, monthSpec.tabKey);
            if (tab) {
                resolvedMonthTabs.set(monthSpec.tabKey, tab);
            }
        }

        const directoryTab = resolveDirectorySheetTab(sheetsList);

        let importedBlocksCount = 0;
        let importedUnblocksCount = 0;
        const customHostTextMap = new Map<string, string>();

        // 3. PHASE A: Safe Sheet -> App Import (with strict BOLA, structural checks & 3-way diff)
        const monthStructures = new Map<string, ReturnType<typeof extractMonthSheetStructure>>();
        const pendingDraftCellKeys = new Set<string>();

        for (const monthSpec of rollingMonths) {
            const tab = resolvedMonthTabs.get(monthSpec.tabKey);
            if (!tab) {
                continue;
            }

            const isMonthConfirmed = Boolean(
                options.forceConfirm ||
                options.mode === "initialize" ||
                isMonthTabCheckboxConfirmed(tab),
            );

            const structure = extractMonthSheetStructure(tab);
            monthStructures.set(monthSpec.tabKey, structure);

            // Detect duplicate listing_id columns
            for (const dupListingId of structure.duplicateListingIds) {
                if (!allListingIds.includes(dupListingId)) {
                    continue;
                }
                conflictsDetectedCount += 1;
                await recordConflictIfNotOpen({
                    hostUserId,
                    integrationId: integration.integrationId,
                    listingId: dupListingId,
                    monthTab: monthSpec.tabKey,
                    conflictType: "duplicate_listing_row",
                    severity: "high",
                    status: "open",
                    description: `Căn #${dupListingId} đang bị nhân bản thành nhiều cột trong tab ${monthSpec.tabKey}. Đã tạm dừng nhận thay đổi từ các cột trùng để bảo vệ lịch.`,
                });
            }

            // Detect missing active listing columns when Sheet was previously synced
            if (integration.lastSyncedAt) {
                for (const listing of activeOrManagedListings) {
                    const listingCreatedBeforeLastSync =
                        listing.createdAt &&
                        new Date(listing.createdAt).getTime() + 1_000 <
                            new Date(integration.lastSyncedAt).getTime();

                    if (
                        listingCreatedBeforeLastSync &&
                        !structure.rowsByListingId.has(listing.listingId)
                    ) {
                        conflictsDetectedCount += 1;
                        await recordConflictIfNotOpen({
                            hostUserId,
                            integrationId: integration.integrationId,
                            listingId: listing.listingId,
                            monthTab: monthSpec.tabKey,
                            conflictType: "missing_listing_row",
                            severity: "high",
                            status: "auto_repaired",
                            description: `Cột lịch của căn #${listing.listingId} (${listing.title}) bị xóa khỏi tab ${monthSpec.tabKey}. Hệ thống KHÔNG mở trống ngày và đã khôi phục lại cột từ DB.`,
                        });
                        await HostSheetChangeLog.create({
                            hostUserId,
                            integrationId: integration.integrationId,
                            listingId: listing.listingId,
                            direction: "structure_repair",
                            action: "restore_missing_listing_row",
                            previousValue: "missing_row",
                            newValue: `restored_in_${monthSpec.tabKey}`,
                        });
                    }
                }
            }

            // Inspect each non-deleted Host listing row
            for (const listing of activeOrManagedListings) {
                if (structure.duplicateListingIds.has(listing.listingId)) {
                    continue;
                }

                const extractedRows = structure.rowsByListingId.get(listing.listingId);
                if (!extractedRows || extractedRows.length !== 1) {
                    continue;
                }

                const sheetRow = extractedRows[0];
                const listingBookings = bookingsByListing.get(listing.listingId) ?? [];
                const newlyBlockedInMonth: Array<{
                    date: string;
                    prevBlocked: boolean;
                    prevIsAvailable: boolean;
                    prevLockSource: string | null;
                    prevNotes: string | null;
                }> = [];

                for (let day = 1; day <= monthSpec.daysInMonth; day += 1) {
                    const isoDate = formatIsoDate(monthSpec.year, monthSpec.month, day);
                    if (isoDate < todayVN) {
                        continue; // Never import availability mutations for past dates
                    }

                    const cell = sheetRow.cellsByDay.get(day);
                    const classified = classifySheetCalendarCell(cell);
                    const cellKey = `${listing.listingId}:${isoDate}`;
                    const authBooking = findAuthoritativeBookingForDate(
                        listingBookings,
                        isoDate,
                        todayVN,
                        now,
                    );

                    // Active DB booking ALWAYS wins
                    if (authBooking) {
                        if (classified.state === "host_blocked") {
                            conflictsDetectedCount += 1;
                            await recordConflictIfNotOpen({
                                hostUserId,
                                integrationId: integration.integrationId,
                                listingId: listing.listingId,
                                bookingId: authBooking.booking.bookingId,
                                conflictDate: isoDate,
                                monthTab: monthSpec.tabKey,
                                conflictType: "booking_vs_sheet_edit",
                                severity: "critical",
                                status: "open",
                                description: `Ngày ${isoDate} của căn #${listing.listingId} đang có đơn #${authBooking.booking.bookingId} trên hệ thống nhưng bị sửa thủ công trên Google Sheets. Hệ thống giữ nguyên đơn đặt.`,
                                detailsJson: {
                                    sheetRawValue: classified.rawValue,
                                    sheetBgHex: classified.bgHex,
                                    bookingId: authBooking.booking.bookingId,
                                    bookingStatus: authBooking.booking.status,
                                },
                            });
                        }
                        continue;
                    }

                    const cal = calendarMap.get(cellKey);
                    const snap = snapshotMap.get(cellKey);
                    const isBlockedByAdmin = Boolean(cal?.isBlockedByAdmin);
                    const isMaintenanceLock = cal?.lockSource === "maintenance";

                    if (isBlockedByAdmin || isMaintenanceLock) {
                        continue;
                    }

                    const appBlocked = Boolean(cal?.isBlockedByHost);
                    const calRev = Number(cal?.syncRevision ?? 0);
                    const snapRev = Number(snap?.syncRevision ?? 0);
                    const snapAppBlocked = Boolean(snap?.lastAppBlockedByHost);

                    const appChanged = snap
                        ? calRev > snapRev || appBlocked !== snapAppBlocked
                        : appBlocked || calRev > 0;

                    // Ignore stale booking markers left on Sheet from an expired/cancelled booking
                    if (classified.state === "pending_hold" || classified.state === "booked") {
                        continue;
                    }

                    const sheetWantsBlock = classified.state === "host_blocked";
                    const prevSheetManualBlock = snap ? snap.lastSheetState === "host_blocked" : false;
                    const sheetBlockChanged = snap ? sheetWantsBlock !== prevSheetManualBlock : sheetWantsBlock;

                    const defaultDailyPrice = Number(getDefaultDailyPrice(listing, isoDate) ?? 0);
                    const currentEffectivePrice =
                        cal?.priceOverride !== null && cal?.priceOverride !== undefined
                            ? Number(cal.priceOverride)
                            : defaultDailyPrice;
                    const parsedSheetPrice = parsePriceFromSheetText(classified.rawValue);
                    const prevSheetPrice = snap?.lastSheetRawValue ? parsePriceFromSheetText(snap.lastSheetRawValue) : null;

                    const sheetPriceChanged =
                        classified.state === "empty" &&
                        (parsedSheetPrice !== null
                            ? parsedSheetPrice !== currentEffectivePrice && parsedSheetPrice !== prevSheetPrice
                            : classified.rawValue === "" && cal?.priceOverride !== null && cal?.priceOverride !== undefined);

                    const sheetChanged = sheetBlockChanged || sheetPriceChanged;

                    if (classified.state === "host_blocked" && classified.rawValue && !isPriceOrNumericText(classified.rawValue)) {
                        customHostTextMap.set(
                            cellKey,
                            sanitizeSheetTextValue(classified.rawValue, 24) || "K",
                        );
                    }

                    if (!sheetChanged) {
                        continue;
                    }

                    if (!isMonthConfirmed) {
                        pendingDraftCellKeys.add(cellKey);
                        continue;
                    }

                    if (
                        appChanged &&
                        (appBlocked !== sheetWantsBlock ||
                            (sheetPriceChanged &&
                                parsedSheetPrice !== null &&
                                cal?.priceOverride !== null &&
                                cal?.priceOverride !== undefined &&
                                Number(cal.priceOverride) !== parsedSheetPrice))
                    ) {
                        // Concurrent conflict between App and Sheet -> fail-safe to BLOCKED (hoặc giữ nguyên giá App khi đụng độ giá)!
                        conflictsDetectedCount += 1;
                        const nextRev = Math.max(calRev, snapRev) + 1;
                        if (appBlocked !== sheetWantsBlock) {
                            if (cal) {
                                cal.isBlockedByHost = true;
                                cal.isAvailable = false;
                                cal.lockSource = "app_manual";
                                cal.syncRevision = nextRev;
                                cal.lastSheetSyncedAt = now;
                                await cal.save();
                            } else {
                                const created = await AvailabilityCalendar.create({
                                    listingId: listing.listingId,
                                    date: isoDate,
                                    isAvailable: false,
                                    isBlockedByHost: true,
                                    isBlockedByAdmin: false,
                                    lockSource: "app_manual",
                                    priceOverride: null,
                                    minNightsOverride: null,
                                    notes: "Khóa an toàn do xung đột đồng thời App & Google Sheets",
                                    syncRevision: nextRev,
                                    lastSheetSyncedAt: now,
                                });
                                calendarMap.set(cellKey, created);
                            }
                            mutatedListingIds.add(listing.listingId);
                        }

                        await recordConflictIfNotOpen({
                            hostUserId,
                            integrationId: integration.integrationId,
                            listingId: listing.listingId,
                            conflictDate: isoDate,
                            monthTab: monthSpec.tabKey,
                            conflictType: "app_vs_sheet_concurrent",
                            severity: "high",
                            status: "open",
                            description:
                                appBlocked !== sheetWantsBlock
                                    ? `Xung đột chỉnh sửa đồng thời ngày ${isoDate} (căn #${listing.listingId}) giữa App và Google Sheets — đã ưu tiên khóa ngày để tránh trùng lịch.`
                                    : `Xung đột đổi giá đồng thời ngày ${isoDate} (căn #${listing.listingId}) giữa App và Google Sheets — giữ nguyên giá trên App chờ kiểm tra.`,
                        });
                        continue;
                    }

                    if (sheetWantsBlock) {
                        if (!appBlocked) {
                            newlyBlockedInMonth.push({
                                date: isoDate,
                                prevBlocked: appBlocked,
                                prevIsAvailable: cal ? Boolean(cal.isAvailable) : true,
                                prevLockSource: cal?.lockSource ?? null,
                                prevNotes: cal?.notes ?? null,
                            });
                        }

                        const nextRev = Math.max(calRev, snapRev) + 1;
                        const customNote =
                            classified.rawValue &&
                            classified.rawValue.toUpperCase() !== "K" &&
                            !isPriceOrNumericText(classified.rawValue)
                                ? sanitizeSheetTextValue(classified.rawValue, 180)
                                : cal?.notes ?? "Khóa lịch từ Google Sheets";

                        if (cal) {
                            cal.isBlockedByHost = true;
                            cal.isAvailable = false;
                            cal.lockSource = "sheet_manual";
                            cal.notes = customNote;
                            if (parsedSheetPrice !== null && parsedSheetPrice > 0) {
                                cal.priceOverride = parsedSheetPrice;
                            }
                            cal.syncRevision = nextRev;
                            cal.lastSheetSyncedAt = now;
                            await cal.save();
                        } else {
                            const created = await AvailabilityCalendar.create({
                                listingId: listing.listingId,
                                date: isoDate,
                                isAvailable: false,
                                isBlockedByHost: true,
                                isBlockedByAdmin: false,
                                lockSource: "sheet_manual",
                                priceOverride: parsedSheetPrice !== null && parsedSheetPrice > 0 ? parsedSheetPrice : null,
                                minNightsOverride: null,
                                notes: customNote,
                                syncRevision: nextRev,
                                lastSheetSyncedAt: now,
                            });
                            calendarMap.set(cellKey, created);
                        }

                        importedBlocksCount += 1;
                        mutatedListingIds.add(listing.listingId);
                        await HostSheetChangeLog.create({
                            hostUserId,
                            integrationId: integration.integrationId,
                            listingId: listing.listingId,
                            targetDate: isoDate,
                            direction: "sheet_to_app",
                            action: "host_block_added",
                            previousValue: "available",
                            newValue: classified.rawValue || "K",
                            metadataJson: { bgHex: classified.bgHex, monthTab: monthSpec.tabKey },
                        });
                    } else if (cal && cal.isBlockedByHost) {
                        // Sheet intentionally cleared a previously synced host_blocked cell -> safe unblock
                        const nextRev = Math.max(calRev, snapRev) + 1;
                        cal.isBlockedByHost = false;
                        cal.lockSource = null;
                        cal.isAvailable = !cal.isBlockedByAdmin;
                        if (
                            cal.notes === "Khóa lịch từ Google Sheets" ||
                            cal.lockSource === null
                        ) {
                            cal.notes = null;
                        }

                        // If host typed a specific price while unblocking
                        if (parsedSheetPrice !== null && parsedSheetPrice !== defaultDailyPrice) {
                            cal.priceOverride = parsedSheetPrice;
                        }

                        cal.syncRevision = nextRev;
                        cal.lastSheetSyncedAt = now;

                        if (
                            cal.isAvailable &&
                            !cal.isBlockedByAdmin &&
                            cal.priceOverride === null &&
                            cal.minNightsOverride === null &&
                            cal.notes === null
                        ) {
                            await cal.destroy();
                            calendarMap.delete(cellKey);
                        } else {
                            await cal.save();
                        }

                        importedUnblocksCount += 1;
                        mutatedListingIds.add(listing.listingId);
                        await HostSheetChangeLog.create({
                            hostUserId,
                            integrationId: integration.integrationId,
                            listingId: listing.listingId,
                            targetDate: isoDate,
                            direction: "sheet_to_app",
                            action: "host_block_removed",
                            previousValue: "host_blocked",
                            newValue: "available",
                            metadataJson: { monthTab: monthSpec.tabKey },
                        });

                        if (parsedSheetPrice !== null && parsedSheetPrice !== defaultDailyPrice) {
                            await HostSheetChangeLog.create({
                                hostUserId,
                                integrationId: integration.integrationId,
                                listingId: listing.listingId,
                                targetDate: isoDate,
                                direction: "sheet_to_app",
                                action: "price_override_updated",
                                previousValue: String(defaultDailyPrice),
                                newValue: String(parsedSheetPrice),
                                metadataJson: { monthTab: monthSpec.tabKey, defaultPrice: defaultDailyPrice },
                            });
                        }
                    } else if (sheetPriceChanged) {
                        const nextRev = Math.max(calRev, snapRev) + 1;
                        if (parsedSheetPrice !== null) {
                            const targetOverride = parsedSheetPrice === defaultDailyPrice ? null : parsedSheetPrice;
                            if (cal) {
                                cal.priceOverride = targetOverride;
                                cal.syncRevision = nextRev;
                                cal.lastSheetSyncedAt = now;
                                if (
                                    cal.isAvailable &&
                                    !cal.isBlockedByHost &&
                                    !cal.isBlockedByAdmin &&
                                    cal.priceOverride === null &&
                                    cal.minNightsOverride === null &&
                                    cal.notes === null
                                ) {
                                    await cal.destroy();
                                    calendarMap.delete(cellKey);
                                } else {
                                    await cal.save();
                                }
                            } else if (targetOverride !== null) {
                                const created = await AvailabilityCalendar.create({
                                    listingId: listing.listingId,
                                    date: isoDate,
                                    isAvailable: true,
                                    isBlockedByHost: false,
                                    isBlockedByAdmin: false,
                                    lockSource: null,
                                    priceOverride: targetOverride,
                                    minNightsOverride: null,
                                    notes: null,
                                    syncRevision: nextRev,
                                    lastSheetSyncedAt: now,
                                });
                                calendarMap.set(cellKey, created);
                            }

                            importedUnblocksCount += 1;
                            mutatedListingIds.add(listing.listingId);
                            await HostSheetChangeLog.create({
                                hostUserId,
                                integrationId: integration.integrationId,
                                listingId: listing.listingId,
                                targetDate: isoDate,
                                direction: "sheet_to_app",
                                action: "price_override_updated",
                                previousValue: String(currentEffectivePrice),
                                newValue: String(parsedSheetPrice),
                                metadataJson: { monthTab: monthSpec.tabKey, defaultPrice: defaultDailyPrice },
                            });
                        } else if (classified.rawValue === "" && cal && cal.priceOverride !== null) {
                            // Host cleared the cell on sheet -> revert to default price
                            cal.priceOverride = null;
                            cal.syncRevision = nextRev;
                            cal.lastSheetSyncedAt = now;
                            if (
                                cal.isAvailable &&
                                !cal.isBlockedByHost &&
                                !cal.isBlockedByAdmin &&
                                cal.priceOverride === null &&
                                cal.minNightsOverride === null &&
                                cal.notes === null
                            ) {
                                await cal.destroy();
                                calendarMap.delete(cellKey);
                            } else {
                                await cal.save();
                            }

                            importedUnblocksCount += 1;
                            mutatedListingIds.add(listing.listingId);
                            await HostSheetChangeLog.create({
                                hostUserId,
                                integrationId: integration.integrationId,
                                listingId: listing.listingId,
                                targetDate: isoDate,
                                direction: "sheet_to_app",
                                action: "price_override_removed",
                                previousValue: String(currentEffectivePrice),
                                newValue: String(defaultDailyPrice),
                                metadataJson: { monthTab: monthSpec.tabKey },
                            });
                        }
                    }
                }

                // Bulk column block guard (accidental whole-column color fill warning + 1-click Undo!)
                if (newlyBlockedInMonth.length >= env.googleSheetsBulkChangeWarnThreshold) {
                    conflictsDetectedCount += 1;
                    await recordConflictIfNotOpen({
                        hostUserId,
                        integrationId: integration.integrationId,
                        listingId: listing.listingId,
                        monthTab: monthSpec.tabKey,
                        conflictType: "bulk_row_block_warning",
                        severity: "medium",
                        status: "open",
                        description: `Cảnh báo khóa hàng loạt: Căn #${listing.listingId} (${listing.title}) vừa bị khóa cùng lúc ${newlyBlockedInMonth.length} ngày trong tháng ${monthSpec.tabKey}. Bạn có thể bấm Hoàn tác nếu tô nhầm cột.`,
                        detailsJson: {
                            count: newlyBlockedInMonth.length,
                            monthTab: monthSpec.tabKey,
                            previousStates: newlyBlockedInMonth,
                        },
                    });
                }
            }
        }

        // 4. PHASE B: Authoritative Render & Diff Export (App -> Sheet)
        const batchRequests: Array<Record<string, unknown>> = [];
        let exportedCellsCount = 0;
        let appendedListingRowsCount = 0;
        const snapshotUpserts: Array<{
            hostUserId: number;
            listingId: number;
            date: string;
            lastSheetState: "empty" | "host_blocked" | "pending_hold" | "booked";
            lastSheetRawValue: string | null;
            lastSheetBgHex: string | null;
            lastAppBlockedByHost: boolean;
            lastActiveBookingId: number | null;
            lockSource: HostSheetLockSource;
            syncRevision: number;
            syncedAt: Date;
        }> = [];

        if (directoryTab) {
            batchRequests.push(
                ...buildDirectoryTabRequests(
                    directoryTab,
                    hostListings.map((l) => ({
                        listingId: l.listingId,
                        title: l.title,
                        district: l.district,
                        city: l.city,
                        basePrice: Number(l.basePrice ?? 0),
                        status: l.status,
                        deletedAt: l.deletedAt ?? null,
                    })),
                ),
            );
        }

        for (const monthSpec of rollingMonths) {
            const tab = resolvedMonthTabs.get(monthSpec.tabKey);
            if (!tab) {
                continue;
            }

            const isMonthConfirmed = Boolean(
                options.forceConfirm ||
                options.mode === "initialize" ||
                isMonthTabCheckboxConfirmed(tab),
            );

            const sheetId = tab.properties.sheetId;
            const structure = monthStructures.get(monthSpec.tabKey) ?? extractMonthSheetStructure(tab);

            // Chỉ reset checkbox A1 về false khi tháng đã được xác nhận hoặc đang khởi tạo; không ghi đè A1 trên lượt poll nháp.
            batchRequests.push(
                ...buildMonthTabHeaderRequests(tab, monthSpec, {
                    listingCount: hostListings.length,
                    resetCheckbox: isMonthConfirmed || options.mode === "initialize",
                }),
            );

            const archivedPresentEntries: Array<{
                listing: ListingDocument;
                sourceCol: ExtractedSheetListingRow;
            }> = [];
            for (const archivedListing of hostListings.filter((l) => Boolean(l.deletedAt))) {
                const existingArchivedCols = structure.rowsByListingId.get(archivedListing.listingId) ?? [];
                if (existingArchivedCols.length >= 1) {
                    archivedPresentEntries.push({
                        listing: archivedListing,
                        sourceCol: existingArchivedCols[0],
                    });
                }
            }

            let nextAppendColIndex = structure.nextAppendColIndex ?? structure.nextAppendRowIndex;
            const currentGridColCount = tab.properties.gridProperties?.columnCount ?? 26;
            const requiredColCount =
                nextAppendColIndex + activeOrManagedListings.length + archivedPresentEntries.length + 5;
            if (requiredColCount > currentGridColCount) {
                batchRequests.push({
                    appendDimension: {
                        sheetId,
                        dimension: "COLUMNS",
                        length: requiredColCount - currentGridColCount,
                    },
                });
            }

            const hasListingAtCol1 =
                structure.isVerticalLayout &&
                Array.from(structure.rowsByListingId.values()).some((rows) =>
                    rows.some((r) => r.colIndex === SHEET_DAY_COLUMN_OFFSET),
                );
            const shouldRealignSequential =
                options.mode === "initialize" || !structure.isVerticalLayout || !hasListingAtCol1;

            /**
             * Giải thuật đồng bộ thẻ `DeveloperMetadata` khóa `agy_listing_id` trên cột `colIndex`:
             * giữ lại tối đa 1 bản ghi khớp `expectedListingId`, xóa mọi bản ghi siêu dữ liệu thừa/lệch mã
             * và tạo mới nếu cột chưa được gắn thẻ định danh bất biến.
             */
            const syncColumnDeveloperMetadata = (colIndex: number, expectedListingId: number) => {
                const existingMetas = structure.columnMetadataEntriesByCol.get(colIndex) ?? [];
                let keptMatching = false;

                for (const meta of existingMetas) {
                    const parsedId = parsePositiveListingId(meta.metadataValue);
                    if (parsedId === expectedListingId && !keptMatching) {
                        keptMatching = true;
                        continue;
                    }
                    if (meta.metadataId !== undefined) {
                        batchRequests.push({
                            deleteDeveloperMetadata: {
                                dataFilter: {
                                    developerMetadataLookup: {
                                        metadataId: meta.metadataId,
                                    },
                                },
                            },
                        });
                    }
                }

                if (!keptMatching) {
                    batchRequests.push({
                        createDeveloperMetadata: {
                            developerMetadata: {
                                metadataKey: SHEET_METADATA_KEYS.LISTING_ROW,
                                metadataValue: String(expectedListingId),
                                location: {
                                    dimensionRange: {
                                        sheetId,
                                        dimension: "COLUMNS",
                                        startIndex: colIndex,
                                        endIndex: colIndex + 1,
                                    },
                                },
                                visibility: "DOCUMENT",
                            },
                        },
                    });
                }
            };

            if (!structure.isVerticalLayout) {
                // Clean up leftover horizontal cells in guide rows (C1:AG8) and rows below the vertical month grid
                batchRequests.push({
                    updateCells: {
                        range: {
                            sheetId,
                            startRowIndex: 0,
                            endRowIndex: SHEET_GUIDE_ROW_COUNT,
                            startColumnIndex: 2,
                            endColumnIndex: 35,
                        },
                        fields: "userEnteredValue,userEnteredFormat,note",
                    },
                });
                const oldRowLen = tab.data?.[0]?.rowData?.length ?? 0;
                const verticalEndRow = SHEET_CALENDAR_START_ROW_INDEX + monthSpec.daysInMonth;
                if (oldRowLen > verticalEndRow) {
                    batchRequests.push({
                        updateCells: {
                            range: {
                                sheetId,
                                startRowIndex: verticalEndRow,
                                endRowIndex: oldRowLen + 2,
                                startColumnIndex: 0,
                                endColumnIndex: 35,
                            },
                            fields: "userEnteredValue,userEnteredFormat,note",
                        },
                    });
                }
                for (const rm of tab.data?.[0]?.rowMetadata ?? []) {
                    for (const meta of rm?.developerMetadata ?? []) {
                        if (
                            meta.metadataKey === SHEET_METADATA_KEYS.LISTING_ROW &&
                            meta.metadataId !== undefined
                        ) {
                            batchRequests.push({
                                deleteDeveloperMetadata: {
                                    dataFilter: {
                                        developerMetadataLookup: {
                                            metadataId: meta.metadataId,
                                        },
                                    },
                                },
                            });
                        }
                    }
                }
            }

            if (shouldRealignSequential) {
                const totalAssignedCols =
                    activeOrManagedListings.length + archivedPresentEntries.length;
                const lastAssignedColIndex = SHEET_DAY_COLUMN_OFFSET + totalAssignedCols - 1;
                const maxOldColIndex = Math.max(structure.nextAppendColIndex, 5);
                if (maxOldColIndex > lastAssignedColIndex) {
                    batchRequests.push({
                        updateCells: {
                            range: {
                                sheetId,
                                startRowIndex: SHEET_GUIDE_ROW_COUNT,
                                endRowIndex: SHEET_CALENDAR_START_ROW_INDEX + monthSpec.daysInMonth,
                                startColumnIndex: lastAssignedColIndex + 1,
                                endColumnIndex: maxOldColIndex + 2,
                            },
                            fields: "userEnteredValue,userEnteredFormat,note",
                        },
                    });
                    for (let clearedCol = lastAssignedColIndex + 1; clearedCol <= maxOldColIndex + 1; clearedCol += 1) {
                        for (const staleMeta of structure.columnMetadataEntriesByCol.get(clearedCol) ?? []) {
                            if (staleMeta.metadataId !== undefined) {
                                batchRequests.push({
                                    deleteDeveloperMetadata: {
                                        dataFilter: {
                                            developerMetadataLookup: {
                                                metadataId: staleMeta.metadataId,
                                            },
                                        },
                                    },
                                });
                            }
                        }
                    }
                }
            }

            for (const [listingIdx, listing] of activeOrManagedListings.entries()) {
                const existingRows = structure.rowsByListingId.get(listing.listingId) ?? [];
                const targetRow = existingRows.length >= 1 ? existingRows[0] : null;
                const colIndex = shouldRealignSequential
                    ? SHEET_DAY_COLUMN_OFFSET + listingIdx
                    : (targetRow ? targetRow.colIndex : nextAppendColIndex++);
                const isNewCol =
                    !targetRow || !structure.isVerticalLayout || colIndex !== targetRow.colIndex;

                if (isNewCol) {
                    appendedListingRowsCount += 1;
                }

                const listingBookings = bookingsByListing.get(listing.listingId) ?? [];
                const safeTitle =
                    listing.status === "inactive"
                        ? sanitizeSheetTextValue(`[TẠM ẨN] ${listing.title}`)
                        : sanitizeSheetTextValue(listing.title);

                const colIdCell = buildCalendarCellWriteData({
                    text: String(listing.listingId),
                    bgColor: SHEET_COLORS.SUBHEADER_BG,
                    bold: true,
                    forcePlainText: true,
                }).cell;

                const colTitleCell: RawSheetCell = {
                    userEnteredValue: { stringValue: safeTitle },
                    userEnteredFormat: {
                        backgroundColorStyle: { rgbColor: SHEET_COLORS.WHITE },
                        horizontalAlignment: "LEFT",
                        textFormat: { bold: true, fontFamily: SHEET_FONT_FAMILY },
                    },
                };

                const layoutShifted =
                    structure.guideRowCount !== undefined &&
                    structure.guideRowCount !== SHEET_GUIDE_ROW_COUNT;

                // Ensure Col Header 1 (Listing ID at Row 10: ô B10, C10...) & Col Header 2 (Title at Row 11: ô B11, C11...)
                if (
                    isNewCol ||
                    layoutShifted ||
                    targetRow.colAText !== String(listing.listingId) ||
                    targetRow.colBTitle !== safeTitle ||
                    targetRow.colMismatch
                ) {
                    batchRequests.push({
                        updateCells: {
                            range: {
                                sheetId,
                                startRowIndex: SHEET_GUIDE_ROW_COUNT,
                                endRowIndex: SHEET_HEADER_ROW_COUNT,
                                startColumnIndex: colIndex,
                                endColumnIndex: colIndex + 1,
                            },
                            rows: [{ values: [colIdCell] }, { values: [colTitleCell] }],
                            fields: "userEnteredValue,userEnteredFormat(backgroundColorStyle,horizontalAlignment,textFormat.bold,textFormat.fontFamily,numberFormat)",
                        },
                    });
                }

                syncColumnDeveloperMetadata(colIndex, listing.listingId);

                // Build day cells 1..daysInMonth down rows 12..(11+daysInMonth)
                const fullColCells: RawSheetCell[] = [];
                let anyDayChangedInCol = isNewCol || layoutShifted;

                for (let day = 1; day <= monthSpec.daysInMonth; day += 1) {
                    const existingCell = targetRow?.cellsByDay.get(day);
                    const isoDate = formatIsoDate(monthSpec.year, monthSpec.month, day);
                    const cellKey = `${listing.listingId}:${isoDate}`;
                    const authBooking = findAuthoritativeBookingForDate(
                        listingBookings,
                        isoDate,
                        todayVN,
                        now,
                    );
                    const cal = calendarMap.get(cellKey);

                    if (!isMonthConfirmed && pendingDraftCellKeys.has(cellKey) && existingCell && !authBooking) {
                        fullColCells.push(existingCell);
                        continue;
                    }

                    let desiredText = "";
                    let desiredNumberValue: number | undefined;
                    let desiredColor: SheetRgbColor = SHEET_COLORS.WHITE;
                    let desiredBold = false;
                    let desiredNote = "";
                    let snapState: "empty" | "host_blocked" | "pending_hold" | "booked" = "empty";
                    let snapLockSource: HostSheetLockSource = "none";
                    let activeBookingId: number | null = null;

                    if (authBooking) {
                        activeBookingId = authBooking.booking.bookingId;
                        const dailyPrice = cal?.priceOverride ?? getDefaultDailyPrice(listing, isoDate);
                        if (dailyPrice !== null && dailyPrice !== undefined && Number(dailyPrice) > 0) {
                            desiredNumberValue = Math.round(Number(dailyPrice));
                            desiredText = String(desiredNumberValue);
                        } else {
                            desiredText = "";
                        }

                        if (authBooking.category === "pending_hold") {
                            desiredColor = SHEET_COLORS.PENDING_HOLD_ORANGE;
                            desiredBold = false;
                            desiredNote = `Giữ chỗ chờ thanh toán #${activeBookingId} (${authBooking.booking.checkInDate} → ${authBooking.booking.checkOutDate})`;
                            snapState = "pending_hold";
                            snapLockSource = "booking_hold";
                        } else {
                            desiredColor = SHEET_COLORS.BOOKED_GREEN;
                            desiredBold = false;
                            desiredNote = `Đã đặt #${activeBookingId} (${authBooking.booking.checkInDate} → ${authBooking.booking.checkOutDate})`;
                            snapState = "booked";
                            snapLockSource = "booking_paid";
                        }
                    } else if (cal?.isBlockedByAdmin) {
                        desiredText = "K";
                        desiredColor = SHEET_COLORS.HOST_BLOCKED_RED;
                        desiredBold = true;
                        desiredNote = "Khóa bởi Quản trị viên";
                        snapState = "host_blocked";
                        snapLockSource = "admin_lock";
                    } else if (cal?.isBlockedByHost || cal?.isAvailable === false) {
                        const existingClassified = classifySheetCalendarCell(existingCell);
                        const dailyPrice = cal?.priceOverride ?? getDefaultDailyPrice(listing, isoDate);
                        const existingPrice = existingClassified.rawValue ? parsePriceFromSheetText(existingClassified.rawValue) : null;
                        const effectivePriceNum = dailyPrice !== null && dailyPrice !== undefined && Number(dailyPrice) > 0
                            ? Math.round(Number(dailyPrice))
                            : (existingPrice ?? null);

                        const preservedCustomText =
                            customHostTextMap.get(cellKey) ||
                            (existingClassified.state === "host_blocked" &&
                            existingClassified.rawValue &&
                            !isPriceOrNumericText(existingClassified.rawValue)
                                ? sanitizeSheetTextValue(existingClassified.rawValue, 24)
                                : null);

                        if (preservedCustomText) {
                            desiredText = preservedCustomText;
                            desiredNumberValue = undefined;
                        } else if (effectivePriceNum !== null) {
                            desiredNumberValue = effectivePriceNum;
                            desiredText = String(effectivePriceNum);
                        } else {
                            desiredText = "";
                            desiredNumberValue = undefined;
                        }

                        desiredColor = SHEET_COLORS.HOST_BLOCKED_RED;
                        desiredBold = true;
                        desiredNote = cal?.notes ? sanitizeSheetTextValue(cal.notes, 200) : "Host khóa lịch";
                        snapState = "host_blocked";
                        snapLockSource =
                            cal?.lockSource === "sheet_manual" ? "sheet_manual" : "app_manual";
                    } else {
                        snapState = "empty";
                        snapLockSource = "none";
                        const dailyPrice = cal?.priceOverride ?? getDefaultDailyPrice(listing, isoDate);
                        if (dailyPrice !== null && dailyPrice !== undefined && Number(dailyPrice) > 0) {
                            desiredNumberValue = Math.round(Number(dailyPrice));
                            desiredText = String(desiredNumberValue);
                        } else {
                            desiredText = "";
                        }
                    }

                    const dayCell = buildCalendarCellWriteData({
                        text: desiredText,
                        numberValue: desiredNumberValue,
                        bgColor: desiredColor,
                        bold: desiredBold,
                        note: desiredNote,
                        fontFamily: SHEET_FONT_FAMILY,
                    }).cell;

                    fullColCells.push(dayCell);

                    if (!isCellDisplayEqual(existingCell, desiredText, desiredColor, desiredNumberValue)) {
                        anyDayChangedInCol = true;
                        exportedCellsCount += 1;
                    }

                    snapshotUpserts.push({
                        hostUserId,
                        listingId: listing.listingId,
                        date: isoDate,
                        lastSheetState: snapState,
                        lastSheetRawValue: desiredText || null,
                        lastSheetBgHex: rgbToHex(desiredColor),
                        lastAppBlockedByHost: Boolean(cal?.isBlockedByHost),
                        lastActiveBookingId: activeBookingId,
                        lockSource: snapLockSource,
                        syncRevision: Number(cal?.syncRevision ?? 0),
                        syncedAt: now,
                    });
                }

                if (anyDayChangedInCol) {
                    batchRequests.push({
                        updateCells: {
                            range: {
                                sheetId,
                                startRowIndex: SHEET_CALENDAR_START_ROW_INDEX,
                                endRowIndex: SHEET_CALENDAR_START_ROW_INDEX + monthSpec.daysInMonth,
                                startColumnIndex: colIndex,
                                endColumnIndex: colIndex + 1,
                            },
                            rows: fullColCells.map((c) => ({ values: [c] })),
                            fields: "userEnteredValue,userEnteredFormat(backgroundColorStyle,horizontalAlignment,textFormat.bold,textFormat.fontFamily,numberFormat),note",
                        },
                    });
                }
            }

            // Preserve soft-deleted (archived) listings' columns and history without overwriting or losing them
            for (const [archIdx, { listing: archivedListing, sourceCol }] of archivedPresentEntries.entries()) {
                const archivedTitle = sanitizeSheetTextValue(`[ĐÃ NGỪNG] ${archivedListing.title}`);
                const archivedColIndex = shouldRealignSequential
                    ? SHEET_DAY_COLUMN_OFFSET + activeOrManagedListings.length + archIdx
                    : sourceCol.colIndex;
                const movedArchivedCol =
                    !structure.isVerticalLayout || archivedColIndex !== sourceCol.colIndex;

                const layoutShiftedArch =
                    structure.guideRowCount !== undefined &&
                    structure.guideRowCount !== SHEET_GUIDE_ROW_COUNT;

                if (
                    movedArchivedCol ||
                    layoutShiftedArch ||
                    sourceCol.colAText !== String(archivedListing.listingId) ||
                    sourceCol.colBTitle !== archivedTitle ||
                    sourceCol.colMismatch
                ) {
                    const archIdCell = buildCalendarCellWriteData({
                        text: String(archivedListing.listingId),
                        bgColor: SHEET_COLORS.ARCHIVED_BG,
                        bold: true,
                        forcePlainText: true,
                    }).cell;

                    const archTitleCell: RawSheetCell = {
                        userEnteredValue: { stringValue: archivedTitle },
                        userEnteredFormat: {
                            backgroundColorStyle: { rgbColor: SHEET_COLORS.ARCHIVED_BG },
                            horizontalAlignment: "LEFT",
                            textFormat: { bold: false, fontFamily: SHEET_FONT_FAMILY },
                        },
                    };

                    batchRequests.push({
                        updateCells: {
                            range: {
                                sheetId,
                                startRowIndex: SHEET_GUIDE_ROW_COUNT,
                                endRowIndex: SHEET_HEADER_ROW_COUNT,
                                startColumnIndex: archivedColIndex,
                                endColumnIndex: archivedColIndex + 1,
                            },
                            rows: [{ values: [archIdCell] }, { values: [archTitleCell] }],
                            fields: "userEnteredValue,userEnteredFormat(backgroundColorStyle,horizontalAlignment,textFormat.bold,textFormat.fontFamily,numberFormat)",
                        },
                    });
                }

                syncColumnDeveloperMetadata(archivedColIndex, archivedListing.listingId);

                if (movedArchivedCol || layoutShiftedArch) {
                    const preservedArchCells: RawSheetCell[] = [];
                    for (let day = 1; day <= monthSpec.daysInMonth; day += 1) {
                        const existingArchCell = sourceCol.cellsByDay.get(day);
                        preservedArchCells.push(
                            existingArchCell ??
                                buildCalendarCellWriteData({
                                    text: "",
                                    bgColor: SHEET_COLORS.WHITE,
                                    bold: false,
                                    fontFamily: SHEET_FONT_FAMILY,
                                }).cell,
                        );
                    }
                    batchRequests.push({
                        updateCells: {
                            range: {
                                sheetId,
                                startRowIndex: SHEET_CALENDAR_START_ROW_INDEX,
                                endRowIndex: SHEET_CALENDAR_START_ROW_INDEX + monthSpec.daysInMonth,
                                startColumnIndex: archivedColIndex,
                                endColumnIndex: archivedColIndex + 1,
                            },
                            rows: preservedArchCells.map((c) => ({ values: [c] })),
                            fields: "userEnteredValue,userEnteredFormat(backgroundColorStyle,horizontalAlignment,textFormat.bold,textFormat.fontFamily,numberFormat),note",
                        },
                    });
                }
            }
        }

        if (batchRequests.length > 0) {
            await transport.batchUpdate({
                spreadsheetId: integration.spreadsheetId,
                requests: batchRequests,
            });
        }

        if (snapshotUpserts.length > 0) {
            await HostSheetCellSnapshot.bulkCreate(snapshotUpserts, {
                updateOnDuplicate: [
                    "hostUserId",
                    "lastSheetState",
                    "lastSheetRawValue",
                    "lastSheetBgHex",
                    "lastAppBlockedByHost",
                    "lastActiveBookingId",
                    "lockSource",
                    "syncRevision",
                    "syncedAt",
                ],
            });
        }

        const nextPollAt = new Date(now.getTime() + env.googleSheetsSyncIntervalSeconds * 1000);
        integration.status = "connected";
        integration.spreadsheetTitle =
            metaSpreadsheet.properties?.title?.trim() || integration.spreadsheetTitle;
        integration.canWriteVerified = true;
        integration.lastSyncedAt = now;
        integration.lastPolledAt = now;
        integration.nextPollAt = nextPollAt;
        integration.lastErrorCode = null;
        integration.lastErrorMessage = null;
        integration.consecutiveFailures = 0;
        integration.syncRevision = Number(integration.syncRevision ?? 0) + 1;
        await integration.save();

        // Giải thuật đồng bộ ngược snapshot JSON `listings.availability_calendar` (diệt khóa ma hồi sinh - P1-8):
        // Mỗi khi Sheet Sync tạo/sửa/xóa dòng trên bảng `availability_calendars`, đồng bộ lại mảng JSON trên `Listing`
        // để bộ đọc dự phòng không bao giờ hồi sinh trạng thái khóa cũ sau khi Host mở trống ngày trên Google Sheets.
        if (mutatedListingIds.size > 0) {
            for (const mutatedListingId of mutatedListingIds) {
                const targetListing = activeOrManagedListings.find(
                    (item) => item.listingId === mutatedListingId,
                );
                if (targetListing) {
                    await syncListingCalendarJsonSnapshot(targetListing);
                }
            }
        }

        // Chỉ tự động đóng các cảnh báo lỗi hạ tầng tạm thời (`permission_revoked`, `sync_error`, `quota_limited`)
        // sau khi đồng bộ thành công; GIỮ NGUYÊN trạng thái `open` cho các xung đột cần Chủ nhà quyết định
        // (`bulk_row_block_warning`, `booking_vs_sheet_edit`, `app_vs_sheet_concurrent`).
        await HostSheetSyncConflict.update(
            {
                status: "resolved",
                resolvedByUserId: hostUserId,
                resolvedAt: now,
            },
            {
                where: {
                    hostUserId,
                    integrationId: integration.integrationId,
                    status: "open",
                    conflictType: {
                        [Op.in]: ["permission_revoked", "sync_error", "quota_limited"],
                    },
                    createdAt: { [Op.lt]: now },
                },
            },
        );

        return {
            importedBlocksCount,
            importedUnblocksCount,
            exportedCellsCount,
            appendedListingRowsCount,
            conflictsDetectedCount,
            syncedAt: now.toISOString(),
        };
    } catch (error) {
        const mapped = mapSheetsErrorToIntegrationStatus(error);
        integration.status = mapped.status;
        integration.lastErrorCode = mapped.code;
        integration.lastErrorMessage = mapped.message;
        integration.consecutiveFailures = Number(integration.consecutiveFailures ?? 0) + 1;
        if (mapped.code === "PERMISSION_DENIED") {
            integration.canWriteVerified = false;
            await recordConflictIfNotOpen({
                hostUserId,
                integrationId: integration.integrationId,
                conflictType: "permission_revoked",
                severity: "critical",
                status: "open",
                description: mapped.message,
            }).catch(() => undefined);
        }
        await integration.save().catch(() => undefined);

        if (error instanceof GoogleSheetsClientError) {
            throw new ApiError(error.httpStatus, error.message);
        }
        throw error;
    } finally {
        await releaseHostSyncLease(integration.integrationId, leaseToken);
    }
};

/**
 * Giải thuật kết nối bảng tính Google Sheets cho Chủ nhà:
 * 1. Phân tích & xác thực liên kết chống SSRF qua `parseAndValidateSpreadsheetInput`.
 * 2. Đảm bảo tính độc quyền của bảng tính: từ chối `409 Conflict` nếu `spreadsheetId` đã gắn với chủ nhà khác.
 * 3. Xác minh quyền ghi thực sự (`Editor`) của Service Account qua `verifySpreadsheetEditorAccess`.
 * 4. Lưu cấu hình `HostSheetIntegration`, ghi nhật ký kiểm toán `AuditLog`, xếp hàng công việc khởi tạo
 *    và ưu tiên chạy ngay chu kỳ dựng khung lịch chuẩn (`mode = "initialize"`), tự động chuyển tiếp an toàn
 *    sang worker nền nếu phiên khởi tạo tức thời gặp nghẽn tạm thời.
 */
export const connectHostSpreadsheet = async (
    hostUserId: number,
    input: ConnectHostSheetInput,
) => {
    const env = getEnv();
    const { spreadsheetId, canonicalUrl } = parseAndValidateSpreadsheetInput(
        input.spreadsheetUrlOrId,
    );

    const existingForSpreadsheet = await HostSheetIntegration.findOne({
        where: { spreadsheetId },
    });

    if (
        existingForSpreadsheet &&
        Number(existingForSpreadsheet.hostUserId) !== Number(hostUserId)
    ) {
        throw new ApiError(
            409,
            "Google Sheets này đã được liên kết với một tài khoản Chủ nhà khác. Mỗi Chủ nhà sử dụng 1 trang tính riêng.",
        );
    }

    let verifiedAccess: Awaited<ReturnType<typeof verifySpreadsheetEditorAccess>>;
    try {
        verifiedAccess = await verifySpreadsheetEditorAccess(spreadsheetId);
    } catch (error) {
        if (error instanceof GoogleSheetsClientError) {
            const serviceAccountEmail = await getConfiguredServiceAccountEmail().catch(() => null);
            throw new ApiError(error.httpStatus, error.message, [
                {
                    path: "spreadsheetUrlOrId",
                    msg: error.message,
                    ...(serviceAccountEmail ? { serviceAccountEmail } : {}),
                },
            ]);
        }
        throw error;
    }

    const hostEditorEmail =
        input.hostEditorEmail !== undefined
            ? input.hostEditorEmail?.trim() || null
            : env.googleSheetsDefaultHostEditorEmail;

    let integration = await HostSheetIntegration.findOne({
        where: { hostUserId },
    });

    const now = new Date();
    const nextPollAt = new Date(now.getTime() + env.googleSheetsSyncIntervalSeconds * 1000);

    const initialTitle = normalizeSpreadsheetTitle(verifiedAccess.title);

    if (!integration) {
        integration = await HostSheetIntegration.create({
            hostUserId,
            spreadsheetId,
            spreadsheetUrl: canonicalUrl,
            spreadsheetTitle: initialTitle,
            hostEditorEmail,
            serviceAccountEmail: verifiedAccess.serviceAccountEmail,
            status: "connected",
            autoSyncEnabled: input.autoSyncEnabled ?? true,
            strictBookingPrecheck: input.strictBookingPrecheck ?? true,
            permissionVerifiedAt: now,
            canWriteVerified: true,
            nextPollAt,
            lastErrorCode: null,
            lastErrorMessage: null,
            consecutiveFailures: 0,
        });
    } else {
        integration.spreadsheetId = spreadsheetId;
        integration.spreadsheetUrl = canonicalUrl;
        integration.spreadsheetTitle = initialTitle;
        integration.hostEditorEmail = hostEditorEmail;
        integration.serviceAccountEmail = verifiedAccess.serviceAccountEmail;
        integration.status = "connected";
        if (input.autoSyncEnabled !== undefined) {
            integration.autoSyncEnabled = input.autoSyncEnabled;
        }
        if (input.strictBookingPrecheck !== undefined) {
            integration.strictBookingPrecheck = input.strictBookingPrecheck;
        }
        integration.permissionVerifiedAt = now;
        integration.canWriteVerified = true;
        integration.nextPollAt = nextPollAt;
        integration.lastErrorCode = null;
        integration.lastErrorMessage = null;
        integration.consecutiveFailures = 0;
        await integration.save();
    }

    await writeAuditLog({
        actorId: hostUserId,
        action: "host_sheet.connect",
        targetType: "host_sheet_integration",
        targetId: integration.integrationId,
        metadata: {
            spreadsheetId,
            spreadsheetTitle: verifiedAccess.title,
        },
    });

    const initJob = await enqueueHostSheetSyncJob({
        hostUserId,
        jobType: "init_standard_calendar",
        forceEvenIfPaused: true,
    });

    if (input.initializeImmediately !== false) {
        try {
            const cycleResult = await runHostSheetSyncCycle(hostUserId, { mode: "initialize" });
            if (initJob && !cycleResult.skippedBecauseLocked) {
                initJob.status = "succeeded";
                initJob.completedAt = new Date();
                await initJob.save();
            }
        } catch (error) {
            logger.warn("Immediate calendar initialization deferred to durable worker queue", {
                hostUserId,
                errorMessage: error instanceof Error ? error.message : String(error),
            });
        }
    }

    return getHostSheetSyncStatus(hostUserId);
};

/**
 * Giải thuật kiểm tra lại quyền truy cập Chỉnh sửa (`Editor`) trên bảng tính đã kết nối,
 * khôi phục trạng thái `connected` và tự động đóng các cảnh báo `permission_revoked` khi quyền ghi hợp lệ trở lại.
 */
export const verifyHostSpreadsheetPermissions = async (hostUserId: number) => {
    const integration = await HostSheetIntegration.findOne({
        where: { hostUserId },
    });

    if (!integration || integration.status === "disconnected") {
        throw new ApiError(404, "Chủ nhà chưa kết nối Google Sheets");
    }

    try {
        const verified = await verifySpreadsheetEditorAccess(integration.spreadsheetId);
        integration.canWriteVerified = true;
        integration.permissionVerifiedAt = new Date();
        integration.spreadsheetTitle = normalizeSpreadsheetTitle(verified.title);
        integration.serviceAccountEmail =
            verified.serviceAccountEmail ?? integration.serviceAccountEmail;
        integration.status = "connected";
        integration.lastErrorCode = null;
        integration.lastErrorMessage = null;
        integration.consecutiveFailures = 0;
        await integration.save();

        // Auto-resolve any open permission_revoked conflicts
        await HostSheetSyncConflict.update(
            {
                status: "resolved",
                resolvedByUserId: hostUserId,
                resolvedAt: new Date(),
            },
            {
                where: {
                    hostUserId,
                    integrationId: integration.integrationId,
                    conflictType: "permission_revoked",
                    status: "open",
                },
            },
        );
    } catch (error) {
        const mapped = mapSheetsErrorToIntegrationStatus(error);
        integration.status = mapped.status;
        integration.canWriteVerified = false;
        integration.lastErrorCode = mapped.code;
        integration.lastErrorMessage = mapped.message;
        await integration.save();
        throw new ApiError(
            error instanceof GoogleSheetsClientError ? error.httpStatus : 403,
            mapped.message,
        );
    }

    return getHostSheetSyncStatus(hostUserId);
};

/**
 * Kích hoạt chu kỳ khởi tạo và chuẩn hóa lại toàn bộ khung lịch chuẩn 6 tháng trên Google Sheets (`mode = "initialize"`).
 */
export const initializeHostStandardCalendar = async (hostUserId: number) => {
    const syncResult = await runHostSheetSyncCycle(hostUserId, { mode: "initialize" });
    const status = await getHostSheetSyncStatus(hostUserId);
    return {
        ...status,
        lastCycle: syncResult,
    };
};

/**
 * Kích hoạt chu kỳ đồng bộ 2 chiều tức thời (`mode = "bidirectional"`) theo yêu cầu chủ động của Chủ nhà.
 */
export const syncHostSpreadsheetNow = async (hostUserId: number) => {
    const syncResult = await runHostSheetSyncCycle(hostUserId, {
        mode: "bidirectional",
        forceConfirm: true,
        trigger: "manual_sync",
    });
    const status = await getHostSheetSyncStatus(hostUserId);
    return {
        ...status,
        lastCycle: syncResult,
    };
};

/**
 * Cập nhật cấu hình tùy chọn đồng bộ Google Sheets của Chủ nhà (`autoSyncEnabled`, `strictBookingPrecheck`, `hostEditorEmail`).
 */
export const updateHostSheetSettings = async (
    hostUserId: number,
    input: UpdateHostSheetSettingsInput,
) => {
    const integration = await HostSheetIntegration.findOne({
        where: { hostUserId },
    });

    if (!integration || integration.status === "disconnected") {
        throw new ApiError(404, "Chủ nhà chưa kết nối Google Sheets");
    }

    if (input.autoSyncEnabled !== undefined) {
        integration.autoSyncEnabled = input.autoSyncEnabled;
    }
    if (input.strictBookingPrecheck !== undefined) {
        integration.strictBookingPrecheck = input.strictBookingPrecheck;
    }
    if (input.hostEditorEmail !== undefined) {
        integration.hostEditorEmail = input.hostEditorEmail?.trim() || null;
    }

    await integration.save();
    return getHostSheetSyncStatus(hostUserId);
};

/**
 * Giải thuật ngắt kết nối Google Sheets an toàn: chuyển trạng thái về `disconnected`, xóa khóa đồng bộ,
 * hủy toàn bộ tác vụ `pending` còn tồn đọng trong hàng đợi của chủ nhà và lưu nhật ký kiểm toán.
 */
export const disconnectHostSpreadsheet = async (hostUserId: number) => {
    const integration = await HostSheetIntegration.findOne({
        where: { hostUserId },
    });

    if (!integration) {
        return getHostSheetSyncStatus(hostUserId);
    }

    integration.status = "disconnected";
    integration.autoSyncEnabled = false;
    integration.canWriteVerified = false;
    integration.syncLockToken = null;
    integration.syncLockExpiresAt = null;
    await integration.save();

    await HostSheetSyncJob.update(
        { status: "cancelled" },
        {
            where: {
                hostUserId,
                status: "pending",
            },
        },
    );

    await writeAuditLog({
        actorId: hostUserId,
        action: "host_sheet.disconnect",
        targetType: "host_sheet_integration",
        targetId: integration.integrationId,
    });

    return getHostSheetSyncStatus(hostUserId);
};

/**
 * Giải thuật tiền kiểm trực tiếp trên Google Sheets (`Live Pre-booking Verification`) ngay trước khi chốt đơn đặt phòng:
 * 1. Liệt kê tập ngày lưu trú qua `buildReservedDates`, gom nhóm theo từng tab tháng `MM-YYYY` và tải trực tiếp
 *    lưới lịch mới nhất từ Google Sheets.
 * 2. Quét từng ngày lưu trú trên cột của căn hộ: nếu phát hiện ô vừa bị chủ nhà khóa thủ công (`host_blocked`),
 *    lập tức đồng bộ khóa đó vào bảng `AvailabilityCalendar`, ghi nhật ký `prebooking_live_block_detected`
 *    và ném lỗi `409 Conflict` để ngăn trùng đặt phòng (double-booking).
 * 3. Cơ chế chịu lỗi: Nếu phát hiện nhân bản cột hoặc mất kết nối tới Google Sheets API khi `strictBookingPrecheck = true`,
 *    chủ động từ chối giao dịch tạm thời (`409` / `503`) để ưu tiên tính nhất quán lịch phòng.
 *
 * Live pre-check executed BEFORE finalizing a Guest booking when the Host has an active Google Sheet.
 * Prevents double-booking if Host painted a date Red seconds before Guest clicked "Đặt phòng".
 */
export const verifySheetAvailabilityBeforeBooking = async (params: {
    listingId: number;
    hostUserId: number;
    checkInDate: string;
    checkOutDate: string;
}): Promise<{ verified: boolean; skipped?: boolean }> => {
    if (!isHostSheetSyncRuntimeActive()) {
        return { verified: false, skipped: true };
    }

    const integration = await HostSheetIntegration.findOne({
        where: { hostUserId: params.hostUserId },
    });

    if (!integration || integration.status === "disconnected") {
        return { verified: false, skipped: true };
    }

    const reservedDates = buildReservedDates(params.checkInDate, params.checkOutDate);
    if (reservedDates.length === 0) {
        return { verified: true };
    }

    const datesByMonthTab = new Map<string, string[]>();
    for (const date of reservedDates) {
        const tabKey = monthTabKeyFromIsoDate(date);
        if (!tabKey) {
            continue;
        }
        const list = datesByMonthTab.get(tabKey) ?? [];
        list.push(date);
        datesByMonthTab.set(tabKey, list);
    }

    try {
        const transport = getGoogleSheetsTransport();
        const meta = await transport.getSpreadsheet({
            spreadsheetId: integration.spreadsheetId,
            includeGridData: false,
            fields: "spreadsheetId,sheets(properties(sheetId,title,gridProperties),developerMetadata)",
        });

        const sheetsList = meta.sheets ?? [];
        const targetTabs = new Map<string, RawSheetTab>();
        const ranges: string[] = [];

        for (const tabKey of datesByMonthTab.keys()) {
            const tab = resolveMonthSheetTab(sheetsList, tabKey);
            if (tab) {
                targetTabs.set(tabKey, tab);
                ranges.push(buildMonthTabA1Range(tab));
            }
        }

        if (ranges.length === 0) {
            return { verified: true };
        }

        const gridData = await transport.getSpreadsheet({
            spreadsheetId: integration.spreadsheetId,
            ranges,
            includeGridData: true,
            fields: "spreadsheetId,sheets(properties(sheetId,title),developerMetadata,data(startRow,startColumn,rowMetadata.developerMetadata,columnMetadata.developerMetadata,rowData.values(userEnteredValue,userEnteredFormat(backgroundColorStyle,backgroundColor))))",
        });

        const gridSheets = gridData.sheets ?? [];
        const blockedDatesDetected: string[] = [];

        for (const [tabKey, datesInTab] of datesByMonthTab.entries()) {
            const tab = resolveMonthSheetTab(gridSheets, tabKey);
            if (!tab) {
                continue;
            }

            const structure = extractMonthSheetStructure(tab);
            if (structure.duplicateListingIds.has(params.listingId)) {
                if (integration.strictBookingPrecheck) {
                    throw new ApiError(
                        409,
                        "Lịch trực tuyến của chỗ nghỉ đang có xung đột cấu trúc tạm thời, vui lòng thử lại sau ít phút",
                    );
                }
                continue;
            }

            const rows = structure.rowsByListingId.get(params.listingId);
            if (!rows || rows.length !== 1) {
                continue;
            }

            const row = rows[0];
            for (const isoDate of datesInTab) {
                const day = Number(isoDate.slice(8, 10));
                const classified = classifySheetCalendarCell(row.cellsByDay.get(day));
                if (classified.state === "host_blocked") {
                    blockedDatesDetected.push(isoDate);

                    // Immediately persist newly discovered Sheet manual block into DB AvailabilityCalendar
                    const existingCal = await AvailabilityCalendar.findOne({
                        where: {
                            listingId: params.listingId,
                            date: isoDate,
                        },
                    });

                    if (existingCal) {
                        existingCal.isBlockedByHost = true;
                        existingCal.isAvailable = false;
                        existingCal.lockSource = existingCal.lockSource ?? "sheet_manual";
                        existingCal.lastSheetSyncedAt = new Date();
                        await existingCal.save();
                    } else {
                        await AvailabilityCalendar.create({
                            listingId: params.listingId,
                            date: isoDate,
                            isAvailable: false,
                            isBlockedByHost: true,
                            isBlockedByAdmin: false,
                            lockSource: "sheet_manual",
                            priceOverride: null,
                            minNightsOverride: null,
                            notes: classified.rawValue
                                ? sanitizeSheetTextValue(classified.rawValue, 180)
                                : "Khóa lịch từ Google Sheets",
                            syncRevision: 1,
                            lastSheetSyncedAt: new Date(),
                        });
                    }
                }
            }
        }

        if (blockedDatesDetected.length > 0) {
            await HostSheetChangeLog.create({
                hostUserId: params.hostUserId,
                integrationId: integration.integrationId,
                listingId: params.listingId,
                targetDate: blockedDatesDetected[0],
                direction: "sheet_to_app",
                action: "prebooking_live_block_detected",
                previousValue: "available",
                newValue: blockedDatesDetected.join(","),
            }).catch(() => undefined);

            throw new ApiError(
                409,
                "Selected dates include unavailable calendar days",
            );
        }

        return { verified: true };
    } catch (error) {
        if (error instanceof ApiError) {
            throw error;
        }

        const mapped = mapSheetsErrorToIntegrationStatus(error);
        integration.status = mapped.status;
        integration.lastErrorCode = mapped.code;
        integration.lastErrorMessage = mapped.message;
        await integration.save().catch(() => undefined);

        if (integration.strictBookingPrecheck) {
            throw new ApiError(
                503,
                "Tạm thời chưa xác minh được lịch trực tuyến của Chủ nhà, vui lòng thử lại sau ít phút",
            );
        }

        return { verified: false };
    }
};

/**
 * Tổng hợp trạng thái kết nối Google Sheets, số liệu thống kê danh mục căn (đang hoạt động/lưu trữ),
 * số đơn giữ chỗ hiệu lực, danh sách cảnh báo xung đột đang mở và lịch sử đồng bộ gần nhất của Chủ nhà.
 */
export const getHostSheetSyncStatus = async (hostUserId: number) => {
    const env = getEnv();
    const [integration, serviceAccountEmail, hostListings] = await Promise.all([
        HostSheetIntegration.findOne({ where: { hostUserId } }),
        getConfiguredServiceAccountEmail().catch(() => null),
        Listing.findAll({
            where: { hostId: hostUserId },
            attributes: ["listingId", "title", "status", "deletedAt"],
            order: [["listingId", "ASC"]],
        }),
    ]);

    const activeListings = hostListings.filter((l) => !l.deletedAt);
    const archivedListings = hostListings.filter((l) => Boolean(l.deletedAt));
    const activeListingIds = activeListings.map((l) => l.listingId);
    const listingTitleMap = new Map<number, string>(
        hostListings.map((l) => [l.listingId, l.title]),
    );

    const now = new Date();
    const pendingHoldsCount =
        activeListingIds.length === 0
            ? 0
            : await Booking.count({
                  where: {
                      listingId: { [Op.in]: activeListingIds },
                      status: "pending_payment",
                      lockedUntil: { [Op.gt]: now },
                  },
              });

    const isConnected = Boolean(integration && integration.status !== "disconnected");

    if (!integration || !isConnected) {
        return {
            connected: false,
            serviceAccountEmail,
            defaultHostEditorEmail: env.googleSheetsDefaultHostEditorEmail,
            integration: null,
            stats: {
                totalListings: activeListings.length,
                archivedListings: archivedListings.length,
                pendingHoldsCount,
                openConflictsCount: 0,
                syncErrorsCount: 0,
                pendingJobsCount: 0,
            },
            listingsSummary: activeListings.map((l) => ({
                listingId: l.listingId,
                title: l.title,
                status: l.status,
            })),
            openWarnings: [],
            recentLogs: [],
        };
    }

    const [openConflictsCount, failedJobsCount, pendingJobsCount, openWarnings, recentLogs] =
        await Promise.all([
            HostSheetSyncConflict.count({
                where: {
                    hostUserId,
                    integrationId: integration.integrationId,
                    status: "open",
                },
            }),
            HostSheetSyncJob.count({
                where: {
                    hostUserId,
                    integrationId: integration.integrationId,
                    status: "failed",
                    ...(integration.lastSyncedAt
                        ? { updatedAt: { [Op.gt]: integration.lastSyncedAt } }
                        : {}),
                },
            }),
            HostSheetSyncJob.count({
                where: {
                    hostUserId,
                    status: "pending",
                },
            }),
            HostSheetSyncConflict.findAll({
                where: {
                    hostUserId,
                    integrationId: integration.integrationId,
                    status: "open",
                },
                order: [["createdAt", "DESC"]],
                limit: 10,
            }),
            HostSheetChangeLog.findAll({
                where: {
                    hostUserId,
                    integrationId: integration.integrationId,
                },
                order: [["detectedAt", "DESC"]],
                limit: 20,
            }),
        ]);

    const integrationHasError = integration.status !== "connected" ? 1 : 0;

    return {
        connected: true,
        serviceAccountEmail: integration.serviceAccountEmail ?? serviceAccountEmail,
        defaultHostEditorEmail: env.googleSheetsDefaultHostEditorEmail,
        integration: {
            integrationId: integration.integrationId,
            spreadsheetId: integration.spreadsheetId,
            spreadsheetUrl: integration.spreadsheetUrl,
            spreadsheetTitle: integration.spreadsheetTitle ?? "Lịch quản lý chỗ nghỉ",
            hostEditorEmail: integration.hostEditorEmail ?? env.googleSheetsDefaultHostEditorEmail,
            status: integration.status,
            autoSyncEnabled: Boolean(integration.autoSyncEnabled),
            strictBookingPrecheck: Boolean(integration.strictBookingPrecheck),
            canWriteVerified: Boolean(integration.canWriteVerified),
            permissionVerifiedAt: integration.permissionVerifiedAt,
            lastSyncedAt: integration.lastSyncedAt,
            lastPolledAt: integration.lastPolledAt,
            nextPollAt: integration.nextPollAt,
            lastErrorCode: integration.lastErrorCode,
            lastErrorMessage: integration.lastErrorMessage,
            consecutiveFailures: Number(integration.consecutiveFailures ?? 0),
        },
        stats: {
            totalListings: activeListings.length,
            archivedListings: archivedListings.length,
            pendingHoldsCount,
            openConflictsCount,
            syncErrorsCount: openConflictsCount + failedJobsCount + integrationHasError,
            pendingJobsCount,
        },
        listingsSummary: activeListings.map((l) => ({
            listingId: l.listingId,
            title: l.title,
            status: l.status,
        })),
        openWarnings: openWarnings.map((item) => ({
            conflictId: item.conflictId,
            listingId: item.listingId,
            listingTitle: item.listingId ? listingTitleMap.get(item.listingId) ?? `Căn #${item.listingId}` : null,
            bookingId: item.bookingId,
            conflictDate: item.conflictDate,
            monthTab: item.monthTab,
            conflictType: item.conflictType,
            severity: item.severity,
            status: item.status,
            description: item.description,
            canUndoBulkChange: item.conflictType === "bulk_row_block_warning",
            createdAt: item.createdAt,
        })),
        recentLogs: recentLogs.map((log) => ({
            logId: log.logId,
            listingId: log.listingId,
            listingTitle: log.listingId ? listingTitleMap.get(log.listingId) ?? `Căn #${log.listingId}` : null,
            targetDate: log.targetDate,
            direction: log.direction,
            action: log.action,
            previousValue: log.previousValue,
            newValue: log.newValue,
            detectedAt: log.detectedAt,
        })),
    };
};

/**
 * Truy vấn danh sách cảnh báo xung đột đồng bộ Google Sheets của Chủ nhà có lọc theo trạng thái,
 * mã căn hộ và phân trang giới hạn an toàn (`limit <= 50`).
 */
export const listHostSheetConflicts = async (
    hostUserId: number,
    query: { status?: string; listingId?: number; page?: number; limit?: number },
) => {
    const page = Math.max(1, Number(query.page ?? 1));
    const limit = Math.min(50, Math.max(1, Number(query.limit ?? 20)));
    const where: Record<string, unknown> = { hostUserId };

    if (query.status && ["open", "auto_repaired", "resolved", "reverted"].includes(query.status)) {
        where.status = query.status;
    }
    if (query.listingId) {
        where.listingId = query.listingId;
    }

    const { rows, count } = await HostSheetSyncConflict.findAndCountAll({
        where,
        order: [["createdAt", "DESC"]],
        offset: (page - 1) * limit,
        limit,
    });

    return {
        items: rows,
        pagination: {
            page,
            limit,
            totalItems: count,
            totalPages: Math.max(1, Math.ceil(count / limit)),
        },
    };
};

/**
 * Giải thuật xử lý và giải quyết xung đột đồng bộ Google Sheets kèm kiểm tra quyền sở hữu BOLA nghiêm ngặt:
 * - `undo_bulk_change`: Đọc tập trạng thái trước khi khóa hàng loạt từ `detailsJson.previousStates`, bỏ qua các ngày
 *   quá khứ hoặc ngày đã có đơn đặt phòng thật, khôi phục trạng thái lịch trên `AvailabilityCalendar`, đặt lại
 *   `HostSheetCellSnapshot` về trống `#FFFFFF` và gọi `updateSheetCellsAfterBulkUndo` xóa ngay màu đỏ trên Sheet.
 * - `unlock_if_safe`: Xác minh ngày xung đột không có đơn đặt hiệu lực và không bị Admin khóa trước khi mở khóa,
 *   cập nhật lại Snapshot và làm trắng ô tương ứng trên Google Sheets.
 * - `repair_structure` / `keep_locked`: Đóng cảnh báo xung đột và kích hoạt dựng lại cấu trúc chuẩn hoặc đồng bộ lại.
 */
/**
 * Giải thuật đồng bộ snapshot JSON `listing.availabilityCalendar` theo bảng quan hệ `availability_calendars`:
 * Đảm bảo mọi thay đổi/xóa khóa từ Google Sheets Sync được phản ánh nhất quán trên cả hai nguồn lưu trữ.
 */
const syncListingCalendarJsonSnapshot = async (listing: ListingDocument) => {
    try {
        const rows = await AvailabilityCalendar.findAll({
            where: { listingId: listing.listingId },
        });
        listing.availabilityCalendar = rows
            .map((row) => ({
                date: row.date,
                isAvailable: Boolean(row.isAvailable),
                isBlockedByHost: Boolean(row.isBlockedByHost),
                isBlockedByAdmin: Boolean(row.isBlockedByAdmin),
                lockSource: row.lockSource ?? null,
                priceOverride: row.priceOverride ?? null,
                minNightsOverride: row.minNightsOverride ?? null,
                notes: row.notes ?? null,
            }))
            .sort((left, right) => left.date.localeCompare(right.date));
        if (typeof listing.save === "function") {
            await listing.save();
        }
    } catch {
        // Không làm gãy luồng chính nếu môi trường mock unit test không cung cấp `listing.save`
    }
};

export const resolveHostSheetConflict = async (
    hostUserId: number,
    conflictId: number,
    action: ResolveConflictAction,
) => {
    const conflict = await HostSheetSyncConflict.findByPk(conflictId);
    if (!conflict) {
        throw new ApiError(404, "Không tìm thấy cảnh báo xung đột");
    }

    // Strict BOLA check: Host B accessing Host A's conflict -> 403 Forbidden
    if (Number(conflict.hostUserId) !== Number(hostUserId)) {
        throw new ApiError(403, "Forbidden");
    }

    // Chặn chạy lại thao tác xử lý xung đột đã đóng (`status !== "open"`).
    if (conflict.status !== "open") {
        throw new ApiError(409, "Cảnh báo xung đột này đã được xử lý trước đó");
    }

    const integration = await HostSheetIntegration.findOne({ where: { hostUserId } });
    const leaseToken = integration ? await acquireHostSyncLease(integration) : null;
    if (integration && !leaseToken) {
        throw new ApiError(409, "Đang có tiến trình đồng bộ Google Sheets khác chạy. Vui lòng thử lại sau giây lát.");
    }

    const now = new Date();
    const todayVN = getTodayInVietnamDateString(now);

    try {
        if (action === "undo_bulk_change") {
            if (conflict.conflictType !== "bulk_row_block_warning" || !conflict.listingId) {
                throw new ApiError(422, "Chỉ hỗ trợ hoàn tác cho cảnh báo khóa hàng loạt trên lịch căn");
            }

            const details = (conflict.detailsJson ?? {}) as {
                previousStates?: Array<{
                    date: string;
                    prevBlocked: boolean;
                    prevIsAvailable: boolean;
                    prevLockSource: string | null;
                    prevNotes: string | null;
                }>;
            };

            const prevStates = Array.isArray(details.previousStates) ? details.previousStates : [];
            const datesToCheck = prevStates.map((s) => s.date);
            const listing = await Listing.findOne({ where: { listingId: conflict.listingId } });

            const activeBookings =
                datesToCheck.length === 0
                    ? []
                    : await Booking.findAll({
                          where: {
                              listingId: conflict.listingId,
                              ...buildActiveBookingStatusWhere(now),
                          },
                      });

            const revertedDates: string[] = [];
            for (const state of prevStates) {
                if (state.prevBlocked || state.date < todayVN) {
                    continue;
                }
                const hasActiveBooking = activeBookings.some(
                    (b) => b.checkInDate <= state.date && state.date < b.checkOutDate,
                );
                if (hasActiveBooking) {
                    continue;
                }

                const cal = await AvailabilityCalendar.findOne({
                    where: {
                        listingId: conflict.listingId,
                        date: state.date,
                    },
                });

                if (cal && !cal.isBlockedByAdmin) {
                    cal.isBlockedByHost = false;
                    cal.lockSource = state.prevLockSource;
                    cal.notes = state.prevNotes;
                    cal.isAvailable = true;
                    cal.syncRevision = Number(cal.syncRevision ?? 0) + 1;

                    if (
                        cal.priceOverride === null &&
                        cal.minNightsOverride === null &&
                        cal.notes === null
                    ) {
                        await cal.destroy();
                    } else {
                        await cal.save();
                    }
                    revertedDates.push(state.date);
                }
            }

            if (listing && revertedDates.length > 0) {
                await syncListingCalendarJsonSnapshot(listing);
            }

            // Đẩy thay đổi lên Google Sheets TRƯỚC khi cập nhật Snapshot và đóng xung đột để không bị lệch trạng thái nếu lỗi mạng.
            await updateSheetCellsAfterBulkUndo(hostUserId, conflict.listingId, prevStates.map((s) => s.date), true);

            for (const state of prevStates) {
                if (state.prevBlocked || state.date < todayVN) {
                    continue;
                }
                const cal = await AvailabilityCalendar.findOne({
                    where: {
                        listingId: conflict.listingId,
                        date: state.date,
                    },
                });
                const dailyPrice = cal?.priceOverride ?? (listing ? getDefaultDailyPrice(listing, state.date) : null);
                const priceText =
                    dailyPrice !== null && dailyPrice !== undefined && Number(dailyPrice) > 0
                        ? String(Math.round(Number(dailyPrice)))
                        : null;

                await HostSheetCellSnapshot.update(
                    {
                        lastSheetState: "empty",
                        lastSheetRawValue: priceText,
                        lastSheetBgHex: "#FFFFFF",
                        lastAppBlockedByHost: false,
                        lockSource: "none",
                        syncedAt: now,
                    },
                    {
                        where: {
                            listingId: conflict.listingId,
                            date: state.date,
                        },
                    },
                );
            }

            conflict.status = "reverted";
            conflict.resolvedByUserId = hostUserId;
            conflict.resolvedAt = now;
            await conflict.save();

            await HostSheetChangeLog.create({
                hostUserId,
                integrationId: conflict.integrationId,
                listingId: conflict.listingId,
                direction: "app_to_sheet",
                action: "bulk_block_reverted",
                previousValue: "bulk_blocked",
                newValue: "reverted",
            });

            return getHostSheetSyncStatus(hostUserId);
        }

        if (action === "unlock_if_safe" && conflict.listingId && conflict.conflictDate) {
            const activeBookings = await Booking.findAll({
                where: {
                    listingId: conflict.listingId,
                    ...buildActiveBookingStatusWhere(now),
                },
            });
            const booked = activeBookings.some(
                (b) => b.checkInDate <= conflict.conflictDate! && conflict.conflictDate! < b.checkOutDate,
            );
            if (booked) {
                throw new ApiError(
                    409,
                    "Không thể mở khóa ngày đang có đơn đặt phòng hoặc giữ chỗ hợp lệ",
                );
            }

            const cal = await AvailabilityCalendar.findOne({
                where: {
                    listingId: conflict.listingId,
                    date: conflict.conflictDate,
                },
            });
            if (cal) {
                if (cal.isBlockedByAdmin) {
                    throw new ApiError(409, "Ngày này đang bị Quản trị viên khóa");
                }
                const listing = await Listing.findOne({ where: { listingId: conflict.listingId } });
                cal.isBlockedByHost = false;
                cal.isAvailable = true;
                cal.lockSource = null;
                cal.syncRevision = Number(cal.syncRevision ?? 0) + 1;
                if (
                    cal.priceOverride === null &&
                    cal.minNightsOverride === null &&
                    cal.notes === null
                ) {
                    await cal.destroy();
                } else {
                    await cal.save();
                }
                if (listing) {
                    await syncListingCalendarJsonSnapshot(listing);
                }

                // Đẩy Google Sheets trước rồi mới ghi nhận Snapshot khớp giá hiển thị thực tế.
                await updateSheetCellsAfterBulkUndo(hostUserId, conflict.listingId, [conflict.conflictDate], true);

                const dailyPrice = cal.priceOverride ?? (listing ? getDefaultDailyPrice(listing, conflict.conflictDate) : null);
                const priceText =
                    dailyPrice !== null && dailyPrice !== undefined && Number(dailyPrice) > 0
                        ? String(Math.round(Number(dailyPrice)))
                        : null;

                await HostSheetCellSnapshot.update(
                    {
                        lastSheetState: "empty",
                        lastSheetRawValue: priceText,
                        lastSheetBgHex: "#FFFFFF",
                        lastAppBlockedByHost: false,
                        lockSource: "none",
                        syncedAt: now,
                    },
                    {
                        where: {
                            listingId: conflict.listingId,
                            date: conflict.conflictDate,
                        },
                    },
                );
            }
        }

        conflict.status = "resolved";
        conflict.resolvedByUserId = hostUserId;
        conflict.resolvedAt = now;
        await conflict.save();
    } finally {
        if (integration && leaseToken) {
            await releaseHostSyncLease(integration.integrationId, leaseToken);
        }
    }

    if (action === "repair_structure") {
        await runHostSheetSyncCycle(hostUserId, { mode: "initialize" }).catch(() => undefined);
    } else {
        await enqueueHostSheetSyncJob({
            hostUserId,
            jobType: "manual_sync",
            listingId: conflict.listingId,
            forceEvenIfPaused: true,
        });
    }

    return getHostSheetSyncStatus(hostUserId);
};

/**
 * Giải thuật ghi đè trực tiếp các ô nền trắng rỗng lên Google Sheets cho danh sách ngày vừa hoàn tác mở khóa,
 * đảm bảo bảng tính trực tuyến phản ánh tức thì trạng thái mở trống mà không bị chu kỳ quét kế tiếp khóa lại.
 */
const updateSheetCellsAfterBulkUndo = async (
    hostUserId: number,
    listingId: number,
    revertedDates: string[],
    throwOnError = false,
) => {
    const integration = await HostSheetIntegration.findOne({ where: { hostUserId } });
    if (!integration || integration.status === "disconnected" || revertedDates.length === 0) {
        return;
    }

    try {
        const transport = getGoogleSheetsTransport();
        const tabKey = monthTabKeyFromIsoDate(revertedDates[0]);
        if (!tabKey) {
            return;
        }

        const meta = await transport.getSpreadsheet({
            spreadsheetId: integration.spreadsheetId,
            includeGridData: false,
            fields: "spreadsheetId,sheets(properties(sheetId,title,gridProperties),developerMetadata)",
        });
        const tab = resolveMonthSheetTab(meta.sheets ?? [], tabKey);
        if (!tab) {
            return;
        }

        const grid = await transport.getSpreadsheet({
            spreadsheetId: integration.spreadsheetId,
            ranges: [buildMonthTabA1Range(tab)],
            includeGridData: true,
            fields: "spreadsheetId,sheets(properties(sheetId,title),developerMetadata,data(startRow,startColumn,rowMetadata.developerMetadata,columnMetadata.developerMetadata,rowData.values(userEnteredValue)))",
        });

        const gridTab = resolveMonthSheetTab(grid.sheets ?? [], tabKey);
        if (!gridTab) {
            return;
        }

        const structure = extractMonthSheetStructure(gridTab);
        const rows = structure.rowsByListingId.get(listingId);
        if (!rows || rows.length !== 1) {
            return;
        }

        const colIndex = rows[0].colIndex;
        const requests: Array<Record<string, unknown>> = [];
        const listing = await Listing.findOne({ where: { listingId } });

        for (const isoDate of revertedDates) {
            const day = Number(isoDate.slice(8, 10));
            const rowIndex = SHEET_CALENDAR_START_ROW_INDEX + (day - 1);
            let dayNumberValue: number | undefined;
            let dayText = "";
            const cal = await AvailabilityCalendar.findOne({
                where: {
                    listingId,
                    date: isoDate,
                },
            });
            const price =
                cal?.priceOverride ?? (listing ? getDefaultDailyPrice(listing, isoDate) : null);
            if (price !== null && price !== undefined && Number(price) > 0) {
                dayNumberValue = Math.round(Number(price));
                dayText = String(dayNumberValue);
            }
            const restoredCell = buildCalendarCellWriteData({
                text: dayText,
                numberValue: dayNumberValue,
                bgColor: SHEET_COLORS.WHITE,
                bold: false,
                note: "",
                fontFamily: SHEET_FONT_FAMILY,
            });

            requests.push({
                updateCells: {
                    range: {
                        sheetId: gridTab.properties.sheetId,
                        startRowIndex: rowIndex,
                        endRowIndex: rowIndex + 1,
                        startColumnIndex: colIndex,
                        endColumnIndex: colIndex + 1,
                    },
                    rows: [{ values: [restoredCell.cell] }],
                    fields: restoredCell.fields,
                },
            });
        }

        if (requests.length > 0) {
            await transport.batchUpdate({
                spreadsheetId: integration.spreadsheetId,
                requests,
            });
        }
    } catch (error) {
        logger.warn("Failed to immediately clear reverted bulk cells on Google Sheets", {
            hostUserId,
            listingId,
            errorMessage: error instanceof Error ? error.message : String(error),
        });
        if (throwOnError) {
            throw error;
        }
    }
};

/**
 * Truy vấn lịch sử nhật ký biến động đồng bộ (`HostSheetChangeLog`) của Chủ nhà,
 * hỗ trợ lọc theo `listingId`, tìm kiếm chuỗi con trên tên/mã căn và phân trang.
 */
export const listHostSheetChangeLogs = async (
    hostUserId: number,
    query: { listingId?: number; search?: string; page?: number; limit?: number },
) => {
    const page = Math.max(1, Number(query.page ?? 1));
    const limit = Math.min(50, Math.max(1, Number(query.limit ?? 20)));

    const hostListings = await Listing.findAll({
        where: { hostId: hostUserId },
        attributes: ["listingId", "title"],
    });
    const titleMap = new Map<number, string>(hostListings.map((l) => [l.listingId, l.title]));

    const where: Record<string, unknown> = { hostUserId };
    if (query.listingId) {
        where.listingId = query.listingId;
    } else if (query.search?.trim()) {
        const needle = query.search.trim().toLowerCase();
        const matchingIds = hostListings
            .filter(
                (l) =>
                    String(l.listingId).includes(needle) ||
                    l.title.toLowerCase().includes(needle),
            )
            .map((l) => l.listingId);
        where.listingId = matchingIds.length > 0 ? { [Op.in]: matchingIds } : -1;
    }

    const { rows, count } = await HostSheetChangeLog.findAndCountAll({
        where,
        order: [["detectedAt", "DESC"]],
        offset: (page - 1) * limit,
        limit,
    });

    return {
        items: rows.map((log) => ({
            logId: log.logId,
            listingId: log.listingId,
            listingTitle: log.listingId ? titleMap.get(log.listingId) ?? `Căn #${log.listingId}` : null,
            targetDate: log.targetDate,
            direction: log.direction,
            action: log.action,
            previousValue: log.previousValue,
            newValue: log.newValue,
            detectedAt: log.detectedAt,
        })),
        pagination: {
            page,
            limit,
            totalItems: count,
            totalPages: Math.max(1, Math.ceil(count / limit)),
        },
    };
};

const SHEET_BUTTON_SIGNATURE_MAX_DRIFT_MS = 5 * 60 * 1000;

/**
 * Giải thuật dẫn xuất khóa bí mật riêng cho từng bảng tính (`integrationId`, `spreadsheetId`) từ khóa máy chủ
 * và ký/kiểm chứng HMAC-SHA256 kèm dấu thời gian chống phát lại (`X-Sheet-Sync-Signature`, `X-Sheet-Sync-Timestamp`).
 */
export const computeSheetButtonSignature = (
    spreadsheetId: string,
    timestamp: string,
    integrationId: number,
): string => {
    const masterSecret = getEnv().jwtSecret;
    const integrationKey = crypto
        .createHmac("sha256", masterSecret)
        .update(`sheet-button:${integrationId}:${spreadsheetId}`)
        .digest("hex");
    return crypto
        .createHmac("sha256", integrationKey)
        .update(`${timestamp}:${spreadsheetId}`)
        .digest("hex");
};

/**
 * Giải thuật xác thực chữ ký HMAC-SHA256 chống truy cập trái phép và chống phát lại cho 2 điểm cuối nút Apps Script (P0-2):
 * Kiểm tra sự tồn tại của tích hợp bảng tính, giới hạn sai lệch thời gian `<= 5 phút` và đối chiếu thời gian hằng `timingSafeEqual`.
 */
export const verifySheetButtonRequestSignature = async (
    spreadsheetId: string,
    signatureHeader?: string,
    timestampHeader?: string,
) => {
    const integration = await HostSheetIntegration.findOne({
        where: { spreadsheetId },
    });
    if (!integration || integration.status === "disconnected") {
        throw new ApiError(404, "Không tìm thấy cấu hình tích hợp Google Sheets cho bảng tính này");
    }

    const signature = String(signatureHeader ?? "").trim().toLowerCase();
    const timestamp = String(timestampHeader ?? "").trim();
    if (!signature || !timestamp || !/^[a-f0-9]{64}$/.test(signature)) {
        throw new ApiError(401, "Thiếu hoặc sai chữ ký xác thực Google Sheets Sync");
    }

    const parsedTimestampMs = /^\d+$/.test(timestamp)
        ? Number(timestamp)
        : Date.parse(timestamp);
    if (
        !Number.isFinite(parsedTimestampMs) ||
        Math.abs(Date.now() - parsedTimestampMs) > SHEET_BUTTON_SIGNATURE_MAX_DRIFT_MS
    ) {
        throw new ApiError(401, "Chữ ký xác thực Google Sheets Sync đã hết hạn");
    }

    const expected = computeSheetButtonSignature(
        spreadsheetId,
        timestamp,
        Number(integration.integrationId),
    );
    const actualBuf = Buffer.from(signature, "hex");
    const expectedBuf = Buffer.from(expected, "hex");
    if (actualBuf.length !== expectedBuf.length || !crypto.timingSafeEqual(actualBuf, expectedBuf)) {
        throw new ApiError(401, "Chữ ký xác thực Google Sheets Sync không hợp lệ");
    }

    return integration;
};

export const previewSheetButtonChanges = async (spreadsheetId: string) => {
    const integration = await HostSheetIntegration.findOne({
        where: { spreadsheetId },
    });
    if (!integration || integration.status === "disconnected") {
        throw new ApiError(404, "Không tìm thấy cấu hình tích hợp Google Sheets cho bảng tính này");
    }

    const hostUserId = integration.hostUserId;
    const transport = getGoogleSheetsTransport();
    const now = new Date();
    const todayVN = getTodayInVietnamDateString(now);

    const [hostListings, metaSpreadsheet] = await Promise.all([
        Listing.findAll({
            where: { hostId: hostUserId },
            order: [["listingId", "ASC"]],
        }),
        transport.getSpreadsheet({
            spreadsheetId: integration.spreadsheetId,
            includeGridData: false,
            fields: "spreadsheetId,properties.title,sheets(properties(sheetId,title,index,gridProperties),developerMetadata)",
        }),
    ]);

    const activeListings = hostListings.filter((l) => !l.deletedAt);
    const activeListingIds = activeListings.map((l) => l.listingId);

    const rollingMonths = buildRollingMonthSpecs(todayVN, 6);
    const sheetsList = metaSpreadsheet.sheets ?? [];
    const resolvedMonthTabs = new Map<string, RawSheetTab>();

    for (const monthSpec of rollingMonths) {
        const tab = resolveMonthSheetTab(sheetsList, monthSpec.tabKey);
        if (tab) {
            resolvedMonthTabs.set(monthSpec.tabKey, tab);
        }
    }

    if (resolvedMonthTabs.size === 0) {
        return {
            success: true,
            changesCount: 0,
            changes: [],
            warnings: [],
        };
    }

    const monthRanges = Array.from(resolvedMonthTabs.values()).map((tab) =>
        buildMonthTabA1Range(tab, activeListings.length),
    );
    const gridResponse = await transport.getSpreadsheet({
        spreadsheetId: integration.spreadsheetId,
        ranges: monthRanges,
        includeGridData: true,
        fields: "sheets(properties(sheetId,title),developerMetadata,data(startRow,startColumn,rowMetadata.developerMetadata,columnMetadata.developerMetadata,rowData.values(userEnteredValue,userEnteredFormat(backgroundColorStyle,backgroundColor))))",
    });

    const gridSheets = gridResponse.sheets ?? [];
    const firstMonth = rollingMonths[0].firstDate;
    const lastMonth = rollingMonths[rollingMonths.length - 1].lastDate;

    const [calendarRows, snapshots, activeBookings] = await Promise.all([
        AvailabilityCalendar.findAll({
            where: {
                listingId: { [Op.in]: activeListingIds },
                date: { [Op.between]: [firstMonth, lastMonth] },
            },
        }),
        HostSheetCellSnapshot.findAll({
            where: {
                hostUserId,
                listingId: { [Op.in]: activeListingIds },
                date: { [Op.between]: [firstMonth, lastMonth] },
            },
        }),
        activeListingIds.length > 0
            ? Booking.findAll({
                  where: {
                      listingId: { [Op.in]: activeListingIds },
                      ...buildActiveBookingStatusWhere(now),
                  },
              })
            : Promise.resolve([]),
    ]);

    const bookingsByListing = new Map<number, typeof activeBookings>();
    for (const b of activeBookings) {
        const list = bookingsByListing.get(b.listingId) ?? [];
        list.push(b);
        bookingsByListing.set(b.listingId, list);
    }

    const calendarMap = new Map<string, AvailabilityCalendar>(
        calendarRows.map((r) => [`${r.listingId}:${r.date}`, r]),
    );
    const snapshotMap = new Map<string, HostSheetCellSnapshot>(
        snapshots.map((s) => [`${s.listingId}:${s.date}`, s]),
    );

    const changes: string[] = [];
    const warnings: string[] = [];

    for (const monthSpec of rollingMonths) {
        const tab = resolveMonthSheetTab(gridSheets, monthSpec.tabKey);
        if (!tab) continue;

        const structure = extractMonthSheetStructure(tab);
        for (const listing of activeListings) {
            const rows = structure.rowsByListingId.get(listing.listingId);
            if (!rows || rows.length !== 1) continue;

            const sheetRow = rows[0];
            const listingBookings = bookingsByListing.get(listing.listingId) ?? [];
            for (let day = 1; day <= monthSpec.daysInMonth; day += 1) {
                const isoDate = formatIsoDate(monthSpec.year, monthSpec.month, day);
                if (isoDate < todayVN) continue;

                const cell = sheetRow.cellsByDay.get(day);
                const classified = classifySheetCalendarCell(cell);
                const cellKey = `${listing.listingId}:${isoDate}`;
                const displayDate = `${String(day).padStart(2, "0")}/${monthSpec.tabKey}`;
                const authBooking = findAuthoritativeBookingForDate(
                    listingBookings,
                    isoDate,
                    todayVN,
                    now,
                );
                if (authBooking) {
                    if (classified.state === "host_blocked") {
                        warnings.push(
                            `[BỎ QUA] Căn ${listing.listingId} (${listing.title}) · Ngày ${displayDate} đang có đơn #${authBooking.booking.bookingId}, không thể khóa thủ công.`,
                        );
                    }
                    continue;
                }

                const cal = calendarMap.get(cellKey);
                const snap = snapshotMap.get(cellKey);

                if (cal?.isBlockedByAdmin) continue;

                const sheetWantsBlock = classified.state === "host_blocked";
                const prevSheetManualBlock = snap ? snap.lastSheetState === "host_blocked" : false;
                const sheetBlockChanged = snap ? sheetWantsBlock !== prevSheetManualBlock : sheetWantsBlock;

                const defaultPrice = Number(getDefaultDailyPrice(listing, isoDate) ?? 0);
                const currentEffectivePrice =
                    cal?.priceOverride !== null && cal?.priceOverride !== undefined
                        ? Number(cal.priceOverride)
                        : defaultPrice;
                const parsedSheetPrice = parsePriceFromSheetText(classified.rawValue);
                const prevSheetPrice = snap?.lastSheetRawValue ? parsePriceFromSheetText(snap.lastSheetRawValue) : null;

                const sheetPriceChanged =
                    classified.state === "empty" &&
                    (parsedSheetPrice !== null
                        ? parsedSheetPrice !== currentEffectivePrice && parsedSheetPrice !== prevSheetPrice
                        : classified.rawValue === "" && cal?.priceOverride !== null && cal?.priceOverride !== undefined);

                if (sheetBlockChanged) {
                    if (sheetWantsBlock) {
                        const note =
                            classified.rawValue &&
                            classified.rawValue.toUpperCase() !== "K" &&
                            !isPriceOrNumericText(classified.rawValue)
                                ? ` (${classified.rawValue})`
                                : (parsedSheetPrice ? ` (Giá: ${parsedSheetPrice.toLocaleString("vi-VN")}đ)` : "");
                        changes.push(`[KHÓA LỊCH] Căn ${listing.listingId} (${listing.title}) · Ngày ${displayDate}: Mở ➔ Khóa${note}`);
                    } else if (cal?.isBlockedByHost) {
                        const newPriceDesc = parsedSheetPrice && parsedSheetPrice !== defaultPrice
                            ? ` · Giá mới: ${parsedSheetPrice.toLocaleString("vi-VN")}đ`
                            : ` · Giá: ${defaultPrice.toLocaleString("vi-VN")}đ`;
                        changes.push(`[MỞ BÁN] Căn ${listing.listingId} (${listing.title}) · Ngày ${displayDate}: Khóa ➔ Mở${newPriceDesc}`);
                    }
                } else if (sheetPriceChanged) {
                    if (parsedSheetPrice !== null) {
                        changes.push(`[ĐỔI GIÁ] Căn ${listing.listingId} (${listing.title}) · Ngày ${displayDate}: ${currentEffectivePrice.toLocaleString("vi-VN")}đ ➔ ${parsedSheetPrice.toLocaleString("vi-VN")}đ`);
                    } else if (classified.rawValue === "" && cal?.priceOverride !== null) {
                        changes.push(`[HỦY GIÁ TÙY CHỈNH] Căn ${listing.listingId} (${listing.title}) · Ngày ${displayDate}: Quay về giá gốc ${defaultPrice.toLocaleString("vi-VN")}đ`);
                    }
                }
            }
        }
    }

    return {
        success: true,
        changesCount: changes.length,
        changes,
        warnings,
    };
};

export const applySheetButtonSync = async (spreadsheetId: string) => {
    const integration = await HostSheetIntegration.findOne({
        where: { spreadsheetId },
    });
    if (!integration || integration.status === "disconnected") {
        throw new ApiError(404, "Không tìm thấy cấu hình tích hợp Google Sheets cho bảng tính này");
    }

    const result = await runHostSheetSyncCycle(integration.hostUserId, {
        mode: "bidirectional",
        forceConfirm: true,
        trigger: "sheet_button",
    });

    return {
        success: true,
        message: `Đã đồng bộ thành công lên App! (${result.importedBlocksCount} ngày khóa, ${result.importedUnblocksCount} ngày mở/đổi giá).`,
        data: result,
    };
};
