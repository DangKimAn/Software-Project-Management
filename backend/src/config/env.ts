export type AppEnv = {
    port: number;
    nodeEnv: string;
    trustProxy: boolean | number | string;
    dbHost: string;
    dbPort: number;
    dbName: string;
    dbUser: string;
    dbPassword: string;
    dbSsl: boolean;
    dbSslCa?: string;
    jwtSecret: string;
    jwtAccessSecret: string;
    jwtRefreshSecret: string;
    tokenHashSecret: string;
    otpHashSecret: string;
    piiEncryptionKey?: string;
    cookieSecret?: string;
    googleClientId?: string;
    vnpayTmnCode?: string;
    vnpayHashSecret?: string;
    vnpayPaymentUrl: string;
    vnpayReturnUrl?: string;
    vnpayLocale: string;
    momoPaymentEnabled: boolean;
    momoPartnerCode?: string;
    momoAccessKey?: string;
    momoSecretKey?: string;
    momoEndpoint: string;
    momoRedirectUrl?: string;
    momoIpnUrl?: string;
    momoRequestType: string;
    momoLang: string;
    momoOrderExpireTimeMinutes?: number;
    momoMinAmountVnd: number;
    momoMaxAmountVnd: number;
    clientDeepLinkScheme: string;
    disbursementMode: "mock" | "payos";
    payosClientId?: string;
    payosApiKey?: string;
    payosChecksumKey?: string;
    accessTokenTtlMinutes: number;
    refreshTokenTtlDays: number;
    refreshTokenTtlMs: number;
    refreshCookieName: string;
    refreshCookiePath: string;
    refreshCookieSameSite: "lax" | "strict" | "none";
    refreshCookieSecure: boolean;
    allowRefreshTokenInBody: boolean;
    allowRefreshTokenInHeader: boolean;
    authDebugOtp: boolean;
    otpTtlMinutes: number;
    otpRateLimitWindowMinutes: number;
    otpRateLimitMax: number;
    otpResendCooldownSeconds: number;
    otpMaxAttempts: number;
    clientOrigin?: string;
    corsOrigins: string[];
    requestBodyLimit: string;
    globalRateLimitWindowMinutes: number;
    globalRateLimitMax: number;
    authRateLimitWindowMinutes: number;
    authRateLimitMax: number;
    otpRateLimitWindowMinutesOverride: number;
    otpRateLimitMaxOverride: number;
    forgotPasswordRateLimitWindowMinutes: number;
    forgotPasswordRateLimitMax: number;
    paymentCallbackRateLimitWindowMinutes: number;
    paymentCallbackRateLimitMax: number;
    mailHost?: string;
    mailPort: number;
    mailUser?: string;
    mailPassword?: string;
    mailFrom?: string;
    backupDir: string;
    backupRetentionDays: number;
    allowProductionAutoSchemaSync: boolean;
    r2AccountId?: string;
    r2AccessKeyId?: string;
    r2SecretAccessKey?: string;
    r2Bucket?: string;
    r2PublicBaseUrl?: string;
    r2PrivateAccessKeyId?: string;
    r2PrivateSecretAccessKey?: string;
    r2PrivateBucket?: string;
    r2PrivateEndpoint?: string;
    r2PrivateRegion: string;
    r2PrivateSignedUrlExpiresSeconds: number;
    openaiApiKey?: string;
    openaiVisionModel: string;
    paymentHoldMinutes: number;
    paymentExpirationSweepIntervalSeconds: number;
    allowDatabaseRootUser: boolean;
    firebaseServiceAccountPath?: string;
    firebaseServiceAccountJson?: string;
    googleSheetsSyncEnabled: boolean;
    googleServiceAccountEmail?: string;
    googleServiceAccountPrivateKey?: string;
    googleSheetsServiceAccountPath?: string;
    googleSheetsServiceAccountJson?: string;
    googleSheetsDefaultHostEditorEmail: string;
    googleSheetsSyncIntervalSeconds: number;
    googleSheetsRateLimitPerMinute: number;
    googleSheetsBulkChangeWarnThreshold: number;
    googleSheetsRequestTimeoutMs: number;
    exchangeRateEnabled: boolean;
    exchangeRateProvider: string;
    exchangeRateCacheTtlMs: number;
    exchangeRateFreshMaxAgeMs: number;
    exchangeRateMaxStaleAgeMs: number;
    exchangeRateTimeoutMs: number;
    exchangeRateSnapshotPath: string;
};

