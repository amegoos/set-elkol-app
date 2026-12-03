import test from "node:test";
import assert from "node:assert/strict";
import crypto from "node:crypto";

const PROJECT_ID = "set-elkol";
const AUTH_URL = "http://127.0.0.1:19099";
const DB_URL = "http://127.0.0.1:19000";
const STORAGE_URL = "http://127.0.0.1:19199";
const STORAGE_BUCKET = "set-elkol.firebasestorage.app";
const FN_URL = `http://127.0.0.1:15001/${PROJECT_ID}/us-central1`;

async function createUser(email, password = "Password123!") {
  const res = await fetch(
    `${AUTH_URL}/identitytoolkit.googleapis.com/v1/accounts:signUp?key=fake-api-key`,
    {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ email, password, returnSecureToken: true }),
    }
  );
  const json = await res.json();
  assert.ok(json.localId && json.idToken, `Failed auth signup: ${JSON.stringify(json)}`);
  return { uid: json.localId, token: json.idToken };
}

async function signInUser(email, password = "Password123!") {
  const res = await fetch(
    `${AUTH_URL}/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=fake-api-key`,
    {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ email, password, returnSecureToken: true }),
    }
  );
  const json = await res.json();
  assert.ok(json.localId && json.idToken, `Failed auth signin: ${JSON.stringify(json)}`);
  return { uid: json.localId, token: json.idToken };
}

async function storageUpload(objectPath, { token, contentType = "image/png", bytes }) {
  const boundary = "setelkol_storage_boundary";
  const meta = JSON.stringify({ name: objectPath, contentType });
  const multipartBody = Buffer.concat([
    Buffer.from(
      `--${boundary}\r\nContent-Type: application/json; charset=utf-8\r\n\r\n${meta}\r\n--${boundary}\r\nContent-Type: ${contentType}\r\n\r\n`
    ),
    bytes,
    Buffer.from(`\r\n--${boundary}--`),
  ]);
  const res = await fetch(
    `${STORAGE_URL}/v0/b/${STORAGE_BUCKET}/o?name=${encodeURIComponent(objectPath)}`,
    {
      method: "POST",
      headers: {
        ...(token ? { Authorization: `Firebase ${token}` } : {}),
        "X-Goog-Upload-Protocol": "multipart",
        "Content-Type": `multipart/related; boundary=${boundary}`,
      },
      body: multipartBody,
    }
  );
  const text = await res.text();
  let json = null;
  try {
    json = text ? JSON.parse(text) : null;
  } catch {
    json = text;
  }
  return { status: res.status, json };
}

async function storageRead(objectPath, { token } = {}) {
  const res = await fetch(
    `${STORAGE_URL}/v0/b/${STORAGE_BUCKET}/o/${encodeURIComponent(objectPath)}?alt=media`,
    {
      method: "GET",
      headers: token ? { Authorization: `Firebase ${token}` } : {},
    }
  );
  return { status: res.status };
}

async function dbRequest(path, method, { token, admin = false, body } = {}) {
  const url = new URL(`${DB_URL}/${path}.json`);
  url.searchParams.set("ns", `${PROJECT_ID}-default-rtdb`);
  const headers = { "Content-Type": "application/json" };
  if (admin) {
    url.searchParams.set("access_token", "owner");
  } else if (token) {
    url.searchParams.set("auth", token);
  }
  const res = await fetch(url.toString(), {
    method,
    headers,
    body: body !== undefined ? JSON.stringify(body) : undefined,
  });
  const text = await res.text();
  let data = null;
  try {
    data = text ? JSON.parse(text) : null;
  } catch {
    data = text;
  }
  return { status: res.status, data };
}

async function callFunction(name, token, data) {
  const res = await fetch(`${FN_URL}/${name}`, {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
    },
    body: JSON.stringify({ data }),
  });
  const json = await res.json();
  return { status: res.status, json };
}

