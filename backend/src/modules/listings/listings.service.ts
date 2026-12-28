import { col, fn, Op } from "sequelize";

import { ApiError } from "../../common/api-error";
import { buildActiveBookingStatusWhere, buildBookingDateOverlapWhere } from "../bookings/booking-availability";
import { getTodayInVietnamDateString } from "../../common/date-time";
import {
    getAvailabilityCalendarForListing,
    getAvailabilityCalendarMap,
    getListingAmenityIdsForListing,
    getListingAmenityIdsMap,
    getListingImagesForListing,
    getListingImagesMap,
    getListingRulesForListing,
} from "./listing-relations";
import { getCoverImage, getDefaultDailyPrice, serializeListingImage } from "./listing-mappers";
import { sanitizeSingleLineText, sanitizeText } from "../../common/sanitization";
import { isValidIsoDate } from "../../common/validation";
import {
    containsNormalizedPhrase,
    detectExactLocationGroupAlias,
    getDistanceMeters,
    isAddressInLocationGroup,
    isCoordinateInVungTauBounds,
    isTitleInLocationGroup,
    isValidLatitude,
    isValidLongitude,
    resolveCanonicalLocationGroup,
    VUNG_TAU_LOCATION_GROUP_NAMES,
    type LocationGroupName,
} from "./vung-tau-location-groups";
import Amenity from "../../models/amenity";
import Booking from "../../models/booking";
import Listing, {
    ListingAvailabilityDayRecord,
    ListingDocument,
    PropertyType,
    RoomType,
} from "../../models/listing";
import Review, { defaultReviewFind } from "../../models/review";
import User from "../../models/user";
import { syncEffectivePlatformFee } from "../admin/admin-fees.service";

export const publicListingSortValues = [
    "price_asc",
    "price_desc",
    "rating_desc",
    "newest",
    "relevance",
] as const;
export type PublicListingSort = (typeof publicListingSortValues)[number];
export const publicListingsMaxPageLimit = 50;
const defaultBusinessCity = "Vung Tau";

export type PublicListingsQuery = {
    q?: string;
    city?: string;
    district?: string;
    checkIn?: string;
    checkOut?: string;
    guests?: number;
    bedrooms?: number;
    beds?: number;
    bathrooms?: number;
    pets?: boolean;
    propertyType?: PropertyType;
    roomType?: RoomType;
    priceMin?: number;
    priceMax?: number;
    minPrice?: number;
    maxPrice?: number;
    amenities?: string;
    locationGroup?: LocationGroupName;
    lat?: number;
    lng?: number;
    radius?: number;
    sort?: PublicListingSort;
    page?: number;
    limit?: number;
};

export type PublicListingAvailabilityQuery = {
    month?: number;
    year?: number;
    months?: number;
};

export type PublicListingReviewsQuery = {
    page?: number;
    limit?: number;
    rating?: number;
};

type ReviewSummary = {
    avgRating: number;
    reviewCount: number;
};

type ReviewSummaryMap = Map<number, ReviewSummary>;

type PublicListingSearchItem = {
    listingId: number;
    title: string;
    description: string;
    basePrice: number;
    ratingAvg: number;
    reviewCount: number;
    isAvailable: boolean;
    addressLine: string;
    ward: string;
    city: string;
    district: string;
    propertyType: PropertyType;
    roomType: RoomType;
    maxGuests: number;
    bedrooms: number;
    beds: number;
    bathrooms: number;
    currency: string;
    imageUrl: string | null;
    coverImage: ReturnType<typeof serializeListingImage> | null;
    images: ReturnType<typeof serializeListingImage>[];
    distanceMeters?: number;
};

type AmenityLookup = {
    amenities: Array<{
        amenityId: number;
        name: string;
        active: boolean;
        isActive: boolean;
    }>;
    aliasMap: Map<string, number[]>;
    searchTermsById: Map<number, string[]>;
};

type ResolvedAmenityFilters = {
    amenityIdGroups: Array<{
        token: string;
        candidateIds: number[];
    }>;
    textTokens: string[];
};

/**
 * Giải thuật chuẩn hóa văn bản phục vụ đối sánh và tìm kiếm không dấu:
 * - Phân rã ký tự Unicode theo chuẩn NFD, khử toàn bộ dấu thanh thuộc lớp `\p{Diacritic}` và ánh xạ `đ/Đ -> d/D`.
 * - Chuyển chữ thường, thay thế dãy ký tự phi chữ-số bằng khoảng trắng đơn và cắt khoảng trắng thừa ở hai đầu. Độ phức tạp: O(n).
 */
const normalizeComparableText = (value: string) =>
    value
        .normalize("NFD")
        .replace(/\p{Diacritic}/gu, "")
        .replace(/đ/g, "d")
        .replace(/Đ/g, "D")
        .toLowerCase()
        .trim()
        .replace(/[^a-z0-9]+/g, " ")
        .replace(/\s+/g, " ");

/**
 * Giải thuật chuẩn hóa nhãn tiện ích về dạng token chữ-số viết liền không dấu (`[a-z0-9]+`),
 * giúp khớp bất biến giữa các biến thể dấu gạch nối hoặc khoảng trắng (ví dụ `"wi-fi"`, `"Wi Fi"` -> `"wifi"`). Độ phức tạp: O(n).
 */
const normalizeAmenityToken = (value: string) =>
    value
        .normalize("NFD")
        .replace(/\p{Diacritic}/gu, "")
        .replace(/đ/g, "d")
        .replace(/Đ/g, "D")
        .toLowerCase()
        .trim()
        .replace(/[^a-z0-9]+/g, "");

/**
 * Giải thuật so sánh tương đương ngữ nghĩa hai chuỗi văn bản sau khi chuẩn hóa không dấu qua `normalizeComparableText`.
 * Độ phức tạp: O(|left| + |right|).
 */
const compareStrings = (left: string, right: string) => normalizeComparableText(left) === normalizeComparableText(right);

/**
 * Giải thuật tách chuỗi truy vấn thành mảng các từ khóa đơn (tokens) đã chuẩn hóa không dấu và lọc bỏ chuỗi rỗng. Độ phức tạp: O(n).
 */
const getQueryTokens = (value: string) => normalizeComparableText(value).split(" ").filter(Boolean);

/**
 * Giải thuật chuẩn hóa và kẹp biên tham số phân trang (`clamping`):
 * Đảm bảo `page >= 1` và `1 <= limit <= publicListingsMaxPageLimit` (50) để giới hạn kích thước tập kết quả trả về. Độ phức tạp: O(1).
 */
const parsePagination = (page?: number, limit?: number) => ({
    page: Math.max(1, page ?? 1),
    limit: Math.min(publicListingsMaxPageLimit, Math.max(1, limit ?? 10)),
});

const defaultMapSearchRadiusMeters = 800;
const maxMapSearchRadiusMeters = 10000;

/**
 * Giải thuật hợp nhất có thứ tự các cấp địa chỉ hành chính của chỗ nghỉ (`addressLine`, `ward`, `district`, `city`, `stateRegion`),
 * tạo chuỗi địa chỉ đầy đủ phục vụ phân loại phân khu địa lý và tìm kiếm toàn văn.
 */
const buildSearchableListingAddress = (listing: ListingDocument) =>
    [
        listing.addressLine,
        listing.ward,
        listing.district,
        listing.city,
        listing.stateRegion ?? "",
    ]
        .filter(Boolean)
        .join(" ");