const parseNumber = (name: string, value: string | undefined, fallback: number) => {
    if (value === undefined || value === "") {
        return fallback;
    }

    const parsed = Number(value);

    if (!Number.isFinite(parsed)) {
        throw new Error(`Environment variable ${name} must be a valid number`);
    }

    return parsed;
};

function parsePositiveInteger(
    name: string,
    value: string | undefined,
    fallback: number,
): number {
    if (value === undefined || value.trim() === "") {
        return fallback;
    }

    const parsed = Number.parseInt(value, 10);

    if (!Number.isFinite(parsed) || parsed <= 0) {
        throw new Error(`${name} must be a positive integer`);
    }

    return parsed;
}

const parseOptionalPositiveInteger = (name: string, value: string | undefined) => {
    if (value === undefined || value === "") {
        return undefined;
    }

    const parsed = parseNumber(name, value, 0);

    if (!Number.isInteger(parsed) || parsed <= 0) {
        throw new Error(`Environment variable ${name} must be a positive integer`);
    }

    return parsed;
};

/**
 * Giải thuật kiểm định lược đồ URL Deep Link (`CLIENT_DEEP_LINK_SCHEME`) cho ứng dụng di động:
 * - Chuẩn hóa chữ thường và ràng buộc cú pháp RFC 3986 (`^[a-z][a-z0-9+.-]*$`),
 *   ngăn tiêm giao thức nguy hiểm (`javascript:`, `data:`, ký tự điều khiển) vào liên kết chuyển hướng.
 */
const parseDeepLinkScheme = (value: string | undefined, fallback: string) => {
    const candidate = (value?.trim() || fallback).toLowerCase();

    if (!/^[a-z][a-z0-9+.-]*$/.test(candidate) || ["javascript", "data", "vbscript", "file"].includes(candidate)) {
        throw new Error(`Environment variable CLIENT_DEEP_LINK_SCHEME has an invalid URL scheme: ${candidate}`);
    }

    return candidate;
};

const parseTrustProxy = (value: string | undefined): AppEnv["trustProxy"] => {
    if (value === undefined || value === "" || value === "false") {
        return false;
    }

    if (value === "true") {
        return 1;
    }

    const numericValue = Number(value);

    if (Number.isInteger(numericValue) && numericValue >= 0) {
        return numericValue;
    }

    return value;
};

const parseList = (value: string | undefined) =>
    (value ?? "")
        .split(",")
        .map((item) => item.trim())
        .filter(Boolean);

const parseBoolean = (name: string, value: string | undefined, fallback: boolean) => {
    if (value === undefined || value === "") {
        return fallback;
    }

    if (value === "true") {
        return true;
    }

    if (value === "false") {
        return false;
    }

    throw new Error(`Environment variable ${name} must be true or false`);
};

const parseBodyLimit = (name: string, value: string | undefined, fallback: string) => {
    const rawValue = (value?.trim() || fallback).toLowerCase();
    const match = rawValue.match(/^(\d+)(b|kb|mb)$/);

    if (!match) {
        throw new Error(`Environment variable ${name} must use a byte size such as 100kb, 1mb, or 1048576b`);
    }

    const amount = Number(match[1]);
    const unit = match[2];
    const multiplier = unit === "mb" ? 1024 * 1024 : unit === "kb" ? 1024 : 1;
    const bytes = amount * multiplier;
    const maxBytes = 10 * 1024 * 1024;

    if (!Number.isSafeInteger(bytes) || bytes <= 0 || bytes > maxBytes) {
        throw new Error(`Environment variable ${name} must be between 1 byte and 10mb`);
    }

    return rawValue;
};

const parseRefreshCookieSameSite = (value: string | undefined): AppEnv["refreshCookieSameSite"] => {
    const normalized = value?.toLowerCase();
    if (normalized === "strict" || normalized === "none") {
        return normalized;
    }

    return "lax";
};

const assertResolvedEnv = (name: string, value: string | undefined) => {
    if (!value) {
        return value;
    }

    if (value.includes("${{") || value.includes("${")) {
        throw new Error(
            `Environment variable ${name} contains an unresolved placeholder: ${value}. ` +
            `Use a real value in .env when running locally.`,
        );
    }

    return value;
};

const weakProductionSecretPattern =
    /^(change[-_]?me.*|replace[-_]?with.*|your[-_].*|test[-_].*|placeholder.*|secret|supersecretkey)$/i;

