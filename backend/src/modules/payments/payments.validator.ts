/**
 * Lược đồ kiểm chứng dữ liệu đầu vào bằng Zod cho phân hệ thanh toán (`payments`):
 * - Kiểm tra yêu cầu tạo giao dịch (`bookingId`, `method`), bộ lọc lịch sử và cấu trúc tham số callback bắt buộc từ VNPay (`vnp_*`) cũng như MoMo.
 */

import { z } from "zod";

/**
 * Schema kiểm chứng yêu cầu khởi tạo thanh toán gồm `bookingId` và phương thức `method` (`vnpay` / `momo`).
 */
export const createPaymentBodySchema = z.object({
    bookingId: z.coerce.number().int().positive(),
    method: z.enum(["vnpay", "momo"]),
});

/**
 * Schema kiểm chứng tham số đường dẫn `paymentId` nguyên dương.
 */
export const paymentIdParamSchema = z.object({
    paymentId: z.coerce.number().int().positive(),
});

/**
 * Schema kiểm chứng bộ lọc trạng thái và phân trang lịch sử thanh toán.
 */
export const paymentsQuerySchema = z.object({
    status: z.enum(["pending", "paid", "failed", "cancelled", "expired", "refunded"]).optional(),
    page: z.coerce.number().int().positive().optional(),
    limit: z.coerce.number().int().positive().max(100).optional(),
});

const vnpayValueSchema = z.union([z.string().max(2048), z.number(), z.boolean(), z.null()]).optional();

/**
 * Schema kiểm chứng sự hiện diện của các trường đối soát và chữ ký bắt buộc trong callback VNPay.
 * Cho phép tham số tùy chọn mang giá trị rỗng (như `vnp_BankTranNo=""`) và tham số ngoài `vnp_*`
 * vì tầng dịch vụ `normalizeVnpayPayload` tự lọc riêng `vnp_*` trước khi xác thực HMAC-SHA512.
 */
export const vnpayCallbackPayloadSchema = z
    .record(z.string().trim().min(1).max(128), vnpayValueSchema)
    .superRefine((payload, context) => {
        const requiredFields = ["vnp_TxnRef", "vnp_Amount", "vnp_ResponseCode", "vnp_SecureHash"];

        for (const field of requiredFields) {
            const rawVal = payload[field];
            if (rawVal === undefined || rawVal === null || String(rawVal).trim() === "") {
                context.addIssue({
                    code: "custom",
                    path: [field],
                    message: `${field} is required`,
                });
            }
        }

        const rawAmount = payload.vnp_Amount !== undefined && payload.vnp_Amount !== null
            ? String(payload.vnp_Amount).trim()
            : "";
        if (rawAmount && !/^\d+$/.test(rawAmount)) {
            context.addIssue({
                code: "custom",
                path: ["vnp_Amount"],
                message: "vnp_Amount must be numeric",
            });
        }
    });

const momoValueSchema = z.union([z.string().max(2048), z.number(), z.boolean(), z.null()]).optional();

/**
 * Schema kiểm chứng cấu trúc dữ liệu và chữ ký trong callback Return/IPN của MoMo.
 */
export const momoCallbackPayloadSchema = z
    .record(z.string().trim().min(1).max(128), momoValueSchema)
    .superRefine((payload, context) => {
        const requiredFields = ["partnerCode", "orderId", "requestId", "amount", "resultCode", "signature"];

        for (const field of requiredFields) {
            if (payload[field] === undefined || payload[field] === null || String(payload[field]).trim() === "") {
                context.addIssue({
                    code: "custom",
                    path: [field],
                    message: `${field} is required`,
                });
            }
        }

        if (payload.amount !== undefined && !/^\d+$/.test(String(payload.amount))) {
            context.addIssue({
                code: "custom",
                path: ["amount"],
                message: "amount must be numeric",
            });
        }
    });