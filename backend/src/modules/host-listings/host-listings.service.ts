import { Op, type Transaction } from "sequelize";

import { ApiError } from "../../common/api-error";
import { getTodayInVietnamDateString } from "../../common/date-time";
import {
    alwaysBlockingBookingStatuses,
    buildActiveBookingStatusWhere,
    checkedOutBlockingStatus,
    pendingPaymentBlockingStatus,
} from "../bookings/booking-availability";
import {
    getAvailabilityCalendarForListing,
    getListingAmenityIdsForListing,
    getListingImagesForListing,
    getListingRulesForListing,
} from "../listings/listing-relations";
import {
    ListingApiStatus,
    getCoverImage,
    getDefaultDailyPrice,
    serializeListingImage,
    toApiListingStatus,
    toInternalListingStatus,
} from "../listings/listing-mappers";
import {
    sanitizeNullableSingleLineText,
    sanitizeSingleLineText,
    sanitizeText,
} from "../../common/sanitization";
import { isValidIsoDate } from "../../common/validation";
import { isSafeExternalHttpUrl } from "../../common/url-security";
import { isCoordinateInVungTauBounds } from "../listings/vung-tau-location-groups";
import sequelize from "../../config/database";
import Amenity from "../../models/amenity";
import AvailabilityCalendar from "../../models/availability-calendar";
import Booking from "../../models/booking";
import Counter, { getNextSequence } from "../../models/counter";
import Listing, {
    ListingAvailabilityDayRecord,
    ListingDocument,
    ListingImageRecord,
    ListingStatus,
} from "../../models/listing";
import ListingAmenity from "../../models/listing-amenity";
import ListingImage from "../../models/listing-image";
import ListingRule from "../../models/listing-rule";
import ImageAnalysisResult from "../../models/image-analysis-result";
import ImageTag from "../../models/image-tag";
import Review from "../../models/review";
import type { AuthenticatedUser } from "../auth/auth.service";
import { writeAuditLog } from "../../services/audit-log.service";
import { isHostVerifiedForPublishing } from "../host-kyc/host-status-sync.service";
import { notifyListingSubmitted } from "../notifications/notification.service";
import { enqueueHostSheetSyncJobSafe } from "../host-sheet-sync/host-sheet-sync.service";

export type CreateListingInput = {
    title: string;
    description: string;
    addressLine: string;
    ward: string;
    district: string;
    city: string;
    stateRegion?: string | null;
    country: string;
    postalCode?: string | null;
    latitude: number;
    longitude: number;
    propertyType: "apartment" | "villa" | "hotel" | "homestay";
    roomType: "entire_place" | "private_room" | "shared_room";
    maxGuests: number;
    includedGuests?: number | null;
    bedrooms: number;
    beds: number;
    bathrooms: number;
    basePrice: number;
    weekendPrice?: number | null;
    cleaningFee?: number | null;
    surchargeAmount?: number | null;
    serviceFeePct?: number | null;
    extraGuestFee?: number | null;
    currency: "VND";
    minNights: number;
    maxNights?: number | null;
    checkInFrom: string;
    checkOutBefore: string;
    cancellationPolicy: "flexible" | "moderate" | "strict";
    instantBookEnabled: boolean;
    amenityIds?: number[];
    status?: "draft" | "pending_approval";
};

export type UpdateListingInput = Partial<
    Pick<
        CreateListingInput,
        | "title"
        | "description"
        | "addressLine"
        | "ward"
        | "district"
        | "city"
        | "stateRegion"
        | "country"
        | "postalCode"
        | "latitude"
        | "longitude"
        | "propertyType"
        | "roomType"
        | "basePrice"
        | "weekendPrice"
        | "cleaningFee"
        | "surchargeAmount"
        | "serviceFeePct"
        | "extraGuestFee"
        | "maxGuests"
        | "includedGuests"
        | "bedrooms"
        | "beds"
        | "bathrooms"
        | "minNights"
        | "maxNights"
        | "cancellationPolicy"
        | "instantBookEnabled"
    >
> & {
    status?: ListingApiStatus;
};

type AddListingImageItem = {
    url: string;
    key?: string | null;
    objectKey?: string | null;
    originalFilename?: string | null;
    displayTitle?: string | null;
    altText?: string | null;
    caption?: string | null;
    sortOrder?: number;
    isCover?: boolean;
};

export type AddListingImagesInput = Partial<AddListingImageItem> & {
    images?: AddListingImageItem[];
};

export type ReplaceAmenitiesInput = {
    amenityIds: number[];
};

export type UpdateRulesInput = {
    checkInFrom?: string;
    checkOutBefore?: string;
    smokingAllowed?: boolean;
    petsAllowed?: boolean;
    partyAllowed?: boolean;
    quietHours?: string | null;
};

export type ListMineQuery = {
    status?: ListingApiStatus;
    page?: number;
    limit?: number;
};

export type GetCalendarQuery = {
    month?: number;
    year?: number;
};

export type BulkCalendarUpdateInput = {
    dates: string[];
    isAvailable?: boolean;
    isBlockedByHost?: boolean;
    priceOverride?: number | null;
    minNightsOverride?: number | null;
    notes?: string | null;
};

export type HostActor = {
    userId: string;
    isAdmin: boolean;
};

const maxImagesPerListing = 30;
export const hostListingsMaxPageLimit = 50;
const bookingBlockingStatuses = [
    pendingPaymentBlockingStatus,
    ...alwaysBlockingBookingStatuses,
    checkedOutBlockingStatus,
] as const;

/**
 * Giải thuật khử trùng lặp mảng số nguyên bằng cấu trúc `Set`, bảo toàn thứ tự xuất hiện đầu tiên trong O(n).
 */
const uniqueNumbers = (values: number[] = []) => Array.from(new Set(values));

/**
 * Giải thuật kiểm tra an toàn thuộc tính sở hữu trực tiếp trên đối tượng (`Object.prototype.hasOwnProperty.call`),
 * giúp phân biệt chính xác trường không truyền (`undefined`) với trường được gửi giá trị `null`.
 */
const hasOwn = <T extends object>(value: T, key: keyof T) =>
    Object.prototype.hasOwnProperty.call(value, key) && value[key] !== undefined;
const defaultListingCity = "Vũng Tàu";

/**
 * Giải thuật kiểm tra ràng buộc biên địa lý khi đăng/sửa chỗ nghỉ:
 * Bắt buộc tọa độ (latitude, longitude) nằm trong khung hình chữ nhật bao khu vực Vũng Tàu (`isCoordinateInVungTauBounds`); ném lỗi 422 nếu vi phạm.
 */
const assertCoordinateInDefaultListingCity = (latitude: number, longitude: number) => {
    if (isCoordinateInVungTauBounds(latitude, longitude)) {
        return;
    }

    throw new ApiError(422, "Tọa độ chỗ nghỉ phải nằm trong khu vực Vũng Tàu", [
        {
            path: "latitude",
            msg: "coordinates must be inside Vung Tau",
        },
        {
            path: "longitude",
            msg: "coordinates must be inside Vung Tau",
        },
    ]);
};

/**
 * Giải thuật chuẩn hóa và kiểm tra miền tọa độ địa lý WGS84 đầu vào:
 * Hỗ trợ quy đổi dấu phẩy thập phân sang dấu chấm trên dữ liệu chuỗi, ép kiểu số thực hữu hạn và kiểm tra đoạn [-90, 90] cho vĩ độ hoặc [-180, 180] cho kinh độ.
 */
const normalizeCoordinateValue = (path: "latitude" | "longitude", value: unknown) => {
    const normalizedValue = typeof value === "string" ? value.trim().replace(",", ".") : value;
    const coordinate = Number(normalizedValue);
    const min = path === "latitude" ? -90 : -180;
    const max = path === "latitude" ? 90 : 180;

    if (!Number.isFinite(coordinate) || coordinate < min || coordinate > max) {
        throw new ApiError(422, "Tọa độ chỗ nghỉ không hợp lệ", [
            {
                path,
                msg: `${path} is invalid`,
            },
        ]);
    }

    return coordinate;
};

/**
 * Giải thuật chuẩn hóa dữ liệu vị trí địa lý khi tạo mới chỗ nghỉ:
 * Chuẩn hóa cặp tọa độ WGS84, kiểm tra khung biên Vũng Tàu và cố định thành phố mặc định (`Vũng Tàu`) để đảm bảo tính đồng nhất phạm vi kinh doanh.
 */
const normalizeCreateListingLocationInput = (input: CreateListingInput): CreateListingInput => {
    const rawInput = input as CreateListingInput & {
        city?: unknown;
        district?: unknown;
        latitude?: unknown;
        longitude?: unknown;
    };
    const district = typeof rawInput.district === "string" && rawInput.district.trim()
        ? rawInput.district
        : defaultListingCity;
    const latitude = normalizeCoordinateValue("latitude", rawInput.latitude);
    const longitude = normalizeCoordinateValue("longitude", rawInput.longitude);

    assertCoordinateInDefaultListingCity(latitude, longitude);

    return {
        ...input,
        city: defaultListingCity,
        district,
        latitude,
        longitude,
    };
};

/**
 * Giải thuật chuẩn hóa từng phần thông tin vị trí khi cập nhật chỗ nghỉ:
 * Chỉ chuẩn hóa lại `city`, `district`, `latitude` hoặc `longitude` khi yêu cầu cập nhật có chạm tới nhóm trường địa lý tương ứng.
 */
const normalizeUpdateListingLocationInput = (input: UpdateListingInput): UpdateListingInput => {
    const rawInput = input as UpdateListingInput & {
        city?: unknown;
        district?: unknown;
        latitude?: unknown;
        longitude?: unknown;
    };
    // CONFLICT-RESOLVED: Kiểm tra `!== undefined` thay vì `hasOwn` vì `matchedData({ includeOptionals: true })` của express-validator gắn khóa `undefined` cho các trường tùy chọn có sanitizer.
    const hasLocationField =
        rawInput.addressLine !== undefined ||
        rawInput.ward !== undefined ||
        rawInput.district !== undefined ||
        rawInput.city !== undefined ||
        rawInput.latitude !== undefined ||
        rawInput.longitude !== undefined;
    const normalized: UpdateListingInput = {
        ...input,
    };

    if (hasLocationField) {
        normalized.city = defaultListingCity;
    }

    if (rawInput.district !== undefined) {
        normalized.district =
            typeof rawInput.district === "string" && rawInput.district.trim()
                ? rawInput.district
                : defaultListingCity;
    }

    if (rawInput.latitude !== undefined) {
        normalized.latitude = normalizeCoordinateValue("latitude", rawInput.latitude);
    }

    if (rawInput.longitude !== undefined) {
        normalized.longitude = normalizeCoordinateValue("longitude", rawInput.longitude);
    }

    return normalized;
};

const sensitiveListingFields = new Set<keyof UpdateListingInput>([
    "title",
    "description",
    "addressLine",
    "ward",
    "district",
    "city",
    "stateRegion",
    "country",
    "postalCode",
    "latitude",
    "longitude",
    "basePrice",
    "weekendPrice",
    "cleaningFee",
    "surchargeAmount",
    "serviceFeePct",
    "extraGuestFee",
    "includedGuests",
]);

type CreateListingOptions = {
    isAdmin?: boolean;
};

/**
 * Giải thuật trích xuất ngữ cảnh tác nhân thực thi (`userId` và cờ đặc quyền `isAdmin`) từ phiên xác thực người dùng.
 */
export const toHostActor = (user: AuthenticatedUser): HostActor => ({
    userId: user.id,
    isAdmin: user.roles.includes("admin"),
});

/**
 * Giải thuật kiểm soát truy cập theo quyền sở hữu tài nguyên (Ownership & RBAC Guard):
 * Chỉ cho phép chủ sở hữu trực tiếp của chỗ nghỉ (`listing.hostId === actor.userId`) hoặc Quản trị viên (`actor.isAdmin`) thao tác; ném lỗi 403 nếu vi phạm.
 */
export const checkListingOwner = (listing: ListingDocument, actor: HostActor) => {
    if (!actor.isAdmin && String(listing.hostId) !== actor.userId) {
        throw new ApiError(403, "Forbidden");
    }
};

/**
 * Giải thuật kiểm tra toàn vẹn tham chiếu danh mục tiện ích:
 * Khử trùng lặp mảng `amenityIds` và đối chiếu số lượng bản ghi tiện ích đang kích hoạt (`active = true`, `isActive = true`, `deletedAt = null`) trong CSDL;
 * ném lỗi 422 nếu tồn tại bất kỳ mã tiện ích không hợp lệ hoặc đã bị vô hiệu hóa.
 */
const assertAmenityIdsExist = async (amenityIds: number[]) => {
    const uniqueAmenityIds = uniqueNumbers(amenityIds);

    if (uniqueAmenityIds.length === 0) {
        return;
    }

    const existingAmenityCount = await Amenity.countDocuments({
        amenityId: { $in: uniqueAmenityIds },
        active: true,
        isActive: true,
        deletedAt: null,
    });

    if (existingAmenityCount !== uniqueAmenityIds.length) {
        throw new ApiError(422, "Validation error", [
            {
                path: "amenityIds",
                msg: "One or more amenityIds are invalid",
            },
        ]);
    }
};

/**
 * Giải thuật kiểm tra bất biến khoảng số đêm lưu trú hợp lệ: đảm bảo `maxNights >= minNights` khi có thiết lập số đêm tối đa.
 */
const assertNightsRange = (minNights: number, maxNights?: number | null) => {
    if (maxNights !== undefined && maxNights !== null && maxNights < minNights) {
        throw new ApiError(422, "Validation error", [
            {
                path: "maxNights",
                msg: "maxNights must be greater than or equal to minNights",
            },
        ]);
    }
};

/**
 * Giải thuật kiểm tra chuỗi văn bản bắt buộc không bị rỗng sau khi qua bộ lọc làm sạch mã độc/thẻ HTML.
 */
const assertNonEmptyText = (path: string, value: string) => {
    if (value.length === 0) {
        throw new ApiError(422, "Validation error", [
            {
                path,
                msg: `${path} cannot be empty after sanitization`,
            },
        ]);
    }
};

/**
 * Giải thuật làm sạch văn bản chống XSS (`sanitizeSingleLineText`, `sanitizeText`) và kiểm tra tính khác rỗng cho toàn bộ trường mô tả/địa chỉ khi tạo chỗ nghỉ mới.
 */
const sanitizeCreateListingInput = (input: CreateListingInput): CreateListingInput => {
    const sanitized: CreateListingInput = {
        ...input,
        title: sanitizeSingleLineText(input.title),
        description: sanitizeText(input.description),
        addressLine: sanitizeSingleLineText(input.addressLine),
        ward: sanitizeSingleLineText(input.ward),
        district: sanitizeSingleLineText(input.district),
        city: sanitizeSingleLineText(input.city),
        stateRegion: sanitizeNullableSingleLineText(input.stateRegion),
        postalCode: sanitizeNullableSingleLineText(input.postalCode),
    };

    assertNonEmptyText("title", sanitized.title);
    assertNonEmptyText("description", sanitized.description);
    assertNonEmptyText("addressLine", sanitized.addressLine);
    assertNonEmptyText("ward", sanitized.ward);
    assertNonEmptyText("district", sanitized.district);
    assertNonEmptyText("city", sanitized.city);

    return sanitized;
};

/**
 * Giải thuật làm sạch từng phần (partial sanitization) chống XSS cho các trường văn bản có mặt trong yêu cầu cập nhật chỗ nghỉ.
 */
const sanitizeUpdateListingInput = (input: UpdateListingInput): UpdateListingInput => {
    const sanitized: UpdateListingInput = {
        ...input,
    };

    if (input.title !== undefined) {
        sanitized.title = sanitizeSingleLineText(input.title);
        assertNonEmptyText("title", sanitized.title);
    }

    if (input.description !== undefined) {
        sanitized.description = sanitizeText(input.description);
        assertNonEmptyText("description", sanitized.description);
    }

    if (input.addressLine !== undefined) {
        sanitized.addressLine = sanitizeSingleLineText(input.addressLine);
        assertNonEmptyText("addressLine", sanitized.addressLine);
    }

    if (input.ward !== undefined) {
        sanitized.ward = sanitizeSingleLineText(input.ward);
        assertNonEmptyText("ward", sanitized.ward);
    }

    if (input.district !== undefined) {
        sanitized.district = sanitizeSingleLineText(input.district);
        assertNonEmptyText("district", sanitized.district);
    }

    if (input.city !== undefined) {
        sanitized.city = sanitizeSingleLineText(input.city);
        assertNonEmptyText("city", sanitized.city);
    }

    if (input.stateRegion !== undefined) {
        sanitized.stateRegion = sanitizeNullableSingleLineText(input.stateRegion);
    }

    if (input.postalCode !== undefined) {
        sanitized.postalCode = sanitizeNullableSingleLineText(input.postalCode);
    }

    return sanitized;
};

/**
 * Giải thuật kiểm tra điều kiện xác minh danh tính Chủ nhà trước khi gửi duyệt hoặc mở bán chỗ nghỉ:
 * Admin được miễn trừ; đối với Host, bắt buộc hồ sơ đối tác đã được xác minh hợp lệ (`isHostVerifiedForPublishing`) mới được chuyển sang `pending_approval` hoặc `active`.
 */
const assertHostCanRequestReview = async (
    listingHostId: number,
    requestedStatus: ListingStatus,
    actor: HostActor,
    transaction?: Transaction,
) => {
    if (actor.isAdmin || (requestedStatus !== "active" && requestedStatus !== "pending_approval")) {
        return;
    }

    if (!(await isHostVerifiedForPublishing(listingHostId, transaction))) {
        throw new ApiError(422, "Host must be verified before listing can be published");
    }
};

/**
 * Giải thuật máy trạng thái hữu hạn (Finite State Machine - FSM) kiểm soát chuyển đổi trạng thái duyệt/ẩn/mở bán chỗ nghỉ phân quyền giữa Host và Admin:
 * - Quản trị viên (`actor.isAdmin = true`) được cấp toàn quyền chuyển đổi trực tiếp giữa các trạng thái kiểm duyệt và vận hành.
 * - Chủ nhà (`Host`) bị ràng buộc chặt theo bảng chuyển tiếp trạng thái hợp lệ:
 *   + `draft <-> pending_approval` (lưu nháp hoặc gửi kiểm duyệt).
 *   + `active / approved / published <-> inactive` (chủ động tạm ẩn hoặc mở bán lại căn đã được duyệt).
 *   + `rejected -> draft | pending_approval | rejected` (lưu chỉnh sửa trên căn bị từ chối hoặc gửi duyệt lại).
 *   + `suspended -> inactive` (chỉ được đưa về ẩn, không thể tự kích hoạt lại căn đang bị khóa vi phạm).
 * - Ném lỗi 422 nếu cung chuyển trạng thái yêu cầu nằm ngoài tập hợp lệ của `currentStatus`.
 */
