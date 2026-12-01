import test from "node:test";
import assert from "node:assert/strict";
import {
  isValidOrderStatusTransition,
  resolveProductUnitPrice,
  computePromoDiscount,
} from "../lib/orderLogic.js";

test("Order state machine enforces valid role transitions", () => {
  assert.equal(isValidOrderStatusTransition("pending", "cancelled", "customer"), true);
  assert.equal(isValidOrderStatusTransition("accepted", "cancelled", "customer"), false);
  assert.equal(isValidOrderStatusTransition("pending", "accepted", "customer"), false);

  assert.equal(isValidOrderStatusTransition("pending", "accepted", "vendor"), true);
  assert.equal(isValidOrderStatusTransition("pending", "rejected", "vendor"), true);
  assert.equal(isValidOrderStatusTransition("pending", "completed", "vendor"), false);
  assert.equal(isValidOrderStatusTransition("accepted", "preparing", "vendor"), true);
  assert.equal(isValidOrderStatusTransition("preparing", "ready", "vendor"), true);
  assert.equal(isValidOrderStatusTransition("ready", "out_for_delivery", "vendor"), true);
  assert.equal(isValidOrderStatusTransition("ready", "completed", "vendor"), true);
  assert.equal(isValidOrderStatusTransition("out_for_delivery", "completed", "vendor"), true);
  assert.equal(isValidOrderStatusTransition("completed", "pending", "vendor"), false);

  assert.equal(isValidOrderStatusTransition("preparing", "cancelled", "admin"), true);
});

test("Server product price resolution rejects deleted/unavailable items and uses valid discount", () => {
  assert.equal(
    resolveProductUnitPrice({
      id: "p1",
      vendorId: "v1",
      name: "طاجن",
      price: 150,
      discountPrice: 120,
      isAvailable: true,
      isDeleted: false,
    }),
    120
  );

  assert.equal(
    resolveProductUnitPrice({
      id: "p2",
      vendorId: "v1",
      name: "كشري",
      price: 60,
      discountPrice: null,
      isAvailable: true,
      isDeleted: false,
    }),
    60
  );

  assert.throws(() =>
    resolveProductUnitPrice({
      id: "p3",
      vendorId: "v1",
      name: "محذوف",
      price: 100,
      isAvailable: true,
      isDeleted: true,
    })
  );

  assert.throws(() =>
    resolveProductUnitPrice({
      id: "p4",
      vendorId: "v1",
      name: "غير متاح",
      price: 100,
      isAvailable: false,
      isDeleted: false,
    })
  );
});

test("Server promo discount handles caps, limits, and expiry", () => {
  const promo = {
    id: "pr1",
    code: "SAVE20",
    discountType: "percentage",
    discountValue: 20,
    minOrderAmount: 100,
    maxDiscount: 35,
    isActive: true,
    validUntil: new Date(Date.now() + 86400_000).toISOString(),
    maxUses: 100,
    currentUses: 2,
    maxUsesPerUser: 1,
  };

  assert.equal(computePromoDiscount(promo, 200, 25, 0), 35);
  assert.throws(() => computePromoDiscount(promo, 80, 25, 0), /PROMO_MIN_ORDER_NOT_MET/);
  assert.throws(() => computePromoDiscount(promo, 200, 25, 1), /PROMO_USER_LIMIT_REACHED/);
  assert.throws(
    () =>
      computePromoDiscount(
        { ...promo, validUntil: new Date(Date.now() - 1000).toISOString() },
        200,
        25,
        0
      ),
    /PROMO_EXPIRED/
  );
});
