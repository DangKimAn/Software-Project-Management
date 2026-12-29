const assert = require("node:assert/strict");
const { createHmac } = require("node:crypto");
const { after, afterEach, beforeEach, describe, it } = require("node:test");
import type { PatchEntry, Rejectable, TransactionCallback } from "./helpers/types";

process.env.NODE_ENV = "test";
process.env.JWT_SECRET_KEY = "test-secret-at-least-32-chars-long!!";
process.env.MOMO_PARTNER_CODE = "MOMO";
process.env.MOMO_ACCESS_KEY = "TEST_MOMO_ACCESS_KEY";
process.env.MOMO_SECRET_KEY = "TEST_MOMO_SECRET_KEY_VALUE_32_CHARS";
process.env.MOMO_ENDPOINT = "https://test-payment.momo.vn/v2/gateway/api/create";
process.env.MOMO_REDIRECT_URL = "http://localhost:7000/api/payments/momo/return";
process.env.MOMO_IPN_URL = "http://localhost:7000/api/payments/webhooks/momo";
process.env.MOMO_REQUEST_TYPE = "payWithMethod";
process.env.MOMO_LANG = "vi";
process.env.MOMO_MIN_AMOUNT_VND = "1000";
process.env.MOMO_MAX_AMOUNT_VND = "50000000";
process.env.CLIENT_DEEP_LINK_SCHEME = "minhthanhvilla";

const { ApiError } = require("../dist/common/api-error");
const sequelize = require("../dist/config/database").default;
const AuditLog = require("../dist/models/audit-log").default;
const Booking = require("../dist/models/booking").default;
const BookingStatusHistory = require("../dist/models/booking-status-history").default;
const Coupon = require("../dist/models/coupon").default;
const CouponRedemption = require("../dist/models/coupon-redemption").default;
const NotificationLog = require("../dist/models/notification-log").default;
const Payment = require("../dist/models/payment").default;
const PaymentTransaction = require("../dist/models/payment-transaction").default;
const Refund = require("../dist/models/refund").default;
const momoService = require("../dist/modules/payments/momo.service");
const paymentsService = require("../dist/modules/payments/payments.service");
const { momoCallbackPayloadSchema } = require("../dist/modules/payments/payments.validator");
const {
    buildPaymentReturnQueryParams,
    sendPaymentReturnResponse,
} = require("../dist/modules/payments/payment-return-response.helper");
const notificationService = require("../dist/modules/notifications/notification.service");
const hostSheetSyncService = require("../dist/modules/host-sheet-sync/host-sheet-sync.service");

const originals: PatchEntry[] = [];

const patch = (target: Record<string, unknown>, key: string, value: unknown): void => {
    originals.push([target, key, target[key]]);
    target[key] = value;
};

beforeEach(() => {
    patch(notificationService, "notifyPaymentSuccess", async () => {});
    patch(notificationService, "notifyPaymentPending", async () => {});
    patch(notificationService, "notifyPaymentExpired", async () => {});
    patch(notificationService, "notifyRefundCreated", async () => {});
    patch(BookingStatusHistory, "create", async () => ({}));
    patch(hostSheetSyncService, "enqueueHostSheetSyncJobSafe", async () => {});
});

afterEach(() => {
    while (originals.length > 0) {
        const [target, key, value] = originals.pop()!;
        target[key] = value;
    }
});

after(async () => {
    try {
        await sequelize.close();
    } catch {
        // ignore
    }
});

const buildBooking = (overrides: Record<string, unknown> = {}) => ({
    bookingId: 9101,
    listingId: 801,
    guestUserId: 201,
    hostUserId: 101,
    status: "pending_payment",
    totalAmount: 2300000,
    discountAmount: 100000,
    couponId: 7,
    currency: "VND",
    paidAt: null,
    lockedUntil: new Date(Date.now() + 10 * 60 * 1000),
    async save() {
        return this;
    },
    ...overrides,
});

