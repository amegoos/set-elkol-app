import * as crypto from "crypto";
import * as admin from "firebase-admin";
import { onCall, onRequest, HttpsError } from "firebase-functions/v2/https";
import { onValueWritten } from "firebase-functions/v2/database";
import { defineSecret } from "firebase-functions/params";

const paymobHmacSecret = defineSecret("PAYMOB_HMAC_SECRET");
import {
  ActorRole,
  computePromoDiscount,
  OrderItemComputed,
  ProductSnapshot,
  PromoRecord,
  isValidOrderStatusTransition,
  resolveProductUnitPrice,
} from "./orderLogic";
import {
  computeElapsedMs,
  computeSlaDeadlines,
  normalizeTicketPriority,
  sanitizeClientRequestId,
  validateSupportAttachment,
} from "./supportLogic";

if (!admin.apps.length) {
  admin.initializeApp({
    databaseURL:
      process.env.DATABASE_URL ?? "https://set-elkol-default-rtdb.firebaseio.com",
  });
}

const db = admin.database();

async function isAdminUser(
  uid: string,
  token?: Record<string, unknown>,
  checkAuthRecord = false
): Promise<boolean> {
  if (token && token.admin === true) {
    return true;
  }
  const snap = await db.ref(`admins/${uid}`).get();
  if (snap.exists() && snap.val() === true) {
    return true;
  }
  if (checkAuthRecord) {
    try {
      const rec = await admin.auth().getUser(uid);
      return rec.customClaims?.admin === true;
    } catch {
      return false;
    }
  }
  return false;
}

async function writeAdminAuditLog(params: {
  actorUid: string;
  actorToken?: Record<string, unknown>;
  action: string;
  targetType: string;
  targetId: string;
  summary: string;
  before?: unknown;
  after?: unknown;
  nowIso?: string;
}): Promise<void> {
  const ts = params.nowIso ?? new Date().toISOString();
  const profileSnap = await db.ref(`profiles/${params.actorUid}`).get();
  const profile = (profileSnap.val() ?? {}) as Record<string, unknown>;
  const token = params.actorToken ?? {};
  const actorEmail = String(
    profile.email ?? token.email ?? ""
  ).trim();
  const actorName = String(
    profile.full_name ?? token.name ?? "إدارة ست الكل"
  ).trim();

  const ref = db.ref("admin_audit_logs").push();
  await ref.set({
    id: ref.key,
    action: params.action,
    actor_uid: params.actorUid,
    actor_email: actorEmail,
    actor_name: actorName,
    target_type: params.targetType,
    target_id: params.targetId,
    summary: params.summary,
    before: params.before ?? null,
    after: params.after ?? null,
    timestamp: ts,
  });
}

async function pushAdminNotification(params: {
  ticketId: string;
  ticketNumber?: string;
  targetAdminUid?: string | null;
  title: string;
  body: string;
  type: string;
  priority?: string;
  nowIso?: string;
}): Promise<void> {
  const ts = params.nowIso ?? new Date().toISOString();
  const ref = db.ref("admin_notifications").push();
  await ref.set({
    id: ref.key,
    ticket_id: params.ticketId,
    ticket_number: params.ticketNumber ?? null,
    target_admin_uid: params.targetAdminUid ?? null,
    title: params.title,
    body: params.body,
    type: params.type,
    priority: params.priority ?? "normal",
    is_read: false,
    created_at: ts,
  });
}

function normalizePromoRecord(id: string, raw: Record<string, unknown>): PromoRecord {
  return {
    id,
    code: String(raw.code ?? "").toUpperCase(),
    discountType: (raw.discount_type as PromoRecord["discountType"]) ?? "percentage",
    discountValue: Number(raw.discount_value ?? 0),
    minOrderAmount: Number(raw.min_order_amount ?? 0),
    maxDiscount: raw.max_discount != null ? Number(raw.max_discount) : null,
    isActive: raw.is_active === true,
    validFrom: raw.valid_from ? String(raw.valid_from) : null,
    validUntil: raw.valid_until ? String(raw.valid_until) : null,
    maxUses: raw.max_uses != null ? Number(raw.max_uses) : null,
    currentUses: Number(raw.current_uses ?? 0),
    maxUsesPerUser: Number(raw.max_uses_per_user ?? 1),
    vendorId: raw.vendor_id ? String(raw.vendor_id) : null,
  };
}

/**
 * Authoritative order creation callable: calculates item prices, delivery fee,
 * promo discount, and payment status strictly on the server.
 */
