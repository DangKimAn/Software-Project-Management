/**
 * Định tuyến HTTP xem nhật ký hệ thống cho Quản trị viên (`/api/admin/logs`):
 * - Yêu cầu JWT hợp lệ (`authenticate`) và quyền `admin` (`requireRole("admin")`).
 */

import express from "express";

import { asyncHandler } from "../../common/async-handler";
import { sendSuccess } from "../../common/http";
import { authenticate } from "../../middlewares/authenticate.middleware";
import { requireRole } from "../../middlewares/require-role.middleware";
import { listAdminSystemLogs } from "./admin-logs.service";

const router = express.Router();

router.use(authenticate, requireRole("admin"));

router.get(
    "/",
    asyncHandler(async (req, res) => {
        const type = typeof req.query.type === "string" ? req.query.type : "all";
        const search = typeof req.query.search === "string" ? req.query.search : "";
        const page = typeof req.query.page === "string" ? Number(req.query.page) : 1;
        const limit = typeof req.query.limit === "string" ? Number(req.query.limit) : 20;
        const sort = req.query.sort === "asc" ? "asc" : "desc";

        const data = await listAdminSystemLogs({ type, search, page, limit, sort });
        return sendSuccess(res, { data });
    }),
);

export default router;