test("Firebase Emulator Security & Cloud Functions Suite", async (t) => {
  // Wipe emulator DB before test run
  await dbRequest("", "DELETE", { admin: true });

  const customerA = await createUser("customera@example.com");
  const customerB = await createUser("customerb@example.com");
  const vendor1 = await createUser("vendor1@example.com");
  const vendor2 = await createUser("vendor2@example.com");
  const adminUser = await createUser("realadmin@example.com");

  // Seed admin via Admin SDK equivalent ("owner" token in RTDB emulator)
  await dbRequest(`admins/${adminUser.uid}`, "PUT", { admin: true, body: true });
  await dbRequest(`profiles/${customerA.uid}`, "PUT", {
    admin: true,
    body: { id: customerA.uid, full_name: "عميل أ", role: "customer" },
  });
  await dbRequest(`profiles/${vendor1.uid}`, "PUT", {
    admin: true,
    body: { id: vendor1.uid, full_name: "مطبخ ١", role: "vendor" },
  });
  await dbRequest(`vendors/${vendor1.uid}`, "PUT", {
    admin: true,
    body: {
      id: vendor1.uid,
      owner_id: vendor1.uid,
      shop_name: "مطبخ أم أحمد",
      delivery_fee: 20,
      min_order_amount: 50,
      is_verified: true,
      is_active: true,
    },
  });

  await t.test("SEC-04: Blocks profile privilege escalation & cross-user PII read", async () => {
    const privEsc1 = await dbRequest(`profiles/${customerA.uid}/is_admin`, "PUT", {
      token: customerA.token,
      body: true,
    });
    assert.equal(privEsc1.status, 401);

    const privEsc2 = await dbRequest(`profiles/${customerA.uid}/role`, "PUT", {
      token: customerA.token,
      body: "admin",
    });
    assert.equal(privEsc2.status, 401);

    const privEsc3 = await dbRequest(`profiles/${customerA.uid}/verified`, "PUT", {
      token: customerA.token,
      body: true,
    });
    assert.equal(privEsc3.status, 401);

    const writeAdminsNode = await dbRequest(`admins/${customerA.uid}`, "PUT", {
      token: customerA.token,
      body: true,
    });
    assert.equal(writeAdminsNode.status, 401);

    const readOtherProfile = await dbRequest(`profiles/${customerA.uid}`, "GET", {
      token: customerB.token,
    });
    assert.equal(readOtherProfile.status, 401);

    const ownUpdate = await dbRequest(`profiles/${customerA.uid}`, "PATCH", {
      token: customerA.token,
      body: { full_name: "عميل أ محدث" },
    });
    assert.equal(ownUpdate.status, 200);
  });

  await t.test("SEC-07: Product ownership, price validation & soft-delete locking", async () => {
    // Vendor1 creates their own valid meal
    const createOk = await dbRequest("products/prod1", "PUT", {
      token: vendor1.token,
      body: {
        id: "prod1",
        vendor_id: vendor1.uid,
        name: "طاجن بامية باللحمة",
        price: 180,
        is_available: true,
        is_deleted: false,
      },
    });
    assert.equal(createOk.status, 200);

    // Vendor2 cannot spoof vendor_id = vendor1.uid
    const spoofCreate = await dbRequest("products/prod_spoof", "PUT", {
      token: vendor2.token,
      body: {
        id: "prod_spoof",
        vendor_id: vendor1.uid,
        name: "وجبة مزيفة",
        price: 50,
        is_available: true,
        is_deleted: false,
      },
    });
    assert.equal(spoofCreate.status, 401);

    // Vendor1 cannot transfer ownership of prod1 to vendor2
    const changeOwner = await dbRequest("products/prod1/vendor_id", "PUT", {
      token: vendor1.token,
      body: vendor2.uid,
    });
    assert.equal(changeOwner.status, 401);

    // Vendor1 cannot set price <= 0
    const badPrice = await dbRequest("products/prod1/price", "PUT", {
      token: vendor1.token,
      body: 0,
    });
    assert.equal(badPrice.status, 401);

    // Vendor1 creates another product, soft-deletes it safely, then cannot revive it
    await dbRequest("products/prod_del", "PUT", {
      token: vendor1.token,
      body: {
        id: "prod_del",
        vendor_id: vendor1.uid,
        name: "محشي مشكل",
        price: 120,
        is_available: true,
        is_deleted: false,
      },
    });
    const softDel = await dbRequest("products/prod_del", "PATCH", {
      token: vendor1.token,
      body: { is_deleted: true, is_available: false },
    });
    assert.equal(softDel.status, 200);

    const reviveDeleted = await dbRequest("products/prod_del", "PATCH", {
      token: vendor1.token,
      body: { is_deleted: false, is_available: true },
    });
    assert.equal(reviveDeleted.status, 401);
  });

  await t.test("SEC-05 & SEC-06: Cloud Function createOrder computes server prices & RTDB enforces immutability", async () => {
    // Seed a promo code by admin
    await dbRequest("promo_codes/promo1", "PUT", {
      admin: true,
      body: {
        id: "promo1",
        code: "WELCOME10",
        discount_type: "percentage",
        discount_value: 10,
        min_order_amount: 100,
        max_discount: 40,
        is_active: true,
        max_uses_per_user: 2,
      },
    });

    // Customer A places order via Cloud Function (note: client attempts to only pass product_id & qty)
    const fnRes = await callFunction("createOrder", customerA.token, {
      items: [{ product_id: "prod1", quantity: 2 }],
      promo_code: "WELCOME10",
      delivery_type: "delivery",
      payment_method: "instapay",
      payment_reference: "IP-998877",
    });
    assert.equal(fnRes.status, 200, `Unexpected createOrder status: ${JSON.stringify(fnRes.json)}`);
    const order = fnRes.json.result;
    assert.equal(order.subtotal, 360);
    assert.equal(order.discount_amount, 36);
    assert.equal(order.delivery_fee, 20);
    assert.equal(order.total_amount, 344);
    assert.equal(order.payment_status, "awaiting_verification");
    assert.equal(order.status, "pending");

    // Deleted product fails server checkout
    const delOrderRes = await callFunction("createOrder", customerA.token, {
      items: [{ product_id: "prod_del", quantity: 1 }],
      delivery_type: "delivery",
      payment_method: "cash_on_delivery",
    });
    assert.notEqual(delOrderRes.status, 200);

    // Customer B cannot read Customer A's order directly
    const readOtherOrder = await dbRequest(`orders/${order.id}`, "GET", {
      token: customerB.token,
    });
    assert.equal(readOtherOrder.status, 401);

    // Customer A cannot list ALL orders un-scoped
    const readAllOrders = await dbRequest("orders", "GET", {
      token: customerA.token,
    });
    assert.equal(readAllOrders.status, 401);

    // Customer A cannot self-verify payment
    const tamperPayment = await dbRequest(`orders/${order.id}/payment_status`, "PUT", {
      token: customerA.token,
      body: "verified",
    });
    assert.equal(tamperPayment.status, 401);

    // Customer A cannot mutate historical item price
    const tamperPrice = await dbRequest(`orders/${order.id}/items/0/unit_price`, "PUT", {
      token: customerA.token,
      body: 1,
    });
    assert.equal(tamperPrice.status, 401);

    // Vendor1 cannot skip pending -> completed
    const skipStep = await dbRequest(`orders/${order.id}/status`, "PUT", {
      token: vendor1.token,
      body: "completed",
    });
    assert.equal(skipStep.status, 401);

    // Vendor1 cannot verify their own payment before admin verification
    const vendorSelfPay = await dbRequest(`orders/${order.id}/payment_status`, "PUT", {
      token: vendor1.token,
      body: "verified",
    });
    assert.equal(vendorSelfPay.status, 401);

    // Admin verifies payment via callable
    const verifyRes = await callFunction("adminVerifyPayment", adminUser.token, {
      order_id: order.id,
      approved: true,
    });
    assert.equal(verifyRes.status, 200);
    assert.equal(verifyRes.json.result.payment_status, "verified");

    // Non-admin CANNOT invoke adminVerifyPayment
    const customerVerifyAttempt = await callFunction("adminVerifyPayment", customerA.token, {
      order_id: order.id,
      approved: false,
    });
    assert.notEqual(customerVerifyAttempt.status, 200);

    // Vendor1 cannot alter verified payment_status to refunded directly in RTDB
    const vendorMutatePay = await dbRequest(`orders/${order.id}/payment_status`, "PUT", {
      token: vendor1.token,
      body: "refunded",
    });
    assert.equal(vendorMutatePay.status, 401);

    // Vendor2 cannot hijack vendor1's order status via Cloud Function
    const wrongVendorStatus = await callFunction("updateOrderStatus", vendor2.token, {
      order_id: order.id,
      status: "accepted",
    });
    assert.notEqual(wrongVendorStatus.status, 200);

    // Non-admin cannot set product is_featured or write categories/app_settings
    const vendorFeatured = await dbRequest("products/prod1/is_featured", "PUT", {
      token: vendor1.token,
      body: true,
    });
    assert.equal(vendorFeatured.status, 401);

    const customerSettings = await dbRequest("app_settings/default_delivery_fee", "PUT", {
      token: customerA.token,
      body: 0,
    });
    assert.equal(customerSettings.status, 401);

    // Private vendor data readable only by owner/admin
    await dbRequest(`vendors_private/${vendor1.uid}`, "PUT", {
      token: vendor1.token,
      body: { national_id_last4: "4421" },
    });
    const readVendorPrivateByOther = await dbRequest(`vendors_private/${vendor1.uid}`, "GET", {
      token: vendor2.token,
    });
    assert.equal(readVendorPrivateByOther.status, 401);

    // Vendor advances order cleanly via updateOrderStatus callable
    const s1 = await callFunction("updateOrderStatus", vendor1.token, {
      order_id: order.id,
      status: "accepted",
    });
    assert.equal(s1.status, 200);
  });

  await t.test("SEC-06B: Paymob HMAC webhook rejects forged/tampered callbacks, handles duplicates & refunds", async () => {
    const onlineRes = await callFunction("createOrder", customerA.token, {
      items: [{ product_id: "prod1", quantity: 1 }],
      delivery_type: "delivery",
      payment_method: "online_card",
    });
    assert.equal(onlineRes.status, 200);
    const onlineOrder = onlineRes.json.result;
    const secret = process.env.PAYMOB_HMAC_SECRET || "sandbox_test_hmac_secret";

    function signPaymobObj(obj) {
      const sourceData = obj.source_data ?? {};
      const orderObj = obj.order ?? {};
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
      return crypto.createHmac("sha512", secret).update(concatString).digest("hex");
    }

    // 1. Forged/unsigned request rejected
    const forged = await fetch(`${FN_URL}/verifyPaymobWebhook`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ obj: { success: true, order: { merchant_order_id: onlineOrder.id } } }),
    });
    assert.ok(forged.status === 401 || forged.status === 503);

    // 2. Signed callback with tampered amount_cents (100 piasters instead of total_amount*100) rejected
    const tamperedObj = {
      id: 777001,
      amount_cents: 100,
      currency: "EGP",
      created_at: "2026-11-30T19:00:00",
      error_occured: false,
      has_parent_transaction: false,
      integration_id: 1,
      is_3d_secure: true,
      is_auth: false,
      is_capture: true,
      is_refunded: false,
      is_standalone_payment: true,
      is_voided: false,
      order: { id: 9001, merchant_order_id: onlineOrder.id },
      owner: 1,
      pending: false,
      source_data: { pan: "1234", sub_type: "MasterCard", type: "card" },
      success: true,
    };
    const tamperedHmac = signPaymobObj(tamperedObj);
    const tamperedRes = await fetch(`${FN_URL}/verifyPaymobWebhook?hmac=${tamperedHmac}`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ obj: tamperedObj }),
    });
    if (tamperedRes.status !== 503) {
      assert.equal(tamperedRes.status, 400);

      // 3. Valid Paymob sandbox callback verifies payment & writes transaction audit
      const validObj = {
        ...tamperedObj,
        id: 777002,
        amount_cents: Math.round(onlineOrder.total_amount * 100),
      };
      const validHmac = signPaymobObj(validObj);
      const validRes = await fetch(`${FN_URL}/verifyPaymobWebhook?hmac=${validHmac}`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ obj: validObj }),
      });
      assert.equal(validRes.status, 200);
      const validJson = await validRes.json();
      assert.equal(validJson.verified, true);
      assert.equal(validJson.status, "verified");
      assert.equal(validJson.duplicate, false);

      // 4. Duplicate callback idempotency check
      const dupRes = await fetch(`${FN_URL}/verifyPaymobWebhook?hmac=${validHmac}`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ obj: validObj }),
      });
      assert.equal(dupRes.status, 200);
      const dupJson = await dupRes.json();
      assert.equal(dupJson.duplicate, true);

      // 5. Refund webhook updates order & transaction to refunded
      const refundObj = {
        ...validObj,
        id: 777003,
        is_refunded: true,
        success: false,
      };
      const refundHmac = signPaymobObj(refundObj);
      const refundRes = await fetch(`${FN_URL}/verifyPaymobWebhook?hmac=${refundHmac}`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ obj: refundObj }),
      });
      assert.equal(refundRes.status, 200);
      const refundJson = await refundRes.json();
      assert.equal(refundJson.status, "refunded");

      const updatedOrder = await dbRequest(`orders/${onlineOrder.id}`, "GET", { admin: true });
      assert.equal(updatedOrder.data.payment_status, "refunded");
    }
  });

  await t.test("ADMIN-AUTH: Official admin email requires trusted server claim/node; customer & vendor denied", async () => {
    const officialAdmin = await createUser("setelkol.support@gmail.com");

    // 1. Before server claim /admins/$uid is granted, verifyAdminSession MUST deny Admin access
    const beforeGrant = await callFunction("verifyAdminSession", officialAdmin.token, {});
    assert.equal(beforeGrant.status, 200);
    assert.equal(beforeGrant.json.result.isAdmin, false);

    // Non-admin client cannot self-promote in /profiles or /admins
    const clientPromote = await dbRequest(`profiles/${officialAdmin.uid}`, "PATCH", {
      token: officialAdmin.token,
      body: { full_name: "Support Admin", role: "admin", is_admin: true },
    });
    assert.equal(clientPromote.status, 401);

    // 2. Grant trusted /admins/$uid allowlist (equivalent to Admin SDK seedAdmin.js)
    await dbRequest(`admins/${officialAdmin.uid}`, "PUT", { admin: true, body: true });
    await dbRequest(`profiles/${officialAdmin.uid}`, "PUT", {
      admin: true,
      body: {
        id: officialAdmin.uid,
        full_name: "إدارة ست الكل",
        email: "setelkol.support@gmail.com",
        role: "admin",
        is_admin: true,
      },
    });

    const afterGrant = await callFunction("verifyAdminSession", officialAdmin.token, {});
    assert.equal(afterGrant.status, 200);
    assert.equal(afterGrant.json.result.isAdmin, true);
    assert.equal(afterGrant.json.result.role, "admin");

    // 3 & 4. Customer & Vendor CANNOT access Admin verification or Admin APIs
    const custCheck = await callFunction("verifyAdminSession", customerA.token, {});
    assert.equal(custCheck.json.result.isAdmin, false);

    const vendorCheck = await callFunction("verifyAdminSession", vendor1.token, {});
    assert.equal(vendorCheck.json.result.isAdmin, false);

    const custAdminApi = await callFunction("adminManageVendor", customerA.token, {
      vendor_id: vendor1.uid,
      action: "approve",
    });
    assert.notEqual(custAdminApi.status, 200);

    const vendorAdminApi = await callFunction("adminManageVendor", vendor1.token, {
      vendor_id: vendor1.uid,
      action: "approve",
    });
    assert.notEqual(vendorAdminApi.status, 200);
  });

  await t.test("SUPPORT-E2E: Persistent Customer & Vendor tickets, Admin Inbox, replies, notifications & isolation", async () => {
    // 5. Customer creates persistent ticket via Cloud Function
    const cCreate = await callFunction("createSupportTicket", customerA.token, {
      subject: "مشكلة في توصيل الطلب",
      message: "الطلب لم يصل في الموعد المحدد",
      category: "order_issue",
      priority: "high",
    });
    assert.equal(cCreate.status, 200, `Customer ticket failed: ${JSON.stringify(cCreate.json)}`);
    const cTicket = cCreate.json.result.ticket;
    assert.ok(cTicket.id && cTicket.ticket_number.startsWith("TKT-"));
    assert.equal(cTicket.user_role, "customer");
    assert.equal(cTicket.user_id, customerA.uid);

    // 6. Vendor creates persistent ticket via Cloud Function
    const vCreate = await callFunction("createSupportTicket", vendor1.token, {
      subject: "تحديث مواعيد استلام الطلبات",
      message: "نرجو مراجعة إعدادات ساعات العمل لمطبخنا",
      category: "vendor_support",
    });
    assert.equal(vCreate.status, 200, `Vendor ticket failed: ${JSON.stringify(vCreate.json)}`);
    const vTicket = vCreate.json.result.ticket;
    assert.equal(vTicket.user_role, "vendor");

    // 7. Admin Inbox reads ALL tickets and sees both Customer & Vendor tickets
    const adminInboxRes = await dbRequest("support_tickets", "GET", {
      token: adminUser.token,
    });
    assert.equal(adminInboxRes.status, 200);
    assert.ok(adminInboxRes.data[cTicket.id], "Customer ticket missing in Admin Inbox");
    assert.ok(adminInboxRes.data[vTicket.id], "Vendor ticket missing in Admin Inbox");

    // Customer A can query their own tickets, Customer B cannot read Customer A's ticket or messages
    const readOwnRes = await dbRequest(`support_tickets/${cTicket.id}`, "GET", {
      token: customerA.token,
    });
    assert.equal(readOwnRes.status, 200);

    const readOtherTicket = await dbRequest(`support_tickets/${cTicket.id}`, "GET", {
      token: customerB.token,
    });
    assert.equal(readOtherTicket.status, 401);

    const readOtherMsgs = await dbRequest(`support_messages/${cTicket.id}`, "GET", {
      token: customerB.token,
    });
    assert.equal(readOtherMsgs.status, 401);

    const listAllDenied = await dbRequest("support_tickets", "GET", {
      token: customerA.token,
    });
    assert.equal(listAllDenied.status, 401);

    // 11. Unauthorized users CANNOT impersonate Admin or change ticket status
    const spoofAdminMsg = await dbRequest(`support_messages/${cTicket.id}/spoof1`, "PUT", {
      token: customerA.token,
      body: {
        id: "spoof1",
        ticket_id: cTicket.id,
        sender_id: customerA.uid,
        sender_role: "admin",
        message: "رد مزيف كإدارة",
        is_from_admin: true,
        created_at: new Date().toISOString(),
      },
    });
    assert.equal(spoofAdminMsg.status, 401);

    const spoofStatus = await dbRequest(`support_tickets/${cTicket.id}/status`, "PUT", {
      token: customerA.token,
      body: "resolved",
    });
    assert.equal(spoofStatus.status, 401);

    const custStatusCallable = await callFunction("updateSupportTicketStatus", customerA.token, {
      ticket_id: cTicket.id,
      status: "resolved",
    });
    assert.notEqual(custStatusCallable.status, 200);

    // Other user cannot reply via callable
    const bReplyAttempt = await callFunction("replySupportTicket", customerB.token, {
      ticket_id: cTicket.id,
      message: "تدخل غير مصرح",
    });
    assert.notEqual(bReplyAttempt.status, 200);

    // 8. Admin replies to Customer ticket -> visible to Customer + notification delivered
    const adminReplyCust = await callFunction("replySupportTicket", adminUser.token, {
      ticket_id: cTicket.id,
      message: "أهلاً بك، تم التواصل مع المندوب وجاري التسليم خلال ١٠ دقائق.",
    });
    assert.equal(adminReplyCust.status, 200);
    assert.equal(adminReplyCust.json.result.status, "in_progress");

    const cMsgs = await dbRequest(`support_messages/${cTicket.id}`, "GET", {
      token: customerA.token,
    });
    assert.equal(cMsgs.status, 200);
    const cMsgList = Object.values(cMsgs.data);
    assert.equal(cMsgList.length, 2);
    assert.equal(cMsgList.some((m) => m.is_from_admin === true), true);

    const cNotifs = await dbRequest(`notifications/${customerA.uid}`, "GET", {
      token: customerA.token,
    });
    assert.equal(cNotifs.status, 200);
    assert.ok(
      Object.values(cNotifs.data).some(
        (n) => n.type === "support" && n.ticket_id === cTicket.id
      ),
      "Customer notification not delivered on Admin reply"
    );

    // 9. Admin replies to Vendor ticket -> visible to Vendor + notification delivered
    const adminReplyVendor = await callFunction("replySupportTicket", adminUser.token, {
      ticket_id: vTicket.id,
      message: "تم تحديث ساعات العمل واعتماد طلبك.",
      status: "resolved",
    });
    assert.equal(adminReplyVendor.status, 200);
    assert.equal(adminReplyVendor.json.result.status, "resolved");

    const vMsgs = await dbRequest(`support_messages/${vTicket.id}`, "GET", {
      token: vendor1.token,
    });
    assert.equal(vMsgs.status, 200);
    assert.equal(Object.values(vMsgs.data).some((m) => m.is_from_admin === true), true);

    // 12. Customer sends follow-up reply -> complete history preserved across sessions
    const cFollowUp = await callFunction("replySupportTicket", customerA.token, {
      ticket_id: cTicket.id,
      message: "شكراً جزيلاً على سرعة الاستجابة!",
    });
    assert.equal(cFollowUp.status, 200);

    const resolveCust = await callFunction("updateSupportTicketStatus", adminUser.token, {
      ticket_id: cTicket.id,
      status: "resolved",
    });
    assert.equal(resolveCust.status, 200);

    // Re-fetch persisted ticket and messages (simulating fresh app session)
    const persistedTicket = await dbRequest(`support_tickets/${cTicket.id}`, "GET", {
      token: customerA.token,
    });
    assert.equal(persistedTicket.data.status, "resolved");
    const persistedMsgs = await dbRequest(`support_messages/${cTicket.id}`, "GET", {
      token: customerA.token,
    });
    assert.equal(Object.values(persistedMsgs.data).length, 3);
  });

  await t.test("SUP-02: Priority/SLA, Storage Attachments, Admin Notifications, Assignment, Audit Logs & Idempotency", async () => {
    // 1. Verify Admin session mints Custom Claim (`admin: true`) for Storage rules & backend
    const verifyRes = await callFunction("verifyAdminSession", adminUser.token, {});
    assert.equal(verifyRes.status, 200);
    assert.equal(verifyRes.json.result.isAdmin, true);
    const refreshedAdmin = await signInUser("realadmin@example.com");
    adminUser.token = refreshedAdmin.token;

    // 2. Firebase Storage security rules on /support_attachments/{uid}/{fileName}
    const pngBytes = Buffer.from(
      "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==",
      "base64"
    );
    const ownerObjectPath = `support_attachments/${customerA.uid}/receipt_1.png`;
    const uploadOk = await storageUpload(ownerObjectPath, {
      token: customerA.token,
      contentType: "image/png",
      bytes: pngBytes,
    });
    assert.equal(uploadOk.status, 200, `Storage upload failed: ${JSON.stringify(uploadOk.json)}`);

    // Owner and Admin can read attachment; Customer B & unauthenticated cannot
    const ownerRead = await storageRead(ownerObjectPath, { token: customerA.token });
    assert.equal(ownerRead.status, 200);
    const adminRead = await storageRead(ownerObjectPath, { token: adminUser.token });
    assert.equal(adminRead.status, 200);
    const crossRead = await storageRead(ownerObjectPath, { token: customerB.token });
    assert.notEqual(crossRead.status, 200);
    const anonRead = await storageRead(ownerObjectPath);
    assert.notEqual(anonRead.status, 200);

    // Cross-user upload, invalid MIME, >5MB upload, and root path upload are rejected
    const crossUpload = await storageUpload(ownerObjectPath, {
      token: customerB.token,
      contentType: "image/png",
      bytes: pngBytes,
    });
    assert.notEqual(crossUpload.status, 200);

    const badMime = await storageUpload(
      `support_attachments/${customerA.uid}/bad.txt`,
      {
        token: customerA.token,
        contentType: "text/plain",
        bytes: Buffer.from("hello"),
      }
    );
    assert.notEqual(badMime.status, 200);

    const oversized = await storageUpload(
      `support_attachments/${customerA.uid}/huge.png`,
      {
        token: customerA.token,
        contentType: "image/png",
        bytes: Buffer.alloc(5 * 1024 * 1024 + 64, 1),
      }
    );
    assert.notEqual(oversized.status, 200);

    const otherPath = await storageUpload("public_hack/test.png", {
      token: customerA.token,
      contentType: "image/png",
      bytes: pngBytes,
    });
    assert.notEqual(otherPath.status, 200);

    // 3. Create ticket with Critical priority, attachment, and client_request_id idempotency
    const attUrl = `${STORAGE_URL}/v0/b/${STORAGE_BUCKET}/o/${encodeURIComponent(
      ownerObjectPath
    )}?alt=media`;

    // Cross-user attachment reference blocked by server validation
    const stolenAttTicket = await callFunction("createSupportTicket", customerB.token, {
      category: "order_issue",
      priority: "high",
      subject: "محاولة سرقة مرفق",
      message: "اختبار صلاحية المرفقات",
      attachment_url: attUrl,
      attachment_path: ownerObjectPath,
    });
    assert.notEqual(stolenAttTicket.status, 200);

    const reqId = `req_${Date.now()}_crit`;
    const createdCrit = await callFunction("createSupportTicket", customerA.token, {
      category: "payment",
      priority: "critical",
      subject: "خصم مزدوج في الدفع الإلكتروني",
      message: "مرفق صورة الإيصال يرجى المراجعة العاجلة",
      attachment_url: attUrl,
      attachment_path: ownerObjectPath,
      client_request_id: reqId,
    });
    assert.equal(createdCrit.status, 200);
    assert.equal(createdCrit.json.result.duplicate, false);
    const critTicket = createdCrit.json.result.ticket;
    assert.equal(critTicket.priority, "critical");
    assert.equal(critTicket.attachment_count, 1);
    assert.ok(critTicket.first_response_due_at, "Missing SLA first_response_due_at");
    assert.ok(critTicket.resolution_due_at, "Missing SLA resolution_due_at");
    assert.equal(critTicket.unread_by_admin, 1);

    // Duplicate retry with SAME client_request_id returns existing ticket without creating duplicate
    const dupRetry = await callFunction("createSupportTicket", customerA.token, {
      category: "payment",
      priority: "critical",
      subject: "خصم مزدوج في الدفع الإلكتروني",
      message: "مرفق صورة الإيصال يرجى المراجعة العاجلة",
      attachment_url: attUrl,
      attachment_path: ownerObjectPath,
      client_request_id: reqId,
    });
    assert.equal(dupRetry.status, 200);
    assert.equal(dupRetry.json.result.duplicate, true);
    assert.equal(dupRetry.json.result.ticket.id, critTicket.id);

    // 4. Real-time Admin Notifications created & restricted to Admins only
    const custReadAdminNotifs = await dbRequest("admin_notifications", "GET", {
      token: customerA.token,
    });
    assert.equal(custReadAdminNotifs.status, 401);

    const adminNotifs = await dbRequest("admin_notifications", "GET", {
      token: adminUser.token,
    });
    assert.equal(adminNotifs.status, 200);
    assert.ok(
      Object.values(adminNotifs.data).some((n) => n.ticket_id === critTicket.id),
      "Admin real-time notification missing for new critical ticket"
    );

    // 5. Customers cannot tamper SLA/priority/assignment directly
    const directPrioTamper = await dbRequest(
      `support_tickets/${critTicket.id}/priority`,
      "PUT",
      { token: customerA.token, body: "low" }
    );
    assert.equal(directPrioTamper.status, 401);

    const directAssignTamper = await dbRequest(
      `support_tickets/${critTicket.id}/assigned_admin_id`,
      "PUT",
      { token: customerA.token, body: customerA.uid }
    );
    assert.equal(directAssignTamper.status, 401);

    // 6. Secure Assignment: Reject assigning to non-admin Customer B; Allow assigning to Admin
    const assignToCustomer = await callFunction("assignSupportTicket", adminUser.token, {
      ticket_id: critTicket.id,
      assignee_uid: customerB.uid,
    });
    assert.notEqual(assignToCustomer.status, 200);

    const assignToAdmin = await callFunction("assignSupportTicket", adminUser.token, {
      ticket_id: critTicket.id,
      assignee_uid: adminUser.uid,
    });
    assert.equal(assignToAdmin.status, 200);
    assert.equal(assignToAdmin.json.result.assigned_admin_id, adminUser.uid);

    // Update priority recalculates SLA deadlines
    const prioUpdate = await callFunction("updateSupportTicketPriority", adminUser.token, {
      ticket_id: critTicket.id,
      priority: "high",
    });
    assert.equal(prioUpdate.status, 200);
    assert.equal(prioUpdate.json.result.priority, "high");

    // 7. First-response & Resolution Time Tracking + Idempotent Admin Reply
    const replyReqId = `reply_${Date.now()}_1`;
    const firstReply = await callFunction("replySupportTicket", adminUser.token, {
      ticket_id: critTicket.id,
      message: "تم التحقق وجاري رد المبلغ المكرر.",
      client_request_id: replyReqId,
    });
    assert.equal(firstReply.status, 200);
    assert.equal(firstReply.json.result.duplicate, false);

    const dupReply = await callFunction("replySupportTicket", adminUser.token, {
      ticket_id: critTicket.id,
      message: "تم التحقق وجاري رد المبلغ المكرر.",
      client_request_id: replyReqId,
    });
    assert.equal(dupReply.status, 200);
    assert.equal(dupReply.json.result.duplicate, true);

    const resolveCrit = await callFunction("updateSupportTicketStatus", adminUser.token, {
      ticket_id: critTicket.id,
      status: "resolved",
    });
    assert.equal(resolveCrit.status, 200);

    const finalTicket = await dbRequest(`support_tickets/${critTicket.id}`, "GET", {
      token: adminUser.token,
    });
    assert.equal(finalTicket.status, 200);
    assert.ok(finalTicket.data.first_response_at, "first_response_at missing");
    assert.equal(typeof finalTicket.data.first_response_ms, "number");
    assert.ok(finalTicket.data.resolved_at, "resolved_at missing");
    assert.equal(typeof finalTicket.data.resolution_time_ms, "number");
    assert.equal(finalTicket.data.unread_by_admin, 0);
    assert.ok(finalTicket.data.unread_by_user >= 1);

    // 8. Immutable Admin Audit Logs: Readable by Admins only, write-protected from ALL clients
    const auditCustDenied = await dbRequest("admin_audit_logs", "GET", {
      token: customerA.token,
    });
    assert.equal(auditCustDenied.status, 401);

    const auditAdminWriteDenied = await dbRequest("admin_audit_logs/tamper1", "PUT", {
      token: adminUser.token,
      body: { id: "tamper1", action: "forged" },
    });
    assert.equal(auditAdminWriteDenied.status, 401);

    const auditLogs = await dbRequest("admin_audit_logs", "GET", {
      token: adminUser.token,
    });
    assert.equal(auditLogs.status, 200);
    const actions = new Set(Object.values(auditLogs.data).map((l) => l.action));
    assert.ok(actions.has("ticket_assign"), "Audit log missing ticket_assign");
    assert.ok(actions.has("ticket_priority_update"), "Audit log missing ticket_priority_update");
    assert.ok(actions.has("ticket_admin_reply"), "Audit log missing ticket_admin_reply");
    assert.ok(actions.has("ticket_status_update"), "Audit log missing ticket_status_update");
  });

  await t.test("ORD-E2E: Complete Customer-to-Vendor lifecycle (Cloud Functions + RTDB client fallback + multi-vendor + isolation)", async () => {
    // Seed vendor2 kitchen & products cleanly
    await dbRequest(`profiles/${vendor2.uid}`, "PUT", {
      admin: true,
      body: { id: vendor2.uid, full_name: "مطبخ ٢", role: "vendor" },
    });
    await dbRequest(`vendors/${vendor2.uid}`, "PUT", {
      admin: true,
      body: {
        id: vendor2.uid,
        owner_id: vendor2.uid,
        shop_name: "مطبخ النيل",
        delivery_fee: 15,
        min_order_amount: 40,
        is_verified: true,
        is_active: true,
      },
    });
    await dbRequest("products/prod_v2", "PUT", {
      token: vendor2.token,
      body: {
        id: "prod_v2",
        vendor_id: vendor2.uid,
        name: "حمام محشي",
        price: 220,
        is_available: true,
        is_deleted: false,
      },
    });

    // A. Cloud Function single-vendor order placement + Vendor real-time query + Accept + Reject
    const fnOrderRes = await callFunction("createOrder", customerA.token, {
      items: [{ product_id: "prod1", quantity: 1 }],
      delivery_type: "delivery",
      delivery_address: { label: "المنزل", governorate: "القاهرة", area: "المعادي", street: "شارع ٩" },
      payment_method: "cash_on_delivery",
      customer_name: "عميل أ",
    });
    assert.equal(fnOrderRes.status, 200);
    const ord1 = fnOrderRes.json.result;
    assert.equal(ord1.vendor_id, vendor1.uid);
    assert.equal(ord1.status, "pending");

    // Vendor1 receives order via primary RTDB query (`orderBy="vendor_id"`) & secondary index (`/vendor_orders/$uid`)
    const v1QueryUrl = `${DB_URL}/orders.json?ns=${PROJECT_ID}-default-rtdb&orderBy=${encodeURIComponent('"vendor_id"')}&equalTo=${encodeURIComponent(`"${vendor1.uid}"`)}&auth=${encodeURIComponent(vendor1.token)}`;
    const v1OrdersRes = await fetch(v1QueryUrl);
    assert.equal(v1OrdersRes.status, 200);
    const v1Orders = await v1OrdersRes.json();
    assert.ok(v1Orders && v1Orders[ord1.id], "Vendor1 primary query missing placed order");

    const v1Idx = await dbRequest(`vendor_orders/${vendor1.uid}/${ord1.id}`, "GET", {
      token: vendor1.token,
    });
    assert.equal(v1Idx.status, 200);
    assert.equal(v1Idx.data.order_id, ord1.id);

    const v1Notifs = await dbRequest(`notifications/${vendor1.uid}`, "GET", {
      token: vendor1.token,
    });
    assert.equal(v1Notifs.status, 200);
    assert.ok(Object.values(v1Notifs.data).some((n) => n.order_id === ord1.id));

    // Vendor isolation: Vendor2 CANNOT read Vendor1's order, index, or mutate status
    const v2QueryUrl = `${DB_URL}/orders.json?ns=${PROJECT_ID}-default-rtdb&orderBy=${encodeURIComponent('"vendor_id"')}&equalTo=${encodeURIComponent(`"${vendor2.uid}"`)}&auth=${encodeURIComponent(vendor2.token)}`;
    const v2Orders = await (await fetch(v2QueryUrl)).json();
    assert.ok(!v2Orders || !v2Orders[ord1.id], "Vendor2 saw Vendor1 order in query!");

    assert.equal((await dbRequest(`orders/${ord1.id}`, "GET", { token: vendor2.token })).status, 401);
    assert.equal((await dbRequest(`vendor_orders/${vendor1.uid}`, "GET", { token: vendor2.token })).status, 401);
    assert.notEqual((await callFunction("updateOrderStatus", vendor2.token, { order_id: ord1.id, status: "accepted" })).status, 200);
    assert.equal((await dbRequest(`orders/${ord1.id}`, "PATCH", { token: vendor2.token, body: { status: "accepted" } })).status, 401);

    // Customer ownership isolation: Customer B CANNOT read or cancel Customer A's order
    assert.equal((await dbRequest(`orders/${ord1.id}`, "GET", { token: customerB.token })).status, 401);
    const cBQueryUrl = `${DB_URL}/orders.json?ns=${PROJECT_ID}-default-rtdb&orderBy=${encodeURIComponent('"customer_id"')}&equalTo=${encodeURIComponent(`"${customerB.uid}"`)}&auth=${encodeURIComponent(customerB.token)}`;
    const cBOrders = await (await fetch(cBQueryUrl)).json();
    assert.ok(!cBOrders || !cBOrders[ord1.id], "CustomerB saw CustomerA order!");
    assert.equal((await dbRequest(`orders/${ord1.id}`, "PATCH", { token: customerB.token, body: { status: "cancelled" } })).status, 401);

    // Vendor1 accepts ord1 -> Customer receives update + notification
    const acceptRes = await callFunction("updateOrderStatus", vendor1.token, {
      order_id: ord1.id,
      status: "accepted",
    });
    assert.equal(acceptRes.status, 200);

    const custTrackOrd1 = await dbRequest(`orders/${ord1.id}`, "GET", { token: customerA.token });
    assert.equal(custTrackOrd1.status, 200);
    assert.equal(custTrackOrd1.data.status, "accepted");

    const cQueryUrl = `${DB_URL}/orders.json?ns=${PROJECT_ID}-default-rtdb&orderBy=${encodeURIComponent('"customer_id"')}&equalTo=${encodeURIComponent(`"${customerA.uid}"`)}&auth=${encodeURIComponent(customerA.token)}`;
    const cOrders = await (await fetch(cQueryUrl)).json();
    assert.equal(cOrders[ord1.id].status, "accepted");

    // Vendor1 rejects another order -> Customer sees 'rejected'
    const fnOrder2 = await callFunction("createOrder", customerA.token, {
      items: [{ product_id: "prod1", quantity: 1 }],
      delivery_type: "pickup",
      payment_method: "cash_on_delivery",
    });
    assert.equal(fnOrder2.status, 200);
    const ord2Id = fnOrder2.json.result.id;
    const rejectRes = await callFunction("updateOrderStatus", vendor1.token, {
      order_id: ord2Id,
      status: "rejected",
      note: "المطبخ مغلق مؤقتاً",
    });
    assert.equal(rejectRes.status, 200);
    const custTrackOrd2 = await dbRequest(`orders/${ord2Id}`, "GET", { token: customerA.token });
    assert.equal(custTrackOrd2.data.status, "rejected");
    assert.equal(custTrackOrd2.data.cancel_reason, "المطبخ مغلق مؤقتاً");

    // B. Exact Flutter client RTDB fallback payload (checkout_screen.dart + payment_service.dart + vendor_orders_screen.dart)
    const fallbackOrderId = `ord_client_${Date.now()}`;
    const nowIso = new Date().toISOString();
    const fallbackCreate = await dbRequest(`orders/${fallbackOrderId}`, "PUT", {
      token: customerA.token,
      body: {
        id: fallbackOrderId,
        order_number: "SK-909090",
        customer_id: customerA.uid,
        customer_name: "عميل أ",
        customer_phone: "01012345678",
        vendor_id: vendor1.uid,
        vendor_name: "مطبخ أم أحمد",
        vendor_ids: { [vendor1.uid]: true, [vendor2.uid]: true },
        items: [
          {
            product_id: "prod1",
            product_name: "طاجن بامية",
            vendor_id: vendor1.uid,
            unit_price: 180,
            quantity: 1,
            total_price: 180,
          },
          {
            product_id: "prod_v2",
            product_name: "حمام محشي",
            vendor_id: vendor2.uid,
            unit_price: 220,
            quantity: 1,
            total_price: 220,
          },
        ],
        subtotal: 400,
        delivery_fee: 30,
        discount_amount: 0,
        total_amount: 430,
        delivery_type: "delivery",
        payment_method: "instapay",
        payment_reference: "IP-FALLBACK-1",
        payment_status: "awaiting_verification",
        status: "pending",
        order_status: "pending",
        created_at: nowIso,
        updated_at: nowIso,
      },
    });
    assert.equal(fallbackCreate.status, 200, `Fallback order write rejected: ${JSON.stringify(fallbackCreate.data)}`);

    for (const vid of [vendor1.uid, vendor2.uid]) {
      const idxWrite = await dbRequest(`vendor_orders/${vid}/${fallbackOrderId}`, "PUT", {
        token: customerA.token,
        body: { order_id: fallbackOrderId, created_at: nowIso },
      });
      assert.equal(idxWrite.status, 200, `vendor_orders write failed for ${vid}: ${JSON.stringify(idxWrite.data)}`);
    }

    // Customer payment_service fallback update
    const txnRes = await dbRequest(`payment_transactions/TXN_${Date.now()}`, "PUT", {
      token: customerA.token,
      body: {
        id: `TXN_FB`,
        order_id: fallbackOrderId,
        user_id: customerA.uid,
        amount: 430,
        method: "instapay",
        status: "awaiting_verification",
      },
    });
    assert.equal(txnRes.status, 200);
    const payPatch = await dbRequest(`orders/${fallbackOrderId}`, "PATCH", {
      token: customerA.token,
      body: {
        payment_status: "awaiting_verification",
        payment_reference: "IP-FALLBACK-1",
        updated_at: new Date().toISOString(),
      },
    });
    assert.equal(payPatch.status, 200, `Payment patch failed: ${JSON.stringify(payPatch.data)}`);

    // Secondary vendor (vendor2) can read multi-vendor index & order, AND update status via client fallback
    const v2IdxRead = await dbRequest(`vendor_orders/${vendor2.uid}/${fallbackOrderId}`, "GET", {
      token: vendor2.token,
    });
    assert.equal(v2IdxRead.status, 200);
    const v2OrderRead = await dbRequest(`orders/${fallbackOrderId}`, "GET", {
      token: vendor2.token,
    });
    assert.equal(v2OrderRead.status, 200);

    const v2AcceptFallback = await dbRequest(`orders/${fallbackOrderId}`, "PATCH", {
      token: vendor2.token,
      body: {
        status: "accepted",
        order_status: "accepted",
        updated_at: new Date().toISOString(),
      },
    });
    assert.equal(v2AcceptFallback.status, 200, `Vendor fallback accept rejected: ${JSON.stringify(v2AcceptFallback.data)}`);

    // Once accepted, Customer CANNOT cancel directly via RTDB
    const custCancelAfterAccept = await dbRequest(`orders/${fallbackOrderId}`, "PATCH", {
      token: customerA.token,
      body: { status: "cancelled", updated_at: new Date().toISOString() },
    });
    assert.equal(custCancelAfterAccept.status, 401);

    // Vendor1 sees fallback status = accepted
    const v1ReadFallback = await dbRequest(`orders/${fallbackOrderId}`, "GET", {
      token: vendor1.token,
    });
    assert.equal(v1ReadFallback.data.status, "accepted");
  });

  await t.test("SUP-03: createSupportTicket enriches actual product, order_number, and vendor from order", async () => {
    const prodNameOrder = await callFunction("createOrder", customerA.token, {
      items: [{ product_id: "prod1", quantity: 1 }],
      delivery_type: "delivery",
      payment_method: "cash_on_delivery",
    });
    assert.equal(prodNameOrder.status, 200);
    const createdOrd = prodNameOrder.json.result;

    const supRes = await callFunction("createSupportTicket", customerA.token, {
      subject: "مشكلة في الوجبة",
      message: "الأكل وصل بارد",
      category: "order_issue",
      order_id: createdOrd.id,
      client_request_id: "sup03_prod_enrich_1",
    });
    assert.equal(supRes.status, 200, `Expected 200, got ${JSON.stringify(supRes.json)}`);
    const tkt = supRes.json.result.ticket;
    const initMsg = supRes.json.result.initial_message;
    assert.equal(tkt.order_id, createdOrd.id);
    assert.equal(tkt.order_number, createdOrd.order_number);
    assert.equal(tkt.product_name, "طاجن بامية باللحمة");
    assert.equal(tkt.product_id, "prod1");
    assert.equal(tkt.vendor_id, vendor1.uid);
    assert.equal(tkt.vendor_name, "مطبخ أم أحمد");
    assert.equal(initMsg.product_name, "طاجن بامية باللحمة");
    assert.equal(initMsg.order_number, createdOrd.order_number);
    assert.equal(initMsg.vendor_name, "مطبخ أم أحمد");
  });

  await t.test("ADM-DEL-01: adminManageUser(delete) enforces RBAC, blocks self/admin delete, removes auth/PII & preserves financial/support logs", async () => {
    const disposable = await createUser("disposable_vendor@example.com");
    await dbRequest(`profiles/${disposable.uid}`, "PUT", {
      admin: true,
      body: { id: disposable.uid, email: "disposable_vendor@example.com", full_name: "بائع تجريبي", role: "vendor" },
    });
    await dbRequest(`vendors/${disposable.uid}`, "PUT", {
      admin: true,
      body: { id: disposable.uid, owner_id: disposable.uid, shop_name: "مطبخ قابل للحذف", is_verified: true, is_active: true },
    });
    await dbRequest(`vendors_private/${disposable.uid}`, "PUT", {
      admin: true,
      body: { national_id: "29901011234567" },
    });
    await dbRequest(`addresses/${disposable.uid}/addr1`, "PUT", {
      admin: true,
      body: { user_id: disposable.uid, governorate: "القاهرة", area: "المعادي" },
    });
    await dbRequest(`favorites/${disposable.uid}/prod1`, "PUT", {
      admin: true,
      body: true,
    });
    await dbRequest(`notifications/${disposable.uid}/n1`, "PUT", {
      admin: true,
      body: { id: "n1", title: "تنبيه" },
    });
    await dbRequest("products/disp_prod1", "PUT", {
      admin: true,
      body: { id: "disp_prod1", vendor_id: disposable.uid, name: "كشري بيتي", price: 65, is_available: true, is_deleted: false },
    });
    await dbRequest("orders/disp_ord1", "PUT", {
      admin: true,
      body: {
        id: "disp_ord1",
        order_number: "SK-DISP-01",
        customer_id: customerA.uid,
        vendor_id: disposable.uid,
        items: [{ product_id: "disp_prod1", product_name: "كشري بيتي", unit_price: 65, quantity: 1, total_price: 65 }],
        subtotal: 65,
        total_amount: 65,
        status: "completed",
        payment_status: "verified",
      },
    });
    await dbRequest("payment_transactions/disp_tx1", "PUT", {
      admin: true,
      body: { id: "disp_tx1", order_id: "disp_ord1", user_id: customerA.uid, amount: 65, method: "cash_on_delivery", status: "verified" },
    });
    await dbRequest("support_tickets/disp_tkt1", "PUT", {
      admin: true,
      body: { id: "disp_tkt1", user_id: disposable.uid, subject: "استفسار سابق", status: "resolved", created_at: "2026-12-01T10:00:00Z", updated_at: "2026-12-01T10:00:00Z" },
    });

    // Non-admin cannot delete accounts
    const nonAdminDel = await callFunction("adminManageUser", customerB.token, {
      user_id: disposable.uid,
      action: "delete",
    });
    assert.notEqual(nonAdminDel.status, 200);

    // Admin cannot self-delete
    const selfDel = await callFunction("adminManageUser", adminUser.token, {
      user_id: adminUser.uid,
      action: "delete",
    });
    assert.notEqual(selfDel.status, 200);

    // Admin cannot delete another admin
    const admin2 = await createUser("secondadmin@example.com");
    await dbRequest(`admins/${admin2.uid}`, "PUT", { admin: true, body: true });
    const delOtherAdmin = await callFunction("adminManageUser", adminUser.token, {
      user_id: admin2.uid,
      action: "delete",
    });
    assert.notEqual(delOtherAdmin.status, 200);

    // Admin deletes disposable vendor account cleanly
    const delOk = await callFunction("adminManageUser", adminUser.token, {
      user_id: disposable.uid,
      action: "delete",
    });
    assert.equal(delOk.status, 200, `Expected 200 delete, got ${JSON.stringify(delOk.json)}`);
    assert.equal(delOk.json.result.deleted, true);
    assert.equal(delOk.json.result.auth_deleted, true);

    // Firebase Auth user is gone (login fails)
    const signInAttempt = await fetch(
      `${AUTH_URL}/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=fake-api-key`,
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ email: "disposable_vendor@example.com", password: "Password123!", returnSecureToken: true }),
      }
    );
    assert.notEqual(signInAttempt.status, 200);

    // Personal/transient nodes removed, vendor deactivated, products soft-deleted
    const pAfter = await dbRequest(`profiles/${disposable.uid}`, "GET", { admin: true });
    assert.equal(pAfter.data, null);
    const addrAfter = await dbRequest(`addresses/${disposable.uid}`, "GET", { admin: true });
    assert.equal(addrAfter.data, null);
    const favAfter = await dbRequest(`favorites/${disposable.uid}`, "GET", { admin: true });
    assert.equal(favAfter.data, null);
    const vPrivAfter = await dbRequest(`vendors_private/${disposable.uid}`, "GET", { admin: true });
    assert.equal(vPrivAfter.data, null);
    const vendorAfter = await dbRequest(`vendors/${disposable.uid}`, "GET", { admin: true });
    assert.equal(vendorAfter.data.is_active, false);
    assert.equal(vendorAfter.data.owner_deleted, true);
    const prodAfter = await dbRequest("products/disp_prod1", "GET", { admin: true });
    assert.equal(prodAfter.data.is_deleted, true);
    assert.equal(prodAfter.data.is_available, false);

    // Financial & support history strictly preserved
    const ordAfter = await dbRequest("orders/disp_ord1", "GET", { admin: true });
    assert.equal(ordAfter.data.order_number, "SK-DISP-01");
    const txAfter = await dbRequest("payment_transactions/disp_tx1", "GET", { admin: true });
    assert.equal(txAfter.data.amount, 65);
    const tktAfter = await dbRequest("support_tickets/disp_tkt1", "GET", { admin: true });
    assert.equal(tktAfter.data.subject, "استفسار سابق");
  });
});