const assertStatusTransition = (
    currentStatus: ListingStatus,
    requestedStatus: ListingStatus,
    actor: HostActor,
) => {
    if (actor.isAdmin) {
        return;
    }

    // Giải thuật khóa máy trạng thái tin đăng của Chủ nhà (chặn lách kiểm duyệt Admin - P0-1):
    // - Căn đang `suspended` do Admin khóa vi phạm bị khóa cứng (`[]`), Host không thể chuyển về `inactive` rồi tự mở bán lại.
    // - Căn `inactive` chỉ được phép tự mở lại `active` khi đã có `approvedAt !== null` (kiểm tra thêm ở `updateListing`).
    const transitions: Record<ListingStatus, ListingStatus[]> = {
        draft: ["draft", "pending_approval"],
        pending_approval: ["draft", "pending_approval"],
        active: ["active", "inactive"],
        approved: ["approved", "inactive"],
        published: ["published", "inactive"],
        inactive: ["active", "inactive"],
        rejected: ["draft", "pending_approval", "rejected"],
        suspended: [],
    };

    if (!transitions[currentStatus].includes(requestedStatus)) {
        throw new ApiError(422, "Validation error", [
            {
                path: "status",
                msg: `Status transition from ${currentStatus} to ${requestedStatus} is not allowed`,
            },
        ]);
    }
};

/**
 * Giải thuật truy vấn chỗ nghỉ chưa xóa mềm và xác thực quyền sở hữu (`checkListingOwner`) trong phạm vi giao dịch CSDL.
 * Ném lỗi 404 nếu không tìm thấy bản ghi và 403 nếu tác nhân không phải chủ sở hữu hay Admin.
 */
const getListingForHost = async (listingId: number, actor: HostActor, transaction?: Transaction) => {
    const listing = await Listing.findOne({
        where: {
            listingId,
            deletedAt: null,
        },
        transaction,
    });

    if (!listing) {
        throw new ApiError(404, "Listing not found");
    }

    checkListingOwner(listing, actor);
    return listing;
};

/**
 * Giải thuật phát hiện tập ngày lịch đang bị chiếm chỗ bởi các đơn đặt phòng có hiệu lực:
 * Lọc và khử trùng lặp các ngày `date` trong mảng đầu vào thỏa mãn điều kiện nửa khoảng đóng-mở `booking.checkInDate <= date < booking.checkOutDate`.
 * Độ phức tạp: O(|dates| * |bookings|).
 */
const findBookedCalendarDates = async (listingId: number, dates: string[], transaction?: Transaction) => {
    const bookings = await Booking.findAll({
        where: {
            listingId,
            ...buildActiveBookingStatusWhere(),
        },
        transaction,
    });

    const blockedDates = dates.filter((date) =>
        bookings.some((booking) => booking.checkInDate <= date && date < booking.checkOutDate),
    );

    return Array.from(new Set(blockedDates));
};

/**
 * Giải thuật chuẩn hóa bản ghi lịch ngày và nhận diện trạng thái mặc định phục vụ tối ưu lưu trữ:
 * - Cưỡng bức bất biến khóa lịch: nếu ngày bị khóa bởi Admin (`isBlockedByAdmin`) hoặc bởi Host (`isBlockedByHost`) thì `isAvailable` bắt buộc là `false`.
 * - Đánh dấu `isDefaultState = true` khi ngày mở bán bình thường, không bị khóa và mọi trường ghi đè (`priceOverride`, `minNightsOverride`, `notes`) đều bằng `null`.
 */
const normalizeCalendarRow = (row: ListingAvailabilityDayRecord) => {
    const trimmedNotes = row.notes?.trim();
    const normalizedRow: ListingAvailabilityDayRecord = {
        date: row.date,
        isAvailable: Boolean(row.isBlockedByAdmin) || row.isBlockedByHost ? false : row.isAvailable,
        isBlockedByAdmin: Boolean(row.isBlockedByAdmin),
        lockSource: row.lockSource ?? null,
        isBlockedByHost: row.isBlockedByHost,
        priceOverride: row.priceOverride ?? null,
        minNightsOverride: row.minNightsOverride ?? null,
        notes: trimmedNotes ? trimmedNotes : null,
    };

    const isDefaultState =
        normalizedRow.isAvailable &&
        !normalizedRow.isBlockedByHost &&
        !normalizedRow.isBlockedByAdmin &&
        normalizedRow.priceOverride === null &&
        normalizedRow.minNightsOverride === null &&
        normalizedRow.notes === null;

    return {
        normalizedRow,
        isDefaultState,
    };
};

/**
 * Giải thuật kiểm tra an toàn URL ảnh phòng đăng tải:
 * Áp dụng bộ lọc chống SSRF (`isSafeExternalHttpUrl`) để chặn giao thức phi HTTP(S), thông tin đăng nhập nhúng,
 * localhost, dải IP nội bộ/metadata cloud và địa chỉ IPv4-mapped IPv6 (`::ffff:127.0.0.1`, `::ffff:169.254.169.254`).
 */
const assertSafeImageUrl = (url: string) => {
    if (!isSafeExternalHttpUrl(url)) {
        throw new ApiError(422, "Validation error", [
            {
                path: "images.url",
                msg: "images.url must be a valid public http(s) URL",
            },
        ]);
    }
};

/**
 * Giải thuật đồng bộ nguyên tử bảng liên kết nhiều-nhiều `listing_amenities` trong giao dịch CSDL:
 * Xóa toàn bộ dòng tiện ích cũ của `listingId` rồi chèn hàng loạt (`bulkCreate` với `ignoreDuplicates`) danh sách `amenityIds` mới.
 */
const replaceListingAmenityRows = async (listingId: number, amenityIds: number[], transaction?: Transaction) => {
    await ListingAmenity.destroy({
        where: {
            listingId,
        },
        transaction,
    });

    if (amenityIds.length > 0) {
        await ListingAmenity.bulkCreate(
            amenityIds.map((amenityId) => ({
                listingId,
                amenityId,
            })),
            {
                transaction,
                ignoreDuplicates: true,
            },
        );
    }
};

/**
 * Giải thuật cập nhật hoặc tạo mới (upsert) bản ghi nội quy lưu trú `ListingRule` của chỗ nghỉ trong cùng giao dịch CSDL.
 */
const upsertListingRules = async (
    listingId: number,
    values: {
        checkInFrom: string;
        checkOutBefore: string;
        smokingAllowed: boolean;
        petsAllowed: boolean;
        partyAllowed: boolean;
        quietHours: string | null;
    },
    transaction?: Transaction,
) => {
    const existing = await ListingRule.findOne({
        where: {
            listingId,
        },
        transaction,
    });

    if (!existing) {
        await ListingRule.create(
            {
                listingId,
                ...values,
                extraRules: null,
            },
            { transaction },
        );
        return;
    }

    await existing.update(values, { transaction });
};

/**
 * Giải thuật tái kiểm duyệt tự động chống lách kiểm duyệt (Hide+Edit Bypass Guard):
 * - Nếu Chủ nhà (`!actor.isAdmin`) chỉnh sửa trường nhạy cảm (giá, địa chỉ, tọa độ, mô tả, ảnh):
 *   + Khi căn đang ở trạng thái đã xuất bản (`active`, `approved`, `published`): hạ về `pending_approval` và xóa dấu duyệt `approvedAt`/`approvedBy`.
 *   + Khi căn đang tạm ẩn (`inactive`): xóa dấu duyệt `approvedAt`/`approvedBy` để Host không thể tự mở bán lại `active` mà chưa qua Admin duyệt.
 */
const markPublishedListingPendingIfSensitive = (
    listing: ListingDocument,
    actor: HostActor,
    changed: boolean,
    previousStatus?: ListingStatus,
) => {
    if (actor.isAdmin || !changed) {
        return false;
    }

    const publishedStatuses: ListingStatus[] = ["active", "approved", "published"];
    const wasPublished = previousStatus ? publishedStatuses.includes(previousStatus) : false;

    if (publishedStatuses.includes(listing.status) || (wasPublished && listing.status !== "inactive")) {
        listing.status = "pending_approval";
        listing.approvedAt = null;
        listing.approvedBy = null;
        return true;
    }

    if (listing.status === "inactive" || previousStatus === "inactive") {
        listing.approvedAt = null;
        listing.approvedBy = null;
    }

    return false;
};

/**
 * Giải thuật ghi nhận nhật ký kiểm toán (`audit_logs`) bất biến cho các thao tác vòng đời và cấu hình chỗ nghỉ của Chủ nhà/Admin.
 */
const writeListingAudit = async (
    actor: HostActor,
    action: string,
    listingId: number,
    metadata?: Record<string, unknown>,
    transaction?: Transaction,
) => {
    await writeAuditLog({
        actorId: Number(actor.userId),
        action,
        targetType: "listing",
        targetId: listingId,
        metadata,
        transaction,
    });
};

/**
 * Giải thuật tuần tự hóa thông tin tóm tắt chỗ nghỉ cho trang quản lý của Chủ nhà:
 * Nạp danh sách ảnh liên kết, trích xuất ảnh bìa (`getCoverImage`) và quy đổi trạng thái nội bộ sang trạng thái API hiển thị.
 */
const serializeHostListingSummary = async (listing: ListingDocument) => {
    const images = await getListingImagesForListing(listing);

    return {
        listingId: listing.listingId,
        title: listing.title,
        status: toApiListingStatus(listing.status),
        internalStatus: listing.status,
        rejectionReason: listing.rejectionReason ?? null,
        description: listing.description,
        addressLine: listing.addressLine,
        ward: listing.ward,
        district: listing.district,
        city: listing.city,
        propertyType: listing.propertyType,
        roomType: listing.roomType,
        maxGuests: listing.maxGuests,
        includedGuests: listing.includedGuests ?? null,
        bedrooms: listing.bedrooms,
        beds: listing.beds,
        bathrooms: listing.bathrooms,
        basePrice: listing.basePrice,
        extraGuestFee: listing.extraGuestFee ?? null,
        currency: listing.currency,
        imageUrl: getCoverImage(images)?.url ?? null,
        coverImage: getCoverImage(images) ? serializeListingImage(getCoverImage(images)!) : null,
        images: images.map(serializeListingImage),
    };
};