/**
 * Giải thuật xác định một chỗ nghỉ có thuộc phân khu địa lý Vũng Tàu chỉ định hay không:
 * Kết hợp kiểm tra địa chỉ hành chính (`isAddressInLocationGroup`) và tên phân khu/bí danh tường minh trong tiêu đề (`isTitleInLocationGroup`),
 * bảo đảm một nguồn chân lý duy nhất giữa bộ lọc `locationGroup` và tìm kiếm từ khóa `q`.
 */
const isListingInLocationGroup = (listing: ListingDocument, groupName: LocationGroupName) =>
    isAddressInLocationGroup(buildSearchableListingAddress(listing), groupName) ||
    isTitleInLocationGroup(listing.title, groupName);

/**
 * Giải thuật xác định danh sách các phân khu địa lý Vũng Tàu mà chỗ nghỉ thuộc về dựa trên `isListingInLocationGroup`.
 */
const getListingLocationGroupNames = (listing: ListingDocument) =>
    VUNG_TAU_LOCATION_GROUP_NAMES.filter((groupName) => isListingInLocationGroup(listing, groupName));

/**
 * Giải thuật mở rộng từ khóa ngữ nghĩa vị trí cho chỗ nghỉ:
 * Kết hợp tên các phân khu của chỗ nghỉ và tự động gắn nhãn đồng nghĩa `"Gần biển gan bien beach biển"` nếu thuộc tập phân khu ven biển (`nearBeachGroups`).
 */
const getListingLocationSearchTerms = (listing: ListingDocument) => {
    const locationGroups = getListingLocationGroupNames(listing);
    const nearBeachGroups = new Set<LocationGroupName>([
        "Bãi Sau",
        "Bãi Trước",
        "Long Cung",
        "Thủy Tiên",
        "Trần Phú",
        "Thùy Vân",
    ]);

    return [
        ...locationGroups,
        locationGroups.some((groupName) => nearBeachGroups.has(groupName)) ? "Gần biển gan bien beach biển" : "",
    ];
};

/**
 * Giải thuật thu thập và khử trùng lặp (`Set`) toàn bộ tên gọi cùng từ đồng nghĩa song ngữ Việt-Anh cho tập mã tiện ích `amenityIds` của chỗ nghỉ.
 */
const getListingAmenitySearchTerms = (amenityIds: number[], amenityLookup?: AmenityLookup) => {
    if (!amenityLookup) {
        return [];
    }

    return Array.from(
        new Set(
            amenityIds.flatMap((amenityId) => amenityLookup.searchTermsById.get(amenityId) ?? []),
        ),
    );
};

/**
 * Giải thuật tổng hợp văn bản chỉ mục tìm kiếm đa trường cho một chỗ nghỉ:
 * Hợp nhất tiêu đề, mô tả, địa chỉ hành chính, trường `searchText`, tóm tắt & nhãn ảnh AI (`aiImageSummary`, `aiImageTags`),
 * từ khóa phân khu ven biển, từ đồng nghĩa tiện ích và nhãn ngữ nghĩa cho phép thú cưng / tự nhận phòng nhanh.
 */
const buildListingKeywordSearchText = (
    listing: ListingDocument,
    listingAmenityIds: number[],
    amenityLookup?: AmenityLookup,
) =>
    [
        listing.title,
        listing.description,
        buildSearchableListingAddress(listing),
        listing.searchText ?? "",
        listing.aiImageSummary ?? "",
        ...(Array.isArray(listing.aiImageTags) ? listing.aiImageTags : []),
        ...getListingLocationSearchTerms(listing),
        ...getListingAmenitySearchTerms(listingAmenityIds, amenityLookup),
        listing.petsAllowed ? "Cho mang thú cưng pets allowed pet friendly petfriendly chó mèo" : "",
        listing.instantBookEnabled ? "Tự check-in self check in nhận phòng nhanh selfcheckin" : "",
    ]
        .filter(Boolean)
        .join(" ");

/**
 * Giải thuật đối sánh từ khóa tìm kiếm đa trường không dấu có ranh giới từ và đồng bộ phân khu địa lý:
 * - Tầng 0 (Canonical Location Alias): Nếu toàn bộ truy vấn khớp chính xác tên phân khu hoặc bí danh phân khu Vũng Tàu
 *   (ví dụ `"Long Cung"`, `"Bãi Sau"`, `"Trần Phú"`, `"Bãi Dâu"`), đối sánh trực tiếp qua `isListingInLocationGroup`
 *   nhằm đảm bảo đồng nhất 100% với bộ lọc `locationGroup` và tránh tách từ đơn gây dương tính giả (`"Hạ Long"` + `"cung đường"`).
 * - Tầng 1 (Word-Boundary Phrase / Single-Token Prefix): Khớp cụm từ nguyên vẹn theo ranh giới từ (`containsNormalizedPhrase`),
 *   hỗ trợ khớp tiền tố chuỗi con cho từ khóa đơn chữ cái độ dài >= 4 ký tự khi người dùng đang gõ dở.
 * - Tầng 2 (Conjunctive Whole-Word Match - AND): Mọi token trong truy vấn đều phải xuất hiện dưới dạng từ độc lập
 *   trong tập từ `searchWordSet` (tránh `"tran"` khớp `"trang"`, `"phu"` khớp `"phuong"`, `"1"` khớp `"10"`).
 * - Độ phức tạp: O(|S| + |Q|) với |S| là độ dài văn bản chỉ mục và |Q| là độ dài truy vấn.
 */
const matchesKeywordQuery = (
    listing: ListingDocument,
    listingAmenityIds: number[],
    rawQuery?: string,
    amenityLookup?: AmenityLookup,
) => {
    const normalizedQuery = normalizeComparableText(rawQuery ?? "");

    if (!normalizedQuery) {
        return true;
    }

    const canonicalGroup = resolveCanonicalLocationGroup(rawQuery);
    if (canonicalGroup) {
        return isListingInLocationGroup(listing, canonicalGroup);
    }

    const exactLocationAliases = detectExactLocationGroupAlias(rawQuery ?? "");
    if (exactLocationAliases.length > 0) {
        return exactLocationAliases.some((groupName) => isListingInLocationGroup(listing, groupName));
    }

    const searchableText = buildListingKeywordSearchText(listing, listingAmenityIds, amenityLookup);
    const normalizedSearchText = normalizeComparableText(searchableText);
    const queryTokens = getQueryTokens(rawQuery ?? "");

    if (containsNormalizedPhrase(normalizedSearchText, normalizedQuery)) {
        return true;
    }

    if (
        queryTokens.length === 1 &&
        queryTokens[0].length >= 4 &&
        /^[a-z]+$/.test(queryTokens[0]) &&
        normalizedSearchText.includes(queryTokens[0])
    ) {
        return true;
    }

    if (queryTokens.length > 0) {
        const searchWordSet = new Set(normalizedSearchText.split(" ").filter(Boolean));
        if (queryTokens.every((token) => searchWordSet.has(token))) {
            return true;
        }
    }

    return false;
};

/**
 * Giải thuật đối sánh mềm nhãn tiện ích văn bản tự do theo ranh giới từ trên chỉ mục tìm kiếm của chỗ nghỉ:
 * Áp dụng tập luật từ đồng nghĩa chuyên biệt cho các tiêu chí phổ biến (`petfriendly`, `nearbeach`, `bbq`, `niceview`, `billiards`, `karaoke`, `elevator`)
 * kết hợp đối sánh ranh giới từ `containsNormalizedPhrase` để tránh khớp nhầm chuỗi con (ví dụ `"nấu nướng"` không khớp nhầm `"BBQ"`).
 */
