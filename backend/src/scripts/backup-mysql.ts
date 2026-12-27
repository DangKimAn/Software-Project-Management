import { spawn } from "node:child_process";
import { createWriteStream, promises as fs } from "node:fs";
import path from "node:path";
import { pipeline } from "node:stream/promises";
import { createGzip } from "node:zlib";

import { getEnv } from "../config/env";
import { logger } from "../config/logger";

/**
 * Giải thuật dọn dẹp bản sao lưu cơ sở dữ liệu cũ quá hạn lưu trữ (retention policy):
 * Quét thư mục backup, lọc các tệp `.sql.gz` có mtime cũ hơn ngưỡng `retentionDays` và xóa bất đồng bộ.
 */
const cleanupOldBackups = async (backupDir: string, retentionDays: number) => {
    const files = await fs.readdir(backupDir);
    const threshold = Date.now() - retentionDays * 24 * 60 * 60 * 1000;

    await Promise.all(
        files
            .filter((file) => file.endsWith(".sql.gz"))
            .map(async (file) => {
                const filePath = path.join(backupDir, file);
                const stat = await fs.stat(filePath);

                if (stat.mtime.getTime() < threshold) {
                    await fs.unlink(filePath);
                    logger.info("Old database backup deleted", { file });
                }
            }),
    );
};

/**
 * Giải thuật sao lưu MySQL an toàn không khóa bảng (`--single-transaction`):
 * Khởi tạo thư mục quyền 0700, stream dữ liệu từ tiến trình `mysqldump` qua bộ nén Gzip vào tệp quyền 0600,
 * sau đó kích hoạt chính sách thu hồi bản sao lưu cũ.
 */
const runBackup = async () => {
    const env = getEnv();
    const backupDir = path.resolve(process.cwd(), env.backupDir);
    const timestamp = new Date().toISOString().replace(/[:.]/g, "-");
    const outputFile = path.join(backupDir, `${env.dbName}-${timestamp}.sql.gz`);

    await fs.mkdir(backupDir, { recursive: true, mode: 0o700 });

    const args = [
        `--host=${env.dbHost}`,
        `--port=${env.dbPort}`,
        `--user=${env.dbUser}`,
        "--single-transaction",
        "--quick",
        "--routines",
        "--events",
        "--triggers",
        env.dbName,
    ];

    // Giải thuật đường ống sao lưu nguyên tử (`stream/promises.pipeline` + kiểm tra mã thoát tiến trình):
    // Đồng thời chờ luồng ghi nén hoàn tất và `mysqldump` trả mã 0; nếu một trong hai thất bại, xóa ngay tệp dở dang
    // và không bao giờ chạy `cleanupOldBackups()` để tránh mất các bản sao lưu hợp lệ trước đó.
    try {
        const dump = spawn("mysqldump", args, {
            stdio: ["ignore", "pipe", "pipe"],
            env: {
                ...process.env,
                MYSQL_PWD: env.dbPassword,
            },
        });

        const gzip = createGzip();
        const output = createWriteStream(outputFile, { mode: 0o600 });

        let stderr = "";
        dump.stderr.on("data", (chunk) => {
            stderr += String(chunk);
        });

        const dumpExitPromise = new Promise<void>((resolve, reject) => {
            dump.once("error", reject);
            dump.once("close", (code) => {
                if (code !== 0) {
                    reject(new Error(`mysqldump failed with code ${code}: ${stderr.trim()}`));
                    return;
                }
                resolve();
            });
        });

        await Promise.all([pipeline(dump.stdout, gzip, output), dumpExitPromise]);
    } catch (error) {
        await fs.unlink(outputFile).catch(() => undefined);
        throw error;
    }

    await cleanupOldBackups(backupDir, env.backupRetentionDays);

    logger.info("Database backup completed", {
        outputFile,
    });
};

runBackup().catch((error) => {
    logger.error("Database backup failed", error);
    process.exit(1);
});