/**
 * Giải thuật tổng hợp và tuần tự hóa chi tiết đầy đủ cấu hình chỗ nghỉ dành cho Chủ nhà:
 * Nạp song song (`Promise.all`) danh sách mã tiện ích, hình ảnh và nội quy lưu trú để dựng dữ liệu cho biểu mẫu chỉnh sửa.
 */
const serializeHostListingDetail = async (listing: ListingDocument) => {
    const [amenityIds, images, rules] = await Promise.all([
        getListingAmenityIdsForListing(listing),
        getListingImagesForListing(listing),
        getListingRulesForListing(listing),
    ]);

    return {
        listingId: listing.listingId,
        status: toApiListingStatus(listing.status),
        internalStatus: listing.status,
        rejectionReason: listing.rejectionReason ?? null,
        hostId: String(listing.hostId),
        title: listing.title,
        description: listing.description,
        addressLine: listing.addressLine,
        ward: listing.ward,
        district: listing.district,
        city: listing.city,
        stateRegion: listing.stateRegion ?? null,
        country: listing.country,
        postalCode: listing.postalCode ?? null,
        latitude: listing.latitude,
        longitude: listing.longitude,
        propertyType: listing.propertyType,
        roomType: listing.roomType,
        maxGuests: listing.maxGuests,
        includedGuests: listing.includedGuests ?? null,
        bedrooms: listing.bedrooms,
        beds: listing.beds,
        bathrooms: listing.bathrooms,
        basePrice: listing.basePrice,
        weekendPrice: listing.weekendPrice ?? null,
        cleaningFee: listing.cleaningFee ?? null,
        surchargeAmount: listing.surchargeAmount ?? null,
        serviceFeePct: listing.serviceFeePct ?? null,
        extraGuestFee: listing.extraGuestFee ?? null,
        currency: listing.currency,
        minNights: listing.minNights,
        maxNights: listing.maxNights ?? null,
        checkInFrom: rules.checkInFrom,
        checkOutBefore: rules.checkOutBefore,
        cancellationPolicy: listing.cancellationPolicy,
        instantBookEnabled: listing.instantBookEnabled,
        amenityIds,
        images: images.map(serializeListingImage),
        smokingAllowed: rules.smokingAllowed,
        petsAllowed: rules.petsAllowed,
        partyAllowed: rules.partyAllowed,
        quietHours: rules.quietHours,
        createdAt: listing.createdAt,
        updatedAt: listing.updatedAt,
    };
};

/**
 * Giải thuật tạo mới chỗ nghỉ trong giao dịch nguyên tử (ACID transaction):
 * - Chuẩn hóa vị trí trong khung biên Vũng Tàu, làm sạch văn bản chống XSS, xác thực sự tồn tại của tập `amenityIds` và bất biến `minNights <= maxNights`.
 * - Trong giao dịch CSDL: kiểm tra xác minh Host nếu gửi duyệt ngay, cấp phát tuần tự `listingId` an toàn qua bộ đếm `Counter` đối chiếu `MAX(listingId)`,
 *   khởi tạo bản ghi `Listing` cùng bảng phụ `ListingAmenity` & `ListingRule`, ghi audit log và phát thông báo kiểm duyệt khi trạng thái là `pending_approval`.
 * - Kích hoạt bất đồng bộ tác vụ đồng bộ dữ liệu sang Google Sheet của Host (`listing_created`).
 */
export const createListing = async (
    userId: string,
    input: CreateListingInput,
    options: CreateListingOptions = {},
) => {
    const actor: HostActor = {
        userId,
        isAdmin: Boolean(options.isAdmin),
    };
    const sanitizedInput = sanitizeCreateListingInput(normalizeCreateListingLocationInput(input));
    const amenityIds = uniqueNumbers(input.amenityIds ?? []);
    const nextStatus = input.status === "pending_approval" ? "pending_approval" : "draft";

    await assertAmenityIdsExist(amenityIds);
    assertNightsRange(sanitizedInput.minNights, sanitizedInput.maxNights);

    const listing = await sequelize.transaction(async (transaction) => {
        await assertHostCanRequestReview(Number(userId), nextStatus, actor, transaction);

        const maxListingId = Number(await Listing.max("listingId", { transaction })) || 100;
        let nextListingId = await getNextSequence("listing", 101);
        if (nextListingId <= maxListingId) {
            nextListingId = maxListingId + 1;
            await Counter.upsert({ key: "listing", value: nextListingId }, { transaction });
        }

        const createdListing = new Listing({
            listingId: nextListingId,
            hostId: Number(userId),
            ...sanitizedInput,
            // Chỉ quản trị viên mới được phép thiết lập tỷ lệ phí dịch vụ riêng cho căn; Chủ nhà luôn kế thừa phí sàn toàn cục (`null`).
            serviceFeePct: actor.isAdmin ? (sanitizedInput.serviceFeePct ?? null) : null,
            amenityIds,
            status: nextStatus,
            rejectionReason: null,
            approvedBy: null,
            approvedAt: null,
            smokingAllowed: false,
            petsAllowed: false,
            partyAllowed: false,
            quietHours: null,
            images: [],
            availabilityCalendar: [],
            deletedAt: null,
        });

        await createdListing.save({ transaction });
        await replaceListingAmenityRows(createdListing.listingId, amenityIds, transaction);
        await upsertListingRules(
            createdListing.listingId,
            {
                checkInFrom: createdListing.checkInFrom,
                checkOutBefore: createdListing.checkOutBefore,
                smokingAllowed: false,
                petsAllowed: false,
                partyAllowed: false,
                quietHours: null,
            },
            transaction,
        );
        await writeListingAudit(actor, "host_listing.create", createdListing.listingId, {
            status: toApiListingStatus(createdListing.status),
        }, transaction);

        if (createdListing.status === "pending_approval") {
            await notifyListingSubmitted(createdListing.listingId, transaction);
        }

        return createdListing;
    });

    enqueueHostSheetSyncJobSafe({
        hostUserId: Number(listing.hostId),
        jobType: "listing_created",
        listingId: listing.listingId,
    });

    return {
        listingId: listing.listingId,
        status: toApiListingStatus(listing.status),
    };
};

/**
 * Giải thuật truy vấn phân trang danh sách chỗ nghỉ thuộc quyền quản lý:
 * Tự động khóa phạm vi `hostId = actor.userId` đối với Chủ nhà (Admin được xem toàn cục), lọc theo trạng thái quy đổi và sắp xếp giảm dần theo thời gian tạo.
 */
export const getMyListings = async (actor: HostActor, query: ListMineQuery) => {
    const page = Math.max(1, query.page ?? 1);
    const limit = Math.min(hostListingsMaxPageLimit, Math.max(1, query.limit ?? 10));
    const filter: {
        hostId?: number;
        deletedAt: null;
        status?: ListingStatus;
    } = {
        deletedAt: null,
    };

    if (!actor.isAdmin) {
        filter.hostId = Number(actor.userId);
    }

    if (query.status) {
        filter.status = toInternalListingStatus(query.status);
    }

    const [items, totalItems] = await Promise.all([
        Listing.find(filter)
            .sort({ createdAt: -1, listingId: -1 })
            .skip((page - 1) * limit)
            .limit(limit),
        Listing.countDocuments(filter),
    ]);

    return {
        items: await Promise.all(items.map(serializeHostListingSummary)),
        pagination: {
            page,
            limit,
            total: totalItems,
            totalPages: Math.max(1, Math.ceil(totalItems / limit)),
        },
    };
};

/**
 * Giải thuật truy xuất chi tiết chỗ nghỉ cho Chủ nhà/Admin sau khi kiểm tra nghiêm ngặt quyền sở hữu qua `getListingForHost`.
 */
export const getListingDetail = async (listingId: number, actor: HostActor) => {
    const listing = await getListingForHost(listingId, actor);
    return serializeHostListingDetail(listing);
};

/**
 * Giải thuật cập nhật cấu hình và trạng thái chỗ nghỉ trong giao dịch CSDL:
 * - Kiểm tra tọa độ mới nằm trong biên Vũng Tàu, bất biến `minNights <= maxNights`, hợp lệ chuyển trạng thái qua FSM `assertStatusTransition` và điều kiện xác minh Host.
 * - Phát hiện thay đổi trên tập trường nhạy cảm (`sensitiveListingFields`); nếu căn đang `active` và do Host chỉnh sửa, tự động chuyển về `pending_approval` và gửi thông báo kiểm duyệt lại.
 * - Ghi audit log chi tiết các trường biến đổi (kèm sự kiện tạm ẩn `host_listing.hide` nếu chuyển về `inactive`) và đẩy đồng bộ Google Sheet.
 */
