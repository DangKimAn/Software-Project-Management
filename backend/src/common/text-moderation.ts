// CONFLICT-RESOLVED: Chuyển hàm thuần làm sạch và kiểm duyệt văn bản từ `src/services/trust-safety-service.ts` về `src/common/text-moderation.ts`.
import { ApiError } from "./api-error";
import { sanitizeSingleLineText, sanitizeText } from "./sanitization";

type TextMode = "singleLine" | "multiLine";

type SanitizeAndModerateOptions = {
    field: string;
    mode?: TextMode;
    allowEmpty?: boolean;
};

/**
 * Danh sách từ tục không dấu/tiếng Anh được kiểm duyệt trên chuỗi đã tước dấu.
 * Tuyệt đối không đưa các âm tiết đơn tiếng Việt trùng từ phổ thông khi tước dấu
 * (như "lon" trùng "lớn", "cac" trùng "các", "dit") vào danh sách tước dấu này.
 */
const defaultAsciiBlockedTerms = [
    "fuck",
    "shit",
    "dit me",
    "con cac",
    "cai lon",
    "mat lon",
];

/**
 * Danh sách từ tục tiếng Việt nhạy dấu (phải đối chiếu trên văn bản NFC giữ nguyên dấu trước khi tước dấu)
 * nhằm chặn chính xác từ vi phạm mà không bắt nhầm "người lớn", "phòng lớn", "các bạn", "các phòng".
 */
const defaultDiacriticSensitiveTerms = [
    "địt",
    "lồn",
    "cặc",
];

const entityMap: Record<string, string> = {
    amp: "&",
    lt: "<",
    gt: ">",
    quot: "\"",
    "#34": "\"",
    "#39": "'",
    apos: "'",
};

/**
 * Kiểm tra mã điểm số nguyên có thuộc không gian Unicode Scalar hợp lệ (`0..0x10FFFF`, loại trừ dải surrogate
 * `0xD800..0xDFFF`) trước khi chuyển thành ký tự qua `String.fromCodePoint`.
 */
const isValidUnicodeScalar = (codePoint: number) =>
    Number.isInteger(codePoint) &&
    codePoint >= 0 &&
    codePoint <= 0x10ffff &&
    (codePoint < 0xd800 || codePoint > 0xdfff);

/**
 * Giải thuật giải mã một lượt các thực thể HTML (mã hex `&#x...;`, mã thập phân `&#...;` và thực thể đặt tên)
 * về ký tự Unicode thực tế để bóc tách lớp ngụy trang văn bản.
 */
const decodeHtmlEntitiesOnce = (value: string) =>
    value.replace(/&(#\d+|#x[a-f0-9]+|amp|lt|gt|quot|apos|#34|#39);/gi, (match, rawEntity: string) => {
        const entity = rawEntity.toLowerCase();

        if (entity.startsWith("#x")) {
            const codePoint = Number.parseInt(entity.slice(2), 16);
            return isValidUnicodeScalar(codePoint) ? String.fromCodePoint(codePoint) : match;
        }

        if (entity.startsWith("#")) {
            const codePoint = Number.parseInt(entity.slice(1), 10);
            return isValidUnicodeScalar(codePoint) ? String.fromCodePoint(codePoint) : match;
        }

        return entityMap[entity] ?? match;
    });

/**
 * Giải thuật giải mã lặp hội tụ thực thể HTML (tối đa 3 vòng, dừng sớm khi đạt điểm bất động):
 * - Ngăn chặn kỹ thuật mã hóa HTML lồng nhiều lớp (double/triple encoding) nhằm qua mặt bộ kiểm duyệt nội dung.
 */
const decodeHtmlEntities = (value: string) => {
    let decoded = value;

    for (let index = 0; index < 3; index += 1) {
        const nextValue = decodeHtmlEntitiesOnce(decoded);

        if (nextValue === decoded) {
            break;
        }

        decoded = nextValue;
    }

    return decoded;
};

/**
 * Giải thuật chuẩn hóa văn bản giữ nguyên dấu tiếng Việt (NFC chữ thường):
 * - Giữ lại toàn bộ ký tự chữ Unicode có dấu (`\p{L}`) và chữ số (`\p{N}`) để đối sánh chính xác
 *   từ tục nhạy dấu mà không làm biến dạng từ tiếng Việt hợp lệ ("lớn" khác "lồn", "các" khác "cặc").
 */
const normalizePreservingDiacritics = (value: string) =>
    value
        .normalize("NFC")
        .toLowerCase()
        .replace(/[^\p{L}\p{N}]+/gu, " ")
        .trim();

/**
 * Giải thuật chuẩn hóa văn bản không dấu phục vụ đối sánh từ tiếng Anh/cụm từ cấu hình động:
 * - Phân rã tổ hợp Unicode NFD để tước bỏ dấu (`\p{Diacritic}`), chuyển về chữ thường
 *   và thay mọi chuỗi ký tự phi chữ-số bằng khoảng trắng đơn.
 */
