/**
 * Test DB push test: sends two pushes to one Test DB user's saved FCM token
 * and prints what Firebase answered, as TESTDB_PUSHRESULT:{json} lines.
 *
 *   1. direct  - admin.messaging().send(): proves FCM can reach the phone
 *                through APNs (an APNs set-up problem fails here).
 *   2. queue   - a notification_queue document, sent by the live
 *                processNotificationQueue function the app relies on; it
 *                also saves the in-app notification record.
 *
 * Refuses any user outside the "Test DB - for testing" branch.
 *
 *   node scripts/testdb_push.js <userId>
 */
const admin = require("firebase-admin");

const BRANCH_ID = "JBrsumRy5j6MSB0Jlu3w";
admin.initializeApp({projectId: "balajipoints"});
const db = admin.firestore();

const out = (o) => console.log("TESTDB_PUSHRESULT:" + JSON.stringify(o));

async function main() {
  const userId = process.argv[2];
  if (!userId) throw new Error("usage: testdb_push.js <userId>");
  const snap = await db.doc(`users/${userId}`).get();
  const user = snap.data() || {};
  if (user.branchId !== BRANCH_ID) {
    throw new Error(`${userId} is not in the Test DB branch: refusing`);
  }
  const token = user.fcmToken;
  if (!token) {
    out({path: "token", userId, ok: false, error: "no fcmToken saved"});
    return;
  }
  const stamp = new Date().toISOString();

  // 1. Direct. content-available wakes the app in the foreground even
  // where alert permission was never answered.
  try {
    const id = await admin.messaging().send({
      token,
      notification: {
        title: "Test DB push (direct)",
        body: `Sent ${stamp.slice(11, 19)} UTC straight through FCM`,
      },
      data: {testdb: "direct", sentAt: stamp},
      apns: {payload: {aps: {"sound": "default", "content-available": 1}}},
    });
    out({path: "direct", userId, ok: true, messageId: id});
  } catch (e) {
    out({path: "direct", userId, ok: false, code: e.code || "",
      error: String(e.message || e).slice(0, 300)});
  }

  // 2. The app's own queue.
  const ref = await db.collection("notification_queue").add({
    userId,
    fcmToken: token,
    branchId: BRANCH_ID,
    type: "general",
    title: "Test DB push (queue)",
    body: `Queued ${stamp.slice(11, 19)} UTC for processNotificationQueue`,
    data: {testdb: "queue", sentAt: stamp},
    priority: "high",
    status: "pending",
    createdAt: admin.firestore.FieldValue.serverTimestamp(),
    seedTag: "testdb-seed",
    isTestData: true,
  });
  for (let i = 0; i < 40; i++) {
    await new Promise((r) => setTimeout(r, 1500));
    const q = (await ref.get()).data() || {};
    if (q.status && q.status !== "pending" && q.status !== "processing") {
      out({path: "queue", userId, ok: q.status === "sent", status: q.status,
        error: q.error || q.errorMessage || "", queueId: ref.id});
      return;
    }
  }
  out({path: "queue", userId, ok: false, status: "still pending after 60 s",
    queueId: ref.id});
}

main().then(() => process.exit(0)).catch((e) => {
  out({path: "script", ok: false, error: String(e.message || e)});
  process.exit(1);
});