export const createOrder = onCall(async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Authentication is required.");
  }
  const uid = request.auth.uid;

  const profileSnap = await db.ref(`profiles/${uid}`).get();
  if (profileSnap.exists() && profileSnap.child("is_suspended").val() === true) {
    throw new HttpsError("permission-denied", "Account is suspended.");
  }

  const data = (request.data ?? {}) as Record<string, unknown>;
  const rawItems = Array.isArray(data.items) ? data.items : [];
  if (rawItems.length === 0) {
    throw new HttpsError("invalid-argument", "Order must contain at least one item.");
  }

  const deliveryType = data.delivery_type === "pickup" ? "pickup" : "delivery";
  const paymentMethod = String(data.payment_method ?? "cash_on_delivery");
  if (
    !["cash_on_delivery", "instapay", "vodafone_cash", "online_card"].includes(
      paymentMethod
    )
  ) {
    throw new HttpsError("invalid-argument", "Unsupported payment method.");
  }

  const settingsSnap = await db.ref("app_settings").get();
  const settings = (settingsSnap.val() ?? {}) as Record<string, unknown>;
  const defaultDeliveryFee = Number(settings.default_delivery_fee ?? 25);

  const computedItems: OrderItemComputed[] = [];
  const vendorIdsMap: Record<string, boolean> = {};
  let subtotal = 0;
  let primaryVendorId = "";
  let resolvedDeliveryFee = deliveryType === "pickup" ? 0 : defaultDeliveryFee;

  for (const entry of rawItems) {
    const item = (entry ?? {}) as Record<string, unknown>;
    const productId = String(item.product_id ?? "").trim();
    const quantity = Math.floor(Number(item.quantity ?? 0));
    if (!productId || quantity < 1 || quantity > 50) {
      throw new HttpsError("invalid-argument", "Invalid product quantity.");
    }

    const prodSnap = await db.ref(`products/${productId}`).get();
    if (!prodSnap.exists()) {
      throw new HttpsError("not-found", `Product ${productId} does not exist.`);
    }
    const prodRaw = prodSnap.val() as Record<string, unknown>;
    const snapshot: ProductSnapshot = {
      id: productId,
      vendorId: String(prodRaw.vendor_id ?? ""),
      name: String(prodRaw.name ?? ""),
      price: Number(prodRaw.price ?? 0),
      discountPrice:
        prodRaw.discount_price != null ? Number(prodRaw.discount_price) : null,
      isAvailable: prodRaw.is_available !== false,
      isDeleted: prodRaw.is_deleted === true,
      stockQuantity:
        prodRaw.stock_quantity != null ? Number(prodRaw.stock_quantity) : null,
    };

    if (
      snapshot.stockQuantity != null &&
      snapshot.stockQuantity < quantity
    ) {
      throw new HttpsError(
        "failed-precondition",
        `Insufficient stock for ${snapshot.name}.`
      );
    }

    let unitPrice: number;
    try {
      unitPrice = resolveProductUnitPrice(snapshot);
    } catch {
      throw new HttpsError(
        "failed-precondition",
        `Product ${snapshot.name || productId} is unavailable.`
      );
    }

    const vendorSnap = await db.ref(`vendors/${snapshot.vendorId}`).get();
    if (vendorSnap.exists() && vendorSnap.child("is_active").val() === false) {
      throw new HttpsError(
        "failed-precondition",
        "One or more vendors are currently inactive."
      );
    }

    if (!primaryVendorId) {
      primaryVendorId = snapshot.vendorId;
      if (deliveryType === "delivery" && vendorSnap.exists()) {
        const vFee = Number(vendorSnap.child("delivery_fee").val());
        if (!Number.isNaN(vFee) && vFee >= 0) {
          resolvedDeliveryFee = vFee;
        }
      }
    }

    vendorIdsMap[snapshot.vendorId] = true;
    const lineTotal = Number((unitPrice * quantity).toFixed(2));
    subtotal = Number((subtotal + lineTotal).toFixed(2));
    computedItems.push({
      product_id: productId,
      product_name: snapshot.name,
      vendor_id: snapshot.vendorId,
      unit_price: unitPrice,
      quantity,
      total_price: lineTotal,
    });
  }

  let discountAmount = 0;
  let appliedPromoId: string | null = null;
  const promoCode = String(data.promo_code ?? "").trim().toUpperCase();

  if (promoCode) {
    const promosSnap = await db
      .ref("promo_codes")
      .orderByChild("code")
      .equalTo(promoCode)
      .get();
    if (!promosSnap.exists()) {
      throw new HttpsError("not-found", "Invalid promo code.");
    }

    let matchedId = "";
    let matchedPromo: PromoRecord | null = null;
    promosSnap.forEach((child) => {
      matchedId = child.key ?? "";
      matchedPromo = normalizePromoRecord(
        matchedId,
        child.val() as Record<string, unknown>
      );
      return true;
    });

    if (!matchedPromo) {
      throw new HttpsError("not-found", "Promo code not found.");
    }
    const promo = matchedPromo as PromoRecord;
    if (promo.vendorId && promo.vendorId !== primaryVendorId) {
      throw new HttpsError("failed-precondition", "Promo does not apply to this kitchen.");
    }

    const usageSnap = await db
      .ref("promo_code_usage")
      .orderByChild("user_id")
      .equalTo(uid)
      .get();
    let userUsageCount = 0;
    usageSnap.forEach((u) => {
      if (u.child("promo_code_id").val() === promo.id) {
        userUsageCount += 1;
      }
      return false;
    });

    try {
      discountAmount = computePromoDiscount(
        promo,
        subtotal,
        resolvedDeliveryFee,
        userUsageCount
      );
      appliedPromoId = promo.id;
    } catch (err) {
      throw new HttpsError(
        "failed-precondition",
        err instanceof Error ? err.message : "Promo validation failed."
      );
    }
  }

  const totalAmount = Number(
    Math.max(1, subtotal + resolvedDeliveryFee - discountAmount).toFixed(2)
  );
  const nowIso = new Date().toISOString();
  const orderRef = db.ref("orders").push();
  const orderId = orderRef.key!;
  const orderNumber = `SK-${Math.floor(100000 + Math.random() * 900000)}`;
  const paymentReference = String(data.payment_reference ?? "").trim();
  const initialPaymentStatus =
    paymentMethod === "cash_on_delivery"
      ? "pending"
      : paymentReference.length > 0
      ? "awaiting_verification"
      : "pending";

  const orderPayload = {
    id: orderId,
    order_number: orderNumber,
    customer_id: uid,
    customer_name: String(
      data.customer_name ?? profileSnap.child("full_name").val() ?? "عميل"
    ),
    customer_phone: String(
      data.customer_phone ?? profileSnap.child("phone").val() ?? ""
    ),
    vendor_id: primaryVendorId,
    vendor_ids: vendorIdsMap,
    items: computedItems,
    subtotal,
    delivery_fee: resolvedDeliveryFee,
    discount_amount: discountAmount,
    total_amount: totalAmount,
    promo_code: promoCode || null,
    delivery_type: deliveryType,
    delivery_address:
      data.delivery_address && typeof data.delivery_address === "object"
        ? data.delivery_address
        : null,
    notes: data.notes ? String(data.notes) : null,
    payment_method: paymentMethod,
    payment_reference: paymentReference || null,
    payment_status: initialPaymentStatus,
    status: "pending",
    status_history: [
      {
        status: "pending",
        timestamp: nowIso,
        actor_id: uid,
        note: "Order placed",
      },
    ],
    created_at: nowIso,
    updated_at: nowIso,
  };

  await orderRef.set(orderPayload);

  if (appliedPromoId) {
    const usageRef = db.ref("promo_code_usage").push();
    await usageRef.set({
      id: usageRef.key,
      promo_code_id: appliedPromoId,
      user_id: uid,
      order_id: orderId,
      discount_amount: discountAmount,
      used_at: nowIso,
    });
    const currentUsesRef = db.ref(`promo_codes/${appliedPromoId}/current_uses`);
    await currentUsesRef.transaction((cur) => (typeof cur === "number" ? cur + 1 : 1));
  }

  for (const vid of Object.keys(vendorIdsMap)) {
    await db.ref(`vendor_orders/${vid}/${orderId}`).set({
      order_id: orderId,
      created_at: nowIso,
    });
    const notifRef = db.ref(`notifications/${vid}`).push();
    await notifRef.set({
      id: notifRef.key,
      title: `طلب جديد #${orderNumber}`,
      body: `إجمالي ${totalAmount} ج.م — ${computedItems.length} أصناف`,
      type: "order",
      order_id: orderId,
      is_read: false,
      created_at: nowIso,
    });
  }

  return orderPayload;
});

/**
 * Authoritative order status transition callable enforcing ownership & state machine.
 */
export const updateOrderStatus = onCall(async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Authentication is required.");
  }
  const uid = request.auth.uid;
  const data = (request.data ?? {}) as Record<string, unknown>;
  const orderId = String(data.order_id ?? "").trim();
  const nextStatus = String(data.status ?? "").trim();
  const note = data.note ? String(data.note).trim() : "";

  if (!orderId || !nextStatus) {
    throw new HttpsError("invalid-argument", "order_id and status are required.");
  }

  const orderRef = db.ref(`orders/${orderId}`);
  const orderSnap = await orderRef.get();
  if (!orderSnap.exists()) {
    throw new HttpsError("not-found", "Order not found.");
  }

  const order = orderSnap.val() as Record<string, unknown>;
  const currentStatus = String(order.status ?? "pending");
  const isAdmin = await isAdminUser(
    uid,
    request.auth.token as Record<string, unknown>
  );
  const vendorIds = (order.vendor_ids ?? {}) as Record<string, boolean>;
  const isVendor = order.vendor_id === uid || vendorIds[uid] === true;
  const isCustomer = order.customer_id === uid;

  let actorRole: ActorRole | null = null;
  if (isAdmin) {
    actorRole = "admin";
  } else if (isVendor) {
    actorRole = "vendor";
  } else if (isCustomer) {
    actorRole = "customer";
  }

  if (!actorRole || !isValidOrderStatusTransition(currentStatus, nextStatus, actorRole)) {
    throw new HttpsError(
      "permission-denied",
      `Transition ${currentStatus} -> ${nextStatus} is not allowed.`
    );
  }

  const nowIso = new Date().toISOString();
  const history = Array.isArray(order.status_history) ? [...order.status_history] : [];
  history.push({
    status: nextStatus,
    timestamp: nowIso,
    actor_id: uid,
    note: note || `Updated by ${actorRole}`,
  });

  const updates: Record<string, unknown> = {
    status: nextStatus,
    status_history: history,
    updated_at: nowIso,
  };
  if ((nextStatus === "cancelled" || nextStatus === "rejected") && note) {
    updates.cancel_reason = note;
  }
  await orderRef.update(updates);

  const customerId = String(order.customer_id ?? "");
  if (customerId && customerId !== uid) {
    const notifRef = db.ref(`notifications/${customerId}`).push();
    await notifRef.set({
      id: notifRef.key,
      title: `تحديث حالة الطلب #${order.order_number ?? orderId}`,
      body: `الحالة الآن: ${nextStatus}`,
      type: "order",
      order_id: orderId,
      is_read: false,
      created_at: nowIso,
    });
  }

  return { ok: true, order_id: orderId, status: nextStatus, updated_at: nowIso };
});

/**
 * Paymob Server-to-Server HMAC-SHA512 webhook verification.
 */
export const verifyPaymobWebhook = onRequest(
  { secrets: [paymobHmacSecret] },
  async (req, res) => {
    if (req.method !== "POST") {
      res.status(405).json({ error: "Method not allowed" });
      return;
    }

    let hmacSecret = "";
    try {
      hmacSecret = paymobHmacSecret.value();
    } catch {
      hmacSecret = "";
    }
    if (!hmacSecret) {
      hmacSecret = process.env.PAYMOB_HMAC_SECRET ?? "";
    }
    if (!hmacSecret) {
      res.status(503).json({ error: "Payment webhook secret not configured." });
      return;
    }

  const receivedHmac = String(req.query.hmac ?? req.headers["x-paymob-hmac"] ?? "");
  const obj = (req.body?.obj ?? req.body ?? {}) as Record<string, unknown>;
  const sourceData = (obj.source_data ?? {}) as Record<string, unknown>;
  const orderObj = (obj.order ?? {}) as Record<string, unknown>;

  const concatString = [
    obj.amount_cents,
    obj.created_at,
    obj.currency,
    obj.error_occured,
    obj.has_parent_transaction,
    obj.id,
    obj.integration_id,
    obj.is_3d_secure,
    obj.is_auth,
    obj.is_capture,
    obj.is_refunded,
    obj.is_standalone_payment,
    obj.is_voided,
    orderObj.id,
    obj.owner,
    obj.pending,
    sourceData.pan,
    sourceData.sub_type,
    sourceData.type,
    obj.success,
  ]
    .map((v) => String(v ?? ""))
    .join("");

  const computedHmac = crypto
    .createHmac("sha512", hmacSecret)
    .update(concatString)
    .digest("hex");

  const valid =
    receivedHmac.length === computedHmac.length &&
    crypto.timingSafeEqual(
      Buffer.from(computedHmac, "utf8"),
      Buffer.from(receivedHmac.toLowerCase(), "utf8")
    );

  if (!valid) {
    res.status(401).json({ error: "Invalid HMAC signature." });
    return;
  }

  const merchantOrderId = String(orderObj.merchant_order_id ?? "").trim();
  if (!merchantOrderId) {
    res.status(400).json({ error: "Missing merchant_order_id." });
    return;
  }

  const orderRef = db.ref(`orders/${merchantOrderId}`);
  const orderSnap = await orderRef.get();
  if (!orderSnap.exists()) {
    res.status(404).json({ error: "Order not found." });
    return;
  }

  const orderVal = (orderSnap.val() ?? {}) as Record<string, unknown>;
  const amountCents = Number(obj.amount_cents ?? 0);
  const currency = String(obj.currency ?? "EGP").toUpperCase();
  if (amountCents > 0) {
    if (currency && currency !== "EGP") {
      res.status(400).json({ error: "Unsupported currency." });
      return;
    }
    const expectedCents = Math.round(Number(orderVal.total_amount ?? 0) * 100);
    if (Math.abs(amountCents - expectedCents) > 1) {
      res.status(400).json({ error: "Amount mismatch." });
      return;
    }
  }

  const isRefunded = obj.is_refunded === true || obj.is_voided === true;
  const isSuccess = !isRefunded && obj.success === true;
  const isPending = !isRefunded && !isSuccess && obj.pending === true;
  const nextStatus = isRefunded
    ? "refunded"
    : isSuccess
      ? "verified"
      : isPending
        ? "pending"
        : "failed";

  const txId = String(obj.id ?? "").trim();
  const txKey = txId ? `paymob_${txId}` : `paymob_${merchantOrderId}`;
  const txRef = db.ref(`payment_transactions/${txKey}`);
  const existingTxSnap = await txRef.get();
  if (
    existingTxSnap.exists() &&
    existingTxSnap.child("status").val() === nextStatus &&
    existingTxSnap.child("order_id").val() === merchantOrderId
  ) {
    res.status(200).json({
      verified: isSuccess,
      status: nextStatus,
      duplicate: true,
    });
    return;
  }

  const currentPaymentStatus = String(orderVal.payment_status ?? "pending");
  // Prevent stale webhooks from downgrading refunded or verified orders
  const shouldUpdateOrder =
    currentPaymentStatus !== "refunded" &&
    !(currentPaymentStatus === "verified" && nextStatus === "failed");

  const nowIso = new Date().toISOString();
  if (shouldUpdateOrder) {
    await orderRef.update({
      payment_status: nextStatus,
      payment_reference: txId,
      updated_at: nowIso,
    });
  }

  await txRef.set({
    id: txKey,
    order_id: merchantOrderId,
    user_id: String(orderVal.customer_id ?? ""),
    method: "online_card",
    amount: Number(orderVal.total_amount ?? 0),
    status: nextStatus,
    provider_tx_id: txId,
    updated_at: nowIso,
  });

  res.status(200).json({
    verified: isSuccess,
    status: nextStatus,
    duplicate: false,
  });
});

/**
 * Admin-only Vendor Moderation (approve, unverify, suspend, activate).
 */
export const adminManageVendor = onCall(async (request) => {
  if (
    !request.auth ||
    !(await isAdminUser(
      request.auth.uid,
      request.auth.token as Record<string, unknown>
    ))
  ) {
    throw new HttpsError("permission-denied", "Admin privileges required.");
  }

  const data = (request.data ?? {}) as Record<string, unknown>;
  const vendorId = String(data.vendor_id ?? "").trim();
  const action = String(data.action ?? "").trim();
  if (!vendorId || !["approve", "unverify", "suspend", "activate"].includes(action)) {
    throw new HttpsError("invalid-argument", "Invalid vendor_id or action.");
  }

  const vendorRef = db.ref(`vendors/${vendorId}`);
  const snap = await vendorRef.get();
  if (!snap.exists()) {
    throw new HttpsError("not-found", "Vendor not found.");
  }

  const nowIso = new Date().toISOString();
  const patch: Record<string, unknown> = { updated_at: nowIso };
  if (action === "approve") {
    patch.is_verified = true;
    patch.is_active = true;
  } else if (action === "unverify") {
    patch.is_verified = false;
  } else if (action === "suspend") {
    patch.is_active = false;
  } else if (action === "activate") {
    patch.is_active = true;
  }

  await vendorRef.update(patch);

  const notifRef = db.ref(`notifications/${vendorId}`).push();
  await notifRef.set({
    id: notifRef.key,
    title: "تحديث حالة المتجر",
    body: `تم تنفيذ إجراء الإدارة: ${action}`,
    type: "admin",
    is_read: false,
    created_at: nowIso,
  });

  await writeAdminAuditLog({
    actorUid: request.auth.uid,
    actorToken: request.auth.token as Record<string, unknown>,
    action: `vendor_${action}`,
    targetType: "vendor",
    targetId: vendorId,
    summary: `Vendor ${vendorId} ${action}`,
    before: {
      is_verified: snap.child("is_verified").val() ?? null,
      is_active: snap.child("is_active").val() ?? null,
    },
    after: patch,
    nowIso,
  });

  return { ok: true, vendor_id: vendorId, action };
});

