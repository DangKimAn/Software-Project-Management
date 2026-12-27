require("dotenv/config");
const fs = require("node:fs");
const path = require("node:path");
const mysql = require("mysql2/promise");

const dbUser = process.env.MYSQLUSER || process.env.MYSQL_USER || "booking_app";

if (
    dbUser.toLowerCase() === "root" &&
    process.env.ALLOW_DATABASE_ROOT_USER !== "true"
) {
    throw new Error("Refusing to run migration with MySQL root user.");
}

const ssl =
    process.env.MYSQL_SSL === "true"
        ? {
              rejectUnauthorized: true,
              ...(process.env.MYSQL_SSL_CA &&
              fs.existsSync(path.resolve(process.cwd(), process.env.MYSQL_SSL_CA))
                  ? {
                        ca: fs.readFileSync(
                            path.resolve(process.cwd(), process.env.MYSQL_SSL_CA),
                            "utf8",
                        ),
                    }
                  : {}),
          }
        : undefined;

const config = {
    host: process.env.MYSQLHOST || process.env.MYSQL_HOST || "localhost",
    port: Number(process.env.MYSQLPORT || process.env.MYSQL_PORT || 3306),
    user: dbUser,
    password: process.env.MYSQLPASSWORD || process.env.MYSQL_PASSWORD || "",
    database: process.env.MYSQLDATABASE || process.env.MYSQL_DATABASE || "booking_room",
    ssl,
    multipleStatements: false,
};

async function tableExists(connection, tableName) {
    const [rows] = await connection.query(
        `
        SELECT COUNT(*) AS count
        FROM INFORMATION_SCHEMA.TABLES
        WHERE TABLE_SCHEMA = DATABASE()
          AND TABLE_NAME = ?
        `,
        [tableName],
    );
    return Number(rows[0].count) > 0;
}

async function columnMeta(connection, tableName, columnName) {
    const [rows] = await connection.query(
        `
        SELECT
            COLUMN_TYPE AS columnType,
            IS_NULLABLE AS isNullable,
            COLUMN_DEFAULT AS columnDefault
        FROM INFORMATION_SCHEMA.COLUMNS
        WHERE TABLE_SCHEMA = DATABASE()
          AND TABLE_NAME = ?
          AND COLUMN_NAME = ?
        LIMIT 1
        `,
        [tableName, columnName],
    );
    return rows[0] || null;
}

async function indexExists(connection, tableName, indexName) {
    const [rows] = await connection.query(
        `
        SELECT COUNT(*) AS count
        FROM INFORMATION_SCHEMA.STATISTICS
        WHERE TABLE_SCHEMA = DATABASE()
          AND TABLE_NAME = ?
          AND INDEX_NAME = ?
        `,
        [tableName, indexName],
    );
    return Number(rows[0].count) > 0;
}

/**
 * Giải thuật mở rộng cột ENUM an toàn và lũy đẳng:
 * Hợp nhất các giá trị ENUM hiện có trên CSDL với danh sách giá trị bắt buộc mới để không bao giờ cắt cụt dữ liệu lịch sử.
 */
async function ensureEnumContains(connection, tableName, columnName, requiredValues, nullSql, defaultSql = "") {
    const meta = await columnMeta(connection, tableName, columnName);
    if (!meta || !meta.columnType) {
        return;
    }

    const columnType = String(meta.columnType);
    if (requiredValues.every((value) => columnType.includes(`'${value}'`))) {
        return;
    }

    const existingValues = [];
    const enumMatch = columnType.match(/^enum\((.*)\)$/i);
    if (enumMatch) {
        const tokenRegex = /'((?:[^']|'')*)'/g;
        let match;
        while ((match = tokenRegex.exec(enumMatch[1])) !== null) {
            existingValues.push(match[1].replace(/''/g, "'"));
        }
    }

    const mergedValues = Array.from(new Set([...existingValues, ...requiredValues]));
    const enumSql = mergedValues.map((value) => `'${value.replace(/'/g, "''")}'`).join(",");
    await connection.query(
        `ALTER TABLE \`${tableName}\` MODIFY COLUMN \`${columnName}\` ENUM(${enumSql}) ${nullSql} ${defaultSql}`.trim(),
    );
}

/**
 * 1. Đồng bộ bảng cấu hình phí nền tảng `platform_fee_settings` và bản ghi mặc định 10% hoạt động.
 */
