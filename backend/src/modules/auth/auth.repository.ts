/**
 * Tầng truy cập dữ liệu (Repository) của phân hệ xác thực (`auth`):
 * - Tái xuất các mô hình xác thực (`AuthOtpToken`, `RefreshSession`, `SocialAccount`, `User`) và cung cấp các truy vấn SQL tham số hóa
 *   ghi nhật ký kiểm toán an toàn (`audit_logs`) cũng như đếm tần suất sự kiện theo bản băm định danh (`identifierHash`).
 */

import { QueryTypes, type Transaction } from "sequelize";

import sequelize from "../../config/database";
import { logger } from "../../config/logger";
import AuthOtpToken from "../../models/auth-otp-token";
import RefreshSession from "../../models/refresh-session";
import SocialAccount from "../../models/social-account";
import User from "../../models/user";

export { AuthOtpToken, RefreshSession, SocialAccount, User };

type AuditLogInput = {
    actorId?: string | number | null;
    action: string;
    targetType: string;
    targetId?: string | number | null;
    metadata?: Record<string, unknown>;
    ipAddress?: string | null;
    userAgent?: string | null;
    transaction?: Transaction;
};

/**
 * Thực thi câu lệnh SQL tham số hóa chèn bản ghi kiểm toán vào bảng `audit_logs` một cách an toàn lỗi (fail-safe), hỗ trợ chạy trong giao dịch DB.
 */
export const createAuditLog = async (input: AuditLogInput) => {
    try {
        await sequelize.query(
            `
            INSERT INTO audit_logs (
                actor_id,
                action,
                target_type,
                target_id,
                metadata_json,
                ip_address,
                user_agent,
                created_at
            )
            VALUES (
                :actorId,
                :action,
                :targetType,
                :targetId,
                :metadataJson,
                :ipAddress,
                :userAgent,
                NOW()
            )
            `,
            {
                replacements: {
                    actorId: input.actorId == null ? null : Number(input.actorId),
                    action: input.action,
                    targetType: input.targetType,
                    targetId: input.targetId == null ? null : Number(input.targetId),
                    metadataJson: input.metadata ? JSON.stringify(input.metadata) : null,
                    ipAddress: input.ipAddress ?? null,
                    userAgent: input.userAgent ?? null,
                },
                transaction: input.transaction,
            },
        );
    } catch (error) {
        logger.warn("Unable to write audit log", {
            action: input.action,
            targetType: input.targetType,
            error: error instanceof Error ? error.message : error,
        });
    }
};

/**
 * Đếm số lượng sự kiện kiểm toán khớp `action` và khóa băm ẩn danh `$.identifierHash` trong `metadata_json` kể từ mốc thời gian `since` phục vụ chống Brute-Force/Spam.
 */
export const countRecentAuditLogsByIdentifierHash = async (
    action: string,
    identifierHash: string,
    since: Date,
) => {
    try {
        const rows = await sequelize.query<{ count: number }>(
            `
            SELECT COUNT(*) AS count
            FROM audit_logs
            WHERE action = :action
              AND created_at >= :since
              AND JSON_UNQUOTE(JSON_EXTRACT(metadata_json, '$.identifierHash')) = :identifierHash
            `,
            {
                replacements: {
                    action,
                    identifierHash,
                    since,
                },
                type: QueryTypes.SELECT,
            },
        );

        return Number(rows[0]?.count ?? 0);
    } catch (error) {
        logger.warn("Failed to count recent audit logs by identifierHash", {
            action,
            error: error instanceof Error ? error.message : String(error),
        });
        return 0;
    }
};

/**
 * Giải thuật lấy mốc thời gian gửi sự kiện kiểm toán gần nhất theo `identifierHash` và `purpose` tùy chọn,
 * đảm bảo cooldown OTP đồng nhất chống dò tìm tài khoản (kể cả khi tài khoản không tồn tại hoặc đang bị khóa).
 */
export const getLatestAuditLogTimestampByIdentifierHash = async (
    action: string,
    identifierHash: string,
    purpose?: string,
): Promise<Date | null> => {
    try {
        const rows = await sequelize.query<{ latestAt: Date | string | null }>(
            `
            SELECT MAX(created_at) AS latestAt
            FROM audit_logs
            WHERE action = :action
              AND JSON_UNQUOTE(JSON_EXTRACT(metadata_json, '$.identifierHash')) = :identifierHash
              ${purpose ? "AND JSON_UNQUOTE(JSON_EXTRACT(metadata_json, '$.purpose')) = :purpose" : ""}
            `,
            {
                replacements: {
                    action,
                    identifierHash,
                    ...(purpose ? { purpose } : {}),
                },
                type: QueryTypes.SELECT,
            },
        );

        const raw = rows[0]?.latestAt;
        if (!raw) {
            return null;
        }
        const parsed = new Date(raw);
        return Number.isNaN(parsed.getTime()) ? null : parsed;
    } catch {
        return null;
    }
};