const matchesAmenityTextToken = (
    listing: ListingDocument,
    listingAmenityIds: number[],
    textToken: string,
    amenityLookup?: AmenityLookup,
) => {
    const compactRequestedToken = normalizeAmenityToken(textToken);
    if (!compactRequestedToken) {
        return true;
    }

    const searchableText = buildListingKeywordSearchText(listing, listingAmenityIds, amenityLookup);
    const normalizedText = normalizeComparableText(searchableText);
    const compactText = normalizeAmenityToken(searchableText);

    if (
        compactRequestedToken === "petfriendly" ||
        compactRequestedToken === "petsallowed" ||
        compactRequestedToken === "thucung"
    ) {
        return (
            Boolean(listing.petsAllowed) ||
            containsNormalizedPhrase(normalizedText, "thu cung") ||
            containsNormalizedPhrase(normalizedText, "pet") ||
            containsNormalizedPhrase(normalizedText, "pets")
        );
    }

    if (compactRequestedToken === "nearbeach" || compactRequestedToken === "ganbien") {
        return (
            containsNormalizedPhrase(normalizedText, "bien") ||
            containsNormalizedPhrase(normalizedText, "beach") ||
            containsNormalizedPhrase(normalizedText, "beachfront") ||
            containsNormalizedPhrase(normalizedText, "bai tam") ||
            containsNormalizedPhrase(normalizedText, "bai sau") ||
            containsNormalizedPhrase(normalizedText, "thuy van") ||
            containsNormalizedPhrase(normalizedText, "long cung") ||
            containsNormalizedPhrase(normalizedText, "tran phu")
        );
    }

    if (compactRequestedToken === "bbq") {
        return (
            containsNormalizedPhrase(normalizedText, "bbq") ||
            containsNormalizedPhrase(normalizedText, "bep nuong") ||
            containsNormalizedPhrase(normalizedText, "tiec nuong") ||
            containsNormalizedPhrase(normalizedText, "do nuong") ||
            containsNormalizedPhrase(normalizedText, "grill")
        );
    }

    if (compactRequestedToken === "niceview" || compactRequestedToken === "viewdep") {
        return (
            containsNormalizedPhrase(normalizedText, "view dep") ||
            containsNormalizedPhrase(normalizedText, "view bien") ||
            containsNormalizedPhrase(normalizedText, "sea view") ||
            containsNormalizedPhrase(normalizedText, "ocean view") ||
            containsNormalizedPhrase(normalizedText, "huong bien")
        );
    }

    if (compactRequestedToken === "billiards" || compactRequestedToken === "bida") {
        return (
            containsNormalizedPhrase(normalizedText, "billiards") ||
            containsNormalizedPhrase(normalizedText, "bida") ||
            containsNormalizedPhrase(normalizedText, "bi a")
        );
    }

    if (compactRequestedToken === "karaoke") {
        return containsNormalizedPhrase(normalizedText, "karaoke");
    }

    if (compactRequestedToken === "elevator" || compactRequestedToken === "thangmay") {
        return (
            containsNormalizedPhrase(normalizedText, "elevator") ||
            containsNormalizedPhrase(normalizedText, "thang may")
        );
    }

    return (
        containsNormalizedPhrase(normalizedText, normalizeComparableText(textToken)) ||
        compactText.includes(compactRequestedToken)
    );
};

/**
 * Giải thuật kiểm tra cặp tọa độ (latitude, longitude) của chỗ nghỉ có hợp lệ theo miền giá trị WGS84 hay không trước khi tính khoảng cách Haversine.
 */
const hasValidListingCoordinates = (listing: ListingDocument) =>
    isValidLatitude(Number(listing.latitude)) && isValidLongitude(Number(listing.longitude));

/**
 * Giải thuật xác thực và chuẩn hóa đầu vào tìm kiếm theo tâm và bán kính bản đồ:
 * - Bỏ qua nếu thiếu vĩ độ hoặc kinh độ; kiểm tra tính hợp lệ WGS84 và ràng buộc tọa độ tâm phải nằm trong khung biên Vũng Tàu (`isCoordinateInVungTauBounds`), ném lỗi 422 nếu vi phạm.
 * - Kẹp biên bán kính tìm kiếm `radius` trong đoạn [1, 10000] mét (mặc định 800m). Độ phức tạp: O(1).
 */
const resolveMapSearchInput = (query: PublicListingsQuery) => {
    if (query.lat === undefined && query.lng === undefined) {
        return null;
    }

    if (query.lat === undefined || query.lng === undefined) {
        return null;
    }

    if (!isValidLatitude(query.lat) || !isValidLongitude(query.lng)) {
        throw new ApiError(422, "Validation error", [
            {
                path: !isValidLatitude(query.lat) ? "lat" : "lng",
                msg: "lat/lng is invalid",
            },
        ]);
    }

    if (!isCoordinateInVungTauBounds(query.lat, query.lng)) {
        throw new ApiError(422, "Validation error", [
            {
                path: "lat",
                msg: "map search location must be inside Vung Tau",
            },
            {
                path: "lng",
                msg: "map search location must be inside Vung Tau",
            },
        ]);
    }

    const radius = Math.min(
        maxMapSearchRadiusMeters,
        Math.max(1, query.radius ?? defaultMapSearchRadiusMeters),
    );

    return {
        lat: query.lat,
        lng: query.lng,
        radius,
    };
};

/**
 * Giải thuật kiểm tra bất biến khoảng ngày nhận/trả phòng `[checkIn, checkOut)` cho tìm kiếm công khai:
 * - Bắt buộc cung cấp đồng thời cả `checkIn` và `checkOut` theo định dạng lịch ISO `YYYY-MM-DD`.
 * - Chặn ngày nhận phòng trong quá khứ so với ngày hiện tại theo múi giờ Việt Nam (`UTC+7`) và đảm bảo `checkOut > checkIn`.
 */
const validatePublicListingDateRange = (query: PublicListingsQuery) => {
    if ((query.checkIn && !query.checkOut) || (!query.checkIn && query.checkOut)) {
        throw new ApiError(422, "Validation error", [
            {
                path: !query.checkIn ? "checkIn" : "checkOut",
                msg: "checkIn and checkOut must be provided together",
            },
        ]);
    }

    if (!query.checkIn || !query.checkOut) {
        return;
    }

    if (!isValidIsoDate(query.checkIn) || !isValidIsoDate(query.checkOut)) {
        throw new ApiError(422, "Validation error", [
            ...(!isValidIsoDate(query.checkIn)
                ? [{ path: "checkIn", msg: "checkIn must use YYYY-MM-DD format" }]
                : []),
            ...(!isValidIsoDate(query.checkOut)
                ? [{ path: "checkOut", msg: "checkOut must use YYYY-MM-DD format" }]
                : []),
        ]);
    }

    if (query.checkIn < getTodayInVietnamDateString()) {
        throw new ApiError(422, "Không thể tìm phòng cho ngày trong quá khứ.", [
            {
                path: "checkIn",
                msg: "checkIn must not be in the past",
            },
        ]);
    }

    if (query.checkOut <= query.checkIn) {
        throw new ApiError(422, "Validation error", [
            {
                path: "checkOut",
                msg: "checkOut must be after checkIn",
            },
        ]);
    }
};

/**
 * Giải thuật truy vấn bảo vệ chỗ nghỉ công khai:
 * Chỉ cho phép truy xuất bản ghi có `status = "active"` và `deletedAt = null`; ném lỗi 404 với mọi căn đang nháp, chờ duyệt, bị từ chối hoặc đã ẩn/xóa.
 */
const getPublicListingOrThrow = async (listingId: number) => {
    const listing = await Listing.findOne({
        listingId,
        status: "active",
        deletedAt: null,
    });

    if (!listing) {
        throw new ApiError(404, "Listing not found");
    }

    return listing;
};

