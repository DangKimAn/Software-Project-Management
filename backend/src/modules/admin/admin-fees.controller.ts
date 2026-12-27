/**
 * Bộ điều phối HTTP quản trị cấu hình phí dịch vụ nền tảng (Platform Fee):
 * - Tiếp nhận yêu cầu từ quản trị viên để tra cứu mức phí hiện hành, đặt lịch thay đổi phí và hủy lịch thay đổi phí.
 */

import { Request, Response, RequestHandler } from "express";
import { validationResult } from "express-validator";

import { ApiError } from "../../common/api-error";
import { asyncHandler } from "../../common/async-handler";
import {
    cancelScheduledPlatformFee,
    getCurrentPlatformFeeStatus,
    schedulePlatformFeeChange,
} from "./admin-fees.service";

/**
 * Trả về cấu hình tỷ lệ phí dịch vụ nền tảng hiện hành và lịch thay đổi phí sắp tới (nếu có).
 */
export const getCurrentPlatformFeeStatusHandler: RequestHandler = asyncHandler(async (_req: Request, res: Response) => {
    const data = await getCurrentPlatformFeeStatus();
    res.status(200).json({
        success: true,
        message: "Lấy trạng thái phí nền tảng thành công",
        data,
    });
});

/**
 * Đặt lịch áp dụng mức phí nền tảng mới vào thời điểm hiệu lực xác định.
 * Kiểm tra chặt kết quả `express-validator`, kiểu dữ liệu số của `feePct` và đọc chính xác `req.user!.id`.
 */
export const schedulePlatformFeeChangeHandler: RequestHandler = asyncHandler(async (req: Request, res: Response) => {
    const errors = validationResult(req);
    if (!errors.isEmpty()) {
        throw new ApiError(400, errors.array()[0]?.msg ?? "Dữ liệu biểu phí không hợp lệ");
    }

    const rawFeePct = req.body?.feePct;
    const rawReason = req.body?.reason;
    const parsedFeePct = typeof rawFeePct === "number" ? rawFeePct : Number(rawFeePct);
    if (
        rawFeePct === undefined ||
        rawFeePct === null ||
        rawFeePct === "" ||
        !Number.isFinite(parsedFeePct)
    ) {
        throw new ApiError(400, "Tỷ lệ phí nền tảng phải là số hợp lệ từ 0% đến 100%");
    }

    const adminUserId = Number(req.user!.id);
    if (!Number.isInteger(adminUserId) || adminUserId <= 0) {
        throw new ApiError(401, "Unauthorized");
    }

    const data = await schedulePlatformFeeChange({
        feePct: parsedFeePct,
        reason: typeof rawReason === "string" ? rawReason : undefined,
        adminUserId,
    });

    res.status(201).json({
        success: true,
        message: "Lên lịch điều chỉnh phí nền tảng thành công (hiệu lực sau 7 ngày). Đã gửi thông báo đến các Host.",
        data,
    });
});

/**
 * Hủy bỏ lịch thay đổi phí dịch vụ nền tảng đang chờ áp dụng.
 */
export const cancelScheduledPlatformFeeHandler: RequestHandler = asyncHandler(async (req: Request, res: Response) => {
    const adminUserId = Number(req.user!.id);
    if (!Number.isInteger(adminUserId) || adminUserId <= 0) {
        throw new ApiError(401, "Unauthorized");
    }
    const data = await cancelScheduledPlatformFee(adminUserId);

    res.status(200).json({
        success: true,
        message: data.message,
        data,
    });
});
