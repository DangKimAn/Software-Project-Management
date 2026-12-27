import { pipeline, Readable } from "node:stream";
import type { RequestHandler } from "express";

import { ApiError } from "../../common/api-error";
import { asyncHandler } from "../../common/async-handler";
import { sendSuccess } from "../../common/http";
import { assertValidRequest, getValidatedBody } from "../../common/validation";
import { logger } from "../../config/logger";
import {
    createPresignedUploadUrl as createUploadUrl,
    getPublicR2Object,
    type PresignUploadInput,
    uploadBufferToR2,
    type UploadFolder,
} from "./uploads.service";

/**
 * Điểm cuối điều khiển cấp chữ ký tải tệp Presigned URL lên kho công khai Cloudflare R2 sau khi xác thực kích thước và định dạng ảnh.
 */
export const createPresignedUploadUrl: RequestHandler = asyncHandler(async (req, res) => {
    assertValidRequest(req);

    const payload = getValidatedBody<PresignUploadInput>(req);
    const result = await createUploadUrl(
        {
            userId: req.user!.id,
            isAdmin: req.user!.roles.includes("admin"),
            isHost: req.user!.roles.includes("host"),
        },
        payload,
    );

    return sendSuccess(res, {
        data: result,
    });
});

export const uploadDirectFile: RequestHandler = asyncHandler(async (req, res) => {
    if (!req.file) {
        throw new ApiError(400, "No file uploaded");
    }

    const folder = (req.body.folder as UploadFolder) || "chat";
    const rawListingId = req.body.listingId;
    const parsedListingId =
        rawListingId !== undefined && rawListingId !== null && String(rawListingId).trim() !== ""
            ? Number(rawListingId)
            : null;
    if (parsedListingId !== null && (!Number.isInteger(parsedListingId) || parsedListingId < 1)) {
        throw new ApiError(422, "listingId must be a positive integer");
    }

    const result = await uploadBufferToR2({
        userId: req.user!.id,
        actor: {
            userId: req.user!.id,
            isAdmin: req.user!.roles.includes("admin"),
            isHost: req.user!.roles.includes("host"),
        },
        listingId: parsedListingId,
        buffer: req.file.buffer,
        filename: req.file.originalname,
        contentType: req.file.mimetype,
        folder,
    });

    return sendSuccess(res, {
        statusCode: 201,
        message: "File uploaded successfully to R2",
        data: result,
    });
});

export const proxyPublicR2Object: RequestHandler = asyncHandler(async (req, res) => {
    const rawParam = (req.params as Record<string, unknown>).key;
    const objectKey = Array.isArray(rawParam) ? rawParam.join("/") : String(rawParam ?? "");
    const rangeHeader = typeof req.headers.range === "string" ? req.headers.range : undefined;

    const obj = await getPublicR2Object(objectKey, rangeHeader);

    res.setHeader("X-Content-Type-Options", "nosniff");
    res.setHeader("Cross-Origin-Resource-Policy", "cross-origin");
    res.setHeader("Cache-Control", "public, max-age=3600");
    res.setHeader("Accept-Ranges", obj.acceptRanges);
    res.setHeader("Content-Type", obj.contentType);
    if (obj.contentLength !== undefined) {
        res.setHeader("Content-Length", String(obj.contentLength));
    }
    if (obj.contentRange) {
        res.setHeader("Content-Range", obj.contentRange);
    }
    if (obj.etag) {
        res.setHeader("ETag", obj.etag);
    }

    res.status(obj.statusCode);

    if (obj.body instanceof Readable) {
        // Giải thuật truyền tải luồng an toàn qua `stream.pipeline`:
        // Tự động hủy luồng nguồn khi client đóng kết nối sớm và bắt lỗi stream để không làm sập tiến trình Node.js.
        pipeline(obj.body, res, (err) => {
            if (err && (err as NodeJS.ErrnoException).code !== "ERR_STREAM_PREMATURE_CLOSE") {
                logger.warn("Public R2 stream pipeline failed", {
                    objectKey,
                    error: err.message,
                });
            }
        });
        return;
    }

    if (obj.body && typeof (obj.body as { transformToByteArray?: () => Promise<Uint8Array> }).transformToByteArray === "function") {
        const bytes = await (obj.body as { transformToByteArray: () => Promise<Uint8Array> }).transformToByteArray();
        res.send(Buffer.from(bytes));
        return;
    }

    res.end();
});