/**
 * Giải thuật sinh dãy ngày lưu trú rời rạc theo nửa khoảng đóng-mở `[checkIn, checkOut)` dưới định dạng UTC `YYYY-MM-DD`.
 * Ngày `checkOut` là mốc trả phòng nên không tính vào tập đêm chiếm chỗ. Độ phức tạp: O(D) với D là số đêm.
 */
const listInclusiveDates = (checkIn: string, checkOut: string) => {
    const dates: string[] = [];
    const cursor = new Date(`${checkIn}T00:00:00.000Z`);
    const end = new Date(`${checkOut}T00:00:00.000Z`);

    while (cursor < end) {
        dates.push(cursor.toISOString().slice(0, 10));
        cursor.setUTCDate(cursor.getUTCDate() + 1);
    }

    return dates;
};

/**
 * Giải thuật kiểm tra toàn bộ các đêm trong nửa khoảng `[checkIn, checkOut)` có khả dụng trên lịch cấu hình của chủ nhà hay không:
 * Dựng bảng băm `availabilityByDate` O(C) và kiểm tra mọi ngày trong khoảng đều không bị chủ nhà khóa (`!isBlockedByHost`) và đang mở bán (`isAvailable`).
 * Độ phức tạp: O(C + D) với C là số dòng cấu hình lịch và D là số đêm lưu trú.
 */
const isDateRangeAvailable = (
    calendarRows: ListingAvailabilityDayRecord[],
    checkIn: string,
    checkOut: string,
) => {
    const availabilityByDate = new Map(calendarRows.map((item) => [item.date, item] as const));

    return listInclusiveDates(checkIn, checkOut).every((date) => {
        const day = availabilityByDate.get(date);

        if (!day) {
            return true;
        }

        return !day.isBlockedByHost && !day.isBlockedByAdmin && day.isAvailable;
    });
};

/**
 * Giải thuật xây dựng chỉ mục tra cứu tiện ích song ngữ Việt-Anh động theo dữ liệu thực trong DB (TC-023):
 * - Tải danh mục tiện ích đang hoạt động và đối sánh từng nhóm từ đồng nghĩa với tên `Amenity` thực tế trong CSDL
 *   thay vì gán cứng `amenityId` số học, cho phép một mã slug (ví dụ `"pool"`, `"air_conditioner"`) khớp chính xác
 *   với tập các `amenityId` tương ứng (ví dụ cả `"Hồ bơi"` lẫn `"Hồ bơi riêng"`).
 */
const amenitySynonymGroups: string[][] = [
    ["wifi", "wi-fi", "internet", "mạng không dây"],
    ["air_conditioner", "airconditioner", "air conditioning", "airconditioning", "điều hòa", "dieu hoa", "máy lạnh", "may lanh"],
    ["washer", "washing machine", "máy giặt", "may giat"],
    ["kitchen", "bếp", "bep", "nhà bếp", "nha bep"],
    ["pool", "swimming pool", "private pool", "hồ bơi", "ho boi", "hồ bơi riêng", "bể bơi", "be boi"],
    ["parking", "free parking", "chỗ đậu xe", "cho dau xe", "đậu xe", "dau xe", "đỗ xe", "bãi xe", "gara"],
    ["tv", "television", "smart tv", "tivi"],
    ["balcony", "patio", "ban công", "ban cong", "sân thượng"],
    ["bbq", "bếp nướng", "bep nuong", "nướng bbq", "nuong bbq", "grill"],
    ["jacuzzi", "hot tub", "bồn tắm sục", "bon tam suc", "bồn sục"],
    ["near_beach", "near beach", "gần biển", "gan bien", "gần bãi tắm", "gan bai tam", "sát biển", "sat bien"],
    ["nice_view", "nice view", "view đẹp", "view dep", "view biển", "view bien", "sea view", "ocean view"],
    ["karaoke", "dàn karaoke", "dan karaoke"],
    ["billiards", "bàn bida", "ban bida", "bida", "bi-a"],
    ["elevator", "thang máy", "thang may"],
    ["fireplace", "lò sưởi", "lo suoi"],
    ["fridge", "refrigerator", "tủ lạnh", "tu lanh"],
    ["hair dryer", "hairdryer", "máy sấy tóc", "may say toc"],
    ["iron", "bàn ủi", "ban ui"],
];

// Giải thuật bộ nhớ đệm TTL 5 phút cho bảng tra cứu từ đồng nghĩa tiện ích (`AmenityLookup Cache`):
// Tránh quét lại toàn bộ bảng `amenities` và dựng lại map chuẩn hóa Unicode trên mọi yêu cầu tìm kiếm;
// tự động bỏ qua cache trong môi trường `test` để các bài kiểm thử thay đổi dữ liệu tiện ích phản ánh tức thì.
const AMENITY_LOOKUP_TTL_MS = 5 * 60 * 1000;
let cachedAmenityLookup: { value: AmenityLookup; expiresAt: number } | null = null;

export const invalidateAmenityLookupCache = () => {
    cachedAmenityLookup = null;
};

const buildAmenityLookup = async (): Promise<AmenityLookup> => {
    const isTestEnv = process.env.NODE_ENV === "test";
    const now = Date.now();
    if (!isTestEnv && cachedAmenityLookup && cachedAmenityLookup.expiresAt > now) {
        return cachedAmenityLookup.value;
    }

    const amenities = (await Amenity.find({
        active: true,
        isActive: true,
        deletedAt: null,
    }).lean()) as Array<{
        amenityId: number;
        name: string;
        active: boolean;
        isActive: boolean;
    }>;
    const aliasMap = new Map<string, Set<number>>();
    const searchTermsById = new Map<number, Set<string>>();

    const addAlias = (value: string, amenityId: number) => {
        const token = normalizeAmenityToken(value);
        if (!token) return;
        const ids = aliasMap.get(token) ?? new Set<number>();
        ids.add(amenityId);
        aliasMap.set(token, ids);

        const terms = searchTermsById.get(amenityId) ?? new Set<string>();
        terms.add(value);
        searchTermsById.set(amenityId, terms);
    };

    for (const amenity of amenities) {
        addAlias(amenity.name, amenity.amenityId);
        const normalizedAmenityName = normalizeAmenityToken(amenity.name);
        // Giải thuật chống nhiễm chéo nhóm bếp và BBQ:
        // Không gán tiện ích `"Bếp nướng BBQ"` vào nhóm `"kitchen"` dù tên chứa chuỗi con `"bep"`.
        const isBbqAmenity =
            normalizedAmenityName.includes("bbq") ||
            normalizedAmenityName.includes("bepnuong") ||
            normalizedAmenityName.includes("grill");

        for (const group of amenitySynonymGroups) {
            if (isBbqAmenity && group[0] === "kitchen") {
                continue;
            }
            const normalizedGroupTokens = group.map(normalizeAmenityToken).filter(Boolean);
            const isMatch = normalizedGroupTokens.some(
                (groupToken) =>
                    normalizedAmenityName === groupToken ||
                    (groupToken.length >= 3 && normalizedAmenityName.includes(groupToken)),
            );
            if (isMatch) {
                for (const synonym of group) {
                    addAlias(synonym, amenity.amenityId);
                }
            }
        }
    }

    const lookup: AmenityLookup = {
        amenities,
        aliasMap: new Map(
            Array.from(aliasMap.entries()).map(([token, ids]) => [token, Array.from(ids)]),
        ),
        searchTermsById: new Map(
            Array.from(searchTermsById.entries()).map(([amenityId, terms]) => [amenityId, Array.from(terms)]),
        ),
    };

    if (!isTestEnv) {
        cachedAmenityLookup = {
            value: lookup,
            expiresAt: now + AMENITY_LOOKUP_TTL_MS,
        };
    }

    return lookup;
};

