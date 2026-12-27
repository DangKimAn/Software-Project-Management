import { Op, QueryTypes, UniqueConstraintError, type Transaction } from "sequelize";

import { ApiError } from "../../common/api-error";
import sequelize from "../../config/database";
import { logger } from "../../config/logger";
import Booking, { type BookingDocument } from "../../models/booking";
import HostPayoutBatch from "../../models/host-payout-batch";
import Listing, { type ListingDocument } from "../../models/listing";
import NotificationLog from "../../models/notification-log";
import Payment, { type PaymentDocument } from "../../models/payment";
import Refund from "../../models/refund";
import Review from "../../models/review";
import User, { type UserDocument } from "../../models/user";
import { sendMail } from "../../services/mail.service";
import { sendPushToUser } from "../../services/fcm-push.service";
import { emitNotificationNew } from "../../socket/socket";
import type { AuthenticatedUser } from "../auth/auth.service";

export const notificationEventTypes = [
    "USER_REGISTERED",
    "HOST_APPLICATION_SUBMITTED",
    "HOST_APPLICATION_APPROVED",
    "HOST_APPLICATION_REJECTED",
    "HOST_APPLICATION_SUPPLEMENT_REQUIRED",
    "LISTING_SUBMITTED",
    "LISTING_APPROVED",
    "LISTING_REJECTED",
    "BOOKING_CREATED",
    "PAYMENT_PENDING",
    "PAYMENT_SUCCESS",
    "PAYMENT_EXPIRED",
    "BOOKING_CONFIRMED",
    "BOOKING_CANCELLED",
    "REFUND_CREATED",
    "REFUND_SUCCEEDED",
    "REFUND_REJECTED",
    "PAYOUT_CREATED",
    "PAYOUT_PAID",
    "PAYOUT_REJECTED",
    "REVIEW_CREATED",
    "PLATFORM_FEE_SCHEDULED",
] as const;

export type NotificationEventType = (typeof notificationEventTypes)[number];

type EmailContent = {
    to: string;
    subject: string;
    text: string;
    html?: string;
};

type NotificationRecipient = {
    userId: number;
    title: string;
    body: string;
    actionUrl?: string | null;
    payload?: Record<string, unknown> | null;
    email?: EmailContent | null;
};

type NotifyInput = {
    eventType: NotificationEventType;
    targetType: string;
    targetId: string | number;
    recipients: NotificationRecipient[];
    transaction?: Transaction;
};

export type ListNotificationsQuery = {
    page?: number;
    limit?: number;
    unreadOnly?: boolean;
};

const maxPageLimit = 50;

const toNumber = (value: unknown) => Number(value ?? 0);

/**
 * Giải thuật tạo khóa mục tiêu xác định cho các sự kiện vòng đời lặp lại nhiều chu kỳ
 * (ví dụ: tin đăng gửi duyệt -> từ chối -> sửa gửi duyệt lại, hoặc hồ sơ Host bị từ chối rồi nộp lại):
 * Khi có mốc phiên bản (`updatedAt` hoặc `revisionKey`), ghép hậu tố `:rev:<epochMs>` để chu kỳ mới
 * không bị `UniqueConstraintError` nuốt mất thông báo nhưng các lần thử lại cùng chu kỳ vẫn lũy đẳng.
 */
const buildRepeatableTargetId = (
    baseId: number | string,
    revisionMarker?: Date | string | number | null,
): string => {
    if (revisionMarker === null || revisionMarker === undefined || revisionMarker === "") {
        return String(baseId);
    }
    if (revisionMarker instanceof Date) {
        const ms = revisionMarker.getTime();
        return Number.isFinite(ms) ? `${baseId}:rev:${ms}` : String(baseId);
    }
    if (typeof revisionMarker === "number") {
        return Number.isFinite(revisionMarker) ? `${baseId}:rev:${revisionMarker}` : String(baseId);
    }
    const parsedDate = Date.parse(revisionMarker);
    if (Number.isFinite(parsedDate)) {
        return `${baseId}:rev:${parsedDate}`;
    }
    return `${baseId}:rev:${String(revisionMarker).slice(0, 64)}`;
};

/**
 * Giải thuật định dạng giá trị tiền tệ sang chuỗi hiển thị chuẩn `vi-VN` (làm tròn đến đơn vị nguyên, không chữ số thập phân lẻ).
 */
const formatMoney = (value: unknown, currency = "VND") =>
    new Intl.NumberFormat("vi-VN", {
        style: "currency",
        currency,
        maximumFractionDigits: 0,
    }).format(toNumber(value));

/**
 * Giải thuật định dạng mốc ngày/giờ sang chuỗi lịch địa phương `vi-VN` (`DD/MM/YYYY`).
 */
const formatDate = (value: Date | string | null | undefined) =>
    value ? new Intl.DateTimeFormat("vi-VN").format(new Date(value)) : "";

/**
 * Giải thuật mã hóa thực thể HTML (HTML Entity Encoding) cho 5 ký tự nhạy cảm (`&`, `<`, `>`, `"`, `'`)
 * nhằm ngăn chặn tấn công HTML/XSS Injection khi nhúng dữ liệu động vào thân email HTML.
 */