/**
 * Admin-only User Moderation (suspend, unsuspend, set_role, delete).
 */
export const adminManageUser = onCall(async (request) => {
  if (
    !request.auth ||
    !(await isAdminUser(
      request.auth.uid,
      request.auth.token as Record<string, unknown>
    ))
  ) {
    throw new HttpsError("permission-denied", "Admin privileges required.");
  }

  const data = (request.data ?? {}) as Record<string, unknown>;
  const targetUid = String(data.user_id ?? "").trim();
  const action = String(data.action ?? "").trim();
  if (
    !targetUid ||
    !["suspend", "unsuspend", "set_role", "delete"].includes(action)
  ) {
    throw new HttpsError("invalid-argument", "Invalid user_id or action.");
  }

  const profileRef = db.ref(`profiles/${targetUid}`);
  const nowIso = new Date().toISOString();

  if (action === "delete") {
    if (targetUid === request.auth.uid) {
      throw new HttpsError(
        "failed-precondition",
        "You cannot delete your own active admin account."
      );
    }

    const existingProfileSnap = await profileRef.get();
    const existingProfile = (existingProfileSnap.val() ?? {}) as Record<string, unknown>;
    const targetIsAdmin = await isAdminUser(targetUid, undefined, true);
    if (
      targetIsAdmin ||
      String(existingProfile.role ?? "").toLowerCase() === "admin" ||
      existingProfile.is_admin === true
    ) {
      throw new HttpsError(
        "permission-denied",
        "Admin accounts cannot be deleted through user moderation."
      );
    }

    let authDeleted = false;
    try {
      await admin.auth().deleteUser(targetUid);
      authDeleted = true;
    } catch (err: unknown) {
      const code =
        typeof err === "object" && err !== null && "code" in err
          ? String((err as { code?: unknown }).code ?? "")
          : "";
      if (code === "auth/user-not-found") {
        authDeleted = false;
      } else {
        throw new HttpsError(
          "internal",
          "Failed to delete Firebase Authentication user."
        );
      }
    }

    // Remove personal/transient user nodes while strictly preserving financial orders,
    // payment_transactions, support_tickets, support_messages, and admin_audit_logs.
    await Promise.all([
      profileRef.remove(),
      db.ref(`addresses/${targetUid}`).remove(),
      db.ref(`favorites/${targetUid}`).remove(),
      db.ref(`notifications/${targetUid}`).remove(),
      db.ref(`vendors_private/${targetUid}`).remove(),
    ]);

    const vendorRef = db.ref(`vendors/${targetUid}`);
    const vendorSnap = await vendorRef.get();
    if (vendorSnap.exists()) {
      await vendorRef.update({
        is_active: false,
        is_verified: false,
        owner_deleted: true,
        deleted_at: nowIso,
        updated_at: nowIso,
      });
    }

    // Soft-delete vendor products so they hide from storefront without breaking order snapshots
    const vendorProductsSnap = await db
      .ref("products")
      .orderByChild("vendor_id")
      .equalTo(targetUid)
      .get();
    if (vendorProductsSnap.exists()) {
      const productUpdates: Record<string, unknown> = {};
      vendorProductsSnap.forEach((child) => {
        if (child.key) {
          productUpdates[`products/${child.key}/is_deleted`] = true;
          productUpdates[`products/${child.key}/is_available`] = false;
          productUpdates[`products/${child.key}/updated_at`] = nowIso;
        }
        return false;
      });
      if (Object.keys(productUpdates).length > 0) {
        await db.ref().update(productUpdates);
      }
    }

    await writeAdminAuditLog({
      actorUid: request.auth.uid,
      actorToken: request.auth.token as Record<string, unknown>,
      action: "user_delete",
      targetType: "user",
      targetId: targetUid,
      summary: `Deleted account ${String(existingProfile.email ?? existingProfile.full_name ?? targetUid)} (auth_deleted=${authDeleted}); preserved orders/payments/support logs`,
      before: {
        role: existingProfile.role ?? null,
        email: existingProfile.email ?? null,
        had_vendor: vendorSnap.exists(),
      },
      after: {
        deleted: true,
        auth_deleted: authDeleted,
        vendor_deactivated: vendorSnap.exists(),
      },
      nowIso,
    });

    return {
      ok: true,
      user_id: targetUid,
      deleted: true,
      auth_deleted: authDeleted,
      vendor_deactivated: vendorSnap.exists(),
    };
  }

  if (action === "suspend" || action === "unsuspend") {
    const suspended = action === "suspend";
    await profileRef.update({ is_suspended: suspended, updated_at: nowIso });
    try {
      await admin.auth().updateUser(targetUid, { disabled: suspended });
    } catch {
      // Target user might exist in RTDB only in dev/test fixtures
    }
    await writeAdminAuditLog({
      actorUid: request.auth.uid,
      actorToken: request.auth.token as Record<string, unknown>,
      action: suspended ? "user_suspend" : "user_unsuspend",
      targetType: "user",
      targetId: targetUid,
      summary: `User ${targetUid} ${suspended ? "suspended" : "unsuspended"}`,
      after: { is_suspended: suspended },
      nowIso,
    });
    return { ok: true, user_id: targetUid, is_suspended: suspended };
  }

  const role = String(data.role ?? "");
  if (!["customer", "vendor", "admin"].includes(role)) {
    throw new HttpsError("invalid-argument", "Invalid role.");
  }

  await profileRef.update({
    role,
    is_admin: role === "admin",
    updated_at: nowIso,
  });

  if (role === "admin") {
    await db.ref(`admins/${targetUid}`).set(true);
  } else {
    await db.ref(`admins/${targetUid}`).remove();
  }

  try {
    await admin.auth().setCustomUserClaims(targetUid, {
      admin: role === "admin",
      role,
    });
  } catch {
    // Target user might exist in RTDB only in dev/test fixtures
  }

  await writeAdminAuditLog({
    actorUid: request.auth.uid,
    actorToken: request.auth.token as Record<string, unknown>,
    action: "user_set_role",
    targetType: "user",
    targetId: targetUid,
    summary: `User ${targetUid} role set to ${role}`,
    after: { role, is_admin: role === "admin" },
    nowIso,
  });

  return { ok: true, user_id: targetUid, role };
});

/**
 * Admin-only InstaPay / Vodafone Cash manual payment verification.
 */