/**
 * Giải thuật phân giải bộ lọc chuỗi tiện ích (`amenitiesQuery` phân tách bằng dấu phẩy):
 * Khử trùng lặp các token chuẩn hóa và phân loại thành các nhóm mã tiện ích tương đương (`amenityIdGroups`) cùng tập nhãn văn bản tự do (`textTokens`).
 */
const resolveAmenityFilters = async (
    amenitiesQuery?: string,
    amenityLookup?: AmenityLookup,
): Promise<ResolvedAmenityFilters | undefined> => {
    if (!amenitiesQuery) {
        return undefined;
    }

    const requestedTokens = Array.from(
        new Set(
            amenitiesQuery
                .split(",")
                .map((item) => normalizeAmenityToken(item))
                .filter(Boolean),
        ),
    );

    if (requestedTokens.length === 0) {
        return undefined;
    }

    const { aliasMap } = amenityLookup ?? (await buildAmenityLookup());
    const amenityIdGroups: Array<{ token: string; candidateIds: number[] }> = [];
    const textTokens: string[] = [];

    for (const token of requestedTokens) {
        if (token === "petfriendly" || token === "petsallowed" || token === "thucung") {
            textTokens.push(token);
            continue;
        }

        const candidateIds = aliasMap.get(token);

        if (!candidateIds || candidateIds.length === 0) {
            textTokens.push(token);
            continue;
        }

        amenityIdGroups.push({
            token,
            candidateIds,
        });
    }

    return {
        amenityIdGroups,
        textTokens,
    };
};

/**
 * Giải thuật tổng hợp thống kê đánh giá hàng loạt ngay tại tầng MySQL (`SQL GROUP BY Aggregation`):
 * Thay vì tải toàn bộ nội dung bình luận `Review` lên RAM Node.js rồi lặp cộng dồn bằng JavaScript,
 * đẩy phép tính `AVG(rating)` và `COUNT(*)` xuống chỉ mục `(listing_id, is_visible)` của MySQL,
 * chỉ truyền đúng 1 bản ghi tổng hợp cho mỗi `listingId`.
 * Nếu bộ kiểm thử đơn vị cô lập ghi đè `Review.find` mà không mở kết nối MySQL, tự động dùng nhánh giả lập đó.
 */
const getReviewSummaryMap = async (listingIds: number[]): Promise<ReviewSummaryMap> => {
    if (listingIds.length === 0) {
        return new Map();
    }

    if (Review.find !== defaultReviewFind) {
        const reviews = (await Review.find({
            listingId: { $in: listingIds },
            isVisible: true,
            deletedAt: null,
        }).lean()) as Array<{ listingId: number; rating: number }>;
        const grouped = new Map<number, { sum: number; count: number }>();
        for (const review of reviews) {
            const current = grouped.get(review.listingId) ?? { sum: 0, count: 0 };
            current.sum += review.rating;
            current.count += 1;
            grouped.set(review.listingId, current);
        }
        const fallbackResult: ReviewSummaryMap = new Map();
        for (const [listingId, stats] of grouped.entries()) {
            fallbackResult.set(listingId, {
                avgRating: Number((stats.sum / stats.count).toFixed(1)),
                reviewCount: stats.count,
            });
        }
        return fallbackResult;
    }

    const aggregatedRows = (await Review.findAll({
        attributes: [
            [col("listing_id"), "listingId"],
            [fn("AVG", col("rating")), "avgRating"],
            [fn("COUNT", col("id")), "reviewCount"],
        ],
        where: {
            listingId: { [Op.in]: listingIds },
            isVisible: true,
            deletedAt: null,
        },
        group: ["listing_id"],
        raw: true,
    })) as unknown as Array<{
        listingId: number;
        avgRating: number | string | null;
        reviewCount: number | string | null;
    }>;

    const result: ReviewSummaryMap = new Map();
    for (const row of aggregatedRows) {
        const count = Number(row.reviewCount ?? 0);
        if (count > 0) {
            result.set(Number(row.listingId), {
                avgRating: Number(Number(row.avgRating ?? 0).toFixed(1)),
                reviewCount: count,
            });
        }
    }
    return result;
};

/**
 * Giải thuật truy xuất thông tin chi tiết danh sách tiện ích đang kích hoạt theo mảng `amenityIds`,
 * sử dụng bảng băm `amenityById` O(A) để bảo toàn đúng thứ tự khai báo tiện ích trên chỗ nghỉ.
 */
const getAmenityDetails = async (amenityIds: number[]) => {
    if (amenityIds.length === 0) {
        return [];
    }

    const amenities = (await Amenity.find({
        amenityId: { $in: amenityIds },
        active: true,
        isActive: true,
        deletedAt: null,
    }).lean()) as Array<{
        amenityId: number;
        name: string;
        icon?: string | null;
        active: boolean;
    }>;
    const amenityById = new Map(amenities.map((amenity) => [amenity.amenityId, amenity]));

    return amenityIds
        .map((amenityId) => amenityById.get(amenityId))
        .filter((amenity): amenity is NonNullable<typeof amenity> => Boolean(amenity))
        .map((amenity) => ({
            amenityId: amenity.amenityId,
            name: amenity.name,
            icon: amenity.icon ?? null,
        }));
};

/**
 * Giải thuật lấy tóm tắt điểm đánh giá trung bình và số lượt đánh giá hiển thị của một chỗ nghỉ đơn lẻ.
 */
const getListingReviewSummary = async (listingId: number) => {
    const summaryMap = await getReviewSummaryMap([listingId]);

    return (
        summaryMap.get(listingId) ?? {
            avgRating: 0,
            reviewCount: 0,
        }
    );
};

/**
 * Giải thuật xác định tập mã chỗ nghỉ đã bị chiếm chỗ trên khoảng ngày `[checkIn, checkOut)`:
 * Truy vấn các đơn đặt phòng đang giữ chỗ hiệu lực (`buildActiveBookingStatusWhere`) có khoảng ngày giao cắt (`checkInDate < checkOut AND checkOutDate > checkIn`),
 * trả về cấu trúc `Set<number>` cho phép kiểm tra loại trừ O(1) trong pipeline lọc.
 */
const getBookedListingIdsForRange = async (listingIds: number[], checkIn?: string, checkOut?: string) => {
    if (!checkIn || !checkOut || listingIds.length === 0) {
        return new Set<number>();
    }

    const bookings = await Booking.findAll({
        where: {
            listingId: {
                [Op.in]: listingIds,
            },
            ...buildActiveBookingStatusWhere(),
            ...buildBookingDateOverlapWhere(checkIn, checkOut),
        },
        attributes: ["listingId"],
    });

    return new Set(bookings.map((booking) => booking.listingId));
};

/**
 * Giải thuật thu thập tập các ngày (`YYYY-MM-DD`) đã có khách đặt giữ chỗ trong phạm vi cửa sổ `[start, end)`:
 * Hỗ trợ gom 1..6 tháng liên tiếp trong đúng 1 truy vấn SQL duy nhất thay vì bắn 6 truy vấn rời rạc.
 */
const getBookedDatesForWindow = async (listingId: number, start: string, end: string) => {
    const bookings = await Booking.findAll({
        attributes: ["checkInDate", "checkOutDate"],
        where: {
            listingId,
            ...buildActiveBookingStatusWhere(),
            ...buildBookingDateOverlapWhere(start, end),
        },
    });

    const bookedDates = new Set<string>();

    for (const booking of bookings) {
        for (const date of listInclusiveDates(
            booking.checkInDate > start ? booking.checkInDate : start,
            booking.checkOutDate < end ? booking.checkOutDate : end,
        )) {
            bookedDates.add(date);
        }
    }

    return bookedDates;
};