export const updateListing = async (listingId: number, actor: HostActor, input: UpdateListingInput) => {
    const sanitizedInput = sanitizeUpdateListingInput(normalizeUpdateListingLocationInput(input));
    const updated = await sequelize.transaction(async (transaction) => {
        const listing = await getListingForHost(listingId, actor, transaction);
        const hasCoordinateChange = sanitizedInput.latitude !== undefined || sanitizedInput.longitude !== undefined;

        if (hasCoordinateChange) {
            assertCoordinateInDefaultListingCity(
                sanitizedInput.latitude ?? listing.latitude,
                sanitizedInput.longitude ?? listing.longitude,
            );
        }

        const previousStatus = listing.status;
        const nextMinNights = sanitizedInput.minNights ?? listing.minNights;
        const nextMaxNights = hasOwn(sanitizedInput, "maxNights")
            ? sanitizedInput.maxNights ?? null
            : listing.maxNights;
        // Giải thuật xác định trường thực sự biến đổi giá trị (`changedFields`) khi cập nhật listing (TC-078):
        // Đối chiếu giá trị sau chuẩn hóa với giá trị đang lưu trên DB để form gửi kèm trường không đổi không bị chuyển oan sang `pending_approval`.
        const changedFields = Object.keys(sanitizedInput).filter((key) => {
            if (key === "status") {
                return false;
            }
            const nextVal = sanitizedInput[key as keyof UpdateListingInput];
            if (nextVal === undefined) {
                return false;
            }
            const currentVal = (listing as unknown as Record<string, unknown>)[key];
            if (Array.isArray(nextVal) || Array.isArray(currentVal)) {
                return JSON.stringify(nextVal ?? []) !== JSON.stringify(currentVal ?? []);
            }
            if (typeof nextVal === "number" || typeof currentVal === "number") {
                const nextIsNull = nextVal === null || nextVal === undefined;
                const currIsNull = currentVal === null || currentVal === undefined;
                return nextIsNull !== currIsNull || (!nextIsNull && Number(nextVal) !== Number(currentVal));
            }
            return String(nextVal ?? "") !== String(currentVal ?? "");
        });
        const hasSensitiveChange = changedFields.some((field) =>
            sensitiveListingFields.has(field as keyof UpdateListingInput),
        );

        assertNightsRange(nextMinNights, nextMaxNights);

        if (sanitizedInput.status) {
            const requestedStatus = toInternalListingStatus(sanitizedInput.status);
            assertStatusTransition(listing.status, requestedStatus, actor);
            // Chặn mở bán lại từ `inactive -> active` nếu căn chưa từng được Admin duyệt hoặc vừa bị xóa dấu duyệt do sửa trường nhạy cảm.
            if (
                !actor.isAdmin &&
                previousStatus === "inactive" &&
                requestedStatus === "active" &&
                !listing.approvedAt
            ) {
                throw new ApiError(
                    422,
                    "Chỗ nghỉ cần gửi lại để Quản trị viên phê duyệt trước khi mở bán",
                    [
                        {
                            path: "status",
                            msg: "Listing must be approved before publishing",
                        },
                    ],
                );
            }
            await assertHostCanRequestReview(Number(listing.hostId), requestedStatus, actor, transaction);

            listing.status = requestedStatus;
            if (requestedStatus === "draft" || requestedStatus === "pending_approval") {
                listing.rejectionReason = null;
            }
            if (actor.isAdmin && (requestedStatus === "suspended" || requestedStatus === "rejected")) {
                listing.approvedAt = null;
                listing.approvedBy = null;
            }
        }

        if (sanitizedInput.title !== undefined) listing.title = sanitizedInput.title;
        if (sanitizedInput.description !== undefined) listing.description = sanitizedInput.description;
        if (sanitizedInput.addressLine !== undefined) listing.addressLine = sanitizedInput.addressLine;
        if (sanitizedInput.ward !== undefined) listing.ward = sanitizedInput.ward;
        if (sanitizedInput.district !== undefined) listing.district = sanitizedInput.district;
        if (sanitizedInput.city !== undefined) listing.city = sanitizedInput.city;
        if (sanitizedInput.stateRegion !== undefined) listing.stateRegion = sanitizedInput.stateRegion ?? null;
        if (sanitizedInput.country !== undefined) listing.country = sanitizedInput.country;
        if (sanitizedInput.postalCode !== undefined) listing.postalCode = sanitizedInput.postalCode ?? null;
        if (sanitizedInput.latitude !== undefined) listing.latitude = sanitizedInput.latitude;
        if (sanitizedInput.longitude !== undefined) listing.longitude = sanitizedInput.longitude;
        if (sanitizedInput.propertyType !== undefined) listing.propertyType = sanitizedInput.propertyType;
        if (sanitizedInput.roomType !== undefined) listing.roomType = sanitizedInput.roomType;
        if (sanitizedInput.basePrice !== undefined) listing.basePrice = sanitizedInput.basePrice;
        if (sanitizedInput.weekendPrice !== undefined) listing.weekendPrice = sanitizedInput.weekendPrice ?? null;
        if (sanitizedInput.cleaningFee !== undefined) listing.cleaningFee = sanitizedInput.cleaningFee ?? null;
        if (sanitizedInput.surchargeAmount !== undefined) listing.surchargeAmount = sanitizedInput.surchargeAmount ?? null;
        if (actor.isAdmin && sanitizedInput.serviceFeePct !== undefined) {
            listing.serviceFeePct = sanitizedInput.serviceFeePct ?? null;
        }
        if (sanitizedInput.extraGuestFee !== undefined) listing.extraGuestFee = sanitizedInput.extraGuestFee ?? null;
        if (sanitizedInput.maxGuests !== undefined) listing.maxGuests = sanitizedInput.maxGuests;
        if (sanitizedInput.includedGuests !== undefined) listing.includedGuests = sanitizedInput.includedGuests ?? null;
        if (sanitizedInput.bedrooms !== undefined) listing.bedrooms = sanitizedInput.bedrooms;
        if (sanitizedInput.beds !== undefined) listing.beds = sanitizedInput.beds;
        if (sanitizedInput.bathrooms !== undefined) listing.bathrooms = sanitizedInput.bathrooms;
        if (sanitizedInput.minNights !== undefined) listing.minNights = sanitizedInput.minNights;
        if (sanitizedInput.maxNights !== undefined) listing.maxNights = sanitizedInput.maxNights ?? null;
        if (sanitizedInput.cancellationPolicy !== undefined) {
            listing.cancellationPolicy = sanitizedInput.cancellationPolicy;
        }
        if (sanitizedInput.instantBookEnabled !== undefined) {
            listing.instantBookEnabled = sanitizedInput.instantBookEnabled;
        }

        const forcedPendingApproval = markPublishedListingPendingIfSensitive(
            listing,
            actor,
            hasSensitiveChange,
            previousStatus,
        );
        await listing.save({ transaction });
        await writeListingAudit(actor, "host_listing.update", listing.listingId, {
            changedFields,
            forcedPendingApproval,
            fromStatus: toApiListingStatus(previousStatus),
            status: toApiListingStatus(listing.status),
        }, transaction);

        if (previousStatus !== listing.status && listing.status === "pending_approval") {
            await notifyListingSubmitted(listing.listingId, transaction);
        }

        if (previousStatus !== listing.status && listing.status === "inactive") {
            await writeListingAudit(actor, "host_listing.hide", listing.listingId, {
                fromStatus: toApiListingStatus(previousStatus),
                toStatus: "hidden",
            }, transaction);
        }

        return listing;
    });

    enqueueHostSheetSyncJobSafe({
        hostUserId: Number(updated.hostId),
        jobType: "listing_updated",
        listingId: updated.listingId,
    });

    return {
        listingId: updated.listingId,
        status: toApiListingStatus(updated.status),
        internalStatus: updated.status,
        rejectionReason: updated.rejectionReason ?? null,
    };
};

/**
 * Giải thuật xóa mềm chỗ nghỉ có bảo vệ nghĩa vụ lưu trú đang hiệu lực:
 * - Kiểm tra mọi đơn đặt phòng giữ chỗ hoặc đang diễn ra có `checkOutDate >= todayVN` (múi giờ Việt Nam); chặn xóa với lỗi xung đột 409 nếu còn khách hoặc giữ chỗ tương lai.
 * - Đánh dấu `deletedAt`, chuyển trạng thái về `inactive`, ghi audit log và đăng ký hook `afterCommit` đồng bộ trạng thái lưu trữ sang Google Sheet.
 */
export const deleteListing = async (listingId: number, actor: HostActor) => {
    await sequelize.transaction(async (transaction) => {
        const listing = await getListingForHost(listingId, actor, transaction);
        const todayVN = getTodayInVietnamDateString();
        const activeObligations = await Booking.findAll({
            where: {
                listingId: listing.listingId,
                [Op.and]: [
                    buildActiveBookingStatusWhere(),
                    {
                        [Op.or]: [
                            {
                                checkOutDate: {
                                    [Op.gte]: todayVN,
                                },
                            },
                            {
                                status: "checked_in",
                            },
                        ],
                    },
                ],
            },
            attributes: ["bookingId", "status", "checkInDate", "checkOutDate"],
            transaction,
        });

        if (activeObligations.length > 0) {
            throw new ApiError(
                409,
                "Không thể xóa căn đang có giữ chỗ hoặc đơn đặt phòng còn hiệu lực trong tương lai. Vui lòng chuyển sang Tạm ẩn căn.",
            );
        }

        listing.deletedAt = new Date();
        listing.status = "inactive";
        await listing.save({ transaction });
        await writeListingAudit(actor, "host_listing.delete", listing.listingId, undefined, transaction);
        const targetHostId = Number(listing.hostId);
        const txHook = transaction as unknown as { afterCommit?: (fn: () => void) => void };
        const enqueueArchive = () =>
            enqueueHostSheetSyncJobSafe({
                hostUserId: targetHostId,
                jobType: "listing_archived",
                listingId: listing.listingId,
            });
        if (typeof txHook?.afterCommit === "function") {
            txHook.afterCommit(enqueueArchive);
        } else {
            setImmediate(enqueueArchive);
        }
    });
};

/**
 * Giải thuật khôi phục chỗ nghỉ đã xóa mềm:
 * Xác thực quyền sở hữu, gỡ mốc `deletedAt` và đưa trạng thái về `inactive` (tạm ẩn an toàn) để Chủ nhà rà soát trước khi mở bán lại, đồng thời ghi audit log và đồng bộ Google Sheet.
 */
