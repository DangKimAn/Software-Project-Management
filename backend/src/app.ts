import compression from "compression";
import cors from "cors";
import cookieParser from "cookie-parser";
import "dotenv/config";
import express from "express";
import path from "path";

import { getCorsOptions } from "./config/cors";
import sequelize from "./config/database";
import { getEnv } from "./config/env";
import { logger } from "./config/logger";
import { errorHandler } from "./middlewares/error-handler.middleware";
import { notFound } from "./middlewares/notFound";
import { getGlobalRateLimiter } from "./middlewares/rate-limit.middleware";
import { requestId } from "./middlewares/requestId";
import { requestLogger } from "./middlewares/requestLogger";
import { sanitizeInput } from "./middlewares/sanitizeInput";
import { securityHeaders } from "./middlewares/securityHeaders";
import adminRoutes from "./modules/admin/admin.routes";
import amenitiesRoutes from "./modules/amenities/amenities.routes";
import authRoutes from "./modules/auth/auth.routes";
// CONFLICT-RESOLVED: Trỏ định tuyến ngân hàng, tài khoản ngân hàng chủ nhà và chi trả về phân hệ chuẩn `modules/payouts`.
import {
    banksRouter as banksRoutes,
    hostBankAccountRouter as hostBankAccountRoutes,
    hostPayoutsRouter as hostPayoutsRoutes,
} from "./modules/payouts/payouts.routes";
import blogsRoutes from "./modules/blogs/blogs.routes";
import bookingsRoutes, { hostBookingsRoutes } from "./modules/bookings/bookings.routes";
import conversationsRoutes from "./modules/conversations/conversations.routes";
import couponsRoutes from "./modules/coupons/coupons.routes";
import exchangeRatesRoutes from "./modules/exchange-rates/exchange-rates.routes";
// CONFLICT-RESOLVED: Trỏ 3 nhánh định tuyến KYC trùng vai trò về phân hệ hợp nhất `modules/host-kyc`.
import {
    hostApplicationsRouter as hostApplicationRoutes,
    hostOnboardingRouter as hostOnboardingRoutes,
    hostVerificationsRouter as hostVerificationsRoutes,
} from "./modules/host-kyc/host-kyc.routes";
import hostListingsRoutes from "./modules/host-listings/host-listings.routes";
import hostSheetSyncRoutes from "./modules/host-sheet-sync/host-sheet-sync.routes";
import notificationsRoutes from "./modules/notifications/notifications.routes";
import paymentsRoutes from "./modules/payments/payments.routes";
import publicListingsRoutes from "./modules/listings/listings.routes";
import reportsRoutes, { hostReportsRouter } from "./modules/reports/reports.routes";
import reviewsRoutes from "./modules/reviews/reviews.routes";
import userRoutes from "./modules/users/users.routes";
import wishlistRoutes from "./modules/wishlist/wishlist.routes";
import { sendSuccess } from "./common/http";
import uploadsRoutes from "./modules/uploads/uploads.routes";
import identityVisionRoutes from "./modules/ai/identity-vision.routes";
import listingImageVisionRoutes, {
    adminImageVisionRoutes,
    hostImageVisionRoutes,
    hostListingImageVisionRoutes,
} from "./modules/ai/listing-image-vision.routes";

/**
 * Giải thuật lắp ráp đường ống HTTP Express và đăng ký định tuyến toàn hệ thống:
 * - Thiết lập tuần tự lớp phòng thủ: `requestId` -> `requestLogger` -> `securityHeaders` (Helmet) -> `cors` -> `GlobalRateLimiter` -> bộ giải mã body có trần kích thước -> `cookieParser` -> `sanitizeInput`.
 * - Gắn điểm kiểm tra sức khỏe `/api/health` có bộ đệm TTL 5 giây tránh dội truy vấn `SELECT 1` liên tục vào MySQL, sau đó kết thúc bằng `notFound` và `errorHandler`.
 */