const normalizeForModeration = (value: string) =>
    value
        .replace(/[đĐ]/g, "d")
        .normalize("NFD")
        .replace(/\p{Diacritic}/gu, "")
        .toLowerCase()
        .replace(/[^a-z0-9]+/g, " ")
        .trim();

const escapeRegExp = (value: string) => value.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");

const hasVietnameseDiacritics = (value: string) =>
    /[đĐ]/.test(value) || /\p{Diacritic}/u.test(value.normalize("NFD"));

/**
 * Tổng hợp danh sách từ/cụm từ bị chặn tách rõ 2 nhóm:
 * - Nhóm nhạy dấu (`diacriticTerms`): kiểm tra trên chuỗi NFC còn dấu.
 * - Nhóm không dấu (`asciiTerms`): kiểm tra trên chuỗi đã chuẩn hóa ASCII.
 */
const getBlockedTermSets = () => {
    const configuredTerms = (process.env.TRUST_SAFETY_BLOCKED_TERMS ?? "")
        .split(",")
        .map((item) => item.trim())
        .filter(Boolean);

    const diacriticTerms = new Set<string>(defaultDiacriticSensitiveTerms);
    const asciiTerms = new Set<string>(defaultAsciiBlockedTerms);

    for (const term of configuredTerms) {
        if (hasVietnameseDiacritics(term)) {
            diacriticTerms.add(term);
        } else {
            asciiTerms.add(term);
        }
    }

    return {
        diacriticTerms: Array.from(diacriticTerms),
        asciiTerms: Array.from(asciiTerms),
    };
};

/**
 * Giải thuật làm sạch văn bản do người dùng nhập (tin nhắn, đánh giá, hồ sơ):
 * - Giải mã thực thể HTML ẩn trước khi chuẩn hóa ký tự điều khiển và khoảng trắng theo chế độ một dòng hoặc nhiều dòng.
 */
export const sanitizeUserText = (value: string, mode: TextMode = "multiLine") => {
    const decodedValue = decodeHtmlEntities(value);
    return mode === "singleLine" ? sanitizeSingleLineText(decodedValue) : sanitizeText(decodedValue);
};

/**
 * Giải thuật kiểm duyệt chính sách nội dung (Content Policy & Anti-Circumvention Moderation) 2 tầng:
 * 1. Tầng nhạy dấu (NFC giữ nguyên dấu): đối chiếu ranh giới từ trên `diacriticTerms` để chặn chính xác
 *    `"lồn"`, `"cặc"`, `"địt"` mà tuyệt đối không bắt nhầm `"người lớn"`, `"phòng lớn"`, `"các bạn"`.
 * 2. Tầng không dấu (ASCII): đối chiếu ranh giới từ trên `asciiTerms` (`"fuck"`, `"shit"`, cụm từ tục không dấu
 *    và các từ khóa cấu hình thêm từ `TRUST_SAFETY_BLOCKED_TERMS`).
 * - Từ chối bằng lỗi `422` khi phát hiện vi phạm.
 */
export const assertTextAllowed = (value: string, field: string) => {
    const nfcNormalized = normalizePreservingDiacritics(value);
    const asciiNormalized = normalizeForModeration(value);

    if (!nfcNormalized && !asciiNormalized) {
        return;
    }

    const { diacriticTerms, asciiTerms } = getBlockedTermSets();

    const matchedDiacriticTerm = diacriticTerms.find((term) => {
        const normalizedTerm = normalizePreservingDiacritics(term);
        if (!normalizedTerm) {
            return false;
        }
        return new RegExp(`(^|\\s)${escapeRegExp(normalizedTerm)}(\\s|$)`, "u").test(nfcNormalized);
    });

    const matchedAsciiTerm = matchedDiacriticTerm
        ? null
        : asciiTerms.find((term) => {
              const normalizedTerm = normalizeForModeration(term);
              if (!normalizedTerm) {
                  return false;
              }
              return new RegExp(`(^|\\s)${escapeRegExp(normalizedTerm)}(\\s|$)`).test(asciiNormalized);
          });

    if (matchedDiacriticTerm || matchedAsciiTerm) {
        throw new ApiError(
            422,
            "Nội dung chứa từ ngữ không phù hợp với tiêu chuẩn cộng đồng.",
            [
                {
                    path: field,
                    msg: "content violates content policy",
                },
            ],
        );
    }
};

/**
 * Quy trình khép kín làm sạch văn bản (`sanitizeUserText`), kiểm tra bắt buộc nhập (`!allowEmpty`)
 * và kiểm duyệt nội dung (`assertTextAllowed`) cho tin nhắn trao đổi, đánh giá và thông tin mô tả của người dùng.
 */
export const sanitizeAndModerateText = (
    value: string | null | undefined,
    options: SanitizeAndModerateOptions,
) => {
    const sanitized = sanitizeUserText(value ?? "", options.mode ?? "multiLine");

    if (!options.allowEmpty && sanitized.length === 0) {
        throw new ApiError(422, "Validation error", [
            {
                path: options.field,
                msg: `${options.field} is required`,
            },
        ]);
    }

    assertTextAllowed(sanitized, options.field);
    return sanitized;
};