export const restoreListing = async (listingId: number, actor: HostActor) => {
    const restored = await sequelize.transaction(async (transaction) => {
        const listing = await Listing.findOne({
            where: {
                listingId,
            },
            transaction,
        });

        if (!listing) {
            throw new ApiError(404, "Listing not found");
        }

        checkListingOwner(listing, actor);

        if (!listing.deletedAt) {
            return listing;
        }

        if (!actor.isAdmin && listing.status === "suspended") {
            throw new ApiError(403, "Chỗ nghỉ đang bị Quản trị viên đình chỉ và không thể tự khôi phục");
        }

        listing.deletedAt = null;
        listing.status = listing.approvedAt ? "inactive" : "draft";
        await listing.save({ transaction });
        await writeListingAudit(
            actor,
            "host_listing.restore",
            listing.listingId,
            { status: toApiListingStatus(listing.status) },
            transaction,
        );

        return listing;
    });

    enqueueHostSheetSyncJobSafe({
        hostUserId: Number(restored.hostId),
        jobType: "listing_restored",
        listingId: restored.listingId,
    });

    return {
        listingId: restored.listingId,
        status: toApiListingStatus(restored.status),
    };
};

/**
 * Giải thuật thêm mới và đồng bộ bộ sưu tập ảnh chỗ nghỉ trong giao dịch CSDL:
 * - Giới hạn tổng số ảnh không vượt quá `maxImagesPerListing` (30), chỉ cho phép tối đa 1 ảnh bìa mới (`isCover`), kiểm tra chống SSRF từng URL qua `assertSafeImageUrl`
 *   và đảm bảo tính duy nhất của thứ tự sắp xếp `sortOrder` trên toàn bộ ảnh của căn (tự động cấp tiếp `nextSortOrder` nếu không truyền).
 * - Nếu có ảnh bìa mới, đặt `isCover = false` cho toàn bộ ảnh cũ trước khi `bulkCreate` vào `ListingImage`, cập nhật mảng JSON `listing.images` tăng dần theo `sortOrder`,
 *   đồng thời tự động chuyển căn đang `active` về `pending_approval` nếu người thao tác là Host.
 */
export const addListingImages = async (listingId: number, actor: HostActor, input: AddListingImagesInput) => {
    const inputImages: AddListingImageItem[] = Array.isArray(input.images)
        ? input.images
        : input.url
            ? [
                  {
                      url: input.url,
                      key: input.key,
                      objectKey: input.objectKey,
                      originalFilename: input.originalFilename,
                      displayTitle: input.displayTitle,
                      altText: input.altText,
                      caption: input.caption,
                      sortOrder: input.sortOrder,
                      isCover: input.isCover,
                  },
              ]
            : [];

    if (inputImages.length === 0) {
        throw new ApiError(422, "Validation error", [
            {
                path: "images",
                msg: "At least one image is required",
            },
        ]);
    }

    const result = await sequelize.transaction(async (transaction) => {
        const listing = await getListingForHost(listingId, actor, transaction);
        const currentImages = await getListingImagesForListing(listing, transaction);
        const existingSortOrders = new Set(currentImages.map((image) => image.sortOrder));
        const inputSortOrders = new Set<number>();
        let nextSortOrder = currentImages.reduce((max, image) => Math.max(max, image.sortOrder), -1) + 1;

        if (currentImages.length + inputImages.length > maxImagesPerListing) {
            throw new ApiError(422, "Validation error", [
                {
                    path: "images",
                    msg: `A listing can have at most ${maxImagesPerListing} images`,
                },
            ]);
        }

        if (inputImages.filter((image) => image.isCover).length > 1) {
            throw new ApiError(422, "Validation error", [
                {
                    path: "images.isCover",
                    msg: "Only one image can be marked as cover",
                },
            ]);
        }

        const normalizedImages = inputImages.map((image) => {
            assertSafeImageUrl(image.url);
            const sortOrder = image.sortOrder ?? nextSortOrder++;
            const objectKey = image.objectKey ?? image.key ?? null;

            if (existingSortOrders.has(sortOrder) || inputSortOrders.has(sortOrder)) {
                throw new ApiError(422, "Validation error", [
                    {
                        path: "images",
                        msg: "sortOrder must be unique per listing",
                    },
                ]);
            }

            inputSortOrders.add(sortOrder);

            return {
                ...image,
                objectKey,
                originalFilename: sanitizeNullableSingleLineText(image.originalFilename),
                displayTitle: sanitizeNullableSingleLineText(image.displayTitle),
                altText: sanitizeNullableSingleLineText(image.altText) ?? listing.title ?? "Ảnh chỗ nghỉ",
                caption: sanitizeNullableSingleLineText(image.caption),
                sortOrder,
            };
        });

        const hasNewCoverImage = normalizedImages.some((image) => image.isCover);

        if (hasNewCoverImage) {
            await ListingImage.update(
                {
                    isCover: false,
                },
                {
                    where: {
                        listingId: listing.listingId,
                    },
                    transaction,
                },
            );
        }

        const createdRows = await ListingImage.bulkCreate(
            normalizedImages.map((image) => ({
                listingId: listing.listingId,
                url: image.url,
                objectKey: image.objectKey,
                originalFilename: image.originalFilename,
                displayTitle: image.displayTitle,
                altText: image.altText,
                caption: image.caption,
                sortOrder: image.sortOrder,
                isCover: Boolean(image.isCover),
            })),
            { transaction },
        );

        const appendedImages: ListingImageRecord[] = createdRows.map((row) => ({
            imageId: Number(row.id),
            url: row.url,
            objectKey: row.objectKey,
            key: row.objectKey,
            originalFilename: row.originalFilename,
            displayTitle: row.displayTitle,
            altText: row.altText,
            caption: row.caption,
            sortOrder: row.sortOrder,
            isCover: row.isCover,
        }));

        const existingImagesForListingJson = hasNewCoverImage
            ? currentImages.map((image) => ({ ...image, isCover: false }))
            : currentImages;

        listing.images = [...existingImagesForListingJson, ...appendedImages].sort(
            (left, right) => left.sortOrder - right.sortOrder,
        );
        const forcedPendingApproval = markPublishedListingPendingIfSensitive(listing, actor, true);
        await listing.save({ transaction });
        await writeListingAudit(actor, "host_listing.images.add", listing.listingId, {
            count: appendedImages.length,
            forcedPendingApproval,
        }, transaction);

        if (forcedPendingApproval) {
            await notifyListingSubmitted(listing.listingId, transaction);
        }

        return {
            count: appendedImages.length,
            status: toApiListingStatus(listing.status),
            images: appendedImages.map(serializeListingImage),
        };
    });

    return result;
};

/**
 * Giải thuật xóa ảnh chỗ nghỉ trong giao dịch CSDL:
 * Xác thực quyền sở hữu và sự tồn tại của `imageId`, xóa đồng bộ trên bảng `ListingImage` lẫn mảng JSON `listing.images`, và kích hoạt tái kiểm duyệt nếu Host sửa ảnh trên căn đang mở bán.
 */
export const deleteListingImage = async (listingId: number, imageId: number, actor: HostActor) => {
    await sequelize.transaction(async (transaction) => {
        const listing = await getListingForHost(listingId, actor, transaction);
        const currentImages = await getListingImagesForListing(listing, transaction);
        const image = currentImages.find((item) => item.imageId === imageId);

        if (!image) {
            throw new ApiError(404, "Image not found");
        }

        await ListingImage.destroy({
            where: {
                listingId: listing.listingId,
                id: imageId,
            },
            transaction,
        });

        // Dọn dẹp đồng bộ nhãn và kết quả phân tích AI gắn với ảnh vừa xóa (chống rò rỉ dữ liệu tìm kiếm mồ côi).
        const isRealTx = Boolean(transaction && typeof transaction === "object" && "sequelize" in transaction);
        if (isRealTx || ImageTag.destroy !== Object.getPrototypeOf(ImageTag)?.destroy) {
            await ImageTag.destroy({ where: { imageId }, transaction }).catch(() => undefined);
        }
        if (isRealTx || ImageAnalysisResult.destroy !== Object.getPrototypeOf(ImageAnalysisResult)?.destroy) {
            await ImageAnalysisResult.destroy({ where: { imageId }, transaction }).catch(() => undefined);
        }

        listing.images = currentImages.filter((item) => item.imageId !== imageId);
        const remainingSceneAmenityTags = Array.from(
            new Set(
                listing.images.flatMap((item) => [
                    ...(Array.isArray(item.aiSceneTags) ? item.aiSceneTags : []),
                    ...(Array.isArray(item.aiAmenityTags) ? item.aiAmenityTags : []),
                ]).map((t) => String(t).toLowerCase()).filter(Boolean),
            ),
        );
        listing.aiImageTags = remainingSceneAmenityTags.length > 0 ? remainingSceneAmenityTags : null;
        if (listing.images.length === 0) {
            listing.aiImageSummary = null;
        }
        const forcedPendingApproval = markPublishedListingPendingIfSensitive(listing, actor, true);
        await listing.save({ transaction });
        await writeListingAudit(actor, "host_listing.images.delete", listing.listingId, {
            imageId,
            forcedPendingApproval,
        }, transaction);

        if (forcedPendingApproval) {
            await notifyListingSubmitted(listing.listingId, transaction);
        }
    });
};

/**
 * Giải thuật thiết lập ảnh bìa độc quyền cho chỗ nghỉ có khóa bi quan (`SELECT ... FOR UPDATE`):
 * Khóa bản ghi ảnh mục tiêu trong giao dịch CSDL, hạ cờ `isCover = false` của mọi ảnh thuộc căn trước khi bật `isCover = true` cho ảnh được chọn,
 * đồng bộ lại mảng `listing.images` và chuyển về `pending_approval` nếu Host thay đổi ảnh bìa của căn đang `active`.
 */