const escapeHtml = (value: unknown) =>
    String(value ?? "")
        .replace(/&/g, "&amp;")
        .replace(/</g, "&lt;")
        .replace(/>/g, "&gt;")
        .replace(/"/g, "&quot;")
        .replace(/'/g, "&#39;");

/**
 * Giải thuật chuẩn hóa hậu tương thích tên thương hiệu trong nội dung thông báo:
 * Quy đổi tự động các biến thể tên thương hiệu cũ về chuẩn hiện hành `"The Palm Villa"` và `"The Palm Luxury"`.
 */
export const normalizeNotificationBrandText = (value: string | null | undefined): string | null => {
    if (value === null || value === undefined) {
        return null;
    }

    return String(value)
        .replace(/Minh\s*Th(?:ành|anh)\s+Villa/gi, "The Palm Villa")
        .replace(/MinhThanh\s+Luxury/gi, "The Palm Luxury");
};

/**
 * Giải thuật kết xuất mẫu email HTML chuẩn giao diện thương hiệu có nhúng CID logo và tự động thoát mã độc HTML (`escapeHtml`) cho tiêu đề cùng từng dòng nội dung.
 */
const buildEmailHtml = (title: string, lines: Array<string | null | undefined>) => `
    <div style="font-family:Arial,sans-serif;line-height:1.6;color:#111827;max-width:600px;margin:0 auto;padding:24px;border:1px solid #e5e7eb;border-radius:12px;background-color:#ffffff;">
      <div style="text-align:center;margin-bottom:20px;">
        <img src="cid:the_palm_villa_logo" alt="The Palm Villa" width="56" height="56" style="width:56px;height:56px;object-fit:contain;border-radius:12px;display:inline-block;" />
        <h3 style="margin:8px 0 0 0;color:#0F172A;font-size:18px;font-weight:700;">The Palm Villa</h3>
      </div>
      <h2 style="color:#0F172A;font-size:18px;font-weight:700;margin-bottom:16px;">${escapeHtml(title)}</h2>
      ${lines.filter(Boolean).map((line) => `<p style="margin:8px 0;color:#334155;font-size:14px;">${escapeHtml(line)}</p>`).join("")}
      <hr style="border:none;border-top:1px solid #e2e8f0;margin:24px 0;" />
      <div style="font-size:13px;color:#64748b;text-align:center;">
        <p style="margin:0 0 4px 0;font-weight:600;">The Palm Villa</p>
        <p style="margin:0;">Hệ thống đặt phòng biệt thự nghỉ dưỡng cao cấp</p>
      </div>
    </div>
`;

const listingAddress = (listing: ListingDocument | null) =>
    [
        listing?.addressLine,
        listing?.ward,
        listing?.district,
        listing?.city,
    ]
        .filter(Boolean)
        .join(", ");

/**
 * Giải thuật trì hoãn tác vụ phát tán ngoại vi (Socket.IO, FCM Push, SMTP Email) sang sau thời điểm giao dịch CSDL `commit` thành công:
 * Đảm bảo tính nhất quán sự kiện — không phát nhầm thông báo ra ngoài nếu giao dịch nghiệp vụ chính bị `rollback`.
 */
const runAfterCommit = (transaction: Transaction | undefined, callback: () => Promise<void>) => {
    if (transaction) {
        transaction.afterCommit(() => {
            void callback();
        });
        return;
    }

    void callback();
};

/**
 * Giải thuật tuần tự hóa bản ghi `NotificationLog` sang DTO hộp thư thông báo, suy diễn trạng thái đã đọc (`isRead`) và phạm vi quản trị (`forAdmin`).
 */
const serializeNotification = (notification: NotificationLog) => ({
    id: Number(notification.notificationLogId),
    notificationLogId: Number(notification.notificationLogId),
    eventType: notification.eventType,
    targetType: notification.targetType,
    targetId: notification.targetId,
    title: normalizeNotificationBrandText(notification.title),
    body: normalizeNotificationBrandText(notification.body),
    actionUrl: notification.actionUrl ?? null,
    payload: notification.payload ?? null,
    isRead: Boolean(notification.readAt),
    readAt: notification.readAt ?? null,
    forAdmin: Boolean(
        notification.payload?.forAdmin ||
        notification.payload?.isAdminNotification ||
        notification.title?.startsWith("[Admin]")
    ),
    createdAt: notification.createdAt,
    updatedAt: notification.updatedAt,
});

const serializeLookupError = (error: unknown) => {
    if (error instanceof Error) {
        return {
            name: error.name,
            message: error.message,
            stack: error.stack,
        };
    }

    return {
        message: String(error),
    };
};

/**
 * Giải thuật bọc truy vấn ngữ cảnh thông báo chịu lỗi (fault-tolerant lookup):
 * Bắt và ghi log cảnh báo mọi lỗi truy vấn thực thể liên quan, trả về `null` để không làm gián đoạn luồng giao dịch chính.
 */
const safeNotificationLookup = async <T>(
    label: string,
    metadata: Record<string, unknown>,
    lookup: () => Promise<T | null | undefined>,
): Promise<T | null> => {
    try {
        return (await lookup()) ?? null;
    } catch (error) {
        logger.warn("Notification context lookup failed", {
            label,
            ...metadata,
            error: serializeLookupError(error),
        });
        return null;
    }
};

/**
 * Giải thuật phát sự kiện thông báo thời gian thực qua Socket.IO tới kênh riêng của người dùng `userId`.
 */
const emitCreatedNotification = (userId: number, notification: NotificationLog) => {
    emitNotificationNew(userId, {
        id: Number(notification.notificationLogId),
        notificationLogId: Number(notification.notificationLogId),
        eventType: notification.eventType,
        targetType: notification.targetType,
        targetId: notification.targetId,
        title: normalizeNotificationBrandText(notification.title),
        body: normalizeNotificationBrandText(notification.body),
        actionUrl: notification.actionUrl ?? null,
        payload: notification.payload ?? null,
        readAt: notification.readAt ?? null,
        createdAt: notification.createdAt,
    });
};

/**
 * Giải thuật chuyển phát email qua SMTP và cập nhật trạng thái đối soát vào `NotificationLog` (`sent` kèm `providerMessageId` hoặc `failed` kèm `errorMessage`).
 */
const dispatchEmail = async (notification: NotificationLog, email: EmailContent) => {
    try {
        const result = await sendMail(email);

        await notification.update({
            status: "sent",
            sentAt: new Date(),
            providerMessageId:
                typeof result === "object" && result && "messageId" in result
                    ? String(result.messageId)
                    : null,
            errorMessage: null,
        });
    } catch (error) {
        await notification.update({
            status: "failed",
            errorMessage: error instanceof Error ? error.message : String(error),
        });

        logger.error("Failed to send notification email", error, {
            notificationLogId: notification.notificationLogId,
            eventType: notification.eventType,
            recipient: notification.recipient,
        });
    }
};

/**
 * Giải thuật tạo thông báo In-App khử trùng lặp theo khóa sự kiện và fan-out đa kênh (Socket.IO + FCM Push):
 * - Chèn bản ghi `NotificationLog` với khóa duy nhất tổ hợp `(eventType, targetType, targetId, recipient = "user:<userId>")`.
 * - Nếu chạm ràng buộc duy nhất (`UniqueConstraintError`), bỏ qua êm thấm để đảm bảo tính lũy đẳng (idempotent) khi sự kiện phát lại.
 * - Sau khi giao dịch `commit`, đồng thời đẩy sự kiện realtime qua WebSocket (`emitCreatedNotification`) và gửi thông báo đẩy thiết bị di động (`sendPushToUser`).
 */
const createInAppNotificationOnce = async (
    input: Omit<NotifyInput, "recipients">,
    recipient: NotificationRecipient,
) => {
    try {
        const notification = await NotificationLog.create(
            {
                eventType: input.eventType,
                targetType: input.targetType,
                targetId: String(input.targetId),
                recipient: `user:${recipient.userId}`,
                recipientUserId: recipient.userId,
                title: normalizeNotificationBrandText(recipient.title) ?? recipient.title,
                body: normalizeNotificationBrandText(recipient.body) ?? recipient.body,
                actionUrl: recipient.actionUrl ?? null,
                payload: recipient.payload ?? null,
                status: "sent",
                provider: "in_app",
                providerMessageId: null,
                errorMessage: null,
                sentAt: new Date(),
                readAt: null,
            },
            { transaction: input.transaction },
        );

        runAfterCommit(input.transaction, async () => {
            emitCreatedNotification(recipient.userId, notification);
            await sendPushToUser(recipient.userId, {
                title: normalizeNotificationBrandText(notification.title) ?? "The Palm Villa",
                body: normalizeNotificationBrandText(notification.body) ?? "",
                actionUrl: notification.actionUrl ?? null,
                eventType: notification.eventType,
                targetType: notification.targetType,
                targetId: notification.targetId,
                notificationLogId: Number(notification.notificationLogId),
                data: notification.payload ?? null,
            });
        });
    } catch (error) {
        if (error instanceof UniqueConstraintError) {
            return;
        }

        logger.error("Failed to create in-app notification", error, {
            eventType: input.eventType,
            targetType: input.targetType,
            targetId: input.targetId,
            recipientUserId: recipient.userId,
        });
    }
};

/**
 * Giải thuật tạo và chuyển phát thông báo Email khử trùng lặp theo khóa sự kiện:
 * Ghi nhận `NotificationLog` ở trạng thái `pending` theo khóa `(eventType, targetType, targetId, recipient = email)` để chặn gửi thư lặp,
 * và kích hoạt gửi SMTP bất đồng bộ qua `runAfterCommit`.
 */
const createEmailNotificationOnce = async (
    input: Omit<NotifyInput, "recipients">,
    recipient: NotificationRecipient,
) => {
    if (!recipient.email?.to) {
        return;
    }

    try {
        const notification = await NotificationLog.create(
            {
                eventType: input.eventType,
                targetType: input.targetType,
                targetId: String(input.targetId),
                recipient: recipient.email.to,
                recipientUserId: null,
                title: recipient.email.subject,
                body: recipient.email.text,
                actionUrl: recipient.actionUrl ?? null,
                payload: recipient.payload ?? null,
                status: "pending",
                provider: "smtp",
                providerMessageId: null,
                errorMessage: null,
                sentAt: null,
                readAt: null,
            },
            { transaction: input.transaction },
        );

        runAfterCommit(input.transaction, () => dispatchEmail(notification, recipient.email!));
    } catch (error) {
        if (error instanceof UniqueConstraintError) {
            logger.info("Notification email already processed", {
                eventType: input.eventType,
                targetType: input.targetType,
                targetId: input.targetId,
                recipient: recipient.email.to,
            });
            return;
        }

        logger.error("Failed to create notification email log", error, {
            eventType: input.eventType,
            targetType: input.targetType,
            targetId: input.targetId,
            recipient: recipient.email.to,
        });
    }
};

/**
 * Giải thuật điều phối trung tâm khử trùng lặp người nhận và fan-out thông báo đa kênh:
 * - Lọc bỏ các `userId` không hợp lệ và khử trùng lặp danh sách người nhận bằng bảng băm `Map<number, NotificationRecipient>` trong O(N).
 * - Với mỗi người nhận duy nhất, thực thi độc lập luồng fan-out In-App + Realtime Socket + FCM Push (`createInAppNotificationOnce`) và luồng SMTP Email (`createEmailNotificationOnce`).
 */
export const notify = async (input: NotifyInput) => {
    const uniqueRecipients = new Map<number, NotificationRecipient>();

    for (const recipient of input.recipients) {
        if (!Number.isFinite(recipient.userId) || recipient.userId < 1) {
            continue;
        }

        uniqueRecipients.set(recipient.userId, recipient);
    }

    for (const recipient of uniqueRecipients.values()) {
        await createInAppNotificationOnce(input, recipient);
        await createEmailNotificationOnce(input, recipient);
    }
};

const getActiveUser = async (userId: number, transaction?: Transaction) => {
    if (!Number.isFinite(userId) || userId < 1) {
        return null;
    }

    return safeNotificationLookup<UserDocument>("user", { userId }, () =>
        User.findByPk(userId, {
            transaction,
        }) as Promise<UserDocument | null>,
    );
};

/**
 * Giải thuật truy vấn danh sách `userId` của toàn bộ Quản trị viên đang hoạt động (`r.code = 'admin'` và `u.status = 'active'`)
 * nhằm phục vụ fan-out các thông báo kiểm duyệt hồ sơ Host, chỗ nghỉ và hoàn tiền.
 */
const getAdminRecipientIds = async (transaction?: Transaction) => {
    let rows: Array<{ userId: number }> = [];

    try {
        rows = await sequelize.query<{ userId: number }>(
            `
            SELECT DISTINCT u.user_id AS userId
            FROM users u
            INNER JOIN user_role ur ON ur.user_id = u.user_id
            INNER JOIN roles r ON r.role_id = ur.role_id
            WHERE r.code = 'admin'
              AND u.status = 'active'
              AND u.deleted_at IS NULL
            `,
            {
                type: QueryTypes.SELECT,
                transaction,
            },
        );
    } catch (error) {
        logger.warn("Notification admin recipient lookup failed", {
            error: serializeLookupError(error),
        });
        return [];
    }

    return rows.map((row) => Number(row.userId)).filter((userId) => Number.isFinite(userId));
};

const getListingForNotification = async (listingId: number, transaction?: Transaction) => {
    if (!Number.isFinite(listingId) || listingId < 1) {
        return null;
    }

    return safeNotificationLookup<ListingDocument>("listing", { listingId }, () =>
        Listing.findOne({
            where: {
                listingId,
            },
            transaction,
        }) as Promise<ListingDocument | null>,
    );
};

/**
 * Giải thuật nạp song song (`Promise.all`) ngữ cảnh liên kết của đơn đặt phòng (booking, chỗ nghỉ, khách, chủ nhà và giao dịch thanh toán mới nhất).
 */
const getBookingContext = async (bookingId: number, transaction?: Transaction) => {
    const booking = await safeNotificationLookup<BookingDocument>("booking", { bookingId }, () =>
        Booking.findOne({
            where: {
                bookingId,
            },
            transaction,
        }) as Promise<BookingDocument | null>,
    );

    if (!booking) {
        return null;
    }

    const [listing, guest, host, payment] = await Promise.all([
        getListingForNotification(Number(booking.listingId), transaction),
        getActiveUser(Number(booking.guestUserId), transaction),
        getActiveUser(Number(booking.hostUserId), transaction),
        safeNotificationLookup<PaymentDocument>("payment", { bookingId: booking.bookingId }, () =>
            Payment.findOne({
                where: {
                    bookingId: booking.bookingId,
                },
                order: [["createdAt", "DESC"]],
                transaction,
            }) as Promise<PaymentDocument | null>,
        ),
    ]);

    return {
        booking,
        listing,
        guest,
        host,
        payment,
    };
};

const buildBookingPayload = (
    booking: BookingDocument,
    listing: ListingDocument | null,
    extra: Record<string, unknown> = {},
) => ({
    bookingId: booking.bookingId,
    listingId: booking.listingId,
    listingTitle: listing?.title ?? null,
    checkInDate: booking.checkInDate,
    checkOutDate: booking.checkOutDate,
    status: booking.status,
    ...extra,
});

const bookingSummaryLines = (
    booking: BookingDocument,
    listing: ListingDocument | null,
    payment?: PaymentDocument | null,
) => [
    `Mã booking: ${booking.bookingId}`,
    `Chỗ nghỉ: ${listing?.title ?? ""}`,
    `Địa chỉ: ${listingAddress(listing)}`,
    `Nhận phòng: ${formatDate(booking.checkInDate)}`,
    `Trả phòng: ${formatDate(booking.checkOutDate)}`,
    `Số khách: ${booking.guestCount}`,
    `Tổng tiền: ${formatMoney(payment?.amount ?? booking.totalAmount, payment?.currency ?? booking.currency)}`,
];

/**
 * Giải thuật fan-out thông báo song phương cho cả Khách đặt phòng và Chủ nhà đối với một sự kiện vòng đời booking,
 * gán đúng đường dẫn điều hướng (`actionUrl`) tương ứng với vai trò của từng bên.
 */
const notifyBookingParticipants = async (params: {
    eventType: NotificationEventType;
    bookingId: number;
    guestTitle: string;
    guestBody: string;
    hostTitle: string;
    hostBody: string;
    guestEmail?: EmailContent | null;
    transaction?: Transaction;
    payload?: Record<string, unknown>;
}) => {
    const context = await getBookingContext(params.bookingId, params.transaction);

    if (!context) {
        return;
    }

    const payload = buildBookingPayload(context.booking, context.listing, params.payload);
    await notify({
        eventType: params.eventType,
        targetType: "booking",
        targetId: context.booking.bookingId,
        transaction: params.transaction,
        recipients: [
            {
                userId: Number(context.booking.guestUserId),
                title: params.guestTitle,
                body: params.guestBody,
                actionUrl: "/account/trips",
                payload,
                email: params.guestEmail ?? null,
            },
            {
                userId: Number(context.booking.hostUserId),
                title: params.hostTitle,
                body: params.hostBody,
                actionUrl: "/chu-nha/dat-phong",
                payload,
            },
        ],
    });
};

/**
 * Giải thuật phát thông báo chào mừng người dùng đăng ký mới (`USER_REGISTERED`) qua In-App, Push và Email xác nhận tạo tài khoản.
 */
export const notifyUserRegistered = async (userId: number, transaction?: Transaction) => {
    const user = await getActiveUser(userId, transaction);

    if (!user) {
        return;
    }

    const title = "Xin chào đến với The Palm Villa";
    const body = "Chào mừng bạn đến với The Palm Villa! Tài khoản của bạn đã được tạo thành công.";
    const lines = [
        `Xin chào ${user.fullName || "bạn"},`,
        "Chào mừng bạn đến với The Palm Villa!",
        "Tài khoản của bạn đã được tạo thành công. Bạn có thể bắt đầu khám phá và đặt các biệt thự nghỉ dưỡng đẳng cấp ngay bây giờ.",
    ];

    await notify({
        eventType: "USER_REGISTERED",
        targetType: "user",
        targetId: user.userId,
        transaction,
        recipients: [
            {
                userId: user.userId,
                title,
                body,
                actionUrl: "/account/profile",
                payload: {
                    userId: user.userId,
                },
                email: user.email
                    ? {
                          to: user.email,
                          subject: `${title} - The Palm Villa`,
                          text: lines.filter(Boolean).join("\n"),
                          html: buildEmailHtml(title, lines),
                      }
                    : null,
            },
        ],
    });
};

/**
 * Giải thuật phát tán (fan-out) thông báo hồ sơ đăng ký Host mới (`HOST_APPLICATION_SUBMITTED`) tới toàn bộ tài khoản Admin đang hoạt động.
 */
export const notifyHostApplicationSubmitted = async (
    applicationId: number,
    userId: number,
    transaction?: Transaction,
    revisionMarker?: Date | string | number | null,
) => {
    const user = await getActiveUser(userId, transaction);
    const adminIds = await getAdminRecipientIds(transaction);

    if (adminIds.length === 0) {
        logger.warn("No admin recipients found for host application notification", {
            applicationId,
            userId,
        });
        return;
    }

    const userName = user?.fullName ?? `User #${userId}`;
    const userEmail = user?.email ?? "";
    const userPhone = user?.phone ?? "";

    await notify({
        eventType: "HOST_APPLICATION_SUBMITTED",
        targetType: "host_application",
        targetId: buildRepeatableTargetId(applicationId, revisionMarker),
        transaction,
        recipients: adminIds.map((adminUserId) => ({
            userId: adminUserId,
            title: "[Admin] Có hồ sơ host mới chờ duyệt",
            body: `${userName} (${userEmail || userPhone}) đã gửi hồ sơ đăng ký trở thành host.`,
            actionUrl: "/admin/ho-so-host",
            payload: {
                applicationId,
                userId,
                userName,
                userEmail,
                isAdminNotification: true,
                forAdmin: true,
                targetRole: "admin",
                scope: "admin",
            },
        })),
    });
};

/**
 * Giải thuật thông báo phê duyệt hồ sơ đối tác Chủ nhà (`HOST_APPLICATION_APPROVED`) qua In-App, Push và Email cho người nộp đơn.
 */
export const notifyHostApplicationApproved = async (
    applicationId: number,
    userId: number,
    transaction?: Transaction,
    revisionMarker?: Date | string | number | null,
) => {
    const user = await getActiveUser(userId, transaction);
    const title = "Hồ sơ đối tác đã được duyệt";
    const body = "Chúc mừng bạn đã trở thành Host! Bạn có thể bắt đầu đăng chỗ nghỉ và quản lý đặt phòng ngay bây giờ.";
    const lines = [
        `Xin chào ${user?.fullName ?? ""},`,
        "Chúc mừng bạn! Hồ sơ đăng ký trở thành Host của bạn đã được quản trị viên phê duyệt.",
        "Bạn đã chính thức có quyền Chủ nhà và có thể đăng chỗ nghỉ, tạo ưu đãi và quản lý đặt phòng.",
        `Mã hồ sơ: #${applicationId}`,
    ];

    await notify({
        eventType: "HOST_APPLICATION_APPROVED",
        targetType: "host_application",
        targetId: buildRepeatableTargetId(applicationId, revisionMarker),
        transaction,
        recipients: [
            {
                userId,
                title,
                body,
                actionUrl: "/chu-nha/cho-nghi",
                payload: {
                    applicationId,
                    status: "approved",
                },
                email: user?.email
                    ? {
                          to: user.email,
                          subject: "Hồ sơ đăng ký Host đã được duyệt - The Palm Villa",
                          text: lines.filter(Boolean).join("\n"),
                          html: buildEmailHtml(title, lines),
                      }
                    : null,
            },
        ],
    });
};

/**
 * Giải thuật thông báo từ chối hồ sơ đăng ký Chủ nhà (`HOST_APPLICATION_REJECTED`) kèm lý do chi tiết để người dùng bổ sung giấy tờ và gửi lại.
 */
export const notifyHostApplicationRejected = async (
    applicationId: number,
    userId: number,
    reason: string,
    transaction?: Transaction,
    revisionMarker?: Date | string | number | null,
) => {
    const user = await getActiveUser(userId, transaction);
    const title = "Hồ sơ đăng ký Host bị từ chối";
    const body = `Hồ sơ đăng ký Host của bạn chưa được duyệt. Lý do: ${reason}`;
    const lines = [
        `Xin chào ${user?.fullName ?? ""},`,
        "Rất tiếc, hồ sơ đăng ký trở thành Host của bạn chưa được phê duyệt.",
        `Lý do từ chối: ${reason}`,
        "Vui lòng kiểm tra lại thông tin, giấy tờ tùy thân và gửi lại hồ sơ.",
        `Mã hồ sơ: #${applicationId}`,
    ];

    await notify({
        eventType: "HOST_APPLICATION_REJECTED",
        targetType: "host_application",
        targetId: buildRepeatableTargetId(applicationId, revisionMarker),
        transaction,
        recipients: [
            {
                userId,
                title,
                body,
                actionUrl: "/tro-thanh-host/dang-ky",
                payload: {
                    applicationId,
                    status: "rejected",
                    rejectionReason: reason,
                },
                email: user?.email
                    ? {
                          to: user.email,
                          subject: "Thông báo về hồ sơ đăng ký Host - The Palm Villa",
                          text: lines.filter(Boolean).join("\n"),
                          html: buildEmailHtml(title, lines),
                      }
                    : null,
            },
        ],
    });
};

/**
 * Giải thuật thông báo gửi kiểm duyệt chỗ nghỉ (`LISTING_SUBMITTED`):
 * Gửi đồng thời xác nhận chờ duyệt cho Chủ nhà (`targetRole = "host"`) và thông báo tác vụ kiểm duyệt cho toàn bộ Admin (`forAdmin = true`).
 */
export const notifyListingSubmitted = async (listingId: number, transaction?: Transaction) => {
    const listing = await getListingForNotification(listingId, transaction);

    if (!listing) {
        return;
    }

    const adminIds = await getAdminRecipientIds(transaction);
    const payload = {
        listingId: listing.listingId,
        title: listing.title,
        status: listing.status,
        hostId: listing.hostId,
    };

    await notify({
        eventType: "LISTING_SUBMITTED",
        targetType: "listing",
        targetId: buildRepeatableTargetId(listing.listingId, listing.updatedAt),
        transaction,
        recipients: [
            {
                userId: Number(listing.hostId),
                title: "Tin đăng đã gửi kiểm duyệt",
                body: `${listing.title} đang chờ đội ngũ kiểm duyệt.`,
                actionUrl: "/chu-nha/cho-nghi",
                payload: {
                    ...payload,
                    isAdminNotification: false,
                    targetRole: "host",
                },
            },
            ...adminIds.map((userId) => ({
                userId,
                title: "[Admin] Có listing mới chờ duyệt",
                body: `${listing.title} cần được kiểm duyệt.`,
                actionUrl: "/admin/kiem-duyet",
                payload: {
                    ...payload,
                    isAdminNotification: true,
                    forAdmin: true,
                    targetRole: "admin",
                    scope: "admin",
                },
            })),
        ],
    });
};

/**
 * Giải thuật thông báo chỗ nghỉ được phê duyệt xuất bản (`LISTING_APPROVED`) qua In-App, Push và Email tới Chủ nhà sở hữu.
 */
export const notifyListingApproved = async (listingId: number, transaction?: Transaction) => {
    const listing = await getListingForNotification(listingId, transaction);

    if (!listing) {
        return;
    }

    const host = await getActiveUser(Number(listing.hostId), transaction);
    const title = "Listing đã được duyệt";
    const body = `${listing.title} đã được duyệt và hiển thị trên hệ thống.`;
    const lines = [
        `Xin chào ${host?.fullName ?? ""},`,
        body,
        `Mã listing: ${listing.listingId}`,
        `Địa chỉ: ${listingAddress(listing)}`,
    ];

    await notify({
        eventType: "LISTING_APPROVED",
        targetType: "listing",
        targetId: buildRepeatableTargetId(listing.listingId, listing.approvedAt ?? listing.updatedAt),
        transaction,
        recipients: [
            {
                userId: Number(listing.hostId),
                title,
                body,
                actionUrl: "/chu-nha/cho-nghi",
                payload: {
                    listingId: listing.listingId,
                    status: listing.status,
                },
                email: host?.email
                    ? {
                          to: host.email,
                          subject: "Listing đã được duyệt - The Palm Villa",
                          text: lines.filter(Boolean).join("\n"),
                          html: buildEmailHtml(title, lines),
                      }
                    : null,
            },
        ],
    });
};

/**
 * Giải thuật thông báo chỗ nghỉ bị từ chối kiểm duyệt (`LISTING_REJECTED`) kèm lý do từ chối tới Chủ nhà qua In-App, Push và Email.
 */
export const notifyListingRejected = async (listingId: number, transaction?: Transaction) => {
    const listing = await getListingForNotification(listingId, transaction);

    if (!listing) {
        return;
    }

    const host = await getActiveUser(Number(listing.hostId), transaction);
    const title = "Listing bị từ chối";
    const reason = listing.rejectionReason ? `Lý do: ${listing.rejectionReason}` : "Vui lòng kiểm tra lại nội dung listing.";
    const body = `${listing.title} chưa được duyệt. ${reason}`;
    const lines = [
        `Xin chào ${host?.fullName ?? ""},`,
        `${listing.title} chưa được duyệt.`,
        reason,
        `Mã listing: ${listing.listingId}`,
    ];

    await notify({
        eventType: "LISTING_REJECTED",
        targetType: "listing",
        targetId: buildRepeatableTargetId(listing.listingId, listing.updatedAt),
        transaction,
        recipients: [
            {
                userId: Number(listing.hostId),
                title,
                body,
                actionUrl: "/chu-nha/cho-nghi",
                payload: {
                    listingId: listing.listingId,
                    status: listing.status,
                    rejectionReason: listing.rejectionReason ?? null,
                },
                email: host?.email
                    ? {
                          to: host.email,
                          subject: "Listing cần chỉnh sửa - The Palm Villa",
                          text: lines.filter(Boolean).join("\n"),
                          html: buildEmailHtml(title, lines),
                      }
                    : null,
            },
        ],
    });
};

/**
 * Giải thuật thông báo khởi tạo đơn đặt phòng mới (`BOOKING_CREATED`) tới cả Khách hàng (nhắc thanh toán giữ chỗ) và Chủ nhà.
 */
export const notifyBookingCreated = async (bookingId: number, transaction?: Transaction) => {
    await notifyBookingParticipants({
        eventType: "BOOKING_CREATED",
        bookingId,
        guestTitle: "Booking đã được tạo",
        guestBody: "Vui lòng hoàn tất thanh toán để giữ chỗ.",
        hostTitle: "Có booking mới",
        hostBody: `Booking #${bookingId} đang chờ khách thanh toán.`,
        transaction,
    });
};

/**
 * Giải thuật thông báo giao dịch thanh toán đang chờ xử lý (`PAYMENT_PENDING`) dẫn hướng khách hàng tới trang hoàn tất thanh toán.
 */
export const notifyPaymentPending = async (paymentId: number, transaction?: Transaction) => {
    const payment = await safeNotificationLookup<PaymentDocument>("payment", { paymentId }, () =>
        Payment.findOne({
            where: {
                paymentId,
            },
            transaction,
        }) as Promise<PaymentDocument | null>,
    );

    if (!payment) {
        return;
    }

    await notify({
        eventType: "PAYMENT_PENDING",
        targetType: "payment",
        targetId: payment.paymentId,
        transaction,
        recipients: [
            {
                userId: Number(payment.userId),
                title: "Thanh toán đang chờ xử lý",
                body: `Thanh toán #${payment.paymentId} cho booking #${payment.bookingId} đang chờ hoàn tất.`,
                actionUrl: `/thanh-toan/${payment.bookingId}`,
                payload: {
                    paymentId: payment.paymentId,
                    bookingId: payment.bookingId,
                    amount: toNumber(payment.amount),
                    currency: payment.currency,
                    status: payment.status,
                },
            },
        ],
    });
};

/**
 * Giải thuật thông báo thanh toán đặt phòng thành công (`PAYMENT_SUCCESS`):
 * Chỉ kích hoạt khi `payment.status === "paid"`, gửi biên nhận tóm tắt booking kèm mã giao dịch cho Khách qua Email/In-App và báo đơn chờ xác nhận cho Chủ nhà.
 */
export const notifyPaymentSuccess = async (paymentId: number, transaction?: Transaction) => {
    const payment = await safeNotificationLookup<PaymentDocument>("payment", { paymentId }, () =>
        Payment.findOne({
            where: {
                paymentId,
            },
            transaction,
        }) as Promise<PaymentDocument | null>,
    );

    if (!payment || payment.status !== "paid") {
        return;
    }

    const context = await getBookingContext(payment.bookingId, transaction);

    if (!context) {
        return;
    }

    const title = "Thanh toán thành công";
    const guestBody = `Booking #${context.booking.bookingId} đã thanh toán thành công. Host sẽ xác nhận đặt phòng.`;
    const hostBody = `Booking #${context.booking.bookingId} đã thanh toán và đang chờ xác nhận.`;
    const lines = [
        `Xin chào ${context.guest?.fullName ?? ""},`,
        guestBody,
        ...bookingSummaryLines(context.booking, context.listing, payment),
        `Phương thức: ${payment.method}`,
        `Mã giao dịch: ${payment.providerTransactionNo ?? payment.providerTxnRef ?? payment.paymentId}`,
    ];

    await notify({
        eventType: "PAYMENT_SUCCESS",
        targetType: "payment",
        targetId: payment.paymentId,
        transaction,
        recipients: [
            {
                userId: Number(context.booking.guestUserId),
                title,
                body: guestBody,
                actionUrl: "/account/trips",
                payload: buildBookingPayload(context.booking, context.listing, {
                    paymentId: payment.paymentId,
                    paymentStatus: payment.status,
                }),
                email: context.guest?.email
                    ? {
                          to: context.guest.email,
                          subject: "Thanh toán thành công - The Palm Villa",
                          text: lines.filter(Boolean).join("\n"),
                          html: buildEmailHtml(title, lines),
                      }
                    : null,
            },
            {
                userId: Number(context.booking.hostUserId),
                title: "Booking đã thanh toán",
                body: hostBody,
                actionUrl: "/chu-nha/dat-phong",
                payload: buildBookingPayload(context.booking, context.listing, {
                    paymentId: payment.paymentId,
                    paymentStatus: payment.status,
                }),
            },
        ],
    });
};

/**
 * Giải thuật thông báo phiên giữ chỗ thanh toán đã hết hạn (`PAYMENT_EXPIRED`) tới cả Khách hàng (kèm Email) và Chủ nhà.
 */
export const notifyPaymentExpired = async (bookingId: number, transaction?: Transaction) => {
    const context = await getBookingContext(bookingId, transaction);

    if (!context) {
        return;
    }

    const title = "Phiên thanh toán đã hết hạn";
    const guestBody = `Booking #${context.booking.bookingId} đã hết hạn thanh toán.`;
    const lines = [
        `Xin chào ${context.guest?.fullName ?? ""},`,
        guestBody,
        `Chỗ nghỉ: ${context.listing?.title ?? ""}`,
        `Mã booking: ${context.booking.bookingId}`,
    ];

    await notifyBookingParticipants({
        eventType: "PAYMENT_EXPIRED",
        bookingId,
        guestTitle: title,
        guestBody,
        hostTitle: "Booking đã hết hạn thanh toán",
        hostBody: `Booking #${context.booking.bookingId} không được thanh toán đúng hạn.`,
        transaction,
        payload: {
            paymentStatus: context.payment?.status ?? null,
        },
        guestEmail: context.guest?.email
            ? {
                  to: context.guest.email,
                  subject: "Phiên thanh toán đã hết hạn - The Palm Villa",
                  text: lines.filter(Boolean).join("\n"),
                  html: buildEmailHtml(title, lines),
              }
            : null,
    });
};

/**
 * Giải thuật thông báo Chủ nhà đã xác nhận đơn đặt phòng (`BOOKING_CONFIRMED`) kèm chi tiết lưu trú qua Email/In-App cho Khách hàng.
 */
export const notifyBookingConfirmed = async (bookingId: number, transaction?: Transaction) => {
    const context = await getBookingContext(bookingId, transaction);

    if (!context) {
        return;
    }

    const title = "Đặt phòng đã được xác nhận";
    const guestBody = `Host đã xác nhận booking #${context.booking.bookingId}.`;
    const lines = [
        `Xin chào ${context.guest?.fullName ?? ""},`,
        guestBody,
        ...bookingSummaryLines(context.booking, context.listing, context.payment),
    ];

    await notifyBookingParticipants({
        eventType: "BOOKING_CONFIRMED",
        bookingId,
        guestTitle: title,
        guestBody,
        hostTitle: "Bạn đã xác nhận booking",
        hostBody: `Booking #${context.booking.bookingId} đã được xác nhận.`,
        transaction,
        guestEmail: context.guest?.email
            ? {
                  to: context.guest.email,
                  subject: "Đặt phòng đã được xác nhận - The Palm Villa",
                  text: lines.filter(Boolean).join("\n"),
                  html: buildEmailHtml(title, lines),
              }
            : null,
    });
};

/**
 * Giải thuật thông báo đơn đặt phòng bị hủy (`BOOKING_CANCELLED`) tới Khách hàng và Chủ nhà kèm lý do và thời điểm hủy trong payload.
 */
export const notifyBookingCancelled = async (bookingId: number, transaction?: Transaction) => {
    const context = await getBookingContext(bookingId, transaction);

    if (!context) {
        return;
    }

    await notifyBookingParticipants({
        eventType: "BOOKING_CANCELLED",
        bookingId,
        guestTitle: "Booking đã bị hủy",
        guestBody: `Booking #${context.booking.bookingId} đã bị hủy.`,
        hostTitle: "Booking đã bị hủy",
        hostBody: `Booking #${context.booking.bookingId} đã bị hủy.`,
        transaction,
        payload: {
            cancellationReason: context.booking.cancellationReason ?? null,
            cancelledAt: context.booking.cancelledAt ?? null,
        },
    });
};

/**
 * Giải thuật thông báo khởi tạo yêu cầu hoàn tiền (`REFUND_CREATED`):
 * Gửi thông báo kèm Email cho Khách hàng và fan-out tới toàn bộ Admin đang hoạt động (loại trừ chính `guestUserId` để tránh nhận thông báo kép).
 */
export const notifyRefundCreated = async (refundId: number, transaction?: Transaction) => {
    const refund = await safeNotificationLookup("refund", { refundId }, () =>
        Refund.findByPk(refundId, {
            transaction,
        }),
    );

    if (!refund) {
        return;
    }

    const context = await getBookingContext(refund.bookingId, transaction);

    if (!context) {
        return;
    }

    const adminIds = (await getAdminRecipientIds(transaction)).filter(
        (userId) => userId !== Number(context.booking.guestUserId),
    );
    const title = "Yêu cầu hoàn tiền đã được tạo";
    const body = `Hoàn tiền ${formatMoney(refund.amount, refund.currency)} cho booking #${refund.bookingId} đang chờ xử lý.`;
    const payload = {
        refundId: refund.refundId,
        paymentId: refund.paymentId,
        bookingId: refund.bookingId,
        status: refund.status,
        amount: toNumber(refund.amount),
        currency: refund.currency,
    };
    const lines = [
        `Xin chào ${context.guest?.fullName ?? ""},`,
        body,
        `Mã refund: ${refund.refundId}`,
        `Lý do: ${refund.reason ?? "Không có"}`,
    ];

    await notify({
        eventType: "REFUND_CREATED",
        targetType: "refund",
        targetId: refund.refundId,
        transaction,
        recipients: [
            {
                userId: Number(context.booking.guestUserId),
                title,
                body,
                actionUrl: "/account/trips",
                payload,
                email: context.guest?.email
                    ? {
                          to: context.guest.email,
                          subject: "Cập nhật hoàn tiền - The Palm Villa",
                          text: lines.filter(Boolean).join("\n"),
                          html: buildEmailHtml(title, lines),
                      }
                    : null,
            },
            ...adminIds.map((userId) => ({
                userId,
                title: "Có refund mới cần xử lý",
                body,
                actionUrl: "/admin/chi-tra",
                payload: {
                    ...payload,
                    forAdmin: true,
                    targetRole: "admin",
                },
            })),
        ],
    });
};

// CONFLICT-RESOLVED: Giữ trọn bộ hàm thông báo hoàn tiền (`notifyRefundSucceeded`, `notifyRefundRejected`) từ `origin/develop` và JSDoc giải thuật thông báo chi trả của nhánh refactor.
/**
 * Giải thuật thông báo hoàn tiền thành công (`REFUND_SUCCEEDED`) tới Khách đặt phòng qua In-App, Push và Email.
 * Sử dụng `eventType` riêng biệt để không đụng khóa duy nhất với thông báo `REFUND_CREATED` trước đó.
 */
export const notifyRefundSucceeded = async (refundId: number, transaction?: Transaction) => {
    const refund = await safeNotificationLookup("refund", { refundId }, () =>
        Refund.findByPk(refundId, {
            transaction,
        }),
    );

    if (!refund) {
        return;
    }

    const context = await getBookingContext(refund.bookingId, transaction);

    if (!context) {
        return;
    }

    const title = "Hoàn tiền thành công";
    const body = `Số tiền ${formatMoney(refund.amount, refund.currency)} đã được hoàn về tài khoản ngân hàng của bạn. Mã GD: ${refund.providerRef ?? ""}`;
    const payload = {
        refundId: refund.refundId,
        paymentId: refund.paymentId,
        bookingId: refund.bookingId,
        status: refund.status,
        amount: toNumber(refund.amount),
        currency: refund.currency,
        providerRef: refund.providerRef,
    };
    const lines = [
        `Xin chào ${context.guest?.fullName ?? ""},`,
        body,
        `Mã giao dịch ngân hàng: ${refund.providerRef ?? "N/A"}`,
        `Cảm ơn bạn đã đồng hành cùng The Palm Villa.`,
    ];

    await notify({
        eventType: "REFUND_SUCCEEDED",
        targetType: "refund",
        targetId: refund.refundId,
        transaction,
        recipients: [
            {
                userId: Number(context.booking.guestUserId),
                title,
                body,
                actionUrl: "/account/trips",
                payload,
                email: context.guest?.email
                    ? {
                          to: context.guest.email,
                          subject: "Hoàn tiền thành công - The Palm Villa",
                          text: lines.filter(Boolean).join("\n"),
                          html: buildEmailHtml(title, lines),
                      }
                    : null,
            },
        ],
    });
};

/**
 * Giải thuật thông báo từ chối yêu cầu hoàn tiền tới Khách đặt phòng kèm lý do từ chối chi tiết.
 */
export const notifyRefundRejected = async (refundId: number, rejectionReason: string, transaction?: Transaction) => {
    const refund = await safeNotificationLookup("refund", { refundId }, () =>
        Refund.findByPk(refundId, {
            transaction,
        }),
    );

    if (!refund) {
        return;
    }

    const context = await getBookingContext(refund.bookingId, transaction);

    if (!context) {
        return;
    }

    const title = "Yêu cầu hoàn tiền bị từ chối";
    const body = `Yêu cầu hoàn tiền cho booking #${refund.bookingId} đã bị từ chối. Lý do: ${rejectionReason}`;
    const lines = [
        `Xin chào ${context.guest?.fullName ?? ""},`,
        body,
        `Nếu bạn có bất kỳ thắc mắc nào, vui lòng liên hệ bộ phận hỗ trợ The Palm Villa.`,
    ];

    await notify({
        eventType: "REFUND_REJECTED",
        targetType: "refund",
        targetId: refund.refundId,
        transaction,
        recipients: [
            {
                userId: Number(context.booking.guestUserId),
                title,
                body,
                actionUrl: "/account/trips",
                payload: {
                    refundId: refund.refundId,
                    bookingId: refund.bookingId,
                    status: refund.status,
                    amount: toNumber(refund.amount),
                    rejectionReason,
                },
                email: context.guest?.email
                    ? {
                          to: context.guest.email,
                          subject: "Thông báo từ chối hoàn tiền - The Palm Villa",
                          text: lines.filter(Boolean).join("\n"),
                          html: buildEmailHtml(title, lines),
                      }
                    : null,
            },
        ],
    });
};

/**
 * Giải thuật thông báo khởi tạo lô thanh toán doanh thu (`PAYOUT_CREATED`) tới Chủ nhà qua In-App, Push và Email.
 */
export const notifyPayoutCreated = async (payoutId: number, transaction?: Transaction) => {
    const payout = await HostPayoutBatch.findByPk(payoutId, {
        transaction,
    });

    if (!payout) {
        return;
    }

    const host = await getActiveUser(Number(payout.hostId), transaction);
    const adminIds = await getAdminRecipientIds(transaction);
    const title = "Payout đã được tạo";
    const body = `Payout #${payout.payoutId} trị giá ${formatMoney(payout.amount, payout.currency)} đang chờ xử lý.`;
    const lines = [
        `Xin chào ${host?.fullName ?? ""},`,
        body,
        `Trạng thái: ${payout.status}`,
    ];

    await notify({
        eventType: "PAYOUT_CREATED",
        targetType: "payout",
        targetId: payout.payoutId,
        transaction,
        recipients: [
            {
                userId: Number(payout.hostId),
                title,
                body,
                actionUrl: "/chu-nha/thanh-toan",
                payload: {
                    payoutId: payout.payoutId,
                    amount: toNumber(payout.amount),
                    currency: payout.currency,
                    status: payout.status,
                },
                email: host?.email
                    ? {
                          to: host.email,
                          subject: "Cập nhật payout - The Palm Villa",
                          text: lines.filter(Boolean).join("\n"),
                          html: buildEmailHtml(title, lines),
                      }
                    : null,
            },
            ...adminIds.map((userId) => ({
                userId,
                title: "Có yêu cầu rút tiền Host cần duyệt",
                body: `Host ${host?.fullName ?? ""} yêu cầu rút ${formatMoney(payout.amount, payout.currency)}.`,
                actionUrl: "/admin/chi-tra",
                payload: {
                    payoutId: payout.payoutId,
                    amount: toNumber(payout.amount),
                    currency: payout.currency,
                    status: payout.status,
                    forAdmin: true,
                    targetRole: "admin",
                },
            })),
        ],
    });
};

export const notifyPayoutPaid = async (payoutId: number, transaction?: Transaction) => {
    const payout = await HostPayoutBatch.findByPk(payoutId, {
        transaction,
    });

    if (!payout) {
        return;
    }

    const host = await getActiveUser(Number(payout.hostId), transaction);
    const title = "Chi trả doanh thu thành công";
    const body = `Số tiền ${formatMoney(payout.amount, payout.currency)} đã được chuyển vào tài khoản ngân hàng của bạn. Mã GD: ${payout.transferReference ?? ""}`;
    const lines = [
        `Xin chào ${host?.fullName ?? ""},`,
        body,
        `Mã tham chiếu ngân hàng: ${payout.transferReference ?? "N/A"}`,
        `Thời gian chi trả: ${payout.paidAt ? new Date(payout.paidAt).toLocaleString("vi-VN") : "Hôm nay"}`,
    ];

    await notify({
        eventType: "PAYOUT_PAID",
        targetType: "payout",
        targetId: payout.payoutId,
        transaction,
        recipients: [
            {
                userId: Number(payout.hostId),
                title,
                body,
                actionUrl: "/chu-nha/thanh-toan",
                payload: {
                    payoutId: payout.payoutId,
                    amount: toNumber(payout.amount),
                    currency: payout.currency,
                    status: payout.status,
                    transferReference: payout.transferReference,
                },
                email: host?.email
                    ? {
                          to: host.email,
                          subject: "Chi trả doanh thu thành công - The Palm Villa",
                          text: lines.filter(Boolean).join("\n"),
                          html: buildEmailHtml(title, lines),
                      }
                    : null,
            },
        ],
    });
};

export const notifyPayoutRejected = async (payoutId: number, rejectionReason: string, transaction?: Transaction) => {
    const payout = await HostPayoutBatch.findByPk(payoutId, {
        transaction,
    });

    if (!payout) {
        return;
    }

    const host = await getActiveUser(Number(payout.hostId), transaction);
    const title = "Đợt chi trả Payout bị từ chối";
    const body = `Đợt chi trả #${payout.payoutId} trị giá ${formatMoney(payout.amount, payout.currency)} đã bị từ chối. Lý do: ${rejectionReason}`;
    const lines = [
        `Xin chào ${host?.fullName ?? ""},`,
        body,
        `Vui lòng kiểm tra lại thông tin tài khoản ngân hàng hoặc liên hệ bộ phận hỗ trợ.`,
    ];

    await notify({
        eventType: "PAYOUT_REJECTED",
        targetType: "payout",
        targetId: payout.payoutId,
        transaction,
        recipients: [
            {
                userId: Number(payout.hostId),
                title,
                body,
                actionUrl: "/chu-nha/thanh-toan",
                payload: {
                    payoutId: payout.payoutId,
                    amount: toNumber(payout.amount),
                    currency: payout.currency,
                    status: payout.status,
                    rejectionReason,
                },
                email: host?.email
                    ? {
                          to: host.email,
                          subject: "Thông báo từ chối chi trả - The Palm Villa",
                          text: lines.filter(Boolean).join("\n"),
                          html: buildEmailHtml(title, lines),
                      }
                    : null,
            },
        ],
    });
};

/**
 * Giải thuật thông báo có đánh giá mới từ khách lưu trú (`REVIEW_CREATED`) gửi trực tiếp tới Chủ nhà sở hữu chỗ nghỉ.
 */
export const notifyReviewCreated = async (reviewId: number, transaction?: Transaction) => {
    const review = await Review.findOne({
        where: {
            reviewId,
        },
        transaction,
    });

    if (!review) {
        return;
    }

    const listing = await getListingForNotification(Number(review.listingId), transaction);

    if (!listing) {
        return;
    }

    await notify({
        eventType: "REVIEW_CREATED",
        targetType: "review",
        targetId: review.reviewId,
        transaction,
        recipients: [
            {
                userId: Number(listing.hostId),
                title: "Có đánh giá mới",
                body: `${review.reviewerName} đã đánh giá ${review.rating}/5 cho ${listing.title}.`,
                actionUrl: "/chu-nha/danh-gia",
                payload: {
                    reviewId: review.reviewId,
                    listingId: listing.listingId,
                    rating: review.rating,
                },
            },
        ],
    });
};

/**
 * Giải thuật phát tán hàng loạt (broadcast fan-out) thông báo lịch điều chỉnh phí nền tảng (`PLATFORM_FEE_SCHEDULED`) tới toàn bộ Host đang hoạt động:
 * Truy vấn tập Host duy nhất (`r.code = 'host'`, `u.status = 'active'`), định dạng mốc hiệu lực sau 7 ngày theo múi giờ `Asia/Ho_Chi_Minh` và điều phối qua `notify`.
 */
export const notifyAllHostsPlatformFeeScheduled = async (
    settingId: number,
    oldFeePct: number,
    newFeePct: number,
    effectiveAt: Date,
    reason?: string | null,
    transaction?: Transaction,
) => {
    const hostRows = await sequelize.query<{ userId: number; email: string; name: string }>(
        `
        SELECT DISTINCT u.user_id AS userId, u.email, COALESCE(NULLIF(TRIM(u.full_name), ''), 'Chủ nhà') AS name
        FROM users u
        INNER JOIN user_role ur ON ur.user_id = u.user_id
        INNER JOIN roles r ON r.role_id = ur.role_id
        WHERE r.code = 'host'
          AND u.status = 'active'
          AND u.deleted_at IS NULL
        `,
        {
            type: QueryTypes.SELECT,
            transaction,
        },
    );

    if (!hostRows || hostRows.length === 0) {
        return;
    }

    const formattedDate = new Intl.DateTimeFormat("vi-VN", {
        timeZone: "Asia/Ho_Chi_Minh",
        year: "numeric",
        month: "2-digit",
        day: "2-digit",
        hour: "2-digit",
        minute: "2-digit",
    }).format(effectiveAt);

    const title = "Thông báo điều chỉnh mức phí nền tảng";
    const body = `Mức phí nền tảng sẽ được điều chỉnh từ ${oldFeePct}% sang ${newFeePct}%, chính thức có hiệu lực vào lúc ${formattedDate} (sau 7 ngày).${reason ? ` Lý do: ${reason}` : ""}`;

    const recipients: NotificationRecipient[] = hostRows.map((h) => ({
        userId: Number(h.userId),
        title,
        body,
        actionUrl: "/host/bao-cao",
        email: h.email
            ? {
                  to: h.email,
                  subject: `[The Palm Villa] ${title}`,
                  text: `Xin chào ${h.name || "Chủ nhà"},\n\n${body}\n\nLưu ý: Các đơn đặt phòng tạo trước thời điểm hiệu lực vẫn áp dụng mức phí cũ. Vui lòng truy cập cổng Host Portal để xem chi tiết.\n\nTrân trọng,\nBan Quản trị The Palm Villa`,
              }
            : undefined,
    }));

    await notify({
        eventType: "PLATFORM_FEE_SCHEDULED",
        targetType: "platform_fee",
        targetId: settingId,
        transaction,
        recipients,
    });
};

/**
 * Giải thuật truy vấn phân trang hộp thư thông báo In-App của người dùng:
 * Thực thi song song 3 truy vấn (`Promise.all`) để lấy trang dữ liệu hiện tại, tổng số thông báo khớp bộ lọc và tổng số thông báo chưa đọc (`readAt IS NULL`).
 */
export const listMyNotifications = async (user: AuthenticatedUser, query: ListNotificationsQuery) => {
    const page = Math.max(1, query.page ?? 1);
    const limit = Math.min(maxPageLimit, Math.max(1, query.limit ?? 10));
    const where = {
        recipientUserId: Number(user.id),
        provider: "in_app",
        ...(query.unreadOnly ? { readAt: { [Op.is]: null } } : {}),
    };

    const [items, total, unreadCount] = await Promise.all([
        NotificationLog.findAll({
            where,
            order: [["createdAt", "DESC"], ["notificationLogId", "DESC"]],
            offset: (page - 1) * limit,
            limit,
        }),
        NotificationLog.count({ where }),
        NotificationLog.count({
            where: {
                recipientUserId: Number(user.id),
                provider: "in_app",
                readAt: {
                    [Op.is]: null,
                },
            },
        }),
    ]);

    return {
        items: items.map(serializeNotification),
        unreadCount,
        pagination: {
            page,
            limit,
            total,
            totalPages: Math.max(1, Math.ceil(total / limit)),
        },
    };
};

/**
 * Giải thuật đánh dấu đã đọc một thông báo In-App đơn lẻ:
 * Kiểm tra quyền sở hữu `recipientUserId = Number(user.id)` (ném lỗi 404 nếu không thuộc người dùng) và cập nhật lũy đẳng mốc `readAt`.
 */
export const markNotificationRead = async (user: AuthenticatedUser, notificationLogId: number) => {
    const notification = await NotificationLog.findOne({
        where: {
            notificationLogId,
            recipientUserId: Number(user.id),
            provider: "in_app",
        },
    });

    if (!notification) {
        throw new ApiError(404, "Notification not found");
    }

    if (!notification.readAt) {
        notification.readAt = new Date();
        await notification.save();
    }

    return serializeNotification(notification);
};

/**
 * Giải thuật đánh dấu đã đọc hàng loạt (`bulk update`) toàn bộ thông báo In-App chưa đọc (`readAt IS NULL`) của người dùng hiện tại với cùng mốc `readAt`.
 */
export const markAllNotificationsRead = async (user: AuthenticatedUser) => {
    const readAt = new Date();
    const [updatedCount] = await NotificationLog.update(
        {
            readAt,
        },
        {
            where: {
                recipientUserId: Number(user.id),
                provider: "in_app",
                readAt: {
                    [Op.is]: null,
                },
            },
        },
    );

    return {
        updatedCount,
        readAt,
    };
};
