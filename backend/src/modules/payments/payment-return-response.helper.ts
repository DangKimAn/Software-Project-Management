/**
 * Tiện ích định dạng phản hồi Return URL cho cổng thanh toán (VNPay / MoMo):
 * - Điều hướng 302 về tuyến Hash URL của Flutter Web khi `CLIENT_ORIGIN` được cấu hình.
 * - Trả về trang HTML nhẹ, an toàn (thoát ký tự HTML, không dùng inline script để tuân thủ Helmet CSP)
 *   kèm nút Deep Link (`<scheme>://thanh-toan/ket-qua?...`) khi trình duyệt di động mở trực tiếp mà không có `CLIENT_ORIGIN`.
 * - Bảo toàn phản hồi JSON chuẩn khi máy khách yêu cầu `application/json`.
 */

import type { Request, Response } from "express";

import { sendSuccess } from "../../common/http";
import { getEnv } from "../../config/env";

export type PaymentReturnResult = {
    paymentId: number;
    bookingId: number;
    method: string;
    paymentStatus: string;
    paymentResultStatus?: string | null;
    amount?: number | null;
    requiresRefund?: boolean;
    refundStatus?: string | null;
};

/**
 * Giải thuật thoát ký tự đặc biệt HTML (`&`, `<`, `>`, `"`, `'`) chống tiêm mã XSS
 * trước khi nội suy dữ liệu giao dịch vào trang HTML kết quả thanh toán.
 */
