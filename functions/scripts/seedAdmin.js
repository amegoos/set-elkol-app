/**
 * Trusted server-side operator script to grant or revoke Admin privileges.
 * Accepts either a Firebase Auth UID or email (e.g. setelkol.support@gmail.com).
 * Usage:
 *   GOOGLE_APPLICATION_CREDENTIALS=service-account.json node scripts/seedAdmin.js setelkol.support@gmail.com grant
 *   GOOGLE_APPLICATION_CREDENTIALS=service-account.json node scripts/seedAdmin.js <UID> revoke
 */
const admin = require("firebase-admin");

async function main() {
  const [, , target, action = "grant"] = process.argv;
  if (!target || !["grant", "revoke"].includes(action)) {
    console.error("Usage: node scripts/seedAdmin.js <UID_OR_EMAIL> <grant|revoke>");
    process.exit(1);
  }

  admin.initializeApp({
    databaseURL: "https://set-elkol-default-rtdb.firebaseio.com",
  });

  const userRecord = target.includes("@")
    ? await admin.auth().getUserByEmail(target.trim())
    : await admin.auth().getUser(target.trim());
  const uid = userRecord.uid;

  const db = admin.database();
  if (action === "grant") {
    await db.ref(`admins/${uid}`).set(true);
    await db.ref(`profiles/${uid}`).update({
      id: uid,
      email: userRecord.email ?? null,
      full_name: userRecord.displayName ?? "إدارة ست الكل",
      role: "admin",
      is_admin: true,
      updated_at: new Date().toISOString(),
    });
    await admin.auth().setCustomUserClaims(uid, { admin: true, role: "admin" });
    console.log(`Granted admin claim & RTDB /admins/${uid} for ${userRecord.email ?? uid}`);
  } else {
    await db.ref(`admins/${uid}`).remove();
    await db.ref(`profiles/${uid}`).update({
      role: "customer",
      is_admin: false,
      updated_at: new Date().toISOString(),
    });
    await admin.auth().setCustomUserClaims(uid, { admin: false, role: "customer" });
    console.log(`Revoked admin privileges for ${userRecord.email ?? uid}`);
  }
  process.exit(0);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