export const adminVerifyPayment = onCall(async (request) => {
  if (
    !request.auth ||
    !(await isAdminUser(
      request.auth.uid,
      request.auth.token as Record<string, unknown>
    ))
  ) {
    throw new HttpsError("permission-denied", "Admin privileges required.");
  }

  const data = (request.data ?? {}) as Record<string, unknown>;
  const orderId = String(data.order_id ?? "").trim();
  const approved = data.approved === true;
  if (!orderId) {
    throw new HttpsError("invalid-argument", "order_id is required.");
  }

  const orderRef = db.ref(`orders/${orderId}`);
  const orderSnap = await orderRef.get();
  if (!orderSnap.exists()) {
    throw new HttpsError("not-found", "Order not found.");
  }

  const nowIso = new Date().toISOString();
  const nextPaymentStatus = approved ? "verified" : "failed";
  await orderRef.update({
    payment_status: nextPaymentStatus,
    verified_by_admin: request.auth.uid,
    updated_at: nowIso,
  });

  const customerId = String(orderSnap.child("customer_id").val() ?? "");
  if (customerId) {
    const notifRef = db.ref(`notifications/${customerId}`).push();
    await notifRef.set({
      id: notifRef.key,
      title: approved ? "تم تأكيد الدفع بنجاح" : "فشل التحقق من الدفع",
      body: `الطلب #${orderSnap.child("order_number").val() ?? orderId}`,
      type: "payment",
      order_id: orderId,
      is_read: false,
      created_at: nowIso,
    });
  }

  await writeAdminAuditLog({
    actorUid: request.auth.uid,
    actorToken: request.auth.token as Record<string, unknown>,
    action: approved ? "payment_verified" : "payment_rejected",
    targetType: "order",
    targetId: orderId,
    summary: `Order ${orderId} payment ${nextPaymentStatus}`,
    before: { payment_status: orderSnap.child("payment_status").val() ?? null },
    after: { payment_status: nextPaymentStatus },
    nowIso,
  });

  return { ok: true, order_id: orderId, payment_status: nextPaymentStatus };
});

/**
 * Recomputes product rating and vendor average rating when reviews change.
 */
export const syncVendorRatingOnReview = onValueWritten(
  "/reviews/{productId}/{reviewId}",
  async (event) => {
    const productId = event.params.productId;
    const reviewsSnap = await db.ref(`reviews/${productId}`).get();
    let count = 0;
    let sum = 0;
    reviewsSnap.forEach((child) => {
      const rating = Number(child.child("rating").val() ?? 0);
      if (rating >= 1 && rating <= 5) {
        count += 1;
        sum += rating;
      }
      return false;
    });

    const avg = count > 0 ? Number((sum / count).toFixed(2)) : 5.0;
    const prodRef = db.ref(`products/${productId}`);
    const prodSnap = await prodRef.get();
    if (!prodSnap.exists()) return;

    await prodRef.update({ rating: avg, total_reviews: count });

    const vendorId = String(prodSnap.child("vendor_id").val() ?? "");
    if (!vendorId) return;

    const vendorProdsSnap = await db
      .ref("products")
      .orderByChild("vendor_id")
      .equalTo(vendorId)
      .get();
    let vendorSum = 0;
    let vendorReviews = 0;
    vendorProdsSnap.forEach((p) => {
      if (p.child("is_deleted").val() === true) return false;
      const pCount = Number(p.child("total_reviews").val() ?? 0);
      const pRating = Number(p.child("rating").val() ?? 5);
      if (pCount > 0) {
        vendorSum += pRating * pCount;
        vendorReviews += pCount;
      }
      return false;
    });

    const vendorAvg =
      vendorReviews > 0 ? Number((vendorSum / vendorReviews).toFixed(2)) : 5.0;
    await db.ref(`vendors/${vendorId}`).update({
      rating: vendorAvg,
      total_reviews: vendorReviews,
    });
  }
);

/**
 * Trusted server-side admin verification callable.
 * Grants/confirms admin strictly via Firebase Custom Claim `admin === true`
 * or `/admins/$uid === true` — never trusts email strings or client profile flags.
 */
export const verifyAdminSession = onCall(async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Authentication is required.");
  }
  const uid = request.auth.uid;
  const token = request.auth.token as Record<string, unknown>;
  const adminSnap = await db.ref(`admins/${uid}`).get();
  const inAdminNode = adminSnap.exists() && adminSnap.val() === true;
  const hasClaim = token.admin === true;

  if (!hasClaim && !inAdminNode) {
    return { isAdmin: false, uid, role: "unauthorized" };
  }

  if (inAdminNode && !hasClaim) {
    try {
      await admin.auth().setCustomUserClaims(uid, {
        admin: true,
        role: "admin",
      });
    } catch {
      // Ignore if auth emulator/offline mode lacks IAM permissions
    }
  }

  return {
    isAdmin: true,
    uid,
    role: "admin",
    email: typeof token.email === "string" ? token.email : null,
  };
});

/**
 * Creates a persistent Customer or Vendor support ticket + initial conversation message.
 * Supports 4-level priority, SLA deadlines, Storage attachment validation,
 * idempotency (`client_request_id`), and real-time Admin inbox notifications.
 */