const buildMomoPayment = (overrides: Record<string, unknown> = {}) => ({
    paymentId: 9901,
    bookingId: 9101,
    userId: 201,
    amount: 2300000,
    currency: "VND",
    method: "momo",
    status: "pending",
    provider: "momo",
    providerTxnRef: "TPV9901_1798342477000_a1b2c3",
    providerTransactionNo: null,
    providerResponseCode: null,
    providerPayload: null,
    paidAt: null,
    failedAt: null,
    expiresAt: new Date(Date.now() + 10 * 60 * 1000),
    createdAt: new Date("2026-05-10T00:00:00.000Z"),
    updatedAt: new Date("2026-05-10T00:00:00.000Z"),
    async save() {
        return this;
    },
    ...overrides,
});

const signMomoCallback = (payload: Record<string, string>) => {
    const signatureFields = [
        "amount",
        "extraData",
        "message",
        "orderId",
        "orderInfo",
        "orderType",
        "partnerCode",
        "payType",
        "requestId",
        "responseTime",
        "resultCode",
        "transId",
    ];
    const params: Record<string, string> = {
        accessKey: process.env.MOMO_ACCESS_KEY!,
    };

    for (const key of signatureFields) {
        if (payload[key] !== undefined) {
            params[key] = payload[key];
        }
    }

    const raw = Object.keys(params)
        .sort()
        .map((key) => `${key}=${params[key]}`)
        .join("&");

    return createHmac("sha256", process.env.MOMO_SECRET_KEY!).update(raw, "utf8").digest("hex");
};

const buildMomoCallback = (overrides: Record<string, string> = {}) => {
    const unsigned: Record<string, string> = {
        partnerCode: "MOMO",
        orderId: "TPV9901_1798342477000_a1b2c3",
        requestId: "TPV9901_1798342477000_a1b2c3_REQ",
        amount: "2300000",
        orderInfo: "Thanh toan booking 9101",
        orderType: "momo_wallet",
        transId: "4123456789",
        resultCode: "0",
        message: "Thanh cong.",
        payType: "napas",
        responseTime: String(Date.now()),
        extraData: Buffer.from(JSON.stringify({ paymentId: 9901, bookingId: 9101 }), "utf8").toString("base64"),
        ...overrides,
    };

    return {
        ...unsigned,
        signature: signMomoCallback(unsigned),
    };
};

const assertRejectsApiError = async (fn: Rejectable, statusCode: number): Promise<void> => {
    await assert.rejects(fn, (error: unknown) => {
        assert.equal(error instanceof ApiError, true);
        assert.equal((error as { statusCode: number }).statusCode, statusCode);
        return true;
    });
};

