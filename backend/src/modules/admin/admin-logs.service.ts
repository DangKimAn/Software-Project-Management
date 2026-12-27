/**
 * Dịch vụ truy vấn nhật ký hệ thống tập trung cho Quản trị viên:
 * - Tổng hợp dữ liệu từ `audit_logs`, `security_logs` và `notification_logs`
 * - Hỗ trợ lọc theo loại (`all`, `audit`, `security`, `notification`), tìm kiếm từ khóa và phân trang.
 */

import { QueryTypes } from "sequelize";

import sequelize from "../../config/database";

export type AdminLogTypeFilter = "all" | "audit" | "security" | "notification";

export interface AdminLogQuery {
    type?: string;
    search?: string;
    page?: number;
    limit?: number;
    sort?: "asc" | "desc";
}

export interface AdminLogItem {
    id: string;
    logType: "audit" | "security" | "notification";
    actorName: string;
    action: string;
    targetSummary: string;
    ipAddress: string | null;
    severity: string | null;
    status: string | null;
    metadata: Record<string, unknown> | null;
    createdAt: string;
}

interface RawLogRow {
    id: string;
    logType: "audit" | "security" | "notification";
    actorName: string | null;
    action: string;
    targetSummary: string | null;
    ipAddress: string | null;
    severity: string | null;
    status: string | null;
    metadata: unknown;
    createdAt: Date | string;
}

interface CountRow {
    total: number | string;
}

const parseMetadata = (raw: unknown): Record<string, unknown> | null => {
    if (!raw) return null;
    if (typeof raw === "object" && !Array.isArray(raw)) {
        return raw as Record<string, unknown>;
    }
    if (typeof raw === "string") {
        try {
            const parsed = JSON.parse(raw);
            if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) {
                return parsed as Record<string, unknown>;
            }
        } catch {
            return { raw };
        }
    }
    return null;
};

const normalizeType = (raw?: string): AdminLogTypeFilter => {
    const val = (raw ?? "all").trim().toLowerCase();
    if (val === "audit" || val === "security" || val === "notification") {
        return val;
    }
    return "all";
};

const AUDIT_SELECT = `
    SELECT
        CONCAT('audit-', a.id) AS id,
        'audit' AS logType,
        COALESCE(NULLIF(TRIM(u.full_name), ''), u.email, IF(a.actor_id IS NOT NULL, CONCAT('User #', a.actor_id), 'Hệ thống')) AS actorName,
        a.action AS action,
        CONCAT(a.target_type, IF(a.target_id IS NOT NULL, CONCAT(' #', a.target_id), '')) AS targetSummary,
        a.ip_address AS ipAddress,
        NULL AS severity,
        NULL AS status,
        a.metadata_json AS metadata,
        a.created_at AS createdAt
    FROM audit_logs a
    LEFT JOIN users u ON u.user_id = a.actor_id
`;

const SECURITY_SELECT = `
    SELECT
        CONCAT('security-', s.security_log_id) AS id,
        'security' AS logType,
        COALESCE(NULLIF(TRIM(u.full_name), ''), u.email, IF(s.user_id IS NOT NULL, CONCAT('User #', s.user_id), 'Khách vãng lai')) AS actorName,
        s.event_type AS action,
        CONCAT('Bảo mật · ', UPPER(s.severity)) AS targetSummary,
        s.ip_address AS ipAddress,
        s.severity AS severity,
        NULL AS status,
        s.metadata_json AS metadata,
        s.created_at AS createdAt
    FROM security_logs s
    LEFT JOIN users u ON u.user_id = s.user_id
`;

const NOTIFICATION_SELECT = `
    SELECT
        CONCAT('notif-', n.notification_log_id) AS id,
        'notification' AS logType,
        COALESCE(NULLIF(TRIM(u.full_name), ''), NULLIF(TRIM(n.recipient), ''), CONCAT('Hệ thống ', COALESCE(n.provider, 'FCM'))) AS actorName,
        COALESCE(NULLIF(TRIM(n.title), ''), n.event_type) AS action,
        CONCAT(n.target_type, IF(n.target_id IS NOT NULL AND n.target_id <> '', CONCAT(' #', n.target_id), ''), ' · ', UPPER(n.status)) AS targetSummary,
        NULL AS ipAddress,
        NULL AS severity,
        n.status AS status,
        n.payload_json AS metadata,
        n.created_at AS createdAt
    FROM notification_logs n
    LEFT JOIN users u ON u.user_id = n.recipient_user_id
`;