export const createSupportTicket = onCall(async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Authentication is required.");
  }
  const uid = request.auth.uid;
  const profileSnap = await db.ref(`profiles/${uid}`).get();
  const profile = (profileSnap.val() ?? {}) as Record<string, unknown>;
  if (profile.is_suspended === true) {
    throw new HttpsError("permission-denied", "Account is suspended.");
  }

  const data = (request.data ?? {}) as Record<string, unknown>;
  let clientRequestId: string | null = null;
  let priority;
  let attachment;
  try {
    clientRequestId = sanitizeClientRequestId(data.client_request_id);
    priority = normalizeTicketPriority(data.priority);
    attachment = validateSupportAttachment(
      data.attachment_url,
      data.attachment_path,
      uid
    );
  } catch (err) {
    const msg = err instanceof Error ? err.message : "Invalid ticket parameters.";
    if (msg === "FORBIDDEN_ATTACHMENT_OWNER") {
      throw new HttpsError("permission-denied", "Cannot attach another user's file.");
    }
    throw new HttpsError("invalid-argument", msg);
  }

  // Idempotent duplicate check
  if (clientRequestId) {
    const idemSnap = await db
      .ref(`support_idempotency/${uid}/${clientRequestId}`)
      .get();
    if (idemSnap.exists()) {
      const existingTicketId = String(idemSnap.child("ticket_id").val() ?? "");
      const existingMsgId = String(idemSnap.child("message_id").val() ?? "");
      if (existingTicketId) {
        const [tSnap, mSnap] = await Promise.all([
          db.ref(`support_tickets/${existingTicketId}`).get(),
          existingMsgId
            ? db.ref(`support_messages/${existingTicketId}/${existingMsgId}`).get()
            : Promise.resolve(null),
        ]);
        if (tSnap.exists()) {
          return {
            ok: true,
            duplicate: true,
            ticket: tSnap.val(),
            initial_message: mSnap?.val() ?? null,
          };
        }
      }
    }
  }

  const subject = String(data.subject ?? "").trim();
  const message = String(data.message ?? "").trim();
  const category = String(data.category ?? "general").trim() || "general";
  const orderIdRaw = String(data.order_id ?? "").trim();
  const requestedProductId = String(data.product_id ?? "").trim();
  const requestedProductName = String(data.product_name ?? "").trim();

  if (subject.length < 3 || subject.length > 200) {
    throw new HttpsError(
      "invalid-argument",
      "Subject must be between 3 and 200 characters."
    );
  }
  if (message.length < 2 || message.length > 2000) {
    throw new HttpsError(
      "invalid-argument",
      "Message must be between 2 and 2000 characters."
    );
  }

  const verifiedRole =
    String(profile.role ?? "").toLowerCase() === "vendor" ? "vendor" : "customer";
  const token = request.auth.token as Record<string, unknown>;
  const userName = String(
    profile.full_name ?? data.user_name ?? token.name ?? "مستخدم ست الكل"
  ).trim();
  const userEmail = String(
    profile.email ?? data.user_email ?? token.email ?? ""
  ).trim();

  let orderNumber: string | null = null;
  let productId: string | null = requestedProductId || null;
  let productName: string | null = requestedProductName || null;
  let orderItemsSummary: string | null = null;
  let vendorId: string | null = null;
  let vendorName: string | null = null;

  if (orderIdRaw) {
    const ordSnap = await db.ref(`orders/${orderIdRaw}`).get();
    if (!ordSnap.exists()) {
      throw new HttpsError("not-found", "Associated order does not exist.");
    }
    const ord = (ordSnap.val() ?? {}) as Record<string, unknown>;
    const isOrderOwner =
      ord.customer_id === uid ||
      ord.vendor_id === uid ||
      (typeof ord.vendor_ids === "object" &&
        ord.vendor_ids !== null &&
        (ord.vendor_ids as Record<string, unknown>)[uid] === true);
    if (!isOrderOwner) {
      throw new HttpsError(
        "permission-denied",
        "You are not associated with that order."
      );
    }

    orderNumber = ord.order_number ? String(ord.order_number).trim() : null;
    vendorId = ord.vendor_id ? String(ord.vendor_id).trim() : null;
    vendorName = ord.vendor_name ? String(ord.vendor_name).trim() : null;
    if (!vendorName && vendorId) {
      const vSnap = await db.ref(`vendors/${vendorId}`).get();
      if (vSnap.exists()) {
        vendorName = String(
          vSnap.child("shop_name").val() ??
            vSnap.child("business_name").val() ??
            ""
        ).trim() || null;
      }
    }

    const rawItems = ord.items ?? ord.order_items;
    const itemList: Record<string, unknown>[] = Array.isArray(rawItems)
      ? rawItems.filter((it): it is Record<string, unknown> => !!it && typeof it === "object")
      : rawItems && typeof rawItems === "object"
        ? Object.values(rawItems as Record<string, unknown>).filter(
            (it): it is Record<string, unknown> => !!it && typeof it === "object"
          )
        : [];

    const itemLabels: string[] = [];
    const plainNames: string[] = [];
    for (const it of itemList) {
      const pName = String(
        it.product_name ?? it.product_name_snapshot ?? it.name ?? ""
      ).trim();
      const pId = String(it.product_id ?? "").trim();
      const qty = Math.max(1, Number(it.quantity ?? 1) || 1);
      if (pName) {
        plainNames.push(pName);
        itemLabels.push(qty > 1 ? `${qty}x ${pName}` : pName);
        if (requestedProductId && pId === requestedProductId) {
          productId = pId;
          productName = pName;
        }
      }
    }

    if (itemLabels.length > 0) {
      orderItemsSummary = itemLabels.join("، ");
    }
    if (!productName && plainNames.length > 0) {
      productName =
        plainNames.length === 1 ? plainNames[0] : itemLabels.join("، ");
      if (!productId && itemList.length === 1 && itemList[0].product_id) {
        productId = String(itemList[0].product_id).trim() || null;
      }
    }
  }

  const ticketRef = db.ref("support_tickets").push();
  const ticketId = ticketRef.key as string;
  const suffix = ticketId.replace(/[^a-zA-Z0-9]/g, "").slice(-6).toUpperCase();
  const ticketNumber = `TKT-${suffix || Date.now().toString().slice(-6)}`;
  const nowMs = Date.now();
  const nowIso = new Date(nowMs).toISOString();
  const sla = computeSlaDeadlines(nowMs, priority);

  const ticketData: Record<string, unknown> = {
    id: ticketId,
    ticket_number: ticketNumber,
    user_id: uid,
    user_role: verifiedRole,
    user_name: userName,
    user_email: userEmail,
    category,
    subject,
    order_id: orderIdRaw || null,
    order_number: orderNumber,
    product_id: productId,
    product_name: productName,
    order_items_summary: orderItemsSummary,
    vendor_id: vendorId,
    vendor_name: vendorName,
    status: "open",
    priority,
    last_message: message,
    last_sender_is_admin: false,
    unread_by_admin: 1,
    unread_by_user: 0,
    attachment_count: attachment.url ? 1 : 0,
    last_attachment_url: attachment.url,
    first_response_due_at: sla.firstResponseDueAt,
    resolution_due_at: sla.resolutionDueAt,
    sla_due_at: sla.firstResponseDueAt,
    client_request_id: clientRequestId,
    created_at: nowIso,
    updated_at: nowIso,
  };

  const msgRef = db.ref(`support_messages/${ticketId}`).push();
  const msgId = msgRef.key as string;
  const msgData: Record<string, unknown> = {
    id: msgId,
    ticket_id: ticketId,
    sender_id: uid,
    sender_name: userName,
    sender_role: verifiedRole,
    message,
    is_from_admin: false,
    order_id: orderIdRaw || null,
    order_number: orderNumber,
    product_name: productName,
    vendor_name: vendorName,
    attachment_url: attachment.url,
    attachment_path: attachment.path,
    client_request_id: clientRequestId,
    created_at: nowIso,
  };

  const updates: Record<string, unknown> = {};
  updates[`support_tickets/${ticketId}`] = ticketData;
  updates[`support_messages/${ticketId}/${msgId}`] = msgData;
  if (clientRequestId) {
    updates[`support_idempotency/${uid}/${clientRequestId}`] = {
      ticket_id: ticketId,
      message_id: msgId,
      created_at: nowIso,
    };
  }
  await db.ref().update(updates);

  await pushAdminNotification({
    ticketId,
    ticketNumber,
    title: `تذكرة دعم جديدة (${ticketNumber})`,
    body: `${userName}: ${subject}`,
    type: "support_new_ticket",
    priority,
    nowIso,
  });

  return { ok: true, duplicate: false, ticket: ticketData, initial_message: msgData };
});

/**
 * Replies to an existing support ticket as either the ticket owner or a verified Admin.
 * Records SLA first-response/resolution timestamps, delivers real-time Admin & Owner notifications,
 * enforces Storage attachment ownership & idempotency, and writes Admin audit logs.
 */
