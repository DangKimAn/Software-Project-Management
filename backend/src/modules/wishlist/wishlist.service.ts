import { Op } from "sequelize";

import { ApiError } from "../../common/api-error";
import { getCoverImage, serializeListingImage } from "../listings/listing-mappers";
import { getListingImagesMap } from "../listings/listing-relations";
import Listing, { type ListingDocument } from "../../models/listing";
import Wishlist, { type WishlistDocument } from "../../models/wishlist";
import type { AuthenticatedUser } from "../auth/auth.service";

/**
 * Giải thuật tuần tự hóa thông tin tóm tắt chỗ nghỉ kèm bộ ảnh chuẩn hóa và ảnh bìa (`coverImage`) để hiển thị trong danh sách yêu thích.
 */
const serializeListingSummary = async (listing: ListingDocument) => {
    const imageMap = await getListingImagesMap([listing]);
    const images = imageMap.get(listing.listingId) ?? [];
    const coverImage = getCoverImage(images);

    return {
        listingId: listing.listingId,
        title: listing.title,
        description: listing.description,
        basePrice: Number(listing.basePrice),
        addressLine: listing.addressLine,
        ward: listing.ward,
        district: listing.district,
        city: listing.city,
        propertyType: listing.propertyType,
        roomType: listing.roomType,
        maxGuests: listing.maxGuests,
        bedrooms: listing.bedrooms,
        beds: listing.beds,
        bathrooms: Number(listing.bathrooms),
        currency: listing.currency,
        imageUrl: coverImage?.url ?? null,
        coverImage: coverImage ? serializeListingImage(coverImage) : null,
        images: images.map(serializeListingImage),
    };
};

/**
 * Giải thuật đóng gói bản ghi yêu thích (`WishlistDocument`) cùng dữ liệu tóm tắt chỗ nghỉ liên kết.
 */
const serializeWishlistItem = async (wishlist: WishlistDocument, listing?: ListingDocument | null) => ({
    id: Number(wishlist.wishlistId),
    wishlistId: Number(wishlist.wishlistId),
    userId: Number(wishlist.userId),
    listingId: Number(wishlist.listingId),
    createdAt: wishlist.createdAt,
    listing: listing ? await serializeListingSummary(listing) : null,
});

/**
 * Giải thuật bảo vệ truy vấn chỗ nghỉ khi thêm vào danh sách yêu thích:
 * Chỉ cho phép lưu các căn đang hoạt động công khai (`status = "active"`, `deletedAt IS NULL`); ném lỗi 404 nếu căn không tồn tại hoặc đã bị ẩn/xóa.
 */
const getActiveListingOrThrow = async (listingId: number) => {
    const listing = await Listing.findOne({
        where: {
            listingId,
            status: "active",
            deletedAt: {
                [Op.is]: null,
            },
        },
    });

    if (!listing) {
        throw new ApiError(404, "Listing not found");
    }

    return listing;
};

/**
 * Giải thuật truy vấn và đối soát danh sách chỗ nghỉ yêu thích của người dùng:
 * - Tải danh sách yêu thích sắp xếp mới nhất trước (`createdAt DESC, wishlistId DESC`) và truy vấn tập chỗ nghỉ tương ứng còn đang `active`.
 * - Phân hoạch tập mã căn bằng `Set` O(W) thành `listingIds` hợp lệ và `invalidListingIds` (các căn đã bị ẩn hoặc xóa mềm sau thời điểm lưu),
 *   giúp client đồng bộ trạng thái yêu thích mà không làm rò rỉ thông tin chỗ nghỉ đã ngừng kinh doanh.
 */
export const listMyWishlist = async (user: AuthenticatedUser) => {
    const userId = Number(user.id);
    const wishlists = await Wishlist.findAll({
        where: {
            userId,
        },
        order: [["createdAt", "DESC"], ["wishlistId", "DESC"]],
    });
    const listingIds = wishlists.map((item) => Number(item.listingId));
    const listings = listingIds.length
        ? await Listing.findAll({
              where: {
                  listingId: {
                      [Op.in]: listingIds,
                  },
                  status: "active",
                  deletedAt: {
                      [Op.is]: null,
                  },
              },
          })
        : [];
    const listingById = new Map(listings.map((listing) => [Number(listing.listingId), listing]));
    const validListingIds = new Set(listings.map((listing) => Number(listing.listingId)));
    const invalidListingIds = listingIds.filter((id) => !validListingIds.has(id));

    const validWishlists = wishlists.filter((wishlist) => validListingIds.has(Number(wishlist.listingId)));

    return {
        listingIds: Array.from(validListingIds),
        invalidListingIds,
        items: await Promise.all(
            validWishlists.map((wishlist) => serializeWishlistItem(wishlist, listingById.get(Number(wishlist.listingId)))),
        ),
    };
};

/**
 * Giải thuật thêm chỗ nghỉ vào danh sách yêu thích theo cơ chế lũy đẳng (idempotent `findOrCreate`):
 * Xác thực căn đang mở bán rồi tìm hoặc tạo duy nhất một bản ghi theo cặp khóa `(userId, listingId)`, chống trùng lặp khi thao tác đồng thời.
 */
export const addListingToWishlist = async (user: AuthenticatedUser, listingId: number) => {
    const userId = Number(user.id);
    const listing = await getActiveListingOrThrow(listingId);

    // Chặn Chủ nhà tự lưu chỗ nghỉ của chính mình vào mục Yêu thích.
    if (listing.hostId !== undefined && listing.hostId !== null && Number(listing.hostId) === userId) {
        throw new ApiError(403, "Chủ nhà không thể lưu chỗ nghỉ của chính mình vào mục yêu thích");
    }

    const [wishlist] = await Wishlist.findOrCreate({
        where: {
            userId,
            listingId,
        },
        defaults: {
            userId,
            listingId,
        },
    });

    return serializeWishlistItem(wishlist, listing);
};

/**
 * Giải thuật gỡ chỗ nghỉ khỏi danh sách yêu thích theo cặp khóa `(userId, listingId)` và trả về cờ `removed` phản ánh kết quả xóa thực tế.
 */
export const removeListingFromWishlist = async (user: AuthenticatedUser, listingId: number) => {
    const removedCount = await Wishlist.destroy({
        where: {
            userId: Number(user.id),
            listingId,
        },
    });

    return {
        listingId,
        removed: removedCount > 0,
    };
};