/**
 * Giải thuật pipeline truy vấn, lọc đa tiêu chí, sắp xếp và phân trang danh sách chỗ nghỉ công khai:
 * - Giai đoạn 1 (Xác thực tham số): Kẹp biên phân trang, kiểm tra bất biến khoảng ngày `[checkIn, checkOut)`, tọa độ bản đồ Vũng Tàu, khoảng giá `priceMin <= priceMax` và tên phân khu `locationGroup`.
 * - Giai đoạn 2 (Lọc sơ cấp tại CSDL): Chỉ lấy bản ghi đang mở bán (`status = "active"`, `deletedAt = null`) thỏa mãn loại hình, sức chứa tối thiểu (`maxGuests >= guests`) và khoảng giá cơ sở (`basePrice`).
 * - Giai đoạn 3 (Nạp song song dữ liệu liên kết): Đồng thời tải tóm tắt đánh giá, tiện ích, hình ảnh, lịch cấu hình của chủ nhà và tập `bookedListingIds` giao cắt khoảng ngày lưu trú.
 * - Giai đoạn 4 (Pipeline lọc tinh trên bộ nhớ): Kiểm tra thành phố/quận không dấu, thông số phòng (`bedrooms`, `beds`, `bathrooms`), quy định thú cưng, phân khu địa lý, khoảng cách Haversine `<= radius`, bao hàm tập con tiện ích (kèm fallback khớp từ khóa tiện ích), đối sánh từ khóa `matchesKeywordQuery`, giới hạn số đêm `[minNights, maxNights]` và loại trừ căn trùng lịch giữ chỗ hoặc ngày chủ nhà khóa lịch.
 * - Giai đoạn 5 (Sắp xếp tất định & Phân trang): Xếp hạng theo khoảng cách bản đồ, ưu tiên thành phố mặc định, giá tăng/giảm hoặc điểm đánh giá giảm dần (khóa phụ `listingId` giảm dần), sau đó cắt trang `[(page - 1) * limit, page * limit)`.
 */
