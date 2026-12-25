const controlCharactersPattern = /[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]/g;
const scriptPattern = /<script\b[^<]*(?:(?!<\/script>)<[^<]*)*<\/script>/gi;
const htmlTagPattern = /<\/?[^>]+>/g;

/**
 * Giải thuật làm sạch văn bản đa dòng chống XSS và ký tự điều khiển:
 * - Loại bỏ toàn bộ khối `<script>...</script>` và các thẻ HTML mở/đóng.
 * - Chuẩn hóa xuống dòng `\r\n`/`\r` thành `\n`, chỉ lọc ký tự điều khiển không in được (giữ nguyên `\t` và `\n`),
 *   gom khoảng trắng thừa trên từng dòng và giới hạn tối đa 2 dòng trống liên tiếp để bảo toàn định dạng đoạn văn.
 */
export const sanitizeText = (value: string) =>
    value
        .replace(/\r\n?/g, "\n")
        .replace(scriptPattern, "")
        .replace(htmlTagPattern, "")
        .replace(controlCharactersPattern, " ")
        .replace(/[ \t]+/g, " ")
        .replace(/[ \t]*\n[ \t]*/g, "\n")
        .replace(/\n{3,}/g, "\n\n")
        .trim();

/**
 * Giải thuật làm sạch văn bản một dòng:
 * - Kế thừa bộ lọc HTML/script của `sanitizeText` và gom mọi ký tự trắng liên tiếp (kể cả xuống dòng) thành một dấu cách duy nhất.
 */
export const sanitizeSingleLineText = (value: string) =>
    sanitizeText(value).replace(/\s+/g, " ").trim();

/**
 * Giải thuật chuẩn hóa văn bản một dòng cho phép rỗng (`null`):
 * - Trả về `null` khi giá trị đầu vào là `null`/`undefined` hoặc trở thành chuỗi rỗng sau khi loại bỏ mã độc/khoảng trắng.
 */
export const sanitizeNullableSingleLineText = (value?: string | null) => {
    if (value === undefined || value === null) {
        return null;
    }

    const sanitized = sanitizeSingleLineText(value);
    return sanitized.length > 0 ? sanitized : null;
};
