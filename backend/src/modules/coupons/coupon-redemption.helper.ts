import { UniqueConstraintError, type Transaction } from "sequelize";

import { logger } from "../../config/logger";
import type { BookingDocument } from "../../models/booking";
import Coupon from "../../models/coupon";
import CouponRedemption from "../../models/coupon-redemption";

/**
 * Giải thuật ghi nhận sử dụng mã giảm giá bất biến (Idempotent Coupon Redemption) dùng chung cho:
 * - Quyết toán thanh toán VNPay / MoMo (`payments.service.ts`).
 * - Tự động quyết toán đơn giảm giá 100% (`totalAmount === 0`) trong `bookings.service.ts`.
 * - Nhánh cứu đơn đã thanh toán đúng hạn trong `booking-expiration.service.ts`.
 *
 * Khóa bi quan mức dòng (`FOR UPDATE`) trên `CouponRedemption` & `Coupon`, kết hợp bắt `UniqueConstraintError`
 * làm chốt chặn Idempotency thứ hai ở tầng DB để mỗi `bookingId` chỉ tăng `Coupon.usedCount` đúng một lần duy nhất.
 */
export const redeemBookingCouponIfNeeded = async (
    booking: BookingDocument,
    transaction: Transaction,
) => {
    if (!booking.couponId || !booking.discountAmount || Number(booking.discountAmount) <= 0) {
        return;
    }

    const existingRedemption = await CouponRedemption.findOne({
        where: {
            couponId: booking.couponId,
            bookingId: booking.bookingId,
        },
        transaction,
        lock: transaction.LOCK?.UPDATE,
    });

    if (existingRedemption) {
        return;
    }

    const coupon = await Coupon.findOne({
        where: {
            couponId: booking.couponId,
            deletedAt: null,
        },
        transaction,
        lock: transaction.LOCK?.UPDATE,
    });

    if (!coupon) {
        return;
    }

    const now = new Date();
    if (
        coupon.isActive === false ||
        (coupon.endDate && new Date(coupon.endDate) < now) ||
        (coupon.totalLimit !== null &&
            coupon.totalLimit !== undefined &&
            Number(coupon.usedCount ?? 0) >= Number(coupon.totalLimit))
    ) {
        logger.warn("Coupon redeemed during payment settlement after expiry or limit threshold", {
            couponId: coupon.couponId,
            bookingId: booking.bookingId,
            usedCount: coupon.usedCount,
            totalLimit: coupon.totalLimit,
        });
    }

    try {
        await CouponRedemption.create(
            {
                couponId: booking.couponId,
                userId: booking.guestUserId,
                bookingId: booking.bookingId,
                discountAmount: booking.discountAmount,
            },
            { transaction },
        );
    } catch (error) {
        if (error instanceof UniqueConstraintError) {
            return;
        }

        throw error;
    }

    await Coupon.increment("usedCount", {
        by: 1,
        where: {
            couponId: booking.couponId,
        },
        transaction,
    });
};