/**
 * Giải thuật đếm số lần đăng nhập thất bại hợp nhất theo định danh lẫn `target_id = userId`
 * tính từ mốc `max(since, lần đăng nhập thành công / đặt lại mật khẩu gần nhất)`:
 * - Chống lách khóa Brute-Force bằng cách đổi luân phiên email/SĐT/username trên cùng một tài khoản.
 * - Giải tỏa ngay khóa tạm thời sau khi người dùng đặt lại mật khẩu hoặc đăng nhập thành công.
 */
export const countRecentFailedLoginAuditLogs = async (input: {
    identifierHash: string;
    userId?: number | null;
    since: Date;
}) => {
    try {
        let effectiveSince = input.since;
        if (input.userId && Number.isInteger(input.userId) && input.userId > 0) {
            const resetRows = await sequelize.query<{ latestResetAt: Date | string | null }>(
                `
                SELECT MAX(created_at) AS latestResetAt
                FROM audit_logs
                WHERE target_id = :userId
                  AND action IN ('auth.login.succeeded', 'auth.password.reset')
                  AND created_at >= :since
                `,
                {
                    replacements: {
                        userId: input.userId,
                        since: input.since,
                    },
                    type: QueryTypes.SELECT,
                },
            );
            const rawReset = resetRows[0]?.latestResetAt;
            if (rawReset) {
                const parsedReset = new Date(rawReset);
                if (!Number.isNaN(parsedReset.getTime()) && parsedReset.getTime() > effectiveSince.getTime()) {
                    effectiveSince = parsedReset;
                }
            }
        }

        const rows = await sequelize.query<{ count: number }>(
            `
            SELECT COUNT(*) AS count
            FROM audit_logs
            WHERE action = 'auth.login.failed'
              AND created_at > :effectiveSince
              AND (
                  JSON_UNQUOTE(JSON_EXTRACT(metadata_json, '$.identifierHash')) = :identifierHash
                  ${input.userId ? "OR target_id = :userId" : ""}
              )
            `,
            {
                replacements: {
                    identifierHash: input.identifierHash,
                    effectiveSince,
                    ...(input.userId ? { userId: input.userId } : {}),
                },
                type: QueryTypes.SELECT,
            },
        );

        return Number(rows[0]?.count ?? 0);
    } catch (error) {
        logger.warn("Failed to count recent failed login audit logs", {
            error: error instanceof Error ? error.message : String(error),
        });
        return 0;
    }
};

let cachedHasTokenVersionColumn: boolean | null = null;

/**
 * Kiểm tra có bộ nhớ đệm xem bảng `users` đã được di trú cột `token_version` hay chưa
 * để hỗ trợ vô hiệu hóa tức thì Access Token mà không gây lỗi SQL trên CSDL chưa chạy migration.
 */
const hasUserTokenVersionColumn = async (): Promise<boolean> => {
    if (cachedHasTokenVersionColumn !== null) {
        return cachedHasTokenVersionColumn;
    }
    try {
        const rows = await sequelize.query<{ cnt: number }>(
            `
            SELECT COUNT(*) AS cnt
            FROM information_schema.columns
            WHERE table_schema = DATABASE()
              AND table_name = 'users'
              AND column_name = 'token_version'
            `,
            { type: QueryTypes.SELECT },
        );
        cachedHasTokenVersionColumn = Number(rows[0]?.cnt ?? 0) > 0;
    } catch {
        cachedHasTokenVersionColumn = false;
    }
    return cachedHasTokenVersionColumn;
};

/**
 * Đọc `token_version` hiện hành của tài khoản người dùng phục vụ đối chiếu JWT `tv` claim.
 */
export const getUserTokenVersion = async (
    userId: string | number,
    transaction?: Transaction,
): Promise<number> => {
    const numericId = Number(userId);
    if (!Number.isInteger(numericId) || numericId <= 0) {
        return 0;
    }
    if (!(await hasUserTokenVersionColumn())) {
        return 0;
    }
    try {
        const rows = await sequelize.query<{ tokenVersion: number }>(
            `
            SELECT COALESCE(token_version, 0) AS tokenVersion
            FROM users
            WHERE user_id = :userId
            LIMIT 1
            `,
            {
                replacements: { userId: numericId },
                type: QueryTypes.SELECT,
                transaction,
            },
        );
        return Number(rows[0]?.tokenVersion ?? 0);
    } catch {
        return 0;
    }
};

/**
 * Tăng đơn điệu `token_version` của người dùng để vô hiệu hóa tức thì mọi Access Token đã phát hành trước đó.
 */
export const incrementUserTokenVersion = async (
    userId: string | number,
    transaction?: Transaction,
): Promise<void> => {
    const numericId = Number(userId);
    if (!Number.isInteger(numericId) || numericId <= 0) {
        return;
    }
    if (!(await hasUserTokenVersionColumn())) {
        return;
    }
    try {
        await sequelize.query(
            `
            UPDATE users
            SET token_version = COALESCE(token_version, 0) + 1
            WHERE user_id = :userId
            `,
            {
                replacements: { userId: numericId },
                transaction,
            },
        );
    } catch (error) {
        logger.warn("Unable to increment user token_version", {
            userId: numericId,
            error: error instanceof Error ? error.message : String(error),
        });
    }
};
