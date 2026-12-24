// Test DB branch: fills the "Test DB - for testing" branch on the LIVE
// project with test members of all 4 roles, bills, points, a redemption,
// notifications and announcements, so the whole app can be tested there.
//
// Only that branch is touched. Every record written here carries
// seedTag "testdb-seed" and isTestData true; test members use phone
// numbers 9000200001-9000200099 (checked unused before writing) and PIN 1234.
// Members have no push token, so nothing written here sends a push to a
// phone (the branch's own admin may get the "New account request" push for
// the pending sign-ups, which is part of the test).
//
//   cd functions
//   node scripts/testdb_seed.js              dry run: what would be written
//   node scripts/testdb_seed.js --apply      reset the branch's test data and seed
//   node scripts/testdb_seed.js --clean      dry run of removing it all
//   node scripts/testdb_seed.js --clean --apply   remove it all
//
// --apply first removes the earlier seed and everything the app or the
// server wrote for this branch (bills, notifications, spins, announcements),
// so each test run starts from the same state. The branch and its admin
// are never removed.
const crypto = require("crypto");
const path = require("path");
const admin = require("firebase-admin");
const {Timestamp, FieldValue} = require("firebase-admin/firestore");

const BRANCH_ID = "JBrsumRy5j6MSB0Jlu3w";
const BRANCH_NAME_MUST_INCLUDE = "Test DB";
const SEED_TAG = "testdb-seed";
const PIN = "1234";
const BUCKET = "balajipoints.firebasestorage.app";
const MEDIA = path.join(__dirname, "..", "..", "tool", "testdb_media");
const DAY = 86400000;
const TAG = {seedTag: SEED_TAG, isTestData: true};

const apply = process.argv.includes("--apply");
const cleanOnly = process.argv.includes("--clean");

// India date (yyyy-mm-dd) of a time in ms.
const dayKey = (ms) => new Intl.DateTimeFormat("en-CA", {
  timeZone: "Asia/Kolkata", year: "numeric", month: "2-digit",
  day: "2-digit"}).format(new Date(ms));

/**
 * Small deterministic random numbers, so every run seeds the same data.
 * @param {number} seed start value
 * @return {function(): number} next number in [0, 1)
 */