export const createApp = () => {
    const env = getEnv();
    const app = express();

    app.disable("x-powered-by");
    app.set("trust proxy", env.trustProxy);
    app.use(requestId);
    app.use(requestLogger);
    app.use(securityHeaders());
    app.use(cors(getCorsOptions()));
    // Giải thuật nén luồng HTTP (Gzip/Deflate Response Compression) ngưỡng 1 KB:
    // Giảm 75–88% dung lượng payload JSON (đặc biệt `/api/listings`, `/api/blogs`, báo cáo Host/Admin)
    // mà giữ nguyên 100% hợp đồng API và tương thích mọi trình khách Mobile/Web.
    app.use(
        compression({
            threshold: 1024,
        }),
    );
    app.use(getGlobalRateLimiter());
    app.use(express.json({ limit: env.requestBodyLimit }));
    app.use(express.urlencoded({ extended: true, limit: env.requestBodyLimit, parameterLimit: 100 }));
    app.use(cookieParser(env.cookieSecret));
    app.use(sanitizeInput);

    app.use(
        "/uploads",
        express.static(path.resolve(process.cwd(), "uploads"), {
            dotfiles: "deny",
            index: false,
            maxAge: env.nodeEnv === "production" ? "7d" : 0,
        }),
    );

    app.get("/api/test", (_req, res) => {
        sendSuccess(res, {
            message: "Booking backend ready",
        });
    });

    let cachedDbOkUntil = 0;
    const HEALTH_CACHE_TTL_MS = 5_000;

    app.get("/api/health", async (req, res, next) => {
        try {
            const now = Date.now();
            const isTestEnv = env.nodeEnv === "test";

            if (isTestEnv || cachedDbOkUntil <= now) {
                await sequelize.authenticate();
                if (!isTestEnv) {
                    cachedDbOkUntil = now + HEALTH_CACHE_TTL_MS;
                }
            }

            return sendSuccess(res, {
                message: "OK",
                data: {
                    status: "ok",
                    requestId: req.requestId,
                    uptime: process.uptime(),
                    time: new Date().toISOString(),
                    database: {
                        dialect: "mysql",
                        status: "up",
                    },
                },
            });
        } catch (error) {
            cachedDbOkUntil = 0;
            logger.error("Health check failed", error, { requestId: req.requestId });
            return next(error);
        }
    });

    app.get("/api/health/db", async (_req, res, next) => {
        try {
            const now = Date.now();
            if (env.nodeEnv === "test" || cachedDbOkUntil <= now) {
                await sequelize.authenticate();
                if (env.nodeEnv !== "test") {
                    cachedDbOkUntil = now + HEALTH_CACHE_TTL_MS;
                }
            }
            return sendSuccess(res, {
                message: "Database connection healthy",
                data: {
                    dialect: "mysql",
                    status: "up",
                },
            });
        } catch (error) {
            cachedDbOkUntil = 0;
            return next(error);
        }
    });

    app.use("/api/auth", authRoutes);
    app.use("/api/banks", banksRoutes);
    app.use("/api/blogs", blogsRoutes);
    app.use("/api/users", userRoutes);
    app.use("/api/wishlist", wishlistRoutes);
    app.use("/api/bookings", bookingsRoutes);
    app.use("/api/host/bookings", hostBookingsRoutes);
    app.use("/api/conversations", conversationsRoutes);
    app.use("/api/notifications", notificationsRoutes);
    app.use("/api/host/applications", hostApplicationRoutes);
    app.use("/api/host/listings", hostListingsRoutes);
    app.use("/api/host/sheet-sync", hostSheetSyncRoutes);
    app.use("/api/host/listings", hostListingImageVisionRoutes);
    app.use("/api/host/images", hostImageVisionRoutes);
    app.use("/api/host/verifications", hostVerificationsRoutes);
    app.use("/api/host", hostBankAccountRoutes);
    app.use("/api/host", hostOnboardingRoutes);
    app.use("/api/host", hostPayoutsRoutes);
    app.use("/api/ai/listings", listingImageVisionRoutes);
    app.use("/api/ai/id-card-vision", identityVisionRoutes);
    app.use("/api/ai/identity", identityVisionRoutes);
    app.use("/api/admin/images", adminImageVisionRoutes);
    app.use("/api/admin", adminRoutes);
    app.use("/api/payments", paymentsRoutes);
    app.use("/api/coupons", couponsRoutes);
    app.use("/api/reviews", reviewsRoutes);
    app.use("/api/uploads", uploadsRoutes);
    app.use("/api/listings", publicListingsRoutes);
    app.use("/api/reports", reportsRoutes);
    app.use("/api/host/reports", hostReportsRouter);
    app.use("/api/amenities", amenitiesRoutes);
    app.use("/api/v1/exchange-rates", exchangeRatesRoutes);
    app.use("/api/exchange-rates", exchangeRatesRoutes);

    app.use(notFound);
    app.use(errorHandler);

    return app;
};

const app = createApp();

export default app;