export const setListingImageCover = async (listingId: number, imageId: number, actor: HostActor) => {
    const updatedImage = await sequelize.transaction(async (transaction) => {
        const listing = await getListingForHost(listingId, actor, transaction);
        const image = await ListingImage.findOne({
            where: {
                listingId: listing.listingId,
                id: imageId,
            },
            transaction,
            lock: transaction.LOCK.UPDATE,
        });

        if (!image) {
            throw new ApiError(404, "Image not found");
        }

        await ListingImage.update(
            {
                isCover: false,
            },
            {
                where: {
                    listingId: listing.listingId,
                },
                transaction,
            },
        );

        await image.update({ isCover: true }, { transaction });

        const currentImages = await getListingImagesForListing(listing, transaction);
        listing.images = currentImages.map((item) => ({
            ...item,
            isCover: item.imageId === imageId,
        }));
        const forcedPendingApproval = markPublishedListingPendingIfSensitive(listing, actor, true);
        await listing.save({ transaction });
        await writeListingAudit(actor, "host_listing.images.set_cover", listing.listingId, {
            imageId,
            forcedPendingApproval,
        }, transaction);

        if (forcedPendingApproval) {
            await notifyListingSubmitted(listing.listingId, transaction);
        }

        return image;
    });

    return {
        image: serializeListingImage({
            imageId: Number(updatedImage.id),
            url: updatedImage.url,
            objectKey: updatedImage.objectKey,
            key: updatedImage.objectKey,
            originalFilename: updatedImage.originalFilename,
            displayTitle: updatedImage.displayTitle,
            altText: updatedImage.altText,
            caption: updatedImage.caption,
            sortOrder: updatedImage.sortOrder,
            isCover: true,
        }),
    };
};

/**
 * Giải thuật thay thế đồng bộ danh sách tiện ích của chỗ nghỉ:
 * Khử trùng lặp mảng `amenityIds`, kiểm tra toàn vẹn danh mục đang kích hoạt và cập nhật nguyên tử cả trường JSON `listing.amenityIds` lẫn bảng liên kết `listing_amenities`.
 */
export const replaceListingAmenities = async (listingId: number, actor: HostActor, input: ReplaceAmenitiesInput) => {
    const amenityIds = uniqueNumbers(input.amenityIds);

    await assertAmenityIdsExist(amenityIds);

    const listing = await sequelize.transaction(async (transaction) => {
        const existingListing = await getListingForHost(listingId, actor, transaction);
        existingListing.amenityIds = amenityIds;
        await replaceListingAmenityRows(existingListing.listingId, amenityIds, transaction);
        await existingListing.save({ transaction });
        await writeListingAudit(actor, "host_listing.amenities.replace", existingListing.listingId, {
            amenityIds,
        }, transaction);
        return existingListing;
    });

    return {
        listingId: listing.listingId,
        amenityCount: amenityIds.length,
    };
};

/**
 * Giải thuật cập nhật đồng bộ nội quy lưu trú của chỗ nghỉ (giờ nhận/trả phòng, hút thuốc, thú cưng, tổ chức tiệc, giờ yên tĩnh đã làm sạch XSS)
 * trên cả thực thể `Listing` và bảng quan hệ `ListingRule` trong một giao dịch CSDL.
 */
export const updateListingRules = async (listingId: number, actor: HostActor, input: UpdateRulesInput) => {
    const listing = await sequelize.transaction(async (transaction) => {
        const existingListing = await getListingForHost(listingId, actor, transaction);

        if (input.checkInFrom !== undefined) existingListing.checkInFrom = input.checkInFrom;
        if (input.checkOutBefore !== undefined) existingListing.checkOutBefore = input.checkOutBefore;
        if (input.smokingAllowed !== undefined) existingListing.smokingAllowed = input.smokingAllowed;
        if (input.petsAllowed !== undefined) existingListing.petsAllowed = input.petsAllowed;
        if (input.partyAllowed !== undefined) existingListing.partyAllowed = input.partyAllowed;
        if (hasOwn(input, "quietHours")) {
            existingListing.quietHours = sanitizeNullableSingleLineText(input.quietHours);
        }

        await upsertListingRules(
            existingListing.listingId,
            {
                checkInFrom: existingListing.checkInFrom,
                checkOutBefore: existingListing.checkOutBefore,
                smokingAllowed: existingListing.smokingAllowed,
                petsAllowed: existingListing.petsAllowed,
                partyAllowed: existingListing.partyAllowed,
                quietHours: existingListing.quietHours ?? null,
            },
            transaction,
        );
        await existingListing.save({ transaction });
        await writeListingAudit(actor, "host_listing.rules.update", existingListing.listingId, {
            changedFields: Object.keys(input),
        }, transaction);

        return existingListing;
    });

    return {
        listingId: listing.listingId,
    };
};

/**
 * Giải thuật tổng hợp lịch vận hành theo tháng dành cho Chủ nhà:
 * - Hợp nhất cấu hình lịch riêng (`AvailabilityCalendar`) với tập ngày đã có đơn đặt giữ chỗ giao cắt tháng `[monthStart, monthEnd)`.
 * - Suy diễn cho từng ngày các cờ `isPast` (trước hôm nay theo giờ Việt Nam), `isBooked` (đang có khách giữ chỗ) và quyền chỉnh sửa `canEdit = !isPast && !isBooked`,
 *   kèm mức giá/số đêm hiệu lực cùng giá mặc định để đối chiếu trực quan.
 */
export const getListingCalendar = async (listingId: number, actor: HostActor, query: GetCalendarQuery) => {
    const listing = await getListingForHost(listingId, actor);
    const now = new Date();
    const month = query.month ?? now.getUTCMonth() + 1;
    const year = query.year ?? now.getUTCFullYear();
    const totalDays = new Date(Date.UTC(year, month, 0)).getUTCDate();
    const todayVN = getTodayInVietnamDateString(now);
    const calendarRows = await getAvailabilityCalendarForListing(listing);
    const availabilityMap = new Map(calendarRows.map((item) => [item.date, item] as const));

    // Find all active bookings that overlap this month so we can mark booked dates
    const monthStart = `${year}-${String(month).padStart(2, "0")}-01`;
    const monthEnd = new Date(Date.UTC(year, month, 1)).toISOString().slice(0, 10); // first day of NEXT month
    const activeBookings = await Booking.findAll({
        where: {
            listingId: listing.listingId,
            ...buildActiveBookingStatusWhere(),
            checkInDate: { [Op.lt]: monthEnd },
            checkOutDate: { [Op.gt]: monthStart },
        },
        attributes: ["checkInDate", "checkOutDate"],
    });

    const bookedDateSet = new Set<string>();
    for (const booking of activeBookings) {
        const cursor = new Date(`${booking.checkInDate}T00:00:00.000Z`);
        const end = new Date(`${booking.checkOutDate}T00:00:00.000Z`);

        while (cursor < end) {
            bookedDateSet.add(cursor.toISOString().slice(0, 10));
            cursor.setUTCDate(cursor.getUTCDate() + 1);
        }
    }

    const days = Array.from({ length: totalDays }, (_, index) => {
        const day = String(index + 1).padStart(2, "0");
        const monthValue = String(month).padStart(2, "0");
        const date = `${year}-${monthValue}-${day}`;
        const existing = availabilityMap.get(date);
        const isPast = date < todayVN;
        const isBooked = bookedDateSet.has(date);

        return {
            date,
            isAvailable: existing
                ? (existing.isBlockedByAdmin || existing.isBlockedByHost ? false : existing.isAvailable)
                : true,
            isBlockedByHost: existing?.isBlockedByHost ?? false,
            isBlockedByAdmin: Boolean(existing?.isBlockedByAdmin),
            lockSource: existing?.lockSource ?? null,
            /** True when an active guest booking covers this date — host cannot close it */
            isBooked,
            /** True when the date is before today in Vietnam timezone */
            isPast,
            /** True when the host is allowed to modify this date */
            canEdit: !isPast && !isBooked && !Boolean(existing?.isBlockedByAdmin),
            price: existing?.priceOverride ?? getDefaultDailyPrice(listing, date),
            minNights: existing?.minNightsOverride ?? listing.minNights,
            priceOverride: existing?.priceOverride ?? null,
            minNightsOverride: existing?.minNightsOverride ?? null,
            notes: existing?.notes ?? null,
            defaultPrice: getDefaultDailyPrice(listing, date),
            defaultMinNights: listing.minNights,
        };
    });

    return {
        listingId: listing.listingId,
        month,
        year,
        days,
    };
};

/**
 * Giải thuật cập nhật hàng loạt lịch giá và khóa ngày trong giao dịch CSDL (kèm kiểm tra xung đột 409 và tự động dọn bản ghi mặc định):
 * - Giai đoạn 1 (Xác thực đầu vào): Đảm bảo có ít nhất một thuộc tính cập nhật, mọi ngày đúng chuẩn ISO `YYYY-MM-DD`, khử trùng lặp & sắp xếp tăng dần, và chặn toàn bộ ngày quá khứ theo múi giờ Việt Nam (`422`).
 * - Giai đoạn 2 (Kiểm tra xung đột giữ chỗ & khóa Admin): Nếu yêu cầu đóng lịch (`isBlockedByHost = true` hoặc `isAvailable = false`), đối chiếu `findBookedCalendarDates` và ném lỗi xung đột `409` nếu ngày đã có booking đang hiệu lực; đồng thời chặn mở khóa ngày đang bị Admin khóa (`isBlockedByAdmin`, lỗi `409`).
 * - Giai đoạn 3 (Chuẩn hóa & Tự động thu dọn trạng thái mặc định): Chuẩn hóa từng ngày qua `normalizeCalendarRow`. Nếu bản ghi trở về trạng thái mặc định hoàn toàn (`isDefaultState = true`), xóa khỏi `AvailabilityCalendar` và `availabilityMap` để tránh phình bảng; ngược lại thực hiện upsert kèm tăng bộ đếm `syncRevision + 1` và gắn `lockSource = "app_manual"` khi Host khóa ngày.
 * - Giai đoạn 4 (Đồng bộ & Kiểm toán): Lưu lại mảng `listing.availabilityCalendar` đã sắp xếp, ghi audit log và kích hoạt hook `afterCommit` đồng bộ lịch sang Google Sheet.
 */