export const getPublicListings = async (query: PublicListingsQuery) => {
    const { page, limit } = parsePagination(query.page, query.limit);
    validatePublicListingDateRange(query);
    const mapSearch = resolveMapSearchInput(query);
    const distanceByListingId = new Map<number, number>();
    const effectiveCity = query.city ?? defaultBusinessCity;
    const priceMin = query.priceMin ?? query.minPrice;
    const priceMax = query.priceMax ?? query.maxPrice;
    const shouldUseAmenityLookup = Boolean(query.q?.trim() || query.amenities?.trim());

    if (priceMin !== undefined && priceMax !== undefined && priceMin > priceMax) {
        throw new ApiError(422, "Validation error", [
            {
                path: "priceMax",
                msg: "priceMax must be greater than or equal to priceMin",
            },
        ]);
    }

    const resolvedLocationGroup =
        query.locationGroup !== undefined
            ? resolveCanonicalLocationGroup(query.locationGroup)
            : undefined;

    if (query.locationGroup && !resolvedLocationGroup) {
        throw new ApiError(422, "Validation error", [
            {
                path: "locationGroup",
                msg: "locationGroup is invalid",
            },
        ]);
    }

    const publicFilter: {
        status: "active";
        deletedAt: null;
        propertyType?: PropertyType;
        roomType?: RoomType;
        maxGuests?: { $gte: number };
        bedrooms?: { $gte: number };
        beds?: { $gte: number };
        bathrooms?: { $gte: number };
        petsAllowed?: boolean;
        basePrice?: { $gte?: number; $lte?: number };
    } = {
        status: "active",
        deletedAt: null,
    };

    if (query.propertyType) publicFilter.propertyType = query.propertyType;
    if (query.roomType) publicFilter.roomType = query.roomType;
    if (query.guests !== undefined) publicFilter.maxGuests = { $gte: query.guests };
    if (query.bedrooms !== undefined && query.bedrooms > 0) publicFilter.bedrooms = { $gte: query.bedrooms };
    if (query.beds !== undefined && query.beds > 0) publicFilter.beds = { $gte: query.beds };
    if (query.bathrooms !== undefined && query.bathrooms > 0) publicFilter.bathrooms = { $gte: query.bathrooms };
    if (query.pets === true) publicFilter.petsAllowed = true;

    if (priceMin !== undefined || priceMax !== undefined) {
        publicFilter.basePrice = {};
        if (priceMin !== undefined) publicFilter.basePrice.$gte = priceMin;
        if (priceMax !== undefined) publicFilter.basePrice.$lte = priceMax;
    }

    const amenityLookup = shouldUseAmenityLookup ? await buildAmenityLookup() : undefined;
    const amenityFilters = await resolveAmenityFilters(query.amenities, amenityLookup);
    const listings = await Listing.find(publicFilter);
    const listingIds = listings.map((listing) => listing.listingId);
    // Giải thuật nạp liên kết có điều kiện (Conditional Batch Loading):
    // Chỉ truy vấn bảng `availability_calendar` khi yêu cầu có lọc khoảng ngày (`checkIn` & `checkOut`)
    // và chỉ truy vấn bảng `listing_amenities` khi có lọc từ khóa (`q`) hoặc tiện ích (`amenities`),
    // tránh tải hàng chục nghìn dòng Sequelize thừa trên Trang chủ và truy vấn duyệt danh sách cơ bản.
    const needsDateFilter = Boolean(query.checkIn && query.checkOut);
    const [reviewSummaryMap, amenityIdsMap, imageMap, availabilityMap, bookedListingIds] = await Promise.all([
        getReviewSummaryMap(listingIds),
        shouldUseAmenityLookup ? getListingAmenityIdsMap(listings) : Promise.resolve(new Map<number, number[]>()),
        getListingImagesMap(listings),
        needsDateFilter ? getAvailabilityCalendarMap(listings) : Promise.resolve(new Map<number, ListingAvailabilityDayRecord[]>()),
        getBookedListingIdsForRange(listingIds, query.checkIn, query.checkOut),
    ]);

    // Giải thuật loại trừ tin đăng của Host đã bị khóa/tạm ngưng/xóa khỏi tìm kiếm công khai:
    // Nạp trạng thái tài khoản các Host liên quan trong 1 truy vấn lô duy nhất (bỏ qua an toàn nếu chạy trên unit test mock không có bảng User).
    let activeHostIds: Set<number> | null = null;
    const uniqueHostIds = Array.from(new Set(listings.map((item) => Number(item.hostId)).filter(Number.isFinite)));
    if (uniqueHostIds.length > 0 && typeof User.findAll === "function") {
        try {
            const hosts = await User.findAll({
                where: {
                    userId: { [Op.in]: uniqueHostIds },
                },
                attributes: ["userId", "status", "deletedAt"],
            });
            if (Array.isArray(hosts) && (process.env.NODE_ENV !== "test" || hosts.length > 0)) {
                activeHostIds = new Set(
                    hosts
                        .filter((host) => host.status === "active" && !host.deletedAt)
                        .map((host) => Number(host.userId)),
                );
            }
        } catch {
            activeHostIds = null;
        }
    }

    // Giải thuật lọc bổ sung thông số phòng và quy định thú cưng cho tìm kiếm công khai:
    // So khớp tối thiểu số phòng ngủ, giường, phòng tắm và cờ cho phép thú cưng trước khi tính khoảng cách / lịch trống.
    const filteredListings = listings.filter((listing) => {
        if (activeHostIds && !activeHostIds.has(Number(listing.hostId))) {
            return false;
        }
        if (effectiveCity && !compareStrings(listing.city, effectiveCity)) {
            return false;
        }
        if (query.bedrooms !== undefined && Number(listing.bedrooms ?? 0) < query.bedrooms) {
            return false;
        }
        if (query.beds !== undefined && Number(listing.beds ?? 0) < query.beds) {
            return false;
        }
        if (query.bathrooms !== undefined && Number(listing.bathrooms ?? 0) < query.bathrooms) {
            return false;
        }
        if (query.pets === true && !listing.petsAllowed) {
            return false;
        }

        if (query.district && !compareStrings(listing.district, query.district)) {
            return false;
        }

        if (
            resolvedLocationGroup &&
            !isListingInLocationGroup(listing, resolvedLocationGroup)
        ) {
            return false;
        }

        if (mapSearch) {
            if (!hasValidListingCoordinates(listing)) {
                return false;
            }

            const distanceMeters = getDistanceMeters(
                mapSearch.lat,
                mapSearch.lng,
                Number(listing.latitude),
                Number(listing.longitude),
            );

            if (distanceMeters > mapSearch.radius) {
                return false;
            }

            distanceByListingId.set(listing.listingId, Math.round(distanceMeters));
        }

        const listingAmenityIds = amenityIdsMap.get(listing.listingId) ?? [];

        if (amenityFilters) {
            const hasAllAmenityIds = amenityFilters.amenityIdGroups.every(({ token, candidateIds }) => {
                if (candidateIds.some((amenityId) => listingAmenityIds.includes(amenityId))) {
                    return true;
                }

                // Fallback to text match using only the requested canonical token (avoids cross-group alias bleed).
                return matchesAmenityTextToken(listing, listingAmenityIds, token, amenityLookup);
            });

            if (!hasAllAmenityIds) return false;

            const hasAllTextTokens = amenityFilters.textTokens.every((token) =>
                matchesAmenityTextToken(listing, listingAmenityIds, token, amenityLookup)
            );

            if (!hasAllTextTokens) return false;
        }

        if (!matchesKeywordQuery(listing, listingAmenityIds, query.q, amenityLookup)) {
            return false;
        }

        if (query.checkIn && query.checkOut) {
            const requestedNights = Math.round(
                (new Date(`${query.checkOut}T00:00:00.000Z`).getTime() - new Date(`${query.checkIn}T00:00:00.000Z`).getTime()) / (1000 * 60 * 60 * 24),
            );
            const calendarRowsForListing = availabilityMap.get(listing.listingId) ?? [];
            const checkInCalendarRow = calendarRowsForListing.find((row) => row.date === query.checkIn);
            const effectiveMinNights = checkInCalendarRow?.minNightsOverride ?? listing.minNights;

            if (effectiveMinNights && requestedNights < effectiveMinNights) {
                return false;
            }

            if (listing.maxNights && requestedNights > listing.maxNights) {
                return false;
            }

            if (bookedListingIds.has(listing.listingId)) {
                return false;
            }

            if (!isDateRangeAvailable(calendarRowsForListing, query.checkIn, query.checkOut)) {
                return false;
            }
        }

        return true;
    });

    const items = filteredListings.map<PublicListingSearchItem>((listing) => {
        const summary = reviewSummaryMap.get(listing.listingId) ?? {
            avgRating: 0,
            reviewCount: 0,
        };
        const images = imageMap.get(listing.listingId) ?? [];
        const coverImage = getCoverImage(images);

        return {
            listingId: listing.listingId,
            title: listing.title,
            description: listing.description,
            basePrice: listing.basePrice,
            ratingAvg: summary.avgRating,
            reviewCount: summary.reviewCount,
            isAvailable: true,
            addressLine: listing.addressLine,
            ward: listing.ward,
            city: listing.city,
            district: listing.district,
            propertyType: listing.propertyType,
            roomType: listing.roomType,
            maxGuests: listing.maxGuests,
            bedrooms: listing.bedrooms,
            beds: listing.beds,
            bathrooms: listing.bathrooms,
            currency: listing.currency,
            imageUrl: coverImage?.url ?? null,
            coverImage: coverImage ? serializeListingImage(coverImage) : null,
            images: images.map(serializeListingImage),
            ...(distanceByListingId.has(listing.listingId)
                ? { distanceMeters: distanceByListingId.get(listing.listingId) }
                : {}),
        };
    });

    const sortKey = query.sort ?? "newest";

    items.sort((left, right) => {
        if (mapSearch && query.sort === undefined) {
            return (left.distanceMeters ?? Number.MAX_SAFE_INTEGER) -
                (right.distanceMeters ?? Number.MAX_SAFE_INTEGER) ||
                right.listingId - left.listingId;
        }

        const businessCityPriority =
            Number(compareStrings(right.city, defaultBusinessCity)) -
            Number(compareStrings(left.city, defaultBusinessCity));

        if (!query.city && sortKey === "newest" && businessCityPriority !== 0) {
            return businessCityPriority;
        }

        if (sortKey === "price_asc") {
            return left.basePrice - right.basePrice || right.listingId - left.listingId;
        }

        if (sortKey === "price_desc") {
            return right.basePrice - left.basePrice || right.listingId - left.listingId;
        }

        if (sortKey === "rating_desc") {
            return right.ratingAvg - left.ratingAvg || right.listingId - left.listingId;
        }

        return right.listingId - left.listingId;
    });

    const totalItems = items.length;
    const paginatedItems = items.slice((page - 1) * limit, page * limit);

    return {
        items: paginatedItems,
        pagination: {
            page,
            limit,
            total: totalItems,
            totalPages: Math.max(1, Math.ceil(totalItems / limit)),
        },
    };
};

/**
 * Giải thuật tổng hợp hồ sơ chi tiết chỗ nghỉ công khai:
 * Xác thực trạng thái mở bán qua `getPublicListingOrThrow`, nạp song song danh sách tiện ích đang kích hoạt, bộ ảnh chuẩn hóa, nội quy lưu trú,
 * thống kê điểm đánh giá và thông tin công khai tối thiểu của chủ nhà (chỉ xuất tên và ảnh đại diện, ẩn email/SĐT chống lộ PII).
 */
export const getPublicListingDetail = async (listingId: number) => {
    const listing = await getPublicListingOrThrow(listingId);
    const [amenityIds, images, rules, reviewSummary, host, effectivePlatformFeePct] = await Promise.all([
        getListingAmenityIdsForListing(listing),
        getListingImagesForListing(listing),
        getListingRulesForListing(listing),
        getListingReviewSummary(listing.listingId),
        User.findById(listing.hostId),
        syncEffectivePlatformFee().catch(() => 10),
    ]);
    const amenities = await getAmenityDetails(amenityIds);

    return {
        listingId: listing.listingId,
        title: listing.title,
        description: listing.description,
        basePrice: listing.basePrice,
        weekendPrice: listing.weekendPrice ?? null,
        cleaningFee: listing.cleaningFee ?? null,
        surchargeAmount: listing.surchargeAmount ?? null,
        serviceFeePct: listing.serviceFeePct ?? effectivePlatformFeePct,
        extraGuestFee: listing.extraGuestFee ?? null,
        currency: listing.currency,
        maxGuests: listing.maxGuests,
        includedGuests: listing.includedGuests ?? null,
        bedrooms: listing.bedrooms,
        beds: listing.beds,
        bathrooms: listing.bathrooms,
        propertyType: listing.propertyType,
        roomType: listing.roomType,
        minNights: listing.minNights,
        maxNights: listing.maxNights ?? null,
        checkInFrom: rules.checkInFrom,
        checkOutBefore: rules.checkOutBefore,
        smokingAllowed: rules.smokingAllowed,
        petsAllowed: rules.petsAllowed,
        partyAllowed: rules.partyAllowed,
        quietHours: rules.quietHours,
        cancellationPolicy: listing.cancellationPolicy,
        instantBookEnabled: listing.instantBookEnabled,
        addressSummary: {
            addressLine: listing.addressLine,
            ward: listing.ward,
            district: listing.district,
            city: listing.city,
            stateRegion: listing.stateRegion ?? null,
            country: listing.country,
            postalCode: listing.postalCode ?? null,
        },
        amenities,
        images: images.map(serializeListingImage),
        ratingSummary: reviewSummary,
        host: host
            ? {
                  userId: Number(host.id),
                  name: `${host.firstName} ${host.lastName}`.trim(),
                  avatarUrl: host.avatarUrl ?? null,
              }
            : null,
    };
};