function prng(seed) {
  let s = seed >>> 0;
  return () => {
    s = (s + 0x6D2B79F5) >>> 0;
    let t = s;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

/**
 * Salted PIN hash in the app's format (sha256 of "pin::salt").
 * @param {string} pinCode the PIN
 * @return {{pinHash: string, pinSalt: string}} stored fields
 */
function pinFields(pinCode) {
  const salt = crypto.randomBytes(16).toString("base64url");
  const pinHash = crypto.createHash("sha256")
      .update(`${pinCode}::${salt}`).digest("hex");
  return {pinHash, pinSalt: salt};
}

/**
 * Same thresholds as the server's calculateTier.
 * @param {number} points total points
 * @return {string} tier
 */
function tierFor(points) {
  if (points >= 10000) return "Platinum";
  if (points >= 5000) return "Gold";
  if (points >= 2000) return "Silver";
  return "Bronze";
}

// Approved members: phone, first, last, role, target points (approximate),
// and how many past bills make them up.
const APPROVED = [
  ["9000200001", "Murugan", "Selvam", "carpenter", 17500, 12],
  ["9000200002", "Karthik", "Raja", "carpenter", 7800, 9],
  ["9000200003", "Senthil", "Kumar", "carpenter", 5400, 8],
  ["9000200004", "Prakash", "Arumugam", "carpenter", 3900, 7],
  ["9000200005", "Vignesh", "Babu", "carpenter", 2600, 6],
  ["9000200006", "Arun", "Pandian", "carpenter", 1700, 5],
  ["9000200007", "Saravanan", "Mani", "carpenter", 1200, 4],
  ["9000200008", "Rajesh", "Kannan", "carpenter", 900, 4],
  ["9000200009", "Manikandan", "Ravi", "carpenter", 640, 3],
  ["9000200010", "Dinesh", "Kumar", "carpenter", 420, 3],
  ["9000200011", "Gopal", "Krishnan", "carpenter", 0, 0],
  ["9000200012", "Bala", "Subramani", "carpenter", 310, 2],
  ["9000200013", "Suresh", "Velu", "carpenter", 2250, 5],
  ["9000200014", "Ramesh", "Natarajan", "carpenter", 150, 1],
  ["9000200015", "Ashok", "Raj", "carpenter", 520, 3],
  ["9000200016", "Test", "Delete Member", "carpenter", 80, 1],
  ["9000200021", "Priya", "Shankar", "interior_designer", 6100, 8],
  ["9000200022", "Divya", "Mohan", "interior_designer", 2900, 6],
  ["9000200023", "Lakshmi", "Narayanan", "interior_designer", 1450, 4],
  ["9000200024", "Kavya", "Ramesh", "interior_designer", 600, 3],
  ["9000200025", "Anitha", "Joseph", "interior_designer", 230, 2],
  ["9000200026", "Meena", "Sundar", "interior_designer", 0, 0],
  ["9000200031", "Vikram", "Iyer", "architect", 3100, 6],
  ["9000200032", "Revathi", "Prabhu", "architect", 1250, 4],
  ["9000200033", "Harini", "Venkat", "architect", 540, 3],
  ["9000200034", "Sanjay", "Menon", "architect", 120, 1],
  ["9000200035", "Nithya", "Ganesh", "architect", 0, 0],
  ["9000200041", "Balaji", "Ramanathan", "engineer", 4200, 7],
  ["9000200042", "Gowtham", "Sekar", "engineer", 1600, 4],
  ["9000200043", "Rahul", "Srinivasan", "engineer", 700, 3],
  ["9000200044", "Keerthana", "Siva", "engineer", 260, 2],
  ["9000200045", "Mohan", "Das", "engineer", 0, 0],
];

// Self sign-ups waiting for the branch admin (the live onMemberSignUp
// trigger marks them pending and tells the admin), and one rejected.
const PENDING = [
  ["9000200051", "Naveen", "Pending", "carpenter"],
  ["9000200052", "Sowmya", "Pending", "interior_designer"],
  ["9000200053", "Harish", "Pending", "architect"],
];
const REJECTED = [["9000200054", "Rejected", "Account", "carpenter"]];

// A bill approved today (for today's spin): trade 4 qualify (minimum 3),
// professional 2 (below minimum 3).
const TODAY_APPROVED = {
  "9000200002": 45000, "9000200005": 28000, "9000200007": 15500,
  "9000200022": 36000, "9000200031": 64000, "9000200041": 52000,
};
// Waiting for the admin. 9000200002's repeats today's approved bill (same
// site and amount), so the live onBillCreated trigger marks it duplicate.
const PENDING_BILLS = [
  ["9000200003", 125000, "Gandhipuram Office", 1, "bill_1.jpg"],
  ["9000200004", 38500, "RS Puram House", 1, null],
  ["9000200006", 22000, "Saibaba Colony Flat", 2, null],
  ["9000200008", 9800, "Peelamedu Kitchen", 0, null],
  ["9000200009", 56000, "Singanallur Villa", 2, null],
  ["9000200021", 74000, "Race Course Apartment", 1, "bill_2.jpg"],
  ["9000200032", 98000, "Avinashi Road Showroom", 3, null],
  ["9000200042", 61000, "Ganapathy Warehouse", 1, null],
  ["9000200002", 45000, "Anna Nagar Villa", 0, null],
];
const REJECTED_BILLS = [
  ["9000200010", 18000, "Kovaipudur House", 5, "Bill photo is not clear"],
  ["9000200012", 7500, "Vadavalli Shop", 8, "Bill is from another store"],
  ["9000200024", 26000, "Thudiyalur Flat", 4, "Amount does not match bill"],
];
const SITES = ["Anna Nagar Villa", "Saravanampatti IT Park",
  "Ramanathapuram House", "Kalapatti Apartment", "Sulur Factory",
  "Podanur School", "Ondipudur Hospital", "Mettupalayam Road Mall",
  "Town Hall Shop", "Ukkadam Godown", "Selvapuram Bungalow",
  "Kuniyamuthur Duplex"];

/**
 * Deletes docs in batches of 400.
 * @param {object} db Firestore
 * @param {Array<object>} refs document references
 */
async function deleteAll(db, refs) {
  for (let i = 0; i < refs.length; i += 400) {
    const batch = db.batch();
    refs.slice(i, i + 400).forEach((r) => batch.delete(r));
    await batch.commit();
  }
}

/**
 * Everything to remove for this branch: seed-tagged docs anywhere, and
 * docs the app or server wrote with this branch's id.
 * @param {object} db Firestore
 * @return {Promise<Map<string, Array<object>>>} refs by collection
 */
async function findBranchData(db) {
  const found = new Map();
  const add = (name, docs) => {
    const list = found.get(name) || [];
    for (const d of docs) {
      if (!list.some((r) => r.path === d.ref.path)) list.push(d.ref);
    }
    found.set(name, list);
  };
  const tagged = ["users", "user_points", "bills", "points_history",
    "greetings", "offer_redemptions", "notification_logs"];
  for (const c of tagged) {
    add(c, (await db.collection(c).where("seedTag", "==", SEED_TAG).get()).docs);
  }
  const byBranch = ["bills", "points_history", "greetings",
    "notification_logs", "notification_queue", "daily_winners",
    "daily_prize_winners", "spin_results", "spin_history",
    "spin_eligibility", "spin_notices", "issue_reports", "enquiries",
    "user_points"];
  for (const c of byBranch) {
    add(c, (await db.collection(c).where("branchId", "==", BRANCH_ID).get()).docs);
  }
  // Members of the branch made during a test (sign-ups), never the admin.
  const users = await db.collection("users")
      .where("branchId", "==", BRANCH_ID).get();
  add("users", users.docs.filter((d) => {
    const u = d.data();
    return u.role !== "admin" && u.role !== "super_admin" &&
      (u.seedTag === SEED_TAG || /^90002000\d\d$/.test(String(u.phone)));
  }));
  // Their redemptions (offer_redemptions has no branchId).
  const memberIds = (found.get("users") || []).map((r) => r.id);
  for (let i = 0; i < memberIds.length; i += 30) {
    const ids = memberIds.slice(i, i + 30);
    if (!ids.length) continue;
    add("offer_redemptions", (await db.collection("offer_redemptions")
        .where("carpenterId", "in", ids).get()).docs);
  }
  const settings = await db.doc(`spin_settings/${BRANCH_ID}`).get();
  if (settings.exists) found.set("spin_settings", [settings.ref]);
  return found;
}

/**
 * Uploads a test image and returns its download link.
 * @param {object} bucket storage bucket
 * @param {string} file file in tool/testdb_media
 * @param {string} dest storage path
 * @return {Promise<string>} https download URL
 */
async function upload(bucket, file, dest) {
  const token = crypto.randomUUID();
  await bucket.upload(path.join(MEDIA, file), {
    destination: dest,
    metadata: {contentType: "image/jpeg",
      metadata: {firebaseStorageDownloadTokens: token, seedTag: SEED_TAG}},
  });
  return `https://firebasestorage.googleapis.com/v0/b/${BUCKET}/o/` +
    `${encodeURIComponent(dest)}?alt=media&token=${token}`;
}

/** Runs the seed. */
async function main() {
  admin.initializeApp({projectId: "balajipoints", storageBucket: BUCKET});
  const db = admin.firestore();
  const bucket = admin.storage().bucket();

  const branchSnap = await db.doc(`branches/${BRANCH_ID}`).get();
  const branch = branchSnap.data();
  if (!branch || !String(branch.name).includes(BRANCH_NAME_MUST_INCLUDE)) {
    throw new Error(`Refusing: branches/${BRANCH_ID} is not the Test DB branch.`);
  }
  const adminSnap = await db.collection("users")
      .where("branchId", "==", BRANCH_ID).where("role", "==", "admin").get();
  if (adminSnap.empty) throw new Error("The Test DB branch has no admin.");
  const branchAdmin = adminSnap.docs[0];
  const adminName = `${branchAdmin.data().firstName || ""} ` +
    `${branchAdmin.data().lastName || ""}`.trim();
  console.log(`Branch: ${branch.name} (${BRANCH_ID}); admin ` +
    `${branchAdmin.data().email} (${branchAdmin.id})`);
  console.log(`Mode: ${cleanOnly ? "clean" : "seed"}, ` +
    `${apply ? "APPLY" : "dry run (add --apply)"}`);

  // Phones must be unused by anything that is not test data.
  const all = [...APPROVED, ...PENDING, ...REJECTED].map((m) => m[0]);
  for (const phone of all) {
    const byId = await db.doc(`users/${phone}`).get();
    const byPhone = await db.collection("users").where("phone", "==", phone).get();
    for (const d of [byId, ...byPhone.docs]) {
      if (!d.exists) continue;
      const u = d.data();
      if (u.branchId !== BRANCH_ID) {
        throw new Error(`Refusing: ${phone} is used outside Test DB (${d.id}).`);
      }
    }
  }

  const old = await findBranchData(db);
  let oldCount = 0;
  for (const [c, refs] of old) {
    if (refs.length) console.log(`  remove ${String(refs.length).padStart(4)} ${c}`);
    oldCount += refs.length;
  }
  console.log(`Earlier test data to remove: ${oldCount}`);
  if (apply) {
    for (const [, refs] of old) await deleteAll(db, refs);
    const [files] = await bucket.getFiles({prefix: "testdb_seed/"});
    for (const f of files) await f.delete({ignoreNotFound: true});
  }
  if (cleanOnly) {
    console.log(apply ? "Removed." : "Nothing removed (dry run).");
    return;
  }

  const rates = {};
  for (const r of (await db.collection("roles").get()).docs) {
    rates[r.id] = Number(r.data().rupeesPerPoint) || 1000;
  }
  const rateOf = (role) => rates[role] || 1000;
  const offers = (await db.collection("offers").orderBy("sortOrder").get()).docs;
  const silverPass = offers.find((o) => Number(o.data().points) === 6000);

  const now = Date.now();
  const today = dayKey(now);
  const ts = (ms) => Timestamp.fromMillis(Math.round(ms));
  const rand = prng(20261224);
  const pick = (list) => list[Math.floor(rand() * list.length)];
  const round2 = (n) => Math.round(n * 100) / 100;
  const billNo = (ms) => `BP-TESTDB-${dayKey(ms).replace(/-/g, "")}-` +
    String(100000 + Math.floor(rand() * 899999));
  const writes = []; // [path, data]
  const set = (p, data) => writes.push([p, {...data, ...TAG}]);
  const stats = {members: 0, bills: 0, approved: 0, pending: 0, rejected: 0};

  const base = (phone, first, last, role, extra) => ({
    uid: phone, userId: phone, phone, phoneNumber: phone,
    firstName: first, lastName: last, profileImage: "",
    role, roleId: role, branchId: BRANCH_ID, branchName: branch.name,
    branchShortName: branch.shortName || "", status: "verified",
    verifiedBy: "pin", totalPoints: 0, tier: "Bronze",
    ...pinFields(PIN), pinUpdatedAt: ts(now - 40 * DAY), ...extra,
  });

  const memberPoints = new Map();
  const bill = (phone, role, amount, site, opts) => {
    const id = `testdb_${phone}_${opts.key}`;
    const rate = rateOf(role);
    const points = round2(amount / rate);
    const data = {
      billId: id, billNumber: billNo(opts.billDate), carpenterId: phone,
      carpenterPhone: phone, userId: phone, amount, totalAmount: amount,
      imageUrl: opts.imageUrl || "", status: opts.status,
      pointsEarned: opts.status === "approved" ? points : 0,
      rupeesPerPoint: rate, expectedPoints: points, branchId: BRANCH_ID,
      billDate: ts(opts.billDate), siteName: site, vendorName: "",
      storeName: branch.name, createdAt: ts(opts.createdAt),
    };
    if (opts.status === "approved") {
      Object.assign(data, {
        approvedAt: ts(opts.approvedAt), approvedDate: dayKey(opts.approvedAt),
        approvedBy: branchAdmin.id, approvedByName: adminName,
      });
    }
    if (opts.status === "rejected") {
      Object.assign(data, {rejectedAt: ts(opts.approvedAt),
        rejectedBy: branchAdmin.id, rejectionReason: opts.reason});
    }
    set(`bills/${id}`, data);
    stats.bills++;
    stats[opts.status]++;
    return {id, points, amount, at: opts.approvedAt};
  };

  for (const [i, m] of APPROVED.entries()) {
    const [phone, first, last, role, target, count] = m;
    const rate = rateOf(role);
    const history = [];
    // Past bills that add up to about the target points.
    let left = target;
    for (let b = 0; b < count; b++) {
      const share = b === count - 1 ? left :
        Math.max(1, Math.round(left * (0.15 + rand() * 0.25)));
      left -= share;
      const amount = Math.max(1000, Math.round(share * rate / 100) * 100);
      const daysAgo = 4 + Math.floor(rand() * 55);
      const billDate = now - daysAgo * DAY - 3 * 3600000;
      const approvedAt = billDate + (1 + Math.floor(rand() * 2)) * DAY;
      const r = bill(phone, role, amount, pick(SITES), {key: `past${b}`,
        status: "approved", billDate, createdAt: billDate + 3600000, approvedAt,
        imageUrl: null});
      history.push(r);
    }
    if (TODAY_APPROVED[phone]) {
      const amount = TODAY_APPROVED[phone];
      const approvedAt = now - (20 + i) * 60000;
      history.push(bill(phone, role, amount, "Anna Nagar Villa", {
        key: "today", status: "approved", billDate: now - 4 * 3600000,
        createdAt: now - 3 * 3600000, approvedAt}));
    }
    let total = round2(history.reduce((s, h) => s + h.points, 0));
    const pointsHistory = history.sort((a, b) => a.at - b.at).map((h) => ({
      points: h.points, reason: "Bill approval", date: ts(h.at),
      billId: h.id, amount: h.amount, branchId: BRANCH_ID}));
    for (const h of history) {
      set(`points_history/testdb_${h.id}`, {userId: phone, carpenterId: phone,
        branchId: BRANCH_ID, points: h.points, reason: "Bill approval",
        billId: h.id, amount: h.amount, createdAt: ts(h.at)});
    }
    // The top carpenter already redeemed the 6000-point Silver pass.
    if (phone === "9000200001" && silverPass) {
      const at = now - 6 * DAY;
      total = round2(total - 6000);
      pointsHistory.push({points: -6000, reason: "Offer redemption",
        date: ts(at), offerId: silverPass.id});
      set(`offer_redemptions/testdb_${phone}_silver`, {offerId: silverPass.id,
        carpenterId: phone, pointsUsed: 6000, redeemedAt: ts(at),
        status: "redeemed", branchId: BRANCH_ID});
    }
    memberPoints.set(phone, total);
    const createdAt = now - (90 - i) * DAY;
    set(`users/${phone}`, base(phone, first, last, role, {
      totalPoints: total, tier: tierFor(total), createdAt: ts(createdAt),
      verifiedAt: ts(createdAt), profile_verified: true,
      approvalStatus: "approved", approvedBy: branchAdmin.id,
      approvedByName: adminName, approvedAt: ts(createdAt + 3600000),
      approvalRequestedAt: ts(createdAt), approvalNotifiedAt: ts(createdAt),
      createdByAdmin: true, lastUpdated: ts(now - DAY),
    }));
    set(`user_points/${phone}`, {userId: phone, branchId: BRANCH_ID,
      totalPoints: total, tier: tierFor(total), pointsHistory,
      lastUpdated: ts(now - DAY)});
    stats.members++;
  }

  for (const [phone, first, last, role] of PENDING) {
    // Written like a self sign-up: the live trigger does the rest.
    set(`users/${phone}`, base(phone, first, last, role, {
      createdAt: ts(now - 2 * 3600000), verifiedAt: ts(now - 2 * 3600000),
      profile_verified: false, approvalStatus: "pending",
      approvalRequestedAt: ts(now - 2 * 3600000)}));
    set(`user_points/${phone}`, {userId: phone, branchId: BRANCH_ID,
      totalPoints: 0, tier: "Bronze", pointsHistory: [], lastUpdated: ts(now)});
    stats.members++;
  }
  for (const [phone, first, last, role] of REJECTED) {
    set(`users/${phone}`, base(phone, first, last, role, {
      createdAt: ts(now - 5 * DAY), verifiedAt: ts(now - 5 * DAY),
      profile_verified: false, approvalStatus: "rejected",
      approvalRequestedAt: ts(now - 5 * DAY), approvalNotifiedAt: ts(now - 5 * DAY),
      rejectedBy: branchAdmin.id, rejectedByName: adminName,
      rejectedAt: ts(now - 4 * DAY), rejectReason: "Could not verify this member"}));
    stats.members++;
  }

  const roleOf = new Map([...APPROVED, ...PENDING].map((m) => [m[0], m[3]]));
  const images = {};
  for (const [phone, amount, site, daysAgo, image] of PENDING_BILLS) {
    if (image && apply) {
      images[image] = images[image] ||
        await upload(bucket, image, `testdb_seed/${image}`);
    }
    const billDate = daysAgo === 0 ? now - 2 * 3600000 :
      now - daysAgo * DAY;
    bill(phone, roleOf.get(phone), amount, site, {
      key: `pending_${site.replace(/\W+/g, "_")}`, status: "pending",
      billDate, createdAt: now - (daysAgo * 60 + 30) * 60000,
      imageUrl: image ? (images[image] || "(uploaded on --apply)") : ""});
  }
  for (const [phone, amount, site, daysAgo, reason] of REJECTED_BILLS) {
    const billDate = now - daysAgo * DAY;
    bill(phone, roleOf.get(phone), amount, site, {key: `rejected${daysAgo}`,
      status: "rejected", billDate, createdAt: billDate + 3600000,
      approvedAt: billDate + DAY, reason});
  }

  // Announcements: one live with a photo; one 2 days old (the hourly
  // expireAnnouncements job should switch it off; the app must not show it).
  const photo = apply ?
    await upload(bucket, "announcement.jpg", "testdb_seed/announcement.jpg") :
    "(uploaded on --apply)";
  set("greetings/testdb_old", {message: "Old announcement from two days ago " +
    "(test: must not show)", createdAt: ts(now - 50 * 3600000),
  createdBy: branchAdmin.id, active: true, expiresAt: null, imageUrl: "",
  branchId: BRANCH_ID});
  set("greetings/testdb_live", {message: "Year-end Bonus Week: double points " +
    "on plywood bills, 26-31 December. (Test data)",
  createdAt: ts(now - 10 * 60000), createdBy: branchAdmin.id, active: true,
  expiresAt: ts(now - 10 * 60000 + DAY), imageUrl: photo, branchId: BRANCH_ID});

  // A few personal notifications for the top carpenter's inbox.
  const top = "9000200001";
  const notes = [
    ["billApproved", "Bill Approved ✅", "Your bill of ₹2,40,000 has been approved. +240 points added!", 2],
    ["offerRedeemed", "Offer redeemed 🎁", "You redeemed Within India – Single Pass (Silver) for 6000 points.", 6],
    ["tierUpgraded", "Tier Upgraded! 🎉", "Congratulations! You've reached Platinum tier.", 9],
  ];
  for (const [type, title, body, daysAgo] of notes) {
    set(`notification_logs/testdb_${top}_${type}`, {userId: top, type, title,
      body, data: {}, isBroadcast: false, branchId: BRANCH_ID,
      sentAt: ts(now - daysAgo * DAY), pushStatus: "no_token"});
  }

  console.log(`\nWould write ${writes.length} documents:`, JSON.stringify(stats));
  const totals = [...memberPoints.entries()].sort((a, b) => b[1] - a[1]).slice(0, 5);
  console.log("Top points:", totals.map(([p, t]) => `${p}=${t} (${tierFor(t)})`).join(", "));
  console.log(`Today (${today}) approved for the spin: ` +
    Object.keys(TODAY_APPROVED).join(", "));
  if (!apply) {
    console.log("\nDry run: nothing written.");
    return;
  }
  // Members first, so the triggers on bills find their accounts. Pending
  // bills last and a few seconds later, as a member would submit them: the
  // live duplicate check then flags only the repeat, not the original.
  const order = (p, d) => p.startsWith("users/") ? 0 :
    p.startsWith("user_points/") ? 1 : d.status === "pending" ? 3 : 2;
  writes.sort((a, b) => order(a[0], a[1]) - order(b[0], b[1]));
  const later = writes.filter(([p, d]) => order(p, d) === 3);
  const first = writes.filter(([p, d]) => order(p, d) !== 3);
  const commit = async (list) => {
    for (let i = 0; i < list.length; i += 400) {
      const batch = db.batch();
      for (const [p, data] of list.slice(i, i + 400)) batch.set(db.doc(p), data);
      await batch.commit();
    }
  };
  await commit(first);
  await new Promise((r) => setTimeout(r, 8000));
  await commit(later);
  await db.doc(`branches/${BRANCH_ID}`).set({testDataSeededAt:
    FieldValue.serverTimestamp()}, {merge: true});
  console.log(`\nWritten: ${writes.length} documents. Member PIN: ${PIN}.`);
}

main().then(() => process.exit(0)).catch((e) => {
  console.error(e.message || e);
  process.exit(1);
});