async function ensurePlatformFeeSettingsTable(connection) {
    if (!(await tableExists(connection, "platform_fee_settings"))) {
        await connection.query(`
            CREATE TABLE platform_fee_settings (
                id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
                fee_pct DECIMAL(5,2) NOT NULL,
                status ENUM('active','scheduled','superseded','cancelled') NOT NULL DEFAULT 'scheduled',
                effective_at DATETIME NOT NULL,
                created_by_admin_id BIGINT UNSIGNED NOT NULL,
                cancelled_by_admin_id BIGINT UNSIGNED NULL,
                reason VARCHAR(500) NULL,
                notification_sent_at DATETIME NULL,
                created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
                updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
                PRIMARY KEY (id),
                INDEX idx_fee_status_effective (status, effective_at)
            ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
        `);
    }

    const [rows] = await connection.query("SELECT COUNT(*) AS count FROM platform_fee_settings");
    if (Number(rows[0].count) === 0) {
        await connection.query(`
            INSERT INTO platform_fee_settings (
                fee_pct, status, effective_at, created_by_admin_id, reason, notification_sent_at
            ) VALUES (
                10.00, 'active', NOW(), 1, 'Initial default platform fee 10%', NOW()
            )
        `);
    }
}

/**
 * 2. Đồng bộ `blogs.tags_json`, `reports.target_type` (thêm 'message'), `users.token_version` và ENUM KYC `supplement_required`.
 */
async function ensureCoreSchemaParity(connection) {
    if (await tableExists(connection, "blogs")) {
        if (!(await columnMeta(connection, "blogs", "tags_json"))) {
            await connection.query(`
                ALTER TABLE blogs
                ADD COLUMN tags_json JSON NULL AFTER content_json
            `);
        }
    }

    if (await tableExists(connection, "reports")) {
        await ensureEnumContains(
            connection,
            "reports",
            "target_type",
            ["listing", "user", "review", "booking", "message"],
            "NOT NULL",
        );
    }

    if (await tableExists(connection, "users")) {
        if (!(await columnMeta(connection, "users", "token_version"))) {
            await connection.query(`
                ALTER TABLE users
                ADD COLUMN token_version INT UNSIGNED NOT NULL DEFAULT 0 AFTER status
            `);
        }

        await ensureEnumContains(
            connection,
            "users",
            "host_application_status",
            ["pending", "approved", "rejected", "supplement_required"],
            "NULL",
        );
    }

    if (await tableExists(connection, "host_applications")) {
        await ensureEnumContains(
            connection,
            "host_applications",
            "status",
            ["pending", "approved", "rejected", "supplement_required"],
            "NOT NULL",
            "DEFAULT 'pending'",
        );
    }
}

/**
 * 3. Gỡ mặc định cứng `10.00` trên `listings.service_fee_pct` để chỗ nghỉ mặc định kế thừa phí nền tảng toàn cục,
 *    đồng thời mở rộng `host_payout_batch.amount` lên `DECIMAL(15,2)` tránh tràn số tiền VND.
 */
async function ensureFinancialColumnParity(connection) {
    if (await tableExists(connection, "listings")) {
        const feeMeta = await columnMeta(connection, "listings", "service_fee_pct");
        if (feeMeta) {
            const hadLegacyTenDefault =
                feeMeta.columnDefault !== null && Number(feeMeta.columnDefault) === 10;
            if (feeMeta.isNullable !== "YES" || feeMeta.columnDefault !== null) {
                await connection.query(`
                    ALTER TABLE listings
                    MODIFY COLUMN service_fee_pct DECIMAL(5,2) NULL DEFAULT NULL
                `);
            }
            if (hadLegacyTenDefault) {
                await connection.query(`
                    UPDATE listings
                    SET service_fee_pct = NULL
                    WHERE service_fee_pct = 10.00
                `);
            }
        }
    }

    if (await tableExists(connection, "host_payout_batch")) {
        const amountMeta = await columnMeta(connection, "host_payout_batch", "amount");
        if (amountMeta && !String(amountMeta.columnType || "").toLowerCase().includes("decimal(15,2)")) {
            await connection.query(`
                ALTER TABLE host_payout_batch
                MODIFY COLUMN amount DECIMAL(15,2) NOT NULL
            `);
        }
    }
}

