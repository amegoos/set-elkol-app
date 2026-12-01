export type ActorRole = "customer" | "vendor" | "admin";

export type OrderStatus =
  | "pending"
  | "accepted"
  | "preparing"
  | "ready"
  | "out_for_delivery"
  | "completed"
  | "cancelled"
  | "rejected";

export interface CartItemInput {
  productId: string;
  quantity: number;
}

export interface ProductSnapshot {
  id: string;
  vendorId: string;
  name: string;
  price: number;
  discountPrice?: number | null;
  isAvailable: boolean;
  isDeleted: boolean;
  stockQuantity?: number | null;
}

export interface OrderItemComputed {
  product_id: string;
  product_name: string;
  vendor_id: string;
  unit_price: number;
  quantity: number;
  total_price: number;
}

export interface PromoRecord {
  id: string;
  code: string;
  discountType: "percentage" | "fixed" | "free_delivery";
  discountValue: number;
  minOrderAmount: number;
  maxDiscount?: number | null;
  isActive: boolean;
  validFrom?: string | null;
  validUntil?: string | null;
  maxUses?: number | null;
  currentUses?: number;
  maxUsesPerUser?: number;
  vendorId?: string | null;
}

const VENDOR_TRANSITIONS: Record<string, OrderStatus[]> = {
  pending: ["accepted", "rejected"],
  accepted: ["preparing", "cancelled"],
  preparing: ["ready", "cancelled"],
  ready: ["out_for_delivery", "completed"],
  out_for_delivery: ["completed"],
};

const ALL_STATUSES: ReadonlySet<string> = new Set([
  "pending",
  "accepted",
  "preparing",
  "ready",
  "out_for_delivery",
  "completed",
  "cancelled",
  "rejected",
]);

/**
 * Validates whether an order status transition is permitted for the given actor.
 */
export function isValidOrderStatusTransition(
  currentStatus: string,
  nextStatus: string,
  actorRole: ActorRole
): boolean {
  if (!ALL_STATUSES.has(currentStatus) || !ALL_STATUSES.has(nextStatus)) {
    return false;
  }
  if (currentStatus === nextStatus) {
    return false;
  }
  if (actorRole === "admin") {
    return true;
  }
  if (actorRole === "customer") {
    return currentStatus === "pending" && nextStatus === "cancelled";
  }
  if (actorRole === "vendor") {
    const allowed = VENDOR_TRANSITIONS[currentStatus];
    return Array.isArray(allowed) && allowed.includes(nextStatus as OrderStatus);
  }
  return false;
}

/**
 * Resolves unit price safely on server (uses positive discountPrice < price if active).
 */
export function resolveProductUnitPrice(product: ProductSnapshot): number {
  if (product.isDeleted || !product.isAvailable) {
    throw new Error(`PRODUCT_UNAVAILABLE:${product.id}`);
  }
  if (!(typeof product.price === "number" && product.price > 0)) {
    throw new Error(`INVALID_PRODUCT_PRICE:${product.id}`);
  }
  if (
    typeof product.discountPrice === "number" &&
    product.discountPrice > 0 &&
    product.discountPrice < product.price
  ) {
    return Number(product.discountPrice.toFixed(2));
  }
  return Number(product.price.toFixed(2));
}

/**
 * Computes discount amount for a promo record without trusting any client math.
 */
export function computePromoDiscount(
  promo: PromoRecord,
  subtotal: number,
  deliveryFee: number,
  userUsageCount: number,
  nowMs: number = Date.now()
): number {
  if (!promo.isActive) {
    throw new Error("PROMO_INACTIVE");
  }
  if (promo.validFrom && Date.parse(promo.validFrom) > nowMs) {
    throw new Error("PROMO_NOT_STARTED");
  }
  if (promo.validUntil && Date.parse(promo.validUntil) < nowMs) {
    throw new Error("PROMO_EXPIRED");
  }
  if (
    typeof promo.maxUses === "number" &&
    promo.maxUses > 0 &&
    (promo.currentUses ?? 0) >= promo.maxUses
  ) {
    throw new Error("PROMO_USAGE_LIMIT_REACHED");
  }
  if (
    typeof promo.maxUsesPerUser === "number" &&
    promo.maxUsesPerUser > 0 &&
    userUsageCount >= promo.maxUsesPerUser
  ) {
    throw new Error("PROMO_USER_LIMIT_REACHED");
  }
  if (subtotal < promo.minOrderAmount) {
    throw new Error("PROMO_MIN_ORDER_NOT_MET");
  }

  let discount = 0;
  if (promo.discountType === "percentage") {
    discount = subtotal * (promo.discountValue / 100);
    if (typeof promo.maxDiscount === "number" && promo.maxDiscount > 0) {
      discount = Math.min(discount, promo.maxDiscount);
    }
  } else if (promo.discountType === "fixed") {
    discount = Math.min(promo.discountValue, subtotal);
  } else if (promo.discountType === "free_delivery") {
    discount = deliveryFee;
  }
  return Number(Math.max(0, Math.min(discount, subtotal + deliveryFee)).toFixed(2));
}
