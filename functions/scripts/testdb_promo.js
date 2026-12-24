/**
 * Test DB promo set-up: makes the "Test DB - for testing" branch look
 * presentable while the promo video is recorded, then puts it back.
 * Touches only that branch and its own data.
 *
 *   node scripts/testdb_promo.js --apply     dress the branch for recording
 *   node scripts/testdb_promo.js --restore   undo everything --apply changed
 *
 * --apply saves what it changes to ../build/testdb/promo_restore.json:
 *   - branch name "Demo Store" (short name "Demo")
 *   - the branch's live announcements switched off; one clean announcement
 *     (tool/testdb_media/promo_announcement.jpg) switched on
 *   - "BP-TESTDB-" bill numbers shown as "BP-DEM-"
 *   - today's seeded approvals dated today (the seed may have run before
 *     midnight), so today's spin has its 4 qualifying members
 *   - the featured member (9000200001) gets a profile photo, so Add Bill opens
 *   - spin rules: both groups drawn by the admin, minimum 3
 */
const admin = require("firebase-admin");
const {Timestamp} = require("firebase-admin/firestore");
const crypto = require("crypto");
const fs = require("fs");
const path = require("path");

const BRANCH_ID = "JBrsumRy5j6MSB0Jlu3w";
const TEST_NAME_PART = "Test DB";
const DEMO = {name: "Demo Store", shortName: "Demo"};
const BUCKET = "balajipoints.firebasestorage.app";
const MEDIA = path.join(__dirname, "../../tool/testdb_media");
const RESTORE = path.join(__dirname, "../../build/testdb/promo_restore.json");
const FEATURED = "9000200001";
const PROMO_GREETING = "testdb_promo";
const TAG = {seedTag: "testdb-seed", isTestData: true};

admin.initializeApp({projectId: "balajipoints", storageBucket: BUCKET});
const db = admin.firestore();

const dayKey = (ms) => new Intl.DateTimeFormat("en-CA", {
  timeZone: "Asia/Kolkata", year: "numeric", month: "2-digit", day: "2-digit",
}).format(new Date(ms));
const plain = (v) => (v && v.toMillis ? {__ts: v.toMillis()} : v);
const back = (v) => (v && typeof v === "object" && "__ts" in v ?
  Timestamp.fromMillis(v.__ts) : v);

/**
 * Uploads a promo image with a download token and returns its URL.
 * @param {string} file - File name in tool/testdb_media.
 * @return {Promise<string>} Download URL.
 */
async function upload(file) {
  const token = crypto.randomUUID();
  const dest = `testdb_seed/${file}`;
  await admin.storage().bucket().upload(path.join(MEDIA, file), {
    destination: dest,
    metadata: {contentType: "image/jpeg",
      metadata: {firebaseStorageDownloadTokens: token, seedTag: TAG.seedTag}},
  });
  return `https://firebasestorage.googleapis.com/v0/b/${BUCKET}/o/` +
    `${encodeURIComponent(dest)}?alt=media&token=${token}`;
}