/**
 * 4. Giải thuật nâng cấp khóa chi trả chủ động (`active_lock_key`) cho bảng `host_payout_booking_item`:
 * - Bổ sung `released_at DATETIME NULL` và cột sinh `active_lock_key` (1 khi chưa giải phóng, NULL khi đã giải phóng).
 * - Đánh dấu `released_at` cho mọi dòng thuộc lô đã `rejected`/`cancelled`/`failed`.
 * - Gỡ chỉ mục UNIQUE vô điều kiện cũ trên `(booking_detail_id)` và tạo chỉ mục duy nhất chủ động `(booking_detail_id, active_lock_key)`
 *   để Host có thể tái tạo yêu cầu rút tiền sau khi lô bị từ chối mà vẫn bảo toàn lịch sử kiểm toán.
 */
async function ensurePayoutBookingItemActiveLocks(connection) {
    if (!(await tableExists(connection, "host_payout_booking_item"))) {
        return;
    }

    if (!(await columnMeta(connection, "host_payout_booking_item", "released_at"))) {
        await connection.query(`
            ALTER TABLE host_payout_booking_item
            ADD COLUMN released_at DATETIME NULL AFTER created_at
        `);
    }

    if (!(await columnMeta(connection, "host_payout_booking_item", "active_lock_key"))) {
        await connection.query(`
            ALTER TABLE host_payout_booking_item
            ADD COLUMN active_lock_key TINYINT
            GENERATED ALWAYS AS (CASE WHEN released_at IS NULL THEN 1 ELSE NULL END) VIRTUAL
            AFTER released_at
        `);
    }

    if (await tableExists(connection, "host_payout_batch")) {
        await connection.query(`
            UPDATE host_payout_booking_item item
            INNER JOIN host_payout_batch batch ON batch.payout_id = item.payout_id
            SET item.released_at = COALESCE(batch.updated_at, NOW())
            WHERE item.released_at IS NULL
              AND batch.status IN ('rejected', 'cancelled', 'failed')
        `);
    }

    const [uniqueIndexes] = await connection.query(`
        SELECT
            INDEX_NAME AS indexName,
            GROUP_CONCAT(COLUMN_NAME ORDER BY SEQ_IN_INDEX SEPARATOR ',') AS columns
        FROM INFORMATION_SCHEMA.STATISTICS
        WHERE TABLE_SCHEMA = DATABASE()
          AND TABLE_NAME = 'host_payout_booking_item'
          AND NON_UNIQUE = 0
          AND INDEX_NAME <> 'PRIMARY'
        GROUP BY INDEX_NAME
    `);

    for (const idx of uniqueIndexes) {
        if (String(idx.columns).toLowerCase() === "booking_detail_id") {
            await connection.query(
                `ALTER TABLE host_payout_booking_item DROP INDEX \`${idx.indexName}\``,
            );
        }
    }

    const [duplicates] = await connection.query(`
        SELECT booking_detail_id, COUNT(*) AS count
        FROM host_payout_booking_item
        WHERE released_at IS NULL
        GROUP BY booking_detail_id
        HAVING COUNT(*) > 1
        LIMIT 1
    `);

    if (duplicates.length > 0) {
        throw new Error(
            `Cannot create uq_host_payout_booking_item_active_lock: duplicate active payout lock for booking_detail_id=${duplicates[0].booking_detail_id}.`,
        );
    }

    if (
        !(await indexExists(
            connection,
            "host_payout_booking_item",
            "uq_host_payout_booking_item_active_lock",
        ))
    ) {
        await connection.query(`
            CREATE UNIQUE INDEX uq_host_payout_booking_item_active_lock
            ON host_payout_booking_item (booking_detail_id, active_lock_key)
        `);
    }
}

async function main() {
    const connection = await mysql.createConnection(config);

    try {
        await ensurePlatformFeeSettingsTable(connection);
        await ensureCoreSchemaParity(connection);
        await ensureFinancialColumnParity(connection);
        await ensurePayoutBookingItemActiveLocks(connection);
        console.log("20261225_production_schema_parity_and_payout_locks migrated successfully");
    } finally {
        await connection.end();
    }
}

if (require.main === module) {
    main().catch((error) => {
        console.error("Migration failed:", error);
        process.exit(1);
    });
}