export const replySupportTicket = onCall(async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Authentication is required.");
  }
  const uid = request.auth.uid;
  const token = request.auth.token as Record<string, unknown>;
  const adminUser = await isAdminUser(uid, token);

  const data = (request.data ?? {}) as Record<string, unknown>;
  const ticketId = String(data.ticket_id ?? "").trim();
  const message = String(data.message ?? "").trim();
  const requestedStatus = data.status ? String(data.status).trim() : null;

  if (!ticketId) {
    throw new HttpsError("invalid-argument", "ticket_id is required.");
  }
  if (message.length < 1 || message.length > 2000) {
    throw new HttpsError(
      "invalid-argument",
      "Message must be between 1 and 2000 characters."
    );
  }

  let clientRequestId: string | null = null;
  try {
    clientRequestId = sanitizeClientRequestId(data.client_request_id);
  } catch (err) {
    throw new HttpsError(
      "invalid-argument",
      err instanceof Error ? err.message : "Invalid client_request_id."
    );
  }

  if (clientRequestId) {
    const idemSnap = await db
      .ref(`support_idempotency/${uid}/${clientRequestId}`)
      .get();
    if (idemSnap.exists()) {
      const existingTicketId = String(idemSnap.child("ticket_id").val() ?? "");
      const existingMsgId = String(idemSnap.child("message_id").val() ?? "");
      if (existingTicketId === ticketId && existingMsgId) {
        const [mSnap, tSnap] = await Promise.all([
          db.ref(`support_messages/${ticketId}/${existingMsgId}`).get(),
          db.ref(`support_tickets/${ticketId}`).get(),
        ]);
        if (mSnap.exists()) {
          return {
            ok: true,
            duplicate: true,
            message: mSnap.val(),
            status: tSnap.child("status").val() ?? "open",
          };
        }
      }
    }
  }

  const ticketRef = db.ref(`support_tickets/${ticketId}`);
  const ticketSnap = await ticketRef.get();
  if (!ticketSnap.exists()) {
    throw new HttpsError("not-found", "Ticket not found.");
  }

  const ticket = (ticketSnap.val() ?? {}) as Record<string, unknown>;
  const ownerId = String(ticket.user_id ?? "");
  if (!adminUser && ownerId !== uid) {
    throw new HttpsError(
      "permission-denied",
      "You cannot reply to another user's ticket."
    );
  }
  if (!adminUser && requestedStatus != null) {
    throw new HttpsError(
      "permission-denied",
      "Only admins can modify ticket status."
    );
  }

  let attachment;
  try {
    attachment = validateSupportAttachment(
      data.attachment_url,
      data.attachment_path,
      ownerId || uid
    );
  } catch (err) {
    const msg = err instanceof Error ? err.message : "Invalid attachment.";
    if (msg === "FORBIDDEN_ATTACHMENT_OWNER") {
      throw new HttpsError("permission-denied", "Cannot attach another user's file.");
    }
    throw new HttpsError("invalid-argument", msg);
  }

  const profileSnap = await db.ref(`profiles/${uid}`).get();
  const profile = (profileSnap.val() ?? {}) as Record<string, unknown>;
  const senderRole = adminUser
    ? "admin"
    : String(profile.role ?? ticket.user_role ?? "customer").toLowerCase() ===
          "vendor"
      ? "vendor"
      : "customer";
  const senderName = adminUser
    ? String(profile.full_name ?? "فريق دعم ست الكل")
    : String(profile.full_name ?? ticket.user_name ?? "مستخدم ست الكل");

  const nowIso = new Date().toISOString();
  const msgRef = db.ref(`support_messages/${ticketId}`).push();
  const msgId = msgRef.key as string;
  const msgData: Record<string, unknown> = {
    id: msgId,
    ticket_id: ticketId,
    sender_id: uid,
    sender_name: senderName,
    sender_role: senderRole,
    message,
    is_from_admin: adminUser,
    attachment_url: attachment.url,
    attachment_path: attachment.path,
    client_request_id: clientRequestId,
    created_at: nowIso,
  };

  let nextStatus = String(ticket.status ?? "open");
  if (adminUser) {
    if (
      requestedStatus &&
      ["open", "in_progress", "resolved", "closed"].includes(requestedStatus)
    ) {
      nextStatus = requestedStatus;
    } else if (nextStatus === "open") {
      nextStatus = "in_progress";
    }
  }

  const createdIso = String(ticket.created_at ?? nowIso);
  const ticketPatch: Record<string, unknown> = {
    last_message: message,
    last_sender_is_admin: adminUser,
    updated_at: nowIso,
    status: nextStatus,
  };
  if (attachment.url) {
    ticketPatch.attachment_count = Number(ticket.attachment_count ?? 0) + 1;
    ticketPatch.last_attachment_url = attachment.url;
  }

  if (adminUser) {
    if (!ticket.assigned_admin_id) {
      ticketPatch.assigned_admin_id = uid;
      ticketPatch.assigned_admin_name = senderName;
      ticketPatch.assigned_admin_email = String(profile.email ?? token.email ?? "");
      ticketPatch.assigned_at = nowIso;
    }
    ticketPatch.last_admin_reply_at = nowIso;
    ticketPatch.unread_by_admin = 0;
    ticketPatch.unread_by_user = Number(ticket.unread_by_user ?? 0) + 1;

    if (!ticket.first_response_at) {
      ticketPatch.first_response_at = nowIso;
      ticketPatch.first_response_ms = computeElapsedMs(createdIso, nowIso);
    }
    if (nextStatus === "resolved" || nextStatus === "closed") {
      ticketPatch.resolved_at = nowIso;
      ticketPatch.resolution_time_ms = computeElapsedMs(createdIso, nowIso);
      ticketPatch.sla_due_at = null;
    } else {
      ticketPatch.resolved_at = null;
      ticketPatch.resolution_time_ms = null;
      ticketPatch.sla_due_at = ticket.resolution_due_at ?? null;
    }
  } else {
    ticketPatch.last_user_reply_at = nowIso;
    ticketPatch.unread_by_admin = Number(ticket.unread_by_admin ?? 0) + 1;
    ticketPatch.unread_by_user = 0;
  }

  const updates: Record<string, unknown> = {};
  updates[`support_messages/${ticketId}/${msgId}`] = msgData;
  for (const [k, v] of Object.entries(ticketPatch)) {
    updates[`support_tickets/${ticketId}/${k}`] = v;
  }
  if (clientRequestId) {
    updates[`support_idempotency/${uid}/${clientRequestId}`] = {
      ticket_id: ticketId,
      message_id: msgId,
      created_at: nowIso,
    };
  }
  await db.ref().update(updates);

  if (adminUser && ownerId) {
    const notifRef = db.ref(`notifications/${ownerId}`).push();
    await notifRef.set({
      id: notifRef.key,
      title: `رد جديد من الدعم الفني (${ticket.ticket_number ?? ticketId})`,
      body: message.length > 90 ? `${message.slice(0, 90)}...` : message,
      type: "support",
      ticket_id: ticketId,
      ticket_number: ticket.ticket_number ?? null,
      is_read: false,
      created_at: nowIso,
    });

    await writeAdminAuditLog({
      actorUid: uid,
      actorToken: token,
      action: "ticket_admin_reply",
      targetType: "support_ticket",
      targetId: ticketId,
      summary: `Replied to ${ticket.ticket_number ?? ticketId} (${nextStatus})`,
      before: { status: ticket.status },
      after: { status: nextStatus, message_id: msgId, has_attachment: !!attachment.url },
      nowIso,
    });
  } else {
    await pushAdminNotification({
      ticketId,
      ticketNumber: String(ticket.ticket_number ?? ticketId),
      targetAdminUid: ticket.assigned_admin_id
        ? String(ticket.assigned_admin_id)
        : null,
      title: `رد جديد من ${senderName} (${ticket.ticket_number ?? ticketId})`,
      body: message.length > 90 ? `${message.slice(0, 90)}...` : message,
      type: "support_user_reply",
      priority: String(ticket.priority ?? "normal"),
      nowIso,
    });
  }

  return { ok: true, duplicate: false, message: msgData, status: nextStatus };
});

/**
 * Admin-only ticket status update (open, in_progress, resolved, closed)
 * + SLA resolution timing + user notification + immutable audit log.
 */