const assertProductionValue = (
    name: string,
    value: string | undefined,
    nodeEnv: string,
    options: { secret?: boolean; minLength?: number } = {},
) => {
    const resolvedValue = assertResolvedEnv(name, value);

    if (nodeEnv === "production" && !resolvedValue?.trim()) {
        throw new Error(`Missing required production environment variable: ${name}`);
    }

    if (nodeEnv === "production" && resolvedValue && options.secret) {
        const minLength = options.minLength ?? 32;

        if (resolvedValue.length < minLength || weakProductionSecretPattern.test(resolvedValue)) {
            throw new Error(`Production secret ${name} is missing a strong value`);
        }
    }

    return resolvedValue;
};

const readEnv = (...names: string[]) => {
    for (const name of names) {
        const value = process.env[name];

        if (value !== undefined) {
            const trimmed = value.trim();
            if (trimmed !== "") {
                return trimmed;
            }
        }
    }

    return undefined;
};


/**
 * Giải thuật nạp, ép kiểu và kiểm định an ninh toàn bộ biến môi trường hệ thống (`AppEnv`):
 * - Chặn biến chứa placeholder chưa giải tham chiếu (`${...}`), từ chối khóa bí mật yếu hoặc trùng nhau giữa Access/Refresh/Hash/OTP trên môi trường `production`.
 * - Cấm kết nối MySQL bằng tài khoản `root` và cấm truyền Refresh Token qua `body`/`header` ngoài môi trường phát triển nội bộ.
 */
