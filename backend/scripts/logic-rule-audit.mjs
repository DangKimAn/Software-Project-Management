#!/usr/bin/env node
/**
 * Cổng kiểm toán tĩnh quy tắc logic Backend (Static Logic Rule Audit Gate - CI):
 * Tự động phát hiện và chặn sớm các lỗi kiến trúc tái diễn trước khi ghép nhánh:
 * 1. Truy cập sai thuộc tính `req.user?.userId` / `req.user.userId` (phải dùng `req.user.id`).
 * 2. Lạm dụng `Object.prototype.hasOwnProperty.call(<Model>, ...)` trên lớp Sequelize Model (ngoại trừ hook kiểm thử `CounterModel`).
 * 3. Gán mặc định cứng `serviceFeePct` trên `listings` (phải là `defaultValue: null` để kế thừa `platform_fee_settings`).
 * 4. Dùng trùng `eventType` cho hai sự kiện thông báo vòng đời khác nhau trong `notification.service.ts`.
 * 5. Chèn biểu tượng cảm xúc (emoji) trong mã nguồn Backend vi phạm `rule.md`.
 */
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const backendRoot = path.resolve(__dirname, "..");
const srcDir = path.join(backendRoot, "src");

const violations = [];

const walkTsFiles = (dirPath, collected = []) => {
    if (!fs.existsSync(dirPath)) {
        return collected;
    }
    for (const entry of fs.readdirSync(dirPath, { withFileTypes: true })) {
        const fullPath = path.join(dirPath, entry.name);
        if (entry.isDirectory()) {
            walkTsFiles(fullPath, collected);
        } else if (entry.isFile() && entry.name.endsWith(".ts")) {
            collected.push(fullPath);
        }
    }
    return collected;
};

const rel = (fullPath) => path.relative(backendRoot, fullPath).replace(/\\/g, "/");

const emojiRegex = /[\u{1F300}-\u{1FAFF}]/u;
const hasOwnModelMethodRegex =
    /Object\.prototype\.hasOwnProperty\.call\(\s*([A-Z][A-Za-z0-9_]*)\s*,\s*["'](findAll|findByPk|findOne|findById|update|create|destroy|bulkCreate|count)["']\s*\)/g;
const reqUserIdRegex = /\breq\.user\??\.userId\b/g;

for (const filePath of walkTsFiles(srcDir)) {
    const content = fs.readFileSync(filePath, "utf8");
    const relativePath = rel(filePath);

    if (reqUserIdRegex.test(content)) {
        violations.push(`[AUTH-CONTRACT] Forbidden req.user.userId reference in ${relativePath} (use req.user.id)`);
    }
    reqUserIdRegex.lastIndex = 0;

    if (relativePath !== "src/models/counter.ts") {
        let match;
        while ((match = hasOwnModelMethodRegex.exec(content)) !== null) {
            violations.push(
                `[SEQUELIZE-PROTO] Forbidden hasOwnProperty check on Sequelize model ${match[1]}.${match[2]} in ${relativePath} (use typeof ${match[1]}.${match[2]} === "function")`,
            );
        }
        hasOwnModelMethodRegex.lastIndex = 0;
    }

    if (emojiRegex.test(content)) {
        violations.push(`[RULE-NO-EMOJI] Emoji character found in ${relativePath}`);
    }
}

// Kiểm tra `listings.serviceFeePct` bắt buộc `defaultValue: null`
const listingModelPath = path.join(srcDir, "models", "listing.ts");
if (fs.existsSync(listingModelPath)) {
    const listingSource = fs.readFileSync(listingModelPath, "utf8");
    const feeBlockMatch = listingSource.match(/serviceFeePct\s*:\s*\{[\s\S]*?\}/);
    if (!feeBlockMatch || !/defaultValue\s*:\s*null\b/.test(feeBlockMatch[0])) {
        violations.push(
            "[PLATFORM-FEE-SSOT] src/models/listing.ts serviceFeePct must declare `defaultValue: null` to inherit global platform_fee_settings",
        );
    }
}

// Kiểm tra `notification.service.ts` không tái sử dụng trùng `eventType` cho hai sự kiện hoàn tiền/chi trả đối lập
const notificationServicePath = path.join(srcDir, "modules", "notifications", "notification.service.ts");
if (fs.existsSync(notificationServicePath)) {
    const notifSource = fs.readFileSync(notificationServicePath, "utf8");
    const requiredDistinctEvents = [
        "REFUND_CREATED",
        "REFUND_SUCCEEDED",
        "REFUND_REJECTED",
        "PAYOUT_CREATED",
        "PAYOUT_PAID",
        "PAYOUT_REJECTED",
    ];
    for (const eventType of requiredDistinctEvents) {
        if (!notifSource.includes(`"${eventType}"`) && !notifSource.includes(`'${eventType}'`)) {
            violations.push(
                `[NOTIFICATION-EVENT-DISTINCT] Missing distinct lifecycle eventType ${eventType} in src/modules/notifications/notification.service.ts`,
            );
        }
    }
    const eventTypeCounts = new Map();
    for (const match of notifSource.matchAll(/eventType:\s*["']([A-Z0-9_]+)["']/g)) {
        const key = match[1];
        eventTypeCounts.set(key, (eventTypeCounts.get(key) ?? 0) + 1);
    }
    for (const [eventType, count] of eventTypeCounts.entries()) {
        if (count > 1) {
            violations.push(
                `[NOTIFICATION-EVENT-DISTINCT] Duplicate eventType "${eventType}" used ${count} times across emitters in src/modules/notifications/notification.service.ts`,
            );
        }
    }
}

console.log("====================================================================");
console.log(" THE PALM VILLA — BACKEND STATIC LOGIC RULE AUDIT GATE");
console.log("====================================================================");

if (violations.length === 0) {
    console.log("[PASS] Zero backend logic-rule or anti-regression violations found.");
    process.exit(0);
}

for (const violation of violations) {
    console.error(`  ERROR: ${violation}`);
}
process.exit(1);
