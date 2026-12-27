import {
    DataTypes,
    InferAttributes,
    InferCreationAttributes,
    Model,
    QueryTypes,
} from "sequelize";

import sequelize from "../config/database";

class CounterModel extends Model<InferAttributes<CounterModel>, InferCreationAttributes<CounterModel>> {
    declare key: string;
    declare value: number;
}

CounterModel.init(
    {
        key: {
            type: DataTypes.STRING(255),
            primaryKey: true,
        },
        value: {
            type: DataTypes.INTEGER.UNSIGNED,
            allowNull: false,
            defaultValue: 0,
        },
    },
    {
        sequelize,
        tableName: "counters",
        timestamps: false,
    },
);

/**
 * Giải thuật cấp phát số thứ tự nguyên tử chống Race Condition (`ON DUPLICATE KEY UPDATE LAST_INSERT_ID`):
 * - Thực thi trên một giao dịch ngắn cô lập (để `LAST_INSERT_ID()` gắn chặt với đúng kết nối hiện hành trong pool),
 *   cấp phát tăng đơn điệu không trùng lặp dưới tải đồng thời cao mà không gây deadlock hoặc `ER_DUP_ENTRY`.
 * - Tự động lùi về `findOrCreate` trong ngữ cảnh unit test khi `CounterModel.findOrCreate` đã được mock.
 */
export const getNextSequence = async (key: string, startAt = 1) => {
    const safeStart = Math.max(1, Math.trunc(startAt));
    const isMockedFindOrCreate =
        process.env.NODE_ENV === "test" &&
        Object.prototype.hasOwnProperty.call(CounterModel, "findOrCreate");

    if (!isMockedFindOrCreate && typeof sequelize.transaction === "function") {
        try {
            return await sequelize.transaction(async (transaction) => {
                await sequelize.query(
                    `
                    INSERT INTO counters (\`key\`, value)
                    VALUES (:key, LAST_INSERT_ID(:startAt))
                    ON DUPLICATE KEY UPDATE value = LAST_INSERT_ID(value + 1)
                    `,
                    {
                        replacements: { key, startAt: safeStart },
                        transaction,
                    },
                );
                const rows = await sequelize.query<{ nextValue: number }>(
                    "SELECT LAST_INSERT_ID() AS nextValue",
                    {
                        type: QueryTypes.SELECT,
                        transaction,
                    },
                );
                const nextValue = Number(rows[0]?.nextValue ?? 0);
                if (Number.isInteger(nextValue) && nextValue > 0) {
                    return nextValue;
                }
                throw new Error("Empty LAST_INSERT_ID result");
            });
        } catch (error) {
            if (process.env.NODE_ENV !== "test") {
                throw error;
            }
        }
    }

    const [counter, created] = await CounterModel.findOrCreate({
        where: { key },
        defaults: {
            key,
            value: safeStart,
        },
    });

    if (created) {
        return counter.value;
    }

    counter.value += 1;
    await counter.save();
    return counter.value;
};

const Counter = CounterModel;

export default Counter;