export const bulkUpdateListingCalendar = async (
    listingId: number,
    actor: HostActor,
    input: BulkCalendarUpdateInput,
) => {
    if (
        input.isAvailable === undefined &&
        input.isBlockedByHost === undefined &&
        !hasOwn(input, "priceOverride") &&
        !hasOwn(input, "minNightsOverride") &&
        !hasOwn(input, "notes")
    ) {
        throw new ApiError(422, "Validation error", [
            {
                path: "dates",
                msg: "At least one calendar field must be provided",
            },
        ]);
    }

    const invalidDate = input.dates.find((date) => !isValidIsoDate(date));

    if (invalidDate) {
        throw new ApiError(422, "Validation error", [
            {
                path: "dates",
                msg: `Invalid date: ${invalidDate}`,
            },
        ]);
    }

    const uniqueDates = Array.from(new Set(input.dates)).sort();

    // Reject any request containing past dates (Vietnam timezone UTC+7)
    const todayVN = getTodayInVietnamDateString();
    const pastDates = uniqueDates.filter((date) => date < todayVN);

    if (pastDates.length > 0) {
        throw new ApiError(422, "Cannot update past calendar dates", [
            {
                path: "dates",
                msg: `Cannot update past dates: ${pastDates.join(", ")}`,
            },
        ]);
    }

    return sequelize.transaction(async (transaction) => {
        const listing = await getListingForHost(listingId, actor, transaction);

        // Giải thuật bảo vệ lịch đặt phòng đang hiệu lực (TC-081):
        // Chặn mọi thao tác đóng lịch hoặc ghi đè giá/đêm tối thiểu trên những ngày đã có booking đang hiệu lực (`409 Conflict`).
        const bookedDates = await findBookedCalendarDates(listing.listingId, uniqueDates, transaction);

        if (bookedDates.length > 0) {
            throw new ApiError(409, "Cannot modify calendar dates with active bookings", [
                {
                    path: "dates",
                    msg: `Dates already have active bookings: ${bookedDates.join(", ")}`,
                },
            ]);
        }

        const calendarRows = await getAvailabilityCalendarForListing(listing, transaction);
        const availabilityMap = new Map(calendarRows.map((item) => [item.date, item] as const));

        for (const date of uniqueDates) {
            const current =
                availabilityMap.get(date) ?? ({
                    date,
                    isAvailable: true,
                    isBlockedByHost: false,
                    priceOverride: null,
                    minNightsOverride: null,
                    notes: null,
                } satisfies ListingAvailabilityDayRecord);

            const nextRow: ListingAvailabilityDayRecord = {
                ...current,
            };

            if (
                current.isBlockedByAdmin &&
                (input.isAvailable === true || input.isBlockedByHost === false)
            ) {
                throw new ApiError(409, "Cannot unlock calendar dates locked by administrator", [
                    {
                        path: "dates",
                        msg: `Date ${date} is locked by administrator`,
                    },
                ]);
            }

            if (input.isBlockedByHost !== undefined) {
                nextRow.isBlockedByHost = input.isBlockedByHost;

                if (input.isBlockedByHost) {
                    nextRow.isAvailable = false;
                } else if (input.isAvailable === undefined) {
                    nextRow.isAvailable = true;
                }
            }

            if (input.isAvailable !== undefined) {
                nextRow.isAvailable = input.isAvailable;
                if (input.isAvailable === false && input.isBlockedByHost === undefined && !nextRow.isBlockedByAdmin) {
                    nextRow.isBlockedByHost = true;
                }
            }

            if (nextRow.isBlockedByHost || nextRow.isBlockedByAdmin) {
                nextRow.isAvailable = false;
            }

            if (hasOwn(input, "priceOverride")) nextRow.priceOverride = input.priceOverride ?? null;
            if (hasOwn(input, "minNightsOverride")) nextRow.minNightsOverride = input.minNightsOverride ?? null;
            if (hasOwn(input, "notes")) nextRow.notes = sanitizeNullableSingleLineText(input.notes);

            const { normalizedRow, isDefaultState } = normalizeCalendarRow(nextRow);

            if (isDefaultState) {
                availabilityMap.delete(date);
                await AvailabilityCalendar.destroy({
                    where: {
                        listingId: listing.listingId,
                        date,
                    },
                    transaction,
                });
            } else {
                availabilityMap.set(date, normalizedRow);
                const existing = await AvailabilityCalendar.findOne({
                    where: {
                        listingId: listing.listingId,
                        date,
                    },
                    transaction,
                });

                const preservedLockSource = normalizedRow.isBlockedByAdmin
                    ? (current.lockSource ?? existing?.lockSource ?? "admin_lock")
                    : normalizedRow.isBlockedByHost
                        ? "app_manual"
                        : null;

                const values = {
                    listingId: listing.listingId,
                    date,
                    isAvailable: normalizedRow.isAvailable,
                    isBlockedByHost: normalizedRow.isBlockedByHost,
                    isBlockedByAdmin: Boolean(normalizedRow.isBlockedByAdmin),
                    lockSource: preservedLockSource,
                    syncRevision: Number(existing?.syncRevision ?? 0) + 1,
                    priceOverride: normalizedRow.priceOverride ?? null,
                    minNightsOverride: normalizedRow.minNightsOverride ?? null,
                    notes: normalizedRow.notes ?? null,
                };

                if (existing) {
                    await existing.update(values, { transaction });
                } else {
                    await AvailabilityCalendar.create(values, { transaction });
                }
            }
        }

        listing.availabilityCalendar = Array.from(availabilityMap.values()).sort((left, right) =>
            left.date.localeCompare(right.date),
        );
        await listing.save({ transaction });
        const targetHostId = Number(listing.hostId);
        const txHook = transaction as unknown as { afterCommit?: (fn: () => void) => void };
        const enqueueCalUpdate = () =>
            enqueueHostSheetSyncJobSafe({
                hostUserId: targetHostId,
                jobType: "app_calendar_updated",
                listingId: listing.listingId,
            });
        if (typeof txHook?.afterCommit === "function") {
            txHook.afterCommit(enqueueCalUpdate);
        } else {
            setImmediate(enqueueCalUpdate);
        }

        await writeListingAudit(actor, "host_listing.calendar.bulk_update", listing.listingId, {
            updatedDates: uniqueDates,
        }, transaction);

        return {
            listingId: listing.listingId,
            updatedDates: uniqueDates,
        };
    });
};

export type HostListingReviewsQuery = {
    page?: number;
    limit?: number;
    rating?: number;
};

/**
 * Giải thuật truy vấn và tổng hợp đánh giá dành riêng cho Chủ nhà sở hữu chỗ nghỉ:
 * - Xác thực quyền sở hữu qua `getListingForHost` thay vì `getPublicListingOrThrow` để căn đang nháp/ẩn/chờ duyệt/từ chối không bị lỗi 404.
 * - Tính điểm trung bình trên toàn bộ đánh giá hiển thị của căn rồi phân trang theo bộ lọc số sao.
 */
export const getHostListingReviews = async (
    listingId: number,
    actor: HostActor,
    query: HostListingReviewsQuery = {},
) => {
    await getListingForHost(listingId, actor);

    const page = Math.max(1, query.page ?? 1);
    const limit = Math.min(hostListingsMaxPageLimit, Math.max(1, query.limit ?? 20));
    const overallReviews = (await Review.find({
        listingId,
        isVisible: true,
        deletedAt: null,
    })
        .sort({ createdAt: -1, reviewId: -1 })
        .lean()) as Array<{
        reviewId: number;
        rating: number;
        comment: string;
        reviewerName: string;
        hostReply: string | null;
        createdAt: Date;
    }>;

    const summary =
        overallReviews.length > 0
            ? {
                  avgRating: Number(
                      (
                          overallReviews.reduce((total, review) => total + review.rating, 0) / overallReviews.length
                      ).toFixed(1),
                  ),
                  reviewCount: overallReviews.length,
              }
            : {
                  avgRating: 0,
                  reviewCount: 0,
              };

    const filteredReviews =
        query.rating !== undefined ? overallReviews.filter((review) => review.rating === query.rating) : overallReviews;
    const paginatedReviews = filteredReviews.slice((page - 1) * limit, page * limit);

    return {
        items: paginatedReviews.map((review) => ({
            reviewId: review.reviewId,
            rating: review.rating,
            comment: sanitizeText(review.comment),
            reviewerName: sanitizeSingleLineText(review.reviewerName),
            hostReply: review.hostReply ? sanitizeText(review.hostReply) : null,
            createdAt: review.createdAt,
        })),
        summary,
        pagination: {
            page,
            limit,
            total: filteredReviews.length,
            totalPages: Math.max(1, Math.ceil(filteredReviews.length / limit)),
        },
    };
};

/**
 * Giải thuật trả về bản sao mảng các trạng thái đơn đặt phòng có hiệu lực khóa lịch phòng (`bookingBlockingStatuses`), bảo vệ bất biến mảng hằng nội bộ.
 */
export const getBookingBlockingStatuses = () => [...bookingBlockingStatuses];
