export {};

process.env.TZ = "UTC";
process.env.NODE_ENV = "test";
process.env.JWT_SECRET_KEY = "test-secret-at-least-32-chars-long!!";
process.env.JWT_SECRET = "test-secret-at-least-32-chars-long!!";
process.env.DISBURSEMENT_MODE = "mock";

const assert = require("node:assert/strict");
const { describe, it } = require("node:test");

const { executeDisbursement } = require("../dist/modules/disbursement/disbursement.service");
const {
    disburseHostPayout,
    requestHostPayout,
    cancelHostPayout,
    getAdminTreasuryBalance,
    createHostPayout,
    approveHostPayout,
} = require("../dist/modules/payouts/payouts.service");
const { approveAndDisburseRefund, rejectRefund } = require("../dist/modules/refunds/refunds.service");
const HostPayoutBatch = require("../dist/models/host-payout-batch").default;
const HostPayoutBookingItem = require("../dist/models/host-payout-booking-item").default;
const PayoutAccount = require("../dist/models/payout-account").default;
const Refund = require("../dist/models/refund").default;
const sequelize = require("../dist/config/database").default || require("../dist/config/database").sequelize;

describe("Disbursement & Refund Mock Engine Unit Tests", () => {
    it("executeDisbursement generates FT_NAPAS reference in mock mode", async () => {
        const result = await executeDisbursement({
            targetType: "host_payout",
            targetId: 999,
            bankCode: "MBBANK",
            accountNumber: "0987654321",
            accountName: "NGUYEN VAN A",
            amount: 2500000,
            currency: "VND",
            description: "Chi tra thu nghiem",
        });

        assert.equal(result.success, true);
        assert.equal(result.provider, "mock");
        assert.match(result.transferReference, /^FT_NAPAS_\d+_\d+$/);
        assert.ok(result.transferredAt instanceof Date);
    });

    it("disburseHostPayout successfully transitions batch to paid with transferReference", async () => {
        // Mock Payout Batch
        const mockPayout = {
            payoutId: 101,
            hostId: 202,
            payoutAccountId: 303,
            amount: 5000000,
            currency: "VND",
            status: "approved",
            approvedByUserId: 1,
            approvedAt: new Date(),
            paidAt: null,
            paidByUserId: null,
            transferReference: null,
            save: async () => {},
        };

        const mockAccount = {
            payoutAccountId: 303,
            userId: 202,
            bankName: "Techcombank",
            bankCode: "TCB",
            accountNumber: "1903456789",
            accountName: "TRAN VAN B",
        };

        const origFindByPk = HostPayoutBatch.findByPk;
        const origFindOne = PayoutAccount.findOne;
        const origBookingItemFindAll = HostPayoutBookingItem.findAll;
        const origQuery = sequelize.query;
        const origTransaction = sequelize.transaction;

        HostPayoutBatch.findByPk = async (id: number) => (id === 101 ? mockPayout : null);
        PayoutAccount.findOne = async () => mockAccount;
        HostPayoutBookingItem.findAll = async () => [
            { payoutId: 101, bookingDetailId: 901, hostAmount: "5000000" },
        ];
        sequelize.query = async () => [
            {
                bookingId: 901,
                bookingDetailId: 901,
                listingId: 11,
                hostId: 202,
                bookingStatus: "completed",
                paymentStatus: "paid",
                listingTitle: "Villa Test",
                totalAmount: "5555556",
                currency: "VND",
                serviceFeeAmount: "555556",
                hostAmount: "5000000",
                pendingRefundCount: 0,
            },
        ];
        sequelize.transaction = async (cb: any) => cb({ LOCK: { UPDATE: "UPDATE" } });

        try {
            const result = await disburseHostPayout({
                payoutId: 101,
                actorUserId: 2,
            });

            assert.equal(result.payout.status, "paid");
            assert.match(result.payout.transferReference, /^FT_NAPAS_/);
            assert.equal(result.payout.paidByUserId, 2);
            assert.ok(result.payout.paidAt);
            assert.equal(result.disbursement.success, true);
        } finally {
            HostPayoutBatch.findByPk = origFindByPk;
            PayoutAccount.findOne = origFindOne;
            HostPayoutBookingItem.findAll = origBookingItemFindAll;
            sequelize.query = origQuery;
            sequelize.transaction = origTransaction;
        }
    });

    it("disburseHostPayout fails safe if booking items amount does not match payout amount", async () => {
        const mockPayout = {
            payoutId: 102,
            hostId: 202,
            payoutAccountId: 303,
            amount: 5000000,
            currency: "VND",
            status: "approved",
            approvedByUserId: 1,
            approvedAt: new Date(),
            paidAt: null,
            paidByUserId: null,
            transferReference: null,
            save: async () => {},
        };

        const mockAccount = {
            payoutAccountId: 303,
            userId: 202,
            bankName: "Techcombank",
            bankCode: "TCB",
            accountNumber: "1903456789",
            accountName: "TRAN VAN B",
        };

        const mockItems = [
            { payoutId: 102, bookingDetailId: 888, hostAmount: 3000000 },
        ];

        const origFindByPk = HostPayoutBatch.findByPk;
        const origFindOne = PayoutAccount.findOne;
        const origBookingItemFindAll = HostPayoutBookingItem.findAll;
        const origTransaction = sequelize.transaction;

        HostPayoutBatch.findByPk = async (id: number) => (id === 102 ? mockPayout : null);
        PayoutAccount.findOne = async () => mockAccount;
        HostPayoutBookingItem.findAll = async () => mockItems;
        sequelize.transaction = async (cb: any) => cb({});

        try {
            await assert.rejects(
                async () => {
                    await disburseHostPayout({
                        payoutId: 102,
                        actorUserId: 2,
                    });
                },
                (err: any) => {
                    assert.equal(err.statusCode, 422);
                    assert.ok(err.message.includes("không khớp"));
                    return true;
                },
            );
        } finally {
            HostPayoutBatch.findByPk = origFindByPk;
            PayoutAccount.findOne = origFindOne;
            HostPayoutBookingItem.findAll = origBookingItemFindAll;
            sequelize.transaction = origTransaction;
        }
    });

    it("approveAndDisburseRefund requires bank details and completes refund", async () => {
        const mockRefund = {
            refundId: 555,
            paymentId: 666,
            bookingId: 777,
            amount: 1200000,
            currency: "VND",
            status: "pending",
            bankName: "Vietcombank",
            accountNumber: "001100223344",
            accountName: "LE THI C",
            providerRef: null,
            processedByUserId: null,
            processedAt: null,
            save: async () => {},
        };

        const origFindByPk = Refund.findByPk;
        const origTransaction = sequelize.transaction;

        Refund.findByPk = async (id: number) => (id === 555 ? mockRefund : null);
        sequelize.transaction = async (cb: any) => cb({});

        try {
            const result = await approveAndDisburseRefund({
                refundId: 555,
                actorUserId: 1,
            });

            assert.equal(result.refund.status, "succeeded");
            assert.match(result.refund.providerRef, /^FT_NAPAS_/);
            assert.equal(result.refund.processedByUserId, 1);
            assert.ok(result.refund.processedAt);
            assert.equal(result.disbursement.success, true);
        } finally {
            Refund.findByPk = origFindByPk;
            sequelize.transaction = origTransaction;
        }
    });

    it("rejectRefund transitions refund to cancelled with admin reason", async () => {
        const mockRefund = {
            refundId: 556,
            paymentId: 666,
            bookingId: 778,
            amount: 500000,
            currency: "VND",
            status: "pending",
            reason: "Khách hủy phòng cận giờ",
            processedByUserId: null,
            processedAt: null,
            save: async () => {},
        };

        const origFindByPk = Refund.findByPk;
        const origTransaction = sequelize.transaction;

        Refund.findByPk = async (id: number) => (id === 556 ? mockRefund : null);
        sequelize.transaction = async (cb: any) => cb({});

        try {
            const result = await rejectRefund({
                refundId: 556,
                actorUserId: 1,
                reason: "Không đủ điều kiện hoàn tiền theo chính sách Strict",
            });

            assert.equal(result.status, "cancelled");
            assert.equal(result.processedByUserId, 1);
            assert.match(result.reason, /Không đủ điều kiện/);
        } finally {
            Refund.findByPk = origFindByPk;
            sequelize.transaction = origTransaction;
        }
    });

    it("requestHostPayout validates minimum amount and creates pending batch", async () => {
        const mockHost = { id: 202, roles: ["host"] };

        // Test minimum amount validation (< 200,000 VND)
        await assert.rejects(
            async () => {
                await requestHostPayout(mockHost, { amount: 150000 });
            },
            {
                message: /Số tiền rút tối thiểu là 200.000 VNĐ/,
            },
        );

        // Test successful payout creation with mocked account, eligible booking & batch
        const origFindOne = PayoutAccount.findOne;
        const origQuery = sequelize.query;
        const origBatchCreate = HostPayoutBatch.create;
        const origItemBulkCreate = HostPayoutBookingItem.bulkCreate;
        const origTransaction = sequelize.transaction;

        PayoutAccount.findOne = async () => ({
            payoutAccountId: 303,
            userId: 202,
            bankName: "MBBank",
            accountName: "DANG KIM AN",
            accountNumber: "0929399893",
        });
        sequelize.query = async () => [
            {
                bookingId: 902,
                bookingDetailId: 902,
                listingId: 12,
                hostId: 202,
                bookingStatus: "completed",
                paymentStatus: "paid",
                listingTitle: "Villa Test 2",
                totalAmount: "1100000",
                currency: "VND",
                serviceFeeAmount: "100000",
                hostAmount: "1000000",
                pendingRefundCount: 0,
            },
        ];
        HostPayoutBatch.create = async (data: any) => ({
            payoutId: 888,
            ...data,
            createdAt: new Date(),
        });
        HostPayoutBookingItem.bulkCreate = async (rows: any[]) => rows;
        sequelize.transaction = async (cb: any) => cb({});

        try {
            const result = await requestHostPayout(mockHost, {
                amount: 1000000,
                notes: "Host rut tien test",
            });

            assert.equal(result.payoutId, 888);
            assert.equal(result.amount, 1000000);
            assert.equal(result.status, "pending");
            assert.equal(result.payoutAccount.bankName, "MBBank");

            // Also verify 0-balance withdrawal is rejected with 422
            sequelize.query = async () => [];
            await assert.rejects(
                async () => requestHostPayout(mockHost, { amount: 1000000 }),
                (err: any) => err.statusCode === 422,
            );
        } finally {
            PayoutAccount.findOne = origFindOne;
            sequelize.query = origQuery;
            HostPayoutBatch.create = origBatchCreate;
            HostPayoutBookingItem.bulkCreate = origItemBulkCreate;
            sequelize.transaction = origTransaction;
        }
    });

    it("cancelHostPayout enforces ownership and status rules before cancelling", async () => {
        const mockHost = {
            id: 202,
            email: "host@example.com",
            roles: ["host"],
        };

        const origFindByPk = HostPayoutBatch.findByPk;
        const origTransaction = sequelize.transaction;
        sequelize.transaction = async (cb: any) => cb({ LOCK: { UPDATE: "UPDATE" } });

        try {
            // 1. Not found -> 404
            HostPayoutBatch.findByPk = async () => null;
            await assert.rejects(
                async () => cancelHostPayout(mockHost, 999),
                { message: /Không tìm thấy yêu cầu rút tiền/ },
            );

            // 2. Different host -> 403
            HostPayoutBatch.findByPk = async () => ({
                payoutId: 999,
                hostId: 9999, // other host
                status: "pending",
            });
            await assert.rejects(
                async () => cancelHostPayout(mockHost, 999),
                { message: /Bạn không có quyền thao tác trên yêu cầu này/ },
            );

            // 3. Status not pending -> 400
            HostPayoutBatch.findByPk = async () => ({
                payoutId: 999,
                hostId: 202,
                status: "paid",
            });
            await assert.rejects(
                async () => cancelHostPayout(mockHost, 999),
                { message: /Chỉ có thể hủy yêu cầu rút tiền đang ở trạng thái Chờ duyệt/ },
            );

            // 4. Success -> status updated to cancelled
            let saved = false;
            const mockRecord = {
                payoutId: 999,
                hostId: 202,
                status: "pending",
                amount: 1000000,
                currency: "VND",
                notes: "Can rut gap",
                save: async () => {
                    saved = true;
                },
            };
            HostPayoutBatch.findByPk = async () => mockRecord;

            const res = await cancelHostPayout(mockHost, 999);
            assert.equal(res.payoutId, 999);
            assert.equal(res.status, "cancelled");
            assert.equal(mockRecord.status, "cancelled");
            assert.ok(mockRecord.notes.includes("Đã hủy bởi chủ nhà"));
            assert.equal(saved, true);
        } finally {
            HostPayoutBatch.findByPk = origFindByPk;
            sequelize.transaction = origTransaction;
        }
    });

    it("getAdminTreasuryBalance computes inflow - succeeded refunds - paid payouts", async () => {
        const origQuery = sequelize.query;
        sequelize.query = async (sql: string) => {
            const text = String(sql);
            if (text.includes("AS totalPaidInflow")) {
                return [{ totalPaidInflow: "50000000" }];
            }
            if (text.includes("AS totalSucceededRefunds")) {
                return [{ totalSucceededRefunds: "3500000" }];
            }
            if (text.includes("AS totalPaidHostPayouts")) {
                return [{ totalPaidHostPayouts: "12000000" }];
            }
            return [];
        };

        try {
            const balance = await getAdminTreasuryBalance({
                id: 1,
                email: "admin@example.com",
                roles: ["admin"],
            });

            assert.equal(balance.totalPaidInflowVnd, 50000000);
            assert.equal(balance.totalSucceededRefundsVnd, 3500000);
            assert.equal(balance.totalPaidHostPayoutsVnd, 12000000);
            assert.equal(balance.systemBalanceVnd, 34500000);
            assert.equal(balance.currency, "VND");
        } finally {
            sequelize.query = origQuery;
        }
    });

    it("createHostPayout blocks bookings with pending or processing refunds", async () => {
        const origQuery = sequelize.query;
        const origAccountFindOne = PayoutAccount.findOne;
        const origTransaction = sequelize.transaction;
        const User = require("../dist/models/user").default;
        const origUserFindByPk = User.findByPk;

        User.findByPk = async () => ({
            userId: 202,
            roles: [{ name: "host" }],
            getRoles: async () => [{ name: "host" }],
        });
        PayoutAccount.findOne = async () => ({
            payoutAccountId: 303,
            userId: 202,
        });
        sequelize.transaction = async (cb: any) => cb({ LOCK: { UPDATE: "UPDATE" } });
        sequelize.query = async (sql: string) => {
            const text = String(sql);
            if (text.includes("FROM users")) {
                return [{ userId: 202, email: "host@example.com", fullName: "Host", status: "active" }];
            }
            if (text.includes("FROM user_role")) {
                return [{ count: 1 }];
            }
            if (text.includes("AS pendingRefundCount")) {
                return [
                    {
                        bookingId: 777,
                        bookingDetailId: 777,
                        listingId: 10,
                        hostId: 202,
                        bookingStatus: "checked_out",
                        paymentStatus: "paid",
                        listingTitle: "Palm Villa",
                        totalAmount: "2000000",
                        currency: "VND",
                        serviceFeeAmount: "200000",
                        hostAmount: "1800000",
                        pendingRefundCount: 1,
                    },
                ];
            }
            return [];
        };

        try {
            await assert.rejects(
                async () =>
                    createHostPayout(
                        { id: 1, email: "admin@example.com", roles: ["admin"] },
                        {
                            hostId: 202,
                            bookingIds: [777],
                            payoutAccountId: 303,
                            amount: 1800000,
                            currency: "VND",
                        },
                    ),
                {
                    message: /pending or processing refunds/i,
                },
            );
        } finally {
            User.findByPk = origUserFindByPk;
            sequelize.query = origQuery;
            PayoutAccount.findOne = origAccountFindOne;
            sequelize.transaction = origTransaction;
        }
    });

    it("approveHostPayout rejects when post-refund net hostAmount no longer matches payout amount", async () => {
        const origFindByPk = HostPayoutBatch.findByPk;
        const origFindAll = HostPayoutBookingItem.findAll;
        const origQuery = sequelize.query;
        const origTransaction = sequelize.transaction;

        sequelize.transaction = async (cb: any) => cb({ LOCK: { UPDATE: "UPDATE" } });
        HostPayoutBatch.findByPk = async () => ({
            payoutId: 505,
            hostId: 202,
            status: "pending",
            amount: 1800000,
            createdByUserId: 99,
        });
        HostPayoutBookingItem.findAll = async () => [
            { bookingDetailId: 777, hostAmount: "1800000" },
        ];
        sequelize.query = async () => [
            {
                bookingId: 777,
                bookingDetailId: 777,
                listingId: 10,
                hostId: 202,
                bookingStatus: "checked_out",
                paymentStatus: "paid",
                listingTitle: "Palm Villa",
                totalAmount: "2000000",
                currency: "VND",
                serviceFeeAmount: "200000",
                hostAmount: "900000",
                pendingRefundCount: 0,
            },
        ];

        try {
            await assert.rejects(
                async () => approveHostPayout({ payoutId: 505, actorUserId: 1 }),
                {
                    message: /không còn khớp với số dư thực nhận sau hoàn tiền/i,
                },
            );
        } finally {
            HostPayoutBatch.findByPk = origFindByPk;
            HostPayoutBookingItem.findAll = origFindAll;
            sequelize.query = origQuery;
            sequelize.transaction = origTransaction;
        }
    });
});