const escapeHtml = (value: unknown) =>
    String(value ?? "")
        .replace(/&/g, "&amp;")
        .replace(/</g, "&lt;")
        .replace(/>/g, "&gt;")
        .replace(/"/g, "&quot;")
        .replace(/'/g, "&#39;");

/**
 * Giải thuật xây dựng chuỗi truy vấn chuẩn hóa cho đích chuyển hướng kết quả thanh toán
 * trên cả Flutter Web (`/#/thanh-toan/ket-qua?...`) lẫn Mobile Deep Link (`minhthanhvilla://thanh-toan/ket-qua?...`).
 */
export const buildPaymentReturnQueryParams = (result: PaymentReturnResult) => {
    const params = new URLSearchParams({
        paymentId: String(result.paymentId),
        bookingId: String(result.bookingId),
        method: String(result.method),
        status: String(result.paymentResultStatus ?? result.paymentStatus),
    });

    if (typeof result.amount === "number" && Number.isFinite(result.amount) && result.amount > 0) {
        params.set("amount", String(Math.round(result.amount)));
    }

    if (result.requiresRefund) {
        params.set("requiresRefund", "true");
    }

    if (result.refundStatus) {
        params.set("refundStatus", String(result.refundStatus));
    }

    return params;
};

/**
 * Ánh xạ trạng thái kết quả thanh toán sang tiêu đề, mô tả và màu sắc hiển thị trên trang HTML dự phòng cho thiết bị di động.
 */
const resolveReturnStatusDisplay = (status: string) => {
    switch (status.toLowerCase()) {
        case "paid":
            return {
                title: "Thanh toán thành công",
                description: "Hệ thống đã ghi nhận giao dịch của bạn. Nhấn nút bên dưới để quay lại ứng dụng xem chi tiết đơn đặt phòng.",
                accent: "#15803d",
            };
        case "cancelled":
            return {
                title: "Giao dịch đã bị hủy",
                description: "Bạn đã hủy thao tác thanh toán. Nếu phiên giữ chỗ còn hiệu lực, bạn có thể quay lại ứng dụng để thanh toán lại.",
                accent: "#b45309",
            };
        case "refund_pending":
        case "refunded":
            return {
                title: "Giao dịch đang xử lý hoàn tiền",
                description: "Khoản thanh toán phát sinh sau khi hết thời gian giữ chỗ hoặc trùng lặp và đã được đưa vào hàng đợi hoàn tiền.",
                accent: "#0369a1",
            };
        case "pending":
            return {
                title: "Đang chờ xác nhận thanh toán",
                description: "Giao dịch đang được cổng thanh toán xử lý. Quay lại ứng dụng để theo dõi trạng thái cập nhật tự động.",
                accent: "#0369a1",
            };
        default:
            return {
                title: "Thanh toán chưa hoàn tất",
                description: "Giao dịch chưa thành công. Vui lòng quay lại ứng dụng để kiểm tra trạng thái hoặc thử lại phương thức khác.",
                accent: "#b91c1c",
            };
    }
};

/**
 * Dựng trang HTML tĩnh nhẹ hiển thị kết quả thanh toán và nút mở Deep Link quay lại ứng dụng di động.
 * Không nhúng `<script>` nội tuyến để tuân thủ nghiêm ngặt chính sách CSP mặc định của Helmet.
 */
const renderMobileReturnHtml = (result: PaymentReturnResult, deepLinkUrl: string) => {
    const effectiveStatus = String(result.paymentResultStatus ?? result.paymentStatus);
    const meta = resolveReturnStatusDisplay(effectiveStatus);
    const amountLabel =
        typeof result.amount === "number" && Number.isFinite(result.amount) && result.amount > 0
            ? `${Math.round(result.amount).toLocaleString("vi-VN")} VND`
            : "";

    return `<!doctype html>
<html lang="vi">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>${escapeHtml(meta.title)} - The Palm Villa</title>
  <style>
    body { margin: 0; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif; background: #f8fafc; color: #0f172a; display: flex; align-items: center; justify-content: center; min-height: 100vh; padding: 16px; box-sizing: border-box; }
    .card { width: 100%; max-width: 440px; background: #ffffff; border: 1px solid #e2e8f0; border-radius: 16px; padding: 24px; box-shadow: 0 8px 24px rgba(15, 23, 42, 0.06); }
    .badge { display: inline-block; padding: 4px 10px; border-radius: 999px; font-size: 12px; font-weight: 700; color: #ffffff; background: ${meta.accent}; margin-bottom: 12px; }
    h1 { margin: 0 0 8px; font-size: 20px; line-height: 1.3; }
    p { margin: 0 0 16px; font-size: 14px; line-height: 1.5; color: #475569; }
    .meta { border-top: 1px solid #e2e8f0; border-bottom: 1px solid #e2e8f0; padding: 12px 0; margin-bottom: 20px; font-size: 13px; }
    .row { display: flex; justify-content: space-between; gap: 12px; padding: 4px 0; }
    .label { color: #64748b; }
    .value { font-weight: 600; text-align: right; }
    .btn { display: block; width: 100%; text-align: center; text-decoration: none; background: #0f766e; color: #ffffff; font-weight: 700; font-size: 15px; padding: 12px 16px; border-radius: 12px; box-sizing: border-box; }
    .hint { margin-top: 12px; font-size: 12px; color: #64748b; text-align: center; }
  </style>
</head>
<body>
  <main class="card">
    <span class="badge">${escapeHtml(result.method.toUpperCase())}</span>
    <h1>${escapeHtml(meta.title)}</h1>
    <p>${escapeHtml(meta.description)}</p>
    <div class="meta">
      <div class="row"><span class="label">Mã đặt phòng</span><span class="value">#${escapeHtml(result.bookingId)}</span></div>
      <div class="row"><span class="label">Mã giao dịch</span><span class="value">#${escapeHtml(result.paymentId)}</span></div>
      ${amountLabel ? `<div class="row"><span class="label">Số tiền</span><span class="value">${escapeHtml(amountLabel)}</span></div>` : ""}
      <div class="row"><span class="label">Trạng thái</span><span class="value">${escapeHtml(effectiveStatus)}</span></div>
    </div>
    <a class="btn" href="${escapeHtml(deepLinkUrl)}">Quay lại ứng dụng The Palm Villa</a>
    <p class="hint">Nếu bạn đang dùng trình duyệt máy tính, hãy đóng tab này để quay lại trang kết quả thanh toán.</p>
  </main>
</body>
</html>`;
};

/**
 * Kiểm tra địa chỉ `CLIENT_ORIGIN` có trỏ về loopback máy cục bộ (`localhost` / `127.0.0.1` / `::1`) hay không.
 */
const isLoopbackOrigin = (origin: string) => {
    try {
        const host = new URL(origin).hostname.toLowerCase();
        return host === "localhost" || host === "127.0.0.1" || host === "::1" || host === "[::1]";
    } catch {
        return false;
    }
};

/**
 * Nhận diện trình duyệt di động qua chuỗi `User-Agent` để ưu tiên trang HTML kèm Deep Link quay về app
 * thay vì chuyển hướng tới `CLIENT_ORIGIN` cục bộ không truy cập được trên điện thoại.
 */
const isMobileBrowserUserAgent = (userAgent: string) =>
    /\b(android|iphone|ipad|ipod|mobile)\b/i.test(userAgent);

/**
 * Giải thuật phân luồng phản hồi Return URL theo ngữ cảnh máy khách (Web Redirect / Mobile HTML Deep Link / API JSON):
 * 1. Nếu yêu cầu đến từ trình duyệt di động và `CLIENT_ORIGIN` trống hoặc là loopback cục bộ (`localhost`),
 *    trả trang HTML hiển thị trạng thái cùng liên kết Deep Link `<scheme>://thanh-toan/ket-qua?...` để quay lại ứng dụng.
 * 2. Ngược lại, nếu `CLIENT_ORIGIN` được cấu hình, thực hiện 302 Redirect sang tuyến Hash URL Flutter Web (`/#/thanh-toan/ket-qua?...`).
 * 3. Nếu `CLIENT_ORIGIN` trống và yêu cầu chấp nhận ưu tiên `text/html`, trả trang HTML Deep Link.
 * 4. Các yêu cầu API thuần (`Accept: application/json`) giữ nguyên định dạng JSON `sendSuccess`.
 */
export const sendPaymentReturnResponse = (
    req: Request,
    res: Response,
    result: PaymentReturnResult,
) => {
    const env = getEnv();
    const params = buildPaymentReturnQueryParams(result);

    const preferredFormat = req.accepts(["json", "html"]);
    const acceptHeader = req.get("accept") ?? "";
    const userAgent = req.get("user-agent") ?? "";
    const isBrowserHtmlRequest =
        preferredFormat === "html" ||
        (acceptHeader.includes("text/html") && !acceptHeader.trim().startsWith("application/json"));

    const shouldRenderMobileDeepLink =
        isBrowserHtmlRequest &&
        isMobileBrowserUserAgent(userAgent) &&
        (!env.clientOrigin || isLoopbackOrigin(env.clientOrigin));

    if (env.clientOrigin && !shouldRenderMobileDeepLink) {
        const cleanOrigin = env.clientOrigin.replace(/\/+$/, "");
        return res.redirect(`${cleanOrigin}/#/thanh-toan/ket-qua?${params.toString()}`);
    }

    if (isBrowserHtmlRequest) {
        const deepLinkUrl = `${env.clientDeepLinkScheme}://thanh-toan/ket-qua?${params.toString()}`;
        return res
            .status(200)
            .type("html")
            .send(renderMobileReturnHtml(result, deepLinkUrl));
    }

    return sendSuccess(res, {
        message: "Payment updated",
        data: result,
    });
};