export const getEnv = (): AppEnv => {
    const nodeEnv = process.env.NODE_ENV ?? "development";
    const jwtSecret = assertProductionValue(
        "JWT_SECRET_KEY or JWT_SECRET",
        readEnv("JWT_SECRET_KEY", "JWT_SECRET") ?? (nodeEnv === "production" ? undefined : "dev_jwt_secret_key_at_least_32_chars_long"),
        nodeEnv,
        { secret: true },
    );

    if (!jwtSecret) {
        throw new Error("Missing JWT secret");
    }

    const refreshTokenTtlDays = parsePositiveInteger(
        "REFRESH_TOKEN_TTL_DAYS",
        process.env.REFRESH_TOKEN_TTL_DAYS,
        7,
    );
    const accessTokenTtlMinutes = parsePositiveInteger(
        "ACCESS_TOKEN_TTL_MINUTES",
        process.env.ACCESS_TOKEN_TTL_MINUTES,
        15,
    );
    const otpTtlMinutes = parsePositiveInteger("OTP_TTL_MINUTES", process.env.OTP_TTL_MINUTES, 10);
    const otpRateLimitWindowMinutes = parsePositiveInteger(
        "OTP_RATE_LIMIT_WINDOW_MINUTES",
        process.env.OTP_RATE_LIMIT_WINDOW_MINUTES,
        15,
    );
    const otpRateLimitMax = parsePositiveInteger("OTP_RATE_LIMIT_MAX", process.env.OTP_RATE_LIMIT_MAX, 5);
    const otpResendCooldownSeconds = parsePositiveInteger(
        "OTP_RESEND_COOLDOWN_SECONDS",
        process.env.OTP_RESEND_COOLDOWN_SECONDS,
        60,
    );
    const otpMaxAttempts = parsePositiveInteger("OTP_MAX_ATTEMPTS", process.env.OTP_MAX_ATTEMPTS, 5);
    const clientOrigin = assertResolvedEnv("CLIENT_URL or CLIENT_ORIGIN", readEnv("CLIENT_URL", "CLIENT_ORIGIN"));
    const corsOrigins = [
        ...parseList(process.env.CORS_ORIGIN),
        ...parseList(process.env.CORS_ORIGINS),
        ...(clientOrigin ? [clientOrigin] : []),
    ].filter((value, index, values) => values.indexOf(value) === index);
    const dbHost =
        assertProductionValue(
            "MYSQLHOST",
            readEnv("MYSQLHOST", "MYSQL_HOST", "DB_HOST") ?? (nodeEnv === "production" ? undefined : "127.0.0.1"),
            nodeEnv,
        ) ?? "127.0.0.1";
    const dbName =
        assertProductionValue(
            "MYSQL_DATABASE",
            readEnv("MYSQL_DATABASE", "MYSQLDATABASE", "DB_DATABASE", "DB_NAME") ?? (nodeEnv === "production" ? undefined : "booking_room"),
            nodeEnv,
        ) ?? "booking_room";
    const dbUser =
        assertProductionValue(
            "MYSQLUSER",
            readEnv("MYSQLUSER", "MYSQL_USER", "DB_USERNAME", "DB_USER") ?? (nodeEnv === "production" ? undefined : "booking_app"),
            nodeEnv,
        ) ?? "root";
    const dbPassword =
        assertProductionValue(
            "MYSQLPASSWORD",
            readEnv("MYSQLPASSWORD", "MYSQL_PASSWORD", "DB_PASSWORD") ?? (nodeEnv === "production" ? undefined : ""),
            nodeEnv,
        ) ?? "";
    const allowDatabaseRootUser = parseBoolean(
        "ALLOW_DATABASE_ROOT_USER",
        process.env.ALLOW_DATABASE_ROOT_USER,
        false,
    );

    const paymentHoldMinutes = parsePositiveInteger(
        "PAYMENT_HOLD_MINUTES",
        process.env.PAYMENT_HOLD_MINUTES,
        15,
    );

    const paymentExpirationSweepIntervalSeconds = parsePositiveInteger(
        "PAYMENT_EXPIRATION_SWEEP_INTERVAL_SECONDS",
        process.env.PAYMENT_EXPIRATION_SWEEP_INTERVAL_SECONDS,
        30,
    );

    if (
        dbUser.toLowerCase() === "root" &&
        (!allowDatabaseRootUser || nodeEnv === "production")
    ) {
        throw new Error(
            "Database root user is not allowed. Use a dedicated MySQL user such as booking_app. " +
            "Set ALLOW_DATABASE_ROOT_USER=true only for local development, never production.",
        );
    }
    const rawAccessSecret = process.env.JWT_ACCESS_SECRET;
    const rawRefreshSecret = readEnv("JWT_REFRESH_SECRET", "REFRESH_SECRET", "REFRESH_TOKEN_SECRET");
    const rawTokenHashSecret = process.env.TOKEN_HASH_SECRET;
    const rawOtpHashSecret = process.env.OTP_HASH_SECRET;

    if (nodeEnv === "production") {
        const requiredDerivedSecrets = [
            ["JWT_ACCESS_SECRET", rawAccessSecret],
            ["JWT_REFRESH_SECRET or REFRESH_SECRET", rawRefreshSecret],
            ["TOKEN_HASH_SECRET", rawTokenHashSecret],
            ["OTP_HASH_SECRET", rawOtpHashSecret],
        ] as const;

        for (const [name, value] of requiredDerivedSecrets) {
            if (!value) {
                throw new Error(`Missing required production environment variable: ${name}`);
            }
        }

        if (rawAccessSecret === rawRefreshSecret) {
            throw new Error(
                "Invalid production security configuration: JWT_ACCESS_SECRET and JWT_REFRESH_SECRET must be distinct",
            );
        }

        if (rawTokenHashSecret === rawOtpHashSecret) {
            throw new Error(
                "Invalid production security configuration: TOKEN_HASH_SECRET and OTP_HASH_SECRET must be distinct",
            );
        }
    }

    const rawPiiEncryptionKey = readEnv("PII_ENCRYPTION_KEY");
    const piiEncryptionKey = rawPiiEncryptionKey
        ? assertProductionValue("PII_ENCRYPTION_KEY", rawPiiEncryptionKey, nodeEnv, {
            secret: true,
            minLength: 16,
        })
        : undefined;
    const cookieSecret = assertProductionValue(
        "COOKIE_SECRET",
        process.env.COOKIE_SECRET ?? (nodeEnv === "production" ? undefined : "dev_cookie_secret_at_least_32_chars_long"),
        nodeEnv,
        { secret: true },
    );
    const vnpayPaymentUrl =
        assertProductionValue(
            "VNPAY_PAYMENT_URL",
            process.env.VNPAY_PAYMENT_URL ?? (nodeEnv === "production" ? undefined : "https://sandbox.vnpayment.vn/paymentv2/vpcpay.html"),
            nodeEnv,
        ) ?? "https://sandbox.vnpayment.vn/paymentv2/vpcpay.html";
    const momoEndpoint =
        assertProductionValue(
            "MOMO_ENDPOINT",
            process.env.MOMO_ENDPOINT ?? (nodeEnv === "production" ? undefined : "https://test-payment.momo.vn/v2/gateway/api/create"),
            nodeEnv,
        ) ?? "https://test-payment.momo.vn/v2/gateway/api/create";
    const momoMinAmountVnd = parsePositiveInteger(
        "MOMO_MIN_AMOUNT_VND",
        process.env.MOMO_MIN_AMOUNT_VND,
        1000,
    );
    const momoMaxAmountVnd = parsePositiveInteger(
        "MOMO_MAX_AMOUNT_VND",
        process.env.MOMO_MAX_AMOUNT_VND,
        50_000_000,
    );

    if (momoMaxAmountVnd < momoMinAmountVnd) {
        throw new Error("MOMO_MAX_AMOUNT_VND must be greater than or equal to MOMO_MIN_AMOUNT_VND");
    }

    const clientDeepLinkScheme = parseDeepLinkScheme(
        process.env.CLIENT_DEEP_LINK_SCHEME,
        "minhthanhvilla",
    );
    const refreshCookieSecure =
        process.env.REFRESH_TOKEN_COOKIE_SECURE === "true" ||
        process.env.REFRESH_COOKIE_SECURE === "true" ||
        nodeEnv === "production";
    const refreshCookieSameSite = parseRefreshCookieSameSite(
        process.env.REFRESH_TOKEN_COOKIE_SAME_SITE ?? process.env.REFRESH_COOKIE_SAME_SITE,
    );

    if (refreshCookieSameSite === "none" && !refreshCookieSecure) {
        throw new Error("REFRESH_TOKEN_COOKIE_SAME_SITE=none requires REFRESH_TOKEN_COOKIE_SECURE=true");
    }

    const allowRefreshTokenInBody = parseBoolean(
        "ALLOW_REFRESH_TOKEN_IN_BODY",
        process.env.ALLOW_REFRESH_TOKEN_IN_BODY,
        nodeEnv === "development",
    );
    const allowRefreshTokenInHeader = parseBoolean(
        "ALLOW_REFRESH_TOKEN_IN_HEADER",
        process.env.ALLOW_REFRESH_TOKEN_IN_HEADER,
        nodeEnv === "development",
    );

    if (nodeEnv !== "development" && (allowRefreshTokenInBody || allowRefreshTokenInHeader)) {
        throw new Error(
            "Refresh tokens in request bodies or headers are allowed only in development. " +
            "Use the httpOnly refresh-token cookie.",
        );
    }

    return {
        port: parsePositiveInteger("PORT", process.env.PORT, 7000),
        nodeEnv,
        trustProxy: parseTrustProxy(process.env.TRUST_PROXY ?? (nodeEnv === "production" ? "1" : "false")),
        dbHost,
        dbPort: parsePositiveInteger("MYSQLPORT", readEnv("MYSQLPORT", "MYSQL_PORT", "DB_PORT"), 3306),
        dbName,
        dbUser,
        dbPassword,
        dbSsl: process.env.MYSQL_SSL === "true",
        dbSslCa: process.env.MYSQL_SSL_CA,
        jwtSecret,
        allowDatabaseRootUser,
        paymentHoldMinutes,
        paymentExpirationSweepIntervalSeconds,
        jwtAccessSecret: rawAccessSecret
            ? assertProductionValue("JWT_ACCESS_SECRET", rawAccessSecret, nodeEnv, {
                secret: true,
            })!
            : jwtSecret,
        jwtRefreshSecret:
            assertProductionValue("JWT_REFRESH_SECRET or REFRESH_SECRET", rawRefreshSecret, nodeEnv, {
                secret: true,
            }) ??
            `${jwtSecret}-refresh`,
        tokenHashSecret:
            assertProductionValue("TOKEN_HASH_SECRET", rawTokenHashSecret, nodeEnv, {
                secret: true,
            }) ??
            `${jwtSecret}-token-hash`,
        otpHashSecret:
            assertProductionValue("OTP_HASH_SECRET", rawOtpHashSecret, nodeEnv, {
                secret: true,
            }) ??
            `${jwtSecret}-otp-hash`,
        piiEncryptionKey,
        cookieSecret,
        googleClientId: assertResolvedEnv("GOOGLE_CLIENT_ID", process.env.GOOGLE_CLIENT_ID),
        vnpayTmnCode: assertProductionValue("VNPAY_TMN_CODE", readEnv("VNPAY_TMN_CODE"), nodeEnv),
        vnpayHashSecret: assertProductionValue("VNPAY_HASH_SECRET", readEnv("VNPAY_HASH_SECRET"), nodeEnv, {
            secret: true,
        }),
        vnpayPaymentUrl,
        vnpayReturnUrl: assertProductionValue("VNPAY_RETURN_URL", readEnv("VNPAY_RETURN_URL"), nodeEnv),
        vnpayLocale: readEnv("VNPAY_LOCALE") ?? "vn",
        accessTokenTtlMinutes,
        refreshTokenTtlDays,
        refreshTokenTtlMs: refreshTokenTtlDays * 24 * 60 * 60 * 1000,
        refreshCookieName:
            process.env.REFRESH_TOKEN_COOKIE_NAME ??
            process.env.REFRESH_COOKIE_NAME ??
            "refreshToken",
        refreshCookiePath:
            process.env.REFRESH_TOKEN_COOKIE_PATH ??
            process.env.REFRESH_COOKIE_PATH ??
            "/api/auth",
        refreshCookieSameSite,
        refreshCookieSecure,
        allowRefreshTokenInBody,
        allowRefreshTokenInHeader,
        authDebugOtp: nodeEnv === "production" ? false : parseBoolean("AUTH_DEBUG_OTP", process.env.AUTH_DEBUG_OTP, false),
        otpTtlMinutes,
        otpRateLimitWindowMinutes,
        otpRateLimitMax,
        otpResendCooldownSeconds,
        otpMaxAttempts,
        clientOrigin,
        corsOrigins,
        requestBodyLimit: parseBodyLimit("REQUEST_BODY_LIMIT", process.env.REQUEST_BODY_LIMIT, "1mb"),
        globalRateLimitWindowMinutes: parsePositiveInteger(
            "GLOBAL_RATE_LIMIT_WINDOW_MINUTES",
            process.env.GLOBAL_RATE_LIMIT_WINDOW_MINUTES,
            15,
        ),
        globalRateLimitMax: parsePositiveInteger("GLOBAL_RATE_LIMIT_MAX", process.env.GLOBAL_RATE_LIMIT_MAX, 1000),
        authRateLimitWindowMinutes: parsePositiveInteger("AUTH_RATE_LIMIT_WINDOW_MINUTES", process.env.AUTH_RATE_LIMIT_WINDOW_MINUTES, 15),
        authRateLimitMax: parsePositiveInteger("AUTH_RATE_LIMIT_MAX", process.env.AUTH_RATE_LIMIT_MAX, 30),
        otpRateLimitWindowMinutesOverride: parsePositiveInteger(
            "OTP_HTTP_RATE_LIMIT_WINDOW_MINUTES",
            process.env.OTP_HTTP_RATE_LIMIT_WINDOW_MINUTES,
            otpRateLimitWindowMinutes,
        ),
        otpRateLimitMaxOverride: parsePositiveInteger("OTP_HTTP_RATE_LIMIT_MAX", process.env.OTP_HTTP_RATE_LIMIT_MAX, otpRateLimitMax),
        forgotPasswordRateLimitWindowMinutes: parsePositiveInteger(
            "FORGOT_PASSWORD_RATE_LIMIT_WINDOW_MINUTES",
            process.env.FORGOT_PASSWORD_RATE_LIMIT_WINDOW_MINUTES,
            15,
        ),
        forgotPasswordRateLimitMax: parsePositiveInteger("FORGOT_PASSWORD_RATE_LIMIT_MAX", process.env.FORGOT_PASSWORD_RATE_LIMIT_MAX, 5),
        paymentCallbackRateLimitWindowMinutes: parsePositiveInteger(
            "PAYMENT_CALLBACK_RATE_LIMIT_WINDOW_MINUTES",
            process.env.PAYMENT_CALLBACK_RATE_LIMIT_WINDOW_MINUTES,
            5,
        ),
        paymentCallbackRateLimitMax: parsePositiveInteger("PAYMENT_CALLBACK_RATE_LIMIT_MAX", process.env.PAYMENT_CALLBACK_RATE_LIMIT_MAX, 120),
        mailHost: assertProductionValue("MAIL_HOST", process.env.MAIL_HOST, nodeEnv),
        mailPort: parsePositiveInteger("MAIL_PORT", process.env.MAIL_PORT, 587),
        mailUser: assertProductionValue("MAIL_USER", process.env.MAIL_USER, nodeEnv),
        mailPassword: assertProductionValue("MAIL_PASSWORD", process.env.MAIL_PASSWORD, nodeEnv, {
            secret: true,
            minLength: 8,
        }),
        mailFrom: assertProductionValue("MAIL_FROM", process.env.MAIL_FROM, nodeEnv),
        backupDir: process.env.BACKUP_DIR ?? "backups",
        backupRetentionDays: parsePositiveInteger(
            "BACKUP_RETENTION_DAYS",
            process.env.BACKUP_RETENTION_DAYS,
            14,
        ),
        allowProductionAutoSchemaSync: parseBoolean(
            "ALLOW_PRODUCTION_AUTO_SCHEMA_SYNC",
            process.env.ALLOW_PRODUCTION_AUTO_SCHEMA_SYNC,
            false,
        ),
        r2AccountId: assertResolvedEnv("R2_ACCOUNT_ID", process.env.R2_ACCOUNT_ID),
        r2AccessKeyId: assertResolvedEnv("R2_ACCESS_KEY_ID", process.env.R2_ACCESS_KEY_ID),
        r2SecretAccessKey: assertResolvedEnv("R2_SECRET_ACCESS_KEY", process.env.R2_SECRET_ACCESS_KEY),
        r2Bucket: assertResolvedEnv("R2_BUCKET", process.env.R2_BUCKET),
        r2PublicBaseUrl: assertResolvedEnv("R2_PUBLIC_BASE_URL", process.env.R2_PUBLIC_BASE_URL),
        r2PrivateAccessKeyId: assertResolvedEnv("R2_PRIVATE_ACCESS_KEY_ID", process.env.R2_PRIVATE_ACCESS_KEY_ID),
        r2PrivateSecretAccessKey: assertResolvedEnv(
            "R2_PRIVATE_SECRET_ACCESS_KEY",
            process.env.R2_PRIVATE_SECRET_ACCESS_KEY,
        ),
        r2PrivateBucket: assertResolvedEnv("R2_PRIVATE_BUCKET", process.env.R2_PRIVATE_BUCKET),
        r2PrivateEndpoint: assertResolvedEnv("R2_PRIVATE_ENDPOINT", process.env.R2_PRIVATE_ENDPOINT),
        r2PrivateRegion: assertResolvedEnv("R2_PRIVATE_REGION", process.env.R2_PRIVATE_REGION) ?? "auto",
        r2PrivateSignedUrlExpiresSeconds: parsePositiveInteger(
            "R2_PRIVATE_SIGNED_URL_EXPIRES_SECONDS",
            process.env.R2_PRIVATE_SIGNED_URL_EXPIRES_SECONDS,
            300,
        ),
        momoPaymentEnabled: parseBoolean(
            "MOMO_PAYMENT_ENABLED",
            process.env.MOMO_PAYMENT_ENABLED,
            false,
        ),
        momoPartnerCode: assertProductionValue("MOMO_PARTNER_CODE", process.env.MOMO_PARTNER_CODE, nodeEnv),
        momoAccessKey: assertProductionValue("MOMO_ACCESS_KEY", process.env.MOMO_ACCESS_KEY, nodeEnv),
        momoSecretKey: assertProductionValue("MOMO_SECRET_KEY", process.env.MOMO_SECRET_KEY, nodeEnv, {
            secret: true,
        }),
        momoEndpoint,
        momoRedirectUrl: assertProductionValue("MOMO_REDIRECT_URL", process.env.MOMO_REDIRECT_URL, nodeEnv),
        momoIpnUrl: assertProductionValue("MOMO_IPN_URL", process.env.MOMO_IPN_URL, nodeEnv),
        momoRequestType: process.env.MOMO_REQUEST_TYPE ?? "captureWallet",
        momoLang: process.env.MOMO_LANG ?? "vi",
        momoOrderExpireTimeMinutes: parseOptionalPositiveInteger(
            "MOMO_ORDER_EXPIRE_TIME_MINUTES",
            process.env.MOMO_ORDER_EXPIRE_TIME_MINUTES,
        ),
        momoMinAmountVnd,
        momoMaxAmountVnd,
        clientDeepLinkScheme,
        disbursementMode: (process.env.DISBURSEMENT_MODE === "payos" ? "payos" : "mock") as "mock" | "payos",
        payosClientId: process.env.PAYOS_CLIENT_ID,
        payosApiKey: process.env.PAYOS_API_KEY,
        payosChecksumKey: process.env.PAYOS_CHECKSUM_KEY,
        openaiApiKey: assertResolvedEnv("OPENAI_API_KEY", process.env.OPENAI_API_KEY),
        openaiVisionModel: assertResolvedEnv("OPENAI_VISION_MODEL", process.env.OPENAI_VISION_MODEL) ?? "gpt-4.1-mini",
        firebaseServiceAccountPath: assertResolvedEnv(
            "FIREBASE_SERVICE_ACCOUNT_PATH",
            process.env.FIREBASE_SERVICE_ACCOUNT_PATH,
        ),
        firebaseServiceAccountJson: assertResolvedEnv(
            "FIREBASE_SERVICE_ACCOUNT_JSON",
            process.env.FIREBASE_SERVICE_ACCOUNT_JSON,
        ),
        googleSheetsSyncEnabled: parseBoolean(
            "GOOGLE_SHEETS_SYNC_ENABLED",
            process.env.GOOGLE_SHEETS_SYNC_ENABLED ?? process.env.HOST_SHEET_SYNC_ENABLED,
            true,
        ),
        googleServiceAccountEmail: assertResolvedEnv(
            "GOOGLE_SERVICE_ACCOUNT_EMAIL",
            process.env.GOOGLE_SERVICE_ACCOUNT_EMAIL,
        ),
        googleServiceAccountPrivateKey: assertResolvedEnv(
            "GOOGLE_SERVICE_ACCOUNT_PRIVATE_KEY",
            process.env.GOOGLE_SERVICE_ACCOUNT_PRIVATE_KEY,
        ),
        googleSheetsServiceAccountPath: assertResolvedEnv(
            "GOOGLE_SHEETS_SERVICE_ACCOUNT_PATH",
            process.env.GOOGLE_SHEETS_SERVICE_ACCOUNT_PATH,
        ),
        googleSheetsServiceAccountJson: assertResolvedEnv(
            "GOOGLE_SHEETS_SERVICE_ACCOUNT_JSON",
            process.env.GOOGLE_SHEETS_SERVICE_ACCOUNT_JSON,
        ),
        googleSheetsDefaultHostEditorEmail:
            (assertResolvedEnv(
                "GOOGLE_SHEETS_DEFAULT_HOST_EDITOR_EMAIL",
                process.env.GOOGLE_SHEETS_DEFAULT_HOST_EDITOR_EMAIL,
            ) ?? "athanhnee@gmail.com").trim(),
        googleSheetsSyncIntervalSeconds: parsePositiveInteger(
            "GOOGLE_SHEETS_SYNC_INTERVAL_SECONDS",
            process.env.GOOGLE_SHEETS_SYNC_INTERVAL_SECONDS,
            120,
        ),
        googleSheetsRateLimitPerMinute: parsePositiveInteger(
            "GOOGLE_SHEETS_RATE_LIMIT_PER_MINUTE",
            process.env.GOOGLE_SHEETS_RATE_LIMIT_PER_MINUTE,
            45,
        ),
        googleSheetsBulkChangeWarnThreshold: parsePositiveInteger(
            "GOOGLE_SHEETS_BULK_CHANGE_WARN_THRESHOLD",
            process.env.GOOGLE_SHEETS_BULK_CHANGE_WARN_THRESHOLD,
            14,
        ),
        googleSheetsRequestTimeoutMs: parsePositiveInteger(
            "GOOGLE_SHEETS_REQUEST_TIMEOUT_MS",
            process.env.GOOGLE_SHEETS_REQUEST_TIMEOUT_MS,
            15000,
        ),
        exchangeRateEnabled: parseBoolean(
            "EXCHANGE_RATE_ENABLED",
            process.env.EXCHANGE_RATE_ENABLED,
            true,
        ),
        exchangeRateProvider: (process.env.EXCHANGE_RATE_PROVIDER ?? "frankfurter").trim() || "frankfurter",
        exchangeRateCacheTtlMs: parsePositiveInteger(
            "EXCHANGE_RATE_CACHE_TTL_MS",
            process.env.EXCHANGE_RATE_CACHE_TTL_MS,
            3 * 60 * 60 * 1000,
        ),
        exchangeRateFreshMaxAgeMs: parsePositiveInteger(
            "EXCHANGE_RATE_FRESH_MAX_AGE_MS",
            process.env.EXCHANGE_RATE_FRESH_MAX_AGE_MS,
            48 * 60 * 60 * 1000,
        ),
        exchangeRateMaxStaleAgeMs: parsePositiveInteger(
            "EXCHANGE_RATE_MAX_STALE_AGE_MS",
            process.env.EXCHANGE_RATE_MAX_STALE_AGE_MS,
            7 * 24 * 60 * 60 * 1000,
        ),
        exchangeRateTimeoutMs: parsePositiveInteger(
            "EXCHANGE_RATE_TIMEOUT_MS",
            process.env.EXCHANGE_RATE_TIMEOUT_MS,
            5000,
        ),
        exchangeRateSnapshotPath:
            (process.env.EXCHANGE_RATE_SNAPSHOT_PATH ?? "data/cache/exchange-rates.snapshot.json").trim() ||
            "data/cache/exchange-rates.snapshot.json",
    };
};