export const updateSupportTicketStatus = onCall(async (request) => {
  if (
    !request.auth ||
    !(await isAdminUser(
      request.auth.uid,
      request.auth.token as Record<string, unknown>
    ))
  ) {
    throw new HttpsError("permission-denied", "Admin privileges required.");
  }

  const data = (request.data ?? {}) as Record<string, unknown>;
  const ticketId = String(data.ticket_id ?? "").trim();
  const status = String(data.status ?? "").trim();
  if (!ticketId || !["open", "in_progress", "resolved", "closed"].includes(status)) {
    throw new HttpsError("invalid-argument", "Invalid ticket_id or status.");
  }

  const ticketRef = db.ref(`support_tickets/${ticketId}`);
  const snap = await ticketRef.get();
  if (!snap.exists()) {
    throw new HttpsError("not-found", "Ticket not found.");
  }

  const ticket = (snap.val() ?? {}) as Record<string, unknown>;
  const nowIso = new Date().toISOString();
  const createdIso = String(ticket.created_at ?? nowIso);

  const patch: Record<string, unknown> = {
    status,
    updated_at: nowIso,
  };
  if (!ticket.assigned_admin_id) {
    patch.assigned_admin_id = request.auth.uid;
    patch.assigned_at = nowIso;
  }
  if (status === "resolved" || status === "closed") {
    patch.resolved_at = nowIso;
    patch.resolution_time_ms = computeElapsedMs(createdIso, nowIso);
    patch.sla_due_at = null;
  } else {
    patch.resolved_at = null;
    patch.resolution_time_ms = null;
    patch.sla_due_at = ticket.first_response_at
      ? (ticket.resolution_due_at ?? null)
      : (ticket.first_response_due_at ?? null);
  }
  await ticketRef.update(patch);

  const ownerId = String(ticket.user_id ?? "");
  if (ownerId) {
    const statusAr =
      status === "resolved"
        ? "تم الحل ✓"
        : status === "closed"
          ? "مغلقة"
          : status === "in_progress"
            ? "قيد المعالجة"
            : "مفتوحة";
    const notifRef = db.ref(`notifications/${ownerId}`).push();
    await notifRef.set({
      id: notifRef.key,
      title: "تحديث حالة تذكرة الدعم",
      body: `التذكرة #${ticket.ticket_number ?? ticketId}: ${statusAr}`,
      type: "support",
      ticket_id: ticketId,
      ticket_number: ticket.ticket_number ?? null,
      is_read: false,
      created_at: nowIso,
    });
  }

  await writeAdminAuditLog({
    actorUid: request.auth.uid,
    actorToken: request.auth.token as Record<string, unknown>,
    action: "ticket_status_update",
    targetType: "support_ticket",
    targetId: ticketId,
    summary: `Status ${ticket.status ?? "open"} -> ${status} (${ticket.ticket_number ?? ticketId})`,
    before: { status: ticket.status ?? "open" },
    after: { status, resolved_at: patch.resolved_at ?? null },
    nowIso,
  });

  return { ok: true, ticket_id: ticketId, status };
});

/**
 * Admin-only ticket assignment strictly restricted to verified support administrators.
 */
export const assignSupportTicket = onCall(async (request) => {
  if (
    !request.auth ||
    !(await isAdminUser(
      request.auth.uid,
      request.auth.token as Record<string, unknown>
    ))
  ) {
    throw new HttpsError("permission-denied", "Admin privileges required.");
  }

  const data = (request.data ?? {}) as Record<string, unknown>;
  const ticketId = String(data.ticket_id ?? "").trim();
  const assigneeUid = String(data.assignee_uid ?? "").trim();
  if (!ticketId || !assigneeUid) {
    throw new HttpsError("invalid-argument", "ticket_id and assignee_uid are required.");
  }

  const targetIsAdmin = await isAdminUser(assigneeUid, undefined, true);
  if (!targetIsAdmin) {
    throw new HttpsError(
      "permission-denied",
      "Tickets may only be assigned to verified Admin accounts."
    );
  }

  const ticketRef = db.ref(`support_tickets/${ticketId}`);
  const snap = await ticketRef.get();
  if (!snap.exists()) {
    throw new HttpsError("not-found", "Ticket not found.");
  }
  const ticket = (snap.val() ?? {}) as Record<string, unknown>;

  const assigneeSnap = await db.ref(`profiles/${assigneeUid}`).get();
  const assigneeProfile = (assigneeSnap.val() ?? {}) as Record<string, unknown>;
  let assigneeName = String(assigneeProfile.full_name ?? "").trim();
  let assigneeEmail = String(assigneeProfile.email ?? "").trim();
  if (!assigneeName || !assigneeEmail) {
    try {
      const rec = await admin.auth().getUser(assigneeUid);
      assigneeName = assigneeName || rec.displayName || rec.email || "Admin";
      assigneeEmail = assigneeEmail || rec.email || "";
    } catch {
      assigneeName = assigneeName || "Admin";
    }
  }

  const nowIso = new Date().toISOString();
  await ticketRef.update({
    assigned_admin_id: assigneeUid,
    assigned_admin_name: assigneeName,
    assigned_admin_email: assigneeEmail,
    assigned_at: nowIso,
    updated_at: nowIso,
  });

  await pushAdminNotification({
    ticketId,
    ticketNumber: String(ticket.ticket_number ?? ticketId),
    targetAdminUid: assigneeUid,
    title: `إسناد تذكرة دعم (${ticket.ticket_number ?? ticketId})`,
    body: `تم إسناد التذكرة إلى ${assigneeName}: ${ticket.subject ?? ""}`,
    type: "support_assigned",
    priority: String(ticket.priority ?? "normal"),
    nowIso,
  });

  await writeAdminAuditLog({
    actorUid: request.auth.uid,
    actorToken: request.auth.token as Record<string, unknown>,
    action: "ticket_assign",
    targetType: "support_ticket",
    targetId: ticketId,
    summary: `Assigned ${ticket.ticket_number ?? ticketId} to ${assigneeEmail || assigneeUid}`,
    before: { assigned_admin_id: ticket.assigned_admin_id ?? null },
    after: { assigned_admin_id: assigneeUid, assigned_admin_name: assigneeName },
    nowIso,
  });

  return {
    ok: true,
    ticket_id: ticketId,
    assigned_admin_id: assigneeUid,
    assigned_admin_name: assigneeName,
    assigned_admin_email: assigneeEmail,
  };
});

/**
 * Admin-only ticket priority update (recomputes SLA deadlines & logs audit record).
 */
export const updateSupportTicketPriority = onCall(async (request) => {
  if (
    !request.auth ||
    !(await isAdminUser(
      request.auth.uid,
      request.auth.token as Record<string, unknown>
    ))
  ) {
    throw new HttpsError("permission-denied", "Admin privileges required.");
  }

  const data = (request.data ?? {}) as Record<string, unknown>;
  const ticketId = String(data.ticket_id ?? "").trim();
  if (!ticketId) {
    throw new HttpsError("invalid-argument", "ticket_id is required.");
  }

  let priority;
  try {
    priority = normalizeTicketPriority(data.priority);
  } catch (err) {
    throw new HttpsError(
      "invalid-argument",
      err instanceof Error ? err.message : "Invalid priority."
    );
  }

  const ticketRef = db.ref(`support_tickets/${ticketId}`);
  const snap = await ticketRef.get();
  if (!snap.exists()) {
    throw new HttpsError("not-found", "Ticket not found.");
  }
  const ticket = (snap.val() ?? {}) as Record<string, unknown>;
  const createdMs = Date.parse(String(ticket.created_at ?? "")) || Date.now();
  const sla = computeSlaDeadlines(createdMs, priority);
  const nowIso = new Date().toISOString();
  const isDone =
    ticket.status === "resolved" || ticket.status === "closed";

  await ticketRef.update({
    priority,
    first_response_due_at: sla.firstResponseDueAt,
    resolution_due_at: sla.resolutionDueAt,
    sla_due_at: isDone
      ? null
      : (ticket.first_response_at
          ? sla.resolutionDueAt
          : sla.firstResponseDueAt),
    updated_at: nowIso,
  });

  await writeAdminAuditLog({
    actorUid: request.auth.uid,
    actorToken: request.auth.token as Record<string, unknown>,
    action: "ticket_priority_update",
    targetType: "support_ticket",
    targetId: ticketId,
    summary: `Priority ${ticket.priority ?? "normal"} -> ${priority} (${ticket.ticket_number ?? ticketId})`,
    before: { priority: ticket.priority ?? "normal" },
    after: { priority },
    nowIso,
  });

  return { ok: true, ticket_id: ticketId, priority, ...sla };
});