/** Dresses the branch and saves what it changed. */
async function apply() {
  if (fs.existsSync(RESTORE)) {
    throw new Error(`${RESTORE} exists: run --restore first.`);
  }
  const branchRef = db.doc(`branches/${BRANCH_ID}`);
  const branch = (await branchRef.get()).data();
  if (!branch || !String(branch.name).includes(TEST_NAME_PART)) {
    throw new Error("Refusing: not the Test DB branch.");
  }
  const branchAdmin = (await db.collection("users")
      .where("branchId", "==", BRANCH_ID).where("role", "==", "admin")
      .get()).docs[0];
  const member = (await db.doc(`users/${FEATURED}`).get()).data();
  if (!member || member.branchId !== BRANCH_ID) {
    throw new Error(`${FEATURED} is not a Test DB member.`);
  }
  const now = Date.now();
  const today = dayKey(now);
  const saved = {branch: {name: branch.name, shortName: branch.shortName},
    greetingsOff: [], bills: {}, member: {profileImage: member.profileImage},
    spinSettings: null};

  const settings = await db.doc(`spin_settings/${BRANCH_ID}`).get();
  saved.spinSettings = settings.exists ?
    JSON.parse(JSON.stringify(settings.data(), (k, v) => plain(v))) : null;

  const batch = db.batch();
  batch.update(branchRef, DEMO);

  const live = await db.collection("greetings")
      .where("branchId", "==", BRANCH_ID).where("active", "==", true).get();
  for (const doc of live.docs) {
    saved.greetingsOff.push(doc.id);
    batch.update(doc.ref, {active: false});
  }
  batch.set(db.doc(`greetings/${PROMO_GREETING}`), {
    message: "Year-end Bonus Week: double points on plywood bills, " +
      "26–31 December. Upload your bill in the app!",
    imageUrl: await upload("promo_announcement.jpg"),
    createdAt: Timestamp.fromMillis(now - 5 * 60000),
    expiresAt: Timestamp.fromMillis(now - 5 * 60000 + 24 * 3600000),
    createdBy: branchAdmin ? branchAdmin.id : "", active: true,
    branchId: BRANCH_ID, ...TAG});

  const bills = await db.collection("bills")
      .where("branchId", "==", BRANCH_ID).get();
  for (const doc of bills.docs) {
    const b = doc.data();
    const change = {};
    if (String(b.billNumber || "").startsWith("BP-TESTDB-")) {
      change.billNumber = b.billNumber.replace("BP-TESTDB-", "BP-DEM-");
    }
    if (doc.id.endsWith("_today") && b.status === "approved" &&
        b.approvedDate !== today) {
      change.approvedDate = today;
      change.approvedAt = Timestamp.fromMillis(now - 15 * 60000);
    }
    if (Object.keys(change).length) {
      saved.bills[doc.id] = Object.fromEntries(Object.keys(change)
          .map((k) => [k, plain(b[k] === undefined ? null : b[k])]));
      batch.update(doc.ref, change);
    }
  }

  batch.update(db.doc(`users/${FEATURED}`),
      {profileImage: await upload("promo_avatar.jpg")});
  batch.set(db.doc(`spin_settings/${BRANCH_ID}`), {
    trade: {enabled: true, mode: "manual", minEligible: 3},
    professional: {enabled: true, mode: "manual", minEligible: 3},
  }, {merge: true});

  fs.mkdirSync(path.dirname(RESTORE), {recursive: true});
  fs.writeFileSync(RESTORE, JSON.stringify(saved, null, 1));
  await batch.commit();
  console.log(`Dressed: branch "${DEMO.name}", ${saved.greetingsOff.length} ` +
    `announcement(s) off + 1 promo on, ${Object.keys(saved.bills).length} ` +
    `bill(s) changed, today = ${today}. Undo: --restore`);
}

/** Puts back what apply() changed. */
async function restore() {
  if (!fs.existsSync(RESTORE)) throw new Error(`No ${RESTORE}.`);
  const saved = JSON.parse(fs.readFileSync(RESTORE, "utf8"));
  const branchRef = db.doc(`branches/${BRANCH_ID}`);
  const branch = (await branchRef.get()).data();
  if (!branch || branch.name !== DEMO.name ||
      !String(saved.branch.name).includes(TEST_NAME_PART)) {
    throw new Error("Refusing: branch is not in the promo state.");
  }
  const batch = db.batch();
  batch.update(branchRef, saved.branch);
  batch.delete(db.doc(`greetings/${PROMO_GREETING}`));
  for (const id of saved.greetingsOff) {
    batch.update(db.doc(`greetings/${id}`), {active: true});
  }
  for (const [id, fields] of Object.entries(saved.bills)) {
    const ref = db.doc(`bills/${id}`);
    if (!(await ref.get()).exists) continue;
    batch.update(ref, Object.fromEntries(
        Object.entries(fields).map(([k, v]) => [k, back(v)])));
  }
  // Bills the app made while recording carry the demo store code too.
  const made = await db.collection("bills")
      .where("branchId", "==", BRANCH_ID).get();
  for (const doc of made.docs) {
    const n = String(doc.data().billNumber || "");
    if (n.startsWith("BP-DEM-") && !saved.bills[doc.id]) {
      batch.update(doc.ref, {billNumber: n.replace("BP-DEM-", "BP-TES-")});
    }
  }
  batch.update(db.doc(`users/${FEATURED}`),
      {profileImage: saved.member.profileImage || ""});
  const settingsRef = db.doc(`spin_settings/${BRANCH_ID}`);
  if (saved.spinSettings) {
    batch.set(settingsRef, JSON.parse(JSON.stringify(saved.spinSettings),
        (k, v) => back(v)), {merge: false});
  } else {
    batch.delete(settingsRef);
  }
  await batch.commit();
  fs.renameSync(RESTORE, RESTORE.replace(".json", `.done-${Date.now()}.json`));
  console.log(`Restored: branch "${saved.branch.name}".`);
}

const run = process.argv.includes("--apply") ? apply :
  process.argv.includes("--restore") ? restore : null;
if (!run) {
  console.log("usage: testdb_promo.js --apply | --restore");
  process.exit(1);
}
run().then(() => process.exit(0), (e) => {
  console.error(e.message);
  process.exit(1);
});
