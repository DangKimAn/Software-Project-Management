import "dotenv/config";

import fs from "node:fs";
import path from "node:path";
import dotenv from "dotenv";
import { GetBucketCorsCommand, PutBucketCorsCommand, S3Client } from "@aws-sdk/client-s3";

import { getEnv } from "../config/env";

const loadRootEnvIfNeeded = () => {
    if (process.env.R2_BUCKET && process.env.R2_ACCOUNT_ID) {
        return;
    }
    const parentEnvPath = path.resolve(process.cwd(), "../.env");
    if (fs.existsSync(parentEnvPath)) {
        dotenv.config({ path: parentEnvPath });
    }
};

/**
 * Cấu hình CORS cho bucket công khai Cloudflare R2 để Flutter Web có thể:
 * - Tải ảnh và phát audio/voice chat trực tiếp qua GET/HEAD (kèm Range header).
 * - Tải tệp lên bằng Presigned URL qua PUT.
 */
const main = async () => {
    loadRootEnvIfNeeded();
    const env = getEnv();

    const accountId = env.r2AccountId;
    const accessKeyId = env.r2AccessKeyId;
    const secretAccessKey = env.r2SecretAccessKey;
    const bucket = env.r2Bucket;

    if (!accountId || !accessKeyId || !secretAccessKey || !bucket) {
        throw new Error(
            "Missing required R2 configuration (R2_ACCOUNT_ID, R2_ACCESS_KEY_ID, R2_SECRET_ACCESS_KEY, R2_BUCKET).",
        );
    }

    const client = new S3Client({
        region: "auto",
        endpoint: `https://${accountId}.r2.cloudflarestorage.com`,
        credentials: {
            accessKeyId,
            secretAccessKey,
        },
    });

    const allowedOrigins = Array.from(
        new Set([
            "*",
            ...env.corsOrigins.filter((origin) => origin && origin !== "*"),
        ]),
    );

    const corsRules = [
        {
            AllowedOrigins: allowedOrigins,
            AllowedMethods: ["GET", "HEAD", "PUT"],
            AllowedHeaders: ["*"],
            ExposeHeaders: [
                "ETag",
                "Content-Length",
                "Content-Range",
                "Accept-Ranges",
                "Content-Type",
            ],
            MaxAgeSeconds: 3600,
        },
    ];

    await client.send(
        new PutBucketCorsCommand({
            Bucket: bucket,
            CORSConfiguration: {
                CORSRules: corsRules,
            },
        }),
    );

    const verified = await client.send(
        new GetBucketCorsCommand({
            Bucket: bucket,
        }),
    );

    console.log(`Updated CORS rules for R2 bucket "${bucket}":`);
    console.log(JSON.stringify(verified.CORSRules, null, 2));
};

main().catch((error) => {
    console.error("Failed to configure R2 CORS:", error);
    process.exit(1);
});