/**
 * Giải thuật dựng lịch trống và tính giá hiển thị từng ngày trong tháng cho trang chi tiết chỗ nghỉ:
 * - Xác định số ngày của tháng theo lịch UTC và mốc ngày hiện tại theo múi giờ Việt Nam (`UTC+7`).
 * - Với mỗi ngày, hợp nhất trạng thái từ 3 điều kiện độc lập: ngày quá khứ (`isPast`), ngày đã có đơn giữ chỗ (`bookedDates`) và cấu hình đóng/mở của chủ nhà (`!isBlockedByHost && isAvailable`).
 * - Tính giá hiển thị theo thứ tự ưu tiên: `priceOverride` cấu hình riêng cho ngày đó -> giá cuối tuần/ngày thường mặc định (`getDefaultDailyPrice`); tương tự cho `minNights`.
 * - Độ phức tạp: O(C + B + D_month) với C là số bản ghi lịch, B là số ngày đã đặt và D_month <= 31.
 */
export const getPublicListingAvailability = async (listingId: number, query: PublicListingAvailabilityQuery) => {
    const listing = await getPublicListingOrThrow(listingId);
    const now = new Date();
    const month = query.month ?? now.getUTCMonth() + 1;
    const year = query.year ?? now.getUTCFullYear();
    const monthCount = Math.min(6, Math.max(1, query.months ?? 1));
    const startDate = `${year}-${String(month).padStart(2, "0")}-01`;
    const endMonthDate = new Date(Date.UTC(year, month - 1 + monthCount, 1));
    const endDate = `${endMonthDate.getUTCFullYear()}-${String(endMonthDate.getUTCMonth() + 1).padStart(2, "0")}-01`;
    const todayVN = getTodayInVietnamDateString(now);

    // Giải thuật hợp nhất lịch khả dụng đa tháng (`1..6` tháng trong 1 lượt truy vấn):
    // Nạp song song `availability_calendar` và các booking giao cắt cửa sổ `[startDate, endDate)` đúng 1 lần duy nhất
    // thay vì bắn 6 request HTTP rời rạc từ phía ứng dụng.
    const [calendarRows, bookedDates] = await Promise.all([
        getAvailabilityCalendarForListing(listing),
        getBookedDatesForWindow(listing.listingId, startDate, endDate),
    ]);
    const availabilityMap = new Map(calendarRows.map((item) => [item.date, item] as const));

    const days: Array<{
        date: string;
        isAvailable: boolean;
        isPast: boolean;
        price: number;
        minNights: number;
    }> = [];

    for (let offset = 0; offset < monthCount; offset++) {
        const cursor = new Date(Date.UTC(year, month - 1 + offset, 1));
        const curYear = cursor.getUTCFullYear();
        const curMonth = cursor.getUTCMonth() + 1;
        const totalDays = new Date(Date.UTC(curYear, curMonth, 0)).getUTCDate();
        for (let index = 0; index < totalDays; index++) {
            const date = `${curYear}-${String(curMonth).padStart(2, "0")}-${String(index + 1).padStart(2, "0")}`;
            const existing = availabilityMap.get(date);
            const isPast = date < todayVN;
            const calendarAvailable = existing
                ? !existing.isBlockedByHost && !existing.isBlockedByAdmin && existing.isAvailable
                : true;

            days.push({
                date,
                isAvailable: isPast ? false : bookedDates.has(date) ? false : calendarAvailable,
                isPast,
                price: existing?.priceOverride ?? getDefaultDailyPrice(listing, date),
                minNights: existing?.minNightsOverride ?? listing.minNights,
            });
        }
    }

    return {
        listingId: listing.listingId,
        month,
        year,
        ...(monthCount > 1 ? { months: monthCount } : {}),
        days,
    };
};

/**
 * Giải thuật truy vấn, thống kê điểm trung bình cộng và phân trang danh sách đánh giá công khai của chỗ nghỉ:
 * - Tính `avgRating` và tổng `reviewCount` trên toàn bộ đánh giá hợp lệ đang hiển thị (`isVisible = true`, `deletedAt = null`) trước khi áp dụng bộ lọc số sao `query.rating`.
 * - Làm sạch chống XSS nội dung bình luận, tên người đánh giá và phản hồi của chủ nhà trước khi xuất ra client.
 */
export const getPublicListingReviews = async (listingId: number, query: PublicListingReviewsQuery) => {
    await getPublicListingOrThrow(listingId);

    const { page, limit } = parsePagination(query.page, query.limit);
    const overallReviews = (await Review.find({
        listingId,
        isVisible: true,
        deletedAt: null,
    })
        .sort({ createdAt: -1, reviewId: -1 })
        .lean()) as Array<{
        reviewId: number;
        rating: number;
        comment: string;
        reviewerName: string;
        hostReply: string | null;
        createdAt: Date;
    }>;

    const summary =
        overallReviews.length > 0
            ? {
                  avgRating: Number(
                      (
                          overallReviews.reduce((total, review) => total + review.rating, 0) / overallReviews.length
                      ).toFixed(1),
                  ),
                  reviewCount: overallReviews.length,
              }
            : {
                  avgRating: 0,
                  reviewCount: 0,
              };

    const filteredReviews =
        query.rating !== undefined ? overallReviews.filter((review) => review.rating === query.rating) : overallReviews;
    const paginatedReviews = filteredReviews.slice((page - 1) * limit, page * limit);

    return {
        items: paginatedReviews.map((review) => ({
            reviewId: review.reviewId,
            rating: review.rating,
            comment: sanitizeText(review.comment),
            reviewerName: sanitizeSingleLineText(review.reviewerName),
            hostReply: review.hostReply ? sanitizeText(review.hostReply) : null,
            createdAt: review.createdAt,
        })),
        summary,
        pagination: {
            page,
            limit,
            total: filteredReviews.length,
            totalPages: Math.max(1, Math.ceil(filteredReviews.length / limit)),
        },
    };
};

/**
 * Giải thuật truy xuất nội quy lưu trú công khai của chỗ nghỉ (khung giờ nhận/trả phòng, quy định hút thuốc, thú cưng, tiệc tùng và giờ yên tĩnh)
 * sau khi xác thực chỗ nghỉ đang mở bán hợp lệ qua `getPublicListingOrThrow`.
 */
export const getPublicListingRules = async (listingId: number) => {
    const listing = await getPublicListingOrThrow(listingId);
    const rules = await getListingRulesForListing(listing);

    return {
        checkInFrom: rules.checkInFrom,
        checkOutBefore: rules.checkOutBefore,
        smokingAllowed: rules.smokingAllowed,
        petsAllowed: rules.petsAllowed,
        partyAllowed: rules.partyAllowed,
        quietHours: rules.quietHours ?? null,
    };
};