describe("MoMo Sandbox payment integration, callbacks, and safety invariants", () => {
    it("verifies valid MoMo HMAC-SHA256 signatures and rejects tampered payloads", () => {
        const callback = buildMomoCallback();

        assert.equal(momoService.verifyMomoPayload(callback), true);
        assert.equal(momoService.verifyMomoPayload({ ...callback, amount: "1" }), false);
        assert.equal(momoService.verifyMomoPayload({ ...callback, signature: "not-hex" }), false);
        assert.equal(momoService.verifyMomoPayload({ ...callback, signature: "" }), false);
    });

    it("generates unique MoMo orderIds with TPV prefix to avoid shared sandbox collisions", () => {
        const first = momoService.buildMomoOrderId(907);
        const second = momoService.buildMomoOrderId(907);

        assert.match(first, /^TPV907_\d+_[0-9a-f]{6}$/);
        assert.match(second, /^TPV907_\d+_[0-9a-f]{6}$/);
        assert.notEqual(first, second);
        assert.ok(first.length <= 50, "MoMo orderId must remain within 50-character limit");
    });

    it("rejects out-of-range MoMo amounts before calling the gateway and builds signed create payload", async () => {
        let fetchCalled = false;
        const capturedRequests: Array<Record<string, unknown>> = [];

        patch(globalThis as unknown as Record<string, unknown>, "fetch", async (_url: string, init?: { body?: string }) => {
            fetchCalled = true;
            capturedRequests.push(JSON.parse(String(init?.body ?? "{}")));
            return {
                ok: true,
                status: 200,
                async json() {
                    return {
                        resultCode: 0,
                        message: "Thanh cong.",
                        payUrl: "https://test-payment.momo.vn/v2/gateway/pay?t=mock",
                    };
                },
            };
        });

        await assertRejectsApiError(
            () =>
                momoService.buildMomoPaymentUrl({
                    booking: buildBooking({ totalAmount: 500 }),
                    payment: buildMomoPayment({ amount: 500 }),
                }),
            400,
        );
        await assertRejectsApiError(
            () =>
                momoService.buildMomoPaymentUrl({
                    booking: buildBooking({ totalAmount: 60_000_000 }),
                    payment: buildMomoPayment({ amount: 60_000_000 }),
                }),
            400,
        );
        assert.equal(fetchCalled, false, "Out-of-range amounts must fail locally before calling MoMo");

        const created = await momoService.buildMomoPaymentUrl({
            booking: buildBooking(),
            payment: buildMomoPayment(),
        });

        const capturedRequestBody = capturedRequests[0] as
            | Record<string, unknown>
            | undefined;
        assert.equal(fetchCalled, true);
        assert.equal(created.paymentUrl, "https://test-payment.momo.vn/v2/gateway/pay?t=mock");
        assert.match(created.txnRef, /^TPV9901_\d+_[0-9a-f]{6}$/);
        assert.equal(created.requestId, `${created.txnRef}_REQ`);
        assert.equal(capturedRequestBody?.requestType, "payWithMethod");
        assert.equal(capturedRequestBody?.orderId, created.txnRef);
        assert.equal(capturedRequestBody?.amount, 2300000);
    });

    it("hides MoMo from payment methods and blocks creating MoMo payments by default, and exposes it when MOMO_PAYMENT_ENABLED=true", async () => {
        const previousFlag = process.env.MOMO_PAYMENT_ENABLED;
        try {
            delete process.env.MOMO_PAYMENT_ENABLED;
            const hiddenAvailability = paymentsService.getPaymentMethodAvailability();
            assert.equal(
                hiddenAvailability.items.find((item: { method: string }) => item.method === "momo"),
                undefined,
            );

            await assertRejectsApiError(
                () =>
                    paymentsService.createPayment(
                        { id: "201", roles: ["guest"] },
                        { bookingId: 9101, method: "momo" },
                    ),
                400,
            );

            process.env.MOMO_PAYMENT_ENABLED = "true";
            const enabledAvailability = paymentsService.getPaymentMethodAvailability();
            const momoItem = enabledAvailability.items.find((item: { method: string }) => item.method === "momo");

            assert.ok(momoItem);
            assert.equal(momoItem.available, true);
            assert.equal(momoItem.minAmount, 1000);
            assert.equal(momoItem.maxAmount, 50_000_000);
        } finally {
            if (previousFlag === undefined) {
                delete process.env.MOMO_PAYMENT_ENABLED;
            } else {
                process.env.MOMO_PAYMENT_ENABLED = previousFlag;
            }
        }
    });

    it("returns MoMo webhook protocol error codes for invalid signature, unknown order, and amount mismatch", async () => {
        const payment = buildMomoPayment();
        patch(AuditLog, "create", async () => ({}));

        const invalidSignature = await paymentsService.processMomoWebhook({
            ...buildMomoCallback(),
            signature: "invalid-signature",
        });
        assert.deepEqual(invalidSignature, { resultCode: 97, message: "Invalid signature" });

        patch(Payment, "findOne", async () => null);
        const notFound = await paymentsService.processMomoWebhook(buildMomoCallback());
        assert.deepEqual(notFound, { resultCode: 1, message: "Order not found" });

        patch(Payment, "findOne", async () => payment);
        const wrongAmount = await paymentsService.processMomoWebhook(buildMomoCallback({ amount: "1000" }));
        assert.deepEqual(wrongAmount, { resultCode: 4, message: "Invalid amount" });
        assert.equal(payment.status, "pending");
    });

    it("processes duplicate MoMo webhook callbacks idempotently", async () => {
        const payment = buildMomoPayment();
        const booking = buildBooking();
        let redemptionCreated = 0;
        let redemptionExists = false;
        let couponUsageIncremented = 0;
        let paymentSaves = 0;
        let bookingSaves = 0;
        let paymentTransactionSaves = 0;
        let successNotifications = 0;
        const paymentTransaction = {
            paymentId: 9901,
            bookingId: 9101,
            provider: "momo",
            providerTxnRef: payment.providerTxnRef,
            providerTransactionNo: null,
            transactionType: "payment",
            status: "pending",
            amount: 2300000,
            currency: "VND",
            rawPayloadJson: null,
            processedAt: null,
            async save() {
                paymentTransactionSaves += 1;
                return this;
            },
        };

        patch(notificationService, "notifyPaymentSuccess", async () => {
            successNotifications += 1;
        });
        patch(sequelize, "transaction", async (callback: TransactionCallback) =>
            callback({ LOCK: { UPDATE: "UPDATE" } }),
        );
        patch(Payment, "findOne", async (options: { where?: Record<string, unknown>; providerTxnRef?: string } = {}) => {
            const where = options.where ?? {};
            if (where.providerTxnRef === payment.providerTxnRef || options.providerTxnRef === payment.providerTxnRef) {
                return payment;
            }
            return null;
        });
        patch(Booking, "findOne", async () => booking);
        patch(payment, "save", async () => {
            paymentSaves += 1;
            return payment;
        });
        patch(booking, "save", async () => {
            bookingSaves += 1;
            return booking;
        });
        patch(PaymentTransaction, "findOne", async () => paymentTransaction);
        patch(CouponRedemption, "findOne", async () => (redemptionExists ? { id: 1 } : null));
        patch(CouponRedemption, "create", async () => {
            redemptionCreated += 1;
            redemptionExists = true;
            return { id: 1 };
        });
        patch(Coupon, "findOne", async () => ({ couponId: 7, deletedAt: null }));
        patch(Coupon, "increment", async () => {
            couponUsageIncremented += 1;
        });
        patch(AuditLog, "create", async () => ({}));

        const payload = buildMomoCallback();
        const first = await paymentsService.processMomoWebhook(payload);
        const second = await paymentsService.processMomoWebhook(payload);

        assert.deepEqual(first, { resultCode: 0, message: "Success" });
        assert.deepEqual(second, { resultCode: 0, message: "Success" });
        assert.equal(payment.status, "paid");
        assert.equal(booking.status, "paid");
        assert.equal(redemptionCreated, 1);
        assert.equal(couponUsageIncremented, 1);
        assert.equal(successNotifications, 1);
        assert.equal(paymentSaves, 1);
        assert.equal(bookingSaves, 1);
        assert.equal(paymentTransactionSaves, 1);
        assert.equal(paymentTransaction.providerTransactionNo, "4123456789");
        assert.equal(paymentTransaction.status, "succeeded");
    });

    it("handles consecutive cancelled MoMo callbacks with transId='0' without 409 conflict", async () => {
        const paymentA = buildMomoPayment({
            paymentId: 9910,
            bookingId: 9110,
            providerTxnRef: "TPV9910_1798342477001_aa11bb",
        });
        const paymentB = buildMomoPayment({
            paymentId: 9911,
            bookingId: 9111,
            providerTxnRef: "TPV9911_1798342477002_cc22dd",
        });
        const bookingsById = new Map<number, ReturnType<typeof buildBooking>>([
            [9110, buildBooking({ bookingId: 9110 })],
            [9111, buildBooking({ bookingId: 9111 })],
        ]);
        const paymentsByRef = new Map<string, ReturnType<typeof buildMomoPayment>>([
            [paymentA.providerTxnRef, paymentA],
            [paymentB.providerTxnRef, paymentB],
        ]);
        const transactions: Array<Record<string, unknown>> = [
            {
                paymentId: 9910,
                bookingId: 9110,
                provider: "momo",
                providerTxnRef: paymentA.providerTxnRef,
                providerTransactionNo: null,
                transactionType: "payment",
                status: "pending",
                amount: 2300000,
                currency: "VND",
                rawPayloadJson: null,
                processedAt: null,
                async save() {
                    return this;
                },
            },
            {
                paymentId: 9911,
                bookingId: 9111,
                provider: "momo",
                providerTxnRef: paymentB.providerTxnRef,
                providerTransactionNo: null,
                transactionType: "payment",
                status: "pending",
                amount: 2300000,
                currency: "VND",
                rawPayloadJson: null,
                processedAt: null,
                async save() {
                    return this;
                },
            },
        ];

        patch(sequelize, "transaction", async (callback: TransactionCallback) =>
            callback({ LOCK: { UPDATE: "UPDATE" } }),
        );
        patch(Payment, "findOne", async (options: { where?: Record<string, unknown>; providerTxnRef?: string } = {}) => {
            const ref = String(options.where?.providerTxnRef ?? options.providerTxnRef ?? "");
            return paymentsByRef.get(ref) ?? null;
        });
        patch(Booking, "findOne", async (options: { where?: { bookingId?: number } } = {}) => {
            return bookingsById.get(Number(options.where?.bookingId)) ?? null;
        });
        patch(PaymentTransaction, "findOne", async (options: { where?: Record<string, unknown> } = {}) => {
            const where = options.where ?? {};
            if (where.providerTransactionNo !== undefined) {
                return (
                    transactions.find(
                        (tx) =>
                            tx.provider === where.provider &&
                            tx.transactionType === where.transactionType &&
                            tx.providerTransactionNo === where.providerTransactionNo,
                    ) ?? null
                );
            }
            if (where.providerTxnRef !== undefined) {
                return transactions.find((tx) => tx.providerTxnRef === where.providerTxnRef) ?? null;
            }
            return null;
        });
        patch(AuditLog, "create", async () => ({}));

        const cancelA = await paymentsService.processMomoReturn(
            buildMomoCallback({
                orderId: paymentA.providerTxnRef,
                requestId: `${paymentA.providerTxnRef}_REQ`,
                resultCode: "1006",
                transId: "0",
                payType: "",
                message: "Giao dich bi tu choi boi nguoi dung.",
            }),
        );
        const cancelB = await paymentsService.processMomoReturn(
            buildMomoCallback({
                orderId: paymentB.providerTxnRef,
                requestId: `${paymentB.providerTxnRef}_REQ`,
                resultCode: "1006",
                transId: "0",
                payType: "",
                message: "Giao dich bi tu choi boi nguoi dung.",
            }),
        );

        assert.equal(cancelA.paymentStatus, "cancelled");
        assert.equal(cancelB.paymentStatus, "cancelled");
        assert.equal(paymentA.providerTransactionNo, null);
        assert.equal(paymentB.providerTransactionNo, null);
        assert.equal(transactions[0].providerTransactionNo, null);
        assert.equal(transactions[1].providerTransactionNo, null);
    });

    it("creates a single refund for late MoMo payment after booking hold expired", async () => {
        const payment = buildMomoPayment({
            expiresAt: new Date("2026-05-10T00:00:00.000Z"),
        });
        const booking = buildBooking({
            status: "payment_expired",
            lockedUntil: null,
            cancellationReason: "PAYMENT_EXPIRED",
        });
        let refundCreated = 0;
        let refundExists = false;
        const paymentTransaction = {
            paymentId: 9901,
            bookingId: 9101,
            provider: "momo",
            providerTxnRef: payment.providerTxnRef,
            providerTransactionNo: null,
            transactionType: "payment",
            status: "pending",
            amount: 2300000,
            currency: "VND",
            rawPayloadJson: null,
            processedAt: null,
            async save() {
                return this;
            },
        };

        patch(sequelize, "transaction", async (callback: TransactionCallback) =>
            callback({ LOCK: { UPDATE: "UPDATE" } }),
        );
        patch(Payment, "findOne", async (options: { where?: Record<string, unknown>; providerTxnRef?: string } = {}) => {
            const ref = String(options.where?.providerTxnRef ?? options.providerTxnRef ?? "");
            return ref === payment.providerTxnRef ? payment : null;
        });
        patch(Booking, "findOne", async () => booking);
        patch(PaymentTransaction, "findOne", async () => paymentTransaction);
        patch(Refund, "findOne", async () => (refundExists ? { refundId: 88 } : null));
        patch(Refund, "create", async () => {
            refundCreated += 1;
            refundExists = true;
            return { refundId: 88 };
        });
        patch(NotificationLog, "create", async () => ({ notificationLogId: 1 }));
        patch(AuditLog, "create", async () => ({}));

        const result = await paymentsService.processMomoReturn(buildMomoCallback());

        assert.equal(result.paymentStatus, "paid");
        assert.equal(result.paymentResultStatus, "refund_pending");
        assert.equal(result.requiresRefund, true);
        assert.equal(result.refundStatus, "pending");
        assert.equal(booking.status, "payment_expired");
        assert.equal(refundCreated, 1);
    });

    it("preserves raw callback whitespace in momoCallbackPayloadSchema and formats return responses by client type", () => {
        const rawMessage = "Thanh cong. ";
        const parsed = momoCallbackPayloadSchema.safeParse(buildMomoCallback({ message: rawMessage }));
        assert.equal(parsed.success, true);
        if (parsed.success) {
            assert.equal(parsed.data.message, rawMessage);
        }

        const sampleResult = {
            paymentId: 9901,
            bookingId: 9101,
            method: "momo",
            paymentStatus: "paid",
            paymentResultStatus: "paid",
            amount: 2300000,
            requiresRefund: false,
            refundStatus: null,
        };

        const queryParams = buildPaymentReturnQueryParams(sampleResult);
        assert.equal(queryParams.get("method"), "momo");
        assert.equal(queryParams.get("paymentId"), "9901");
        assert.equal(queryParams.get("status"), "paid");

        const prevClientOrigin = process.env.CLIENT_ORIGIN;
        try {
            process.env.CLIENT_ORIGIN = "http://localhost:5173";
            let redirectedUrl: string | null = null;
            sendPaymentReturnResponse(
                { accepts: () => "html", get: () => "text/html" } as never,
                {
                    redirect(url: string) {
                        redirectedUrl = url;
                        return this;
                    },
                } as never,
                sampleResult,
            );
            assert.equal(
                redirectedUrl,
                "http://localhost:5173/#/thanh-toan/ket-qua?paymentId=9901&bookingId=9101&method=momo&status=paid&amount=2300000",
            );

            let mobileHtmlStatus = 0;
            let mobileHtmlBody = "";
            sendPaymentReturnResponse(
                {
                    accepts: () => "html",
                    get: (header: string) =>
                        header.toLowerCase() === "user-agent"
                            ? "Mozilla/5.0 (Linux; Android 14; SM-A556E) AppleWebKit/537.36 Mobile Safari/537.36"
                            : "text/html,application/xhtml+xml",
                } as never,
                {
                    status(code: number) {
                        mobileHtmlStatus = code;
                        return this;
                    },
                    type() {
                        return this;
                    },
                    send(body: string) {
                        mobileHtmlBody = body;
                        return this;
                    },
                } as never,
                sampleResult,
            );
            assert.equal(mobileHtmlStatus, 200);
            assert.match(mobileHtmlBody, /minhthanhvilla:\/\/thanh-toan\/ket-qua\?/);

            delete process.env.CLIENT_ORIGIN;
            let htmlStatus = 0;
            let htmlType = "";
            let htmlBody = "";
            sendPaymentReturnResponse(
                { accepts: () => "html", get: () => "text/html,application/xhtml+xml" } as never,
                {
                    status(code: number) {
                        htmlStatus = code;
                        return this;
                    },
                    type(contentType: string) {
                        htmlType = contentType;
                        return this;
                    },
                    send(body: string) {
                        htmlBody = body;
                        return this;
                    },
                } as never,
                sampleResult,
            );
            assert.equal(htmlStatus, 200);
            assert.equal(htmlType, "html");
            assert.match(htmlBody, /minhthanhvilla:\/\/thanh-toan\/ket-qua\?/);
            assert.equal(htmlBody.includes("<script"), false);

            let jsonStatus = 0;
            const jsonPayloads: Array<Record<string, unknown>> = [];
            sendPaymentReturnResponse(
                { accepts: () => "json", get: () => "application/json" } as never,
                {
                    status(code: number) {
                        jsonStatus = code;
                        return this;
                    },
                    json(body: Record<string, unknown>) {
                        jsonPayloads.push(body);
                        return this;
                    },
                } as never,
                sampleResult,
            );
            const firstJsonPayload = jsonPayloads[0] as
                | Record<string, unknown>
                | undefined;
            assert.equal(jsonStatus, 200);
            assert.equal(firstJsonPayload?.success, true);
        } finally {
            if (prevClientOrigin === undefined) {
                delete process.env.CLIENT_ORIGIN;
            } else {
                process.env.CLIENT_ORIGIN = prevClientOrigin;
            }
        }
    });
});

export {};