const buildUnionSql = (typeFilter: AdminLogTypeFilter): string => {
    if (typeFilter === "audit") return AUDIT_SELECT;
    if (typeFilter === "security") return SECURITY_SELECT;
    if (typeFilter === "notification") return NOTIFICATION_SELECT;
    return `${AUDIT_SELECT} UNION ALL ${SECURITY_SELECT} UNION ALL ${NOTIFICATION_SELECT}`;
};

export const listAdminSystemLogs = async (query: AdminLogQuery) => {
    const typeFilter = normalizeType(query.type);
    const page = Math.max(1, Number(query.page ?? 1) || 1);
    const limit = Math.min(100, Math.max(1, Number(query.limit ?? 20) || 20));
    const offset = (page - 1) * limit;
    const sortDir = query.sort === "asc" ? "ASC" : "DESC";
    const search = (query.search ?? "").trim();
    const hasSearch = search.length > 0;
    const searchPattern = `%${search}%`;

    const whereClause = hasSearch
        ? `WHERE (
            logs.actorName LIKE :searchPattern
            OR logs.action LIKE :searchPattern
            OR logs.targetSummary LIKE :searchPattern
            OR COALESCE(logs.ipAddress, '') LIKE :searchPattern
        )`
        : "";

    const unionSql = buildUnionSql(typeFilter);
    const replacements: Record<string, unknown> = {
        limit,
        offset,
        ...(hasSearch ? { searchPattern } : {}),
    };

    const [rows, countRows, auditCountRows, securityCountRows, notifCountRows] = await Promise.all([
        sequelize.query<RawLogRow>(
            `SELECT * FROM (${unionSql}) AS logs ${whereClause} ORDER BY logs.createdAt ${sortDir} LIMIT :limit OFFSET :offset`,
            { replacements, type: QueryTypes.SELECT },
        ),
        sequelize.query<CountRow>(
            `SELECT COUNT(*) AS total FROM (${unionSql}) AS logs ${whereClause}`,
            { replacements, type: QueryTypes.SELECT },
        ),
        sequelize.query<CountRow>(`SELECT COUNT(*) AS total FROM audit_logs`, { type: QueryTypes.SELECT }),
        sequelize.query<CountRow>(`SELECT COUNT(*) AS total FROM security_logs`, { type: QueryTypes.SELECT }),
        sequelize.query<CountRow>(`SELECT COUNT(*) AS total FROM notification_logs`, { type: QueryTypes.SELECT }),
    ]);

    const total = Number(countRows[0]?.total ?? 0);
    const auditCount = Number(auditCountRows[0]?.total ?? 0);
    const securityCount = Number(securityCountRows[0]?.total ?? 0);
    const notificationCount = Number(notifCountRows[0]?.total ?? 0);

    const items: AdminLogItem[] = rows.map((row) => ({
        id: String(row.id),
        logType: row.logType,
        actorName: row.actorName?.trim() || "Hệ thống",
        action: row.action,
        targetSummary: row.targetSummary?.trim() || "—",
        ipAddress: row.ipAddress ?? null,
        severity: row.severity ?? null,
        status: row.status ?? null,
        metadata: parseMetadata(row.metadata),
        createdAt:
            row.createdAt instanceof Date
                ? row.createdAt.toISOString()
                : new Date(row.createdAt).toISOString(),
    }));

    return {
        items,
        pagination: {
            page,
            limit,
            total,
            totalPages: Math.max(1, Math.ceil(total / limit)),
        },
        counts: {
            all: auditCount + securityCount + notificationCount,
            audit: auditCount,
            security: securityCount,
            notification: notificationCount,
        },
    };
};
