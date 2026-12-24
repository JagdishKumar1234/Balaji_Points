// Daily spin test data: fills the LOCAL Firebase emulators with fictional
// "Demo" branches, members and bills so the whole spin flow (settings,
// manual draw, automatic draw, winners, notifications) can be tested without
// touching a real store. Refuses to run unless Firestore and Auth point at
// emulators on this computer, so it can never write to live data. Members
// have no push token, so nothing is ever sent through Firebase Messaging.
//
//   FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:9099 \
//     node scripts/spin_demo_seed.js
//
// Logins (local only):
//   Demo Branch admin         9000000900 / PIN 4321
//   Demo Other Branch admin   9000000950 / PIN 4321
//   Members                   9000000901 ... / PIN 1234
//
// Spin rules: each branch has its own (spin_settings/{branchId}), set by
// that branch's admin. The seed sets Demo Branch to both groups admin
// manual, minimum 5; Demo Other Branch has none saved, so it follows the
// defaults (minimum 3); Demo Auto Branch draws trade automatically.
//
// Demo Branch, for today's India date:
//   trade (carpenter + interior designer): 6 qualify (901-906). These do NOT:
//     907 bill approved yesterday, 908 bill still pending, 909 profile not
//     verified, 910 account deleted, 911 bill from the other branch.
//   professional (architect + engineer): 921 and 922 qualify; 923's bill
//     was approved yesterday.
// Demo Other Branch: 951 qualifies there (must never win in Demo Branch).
// Demo Auto Branch: 931 and 932 qualify; trade is drawn automatically at
// 21:30 with a minimum of 1 (for the scheduler and the 21:00 reminder).
const crypto = require("crypto");

const local = (h) => /^(127\.0\.0\.1|localhost):\d+$/.test(h || "");

const DEMO = "demo_branch";
const OTHER = "demo_other";
const AUTO = "demo_auto";
const BRANCHES = {
  [DEMO]: "Demo Branch",
  [OTHER]: "Demo Other Branch",
  [AUTO]: "Demo Auto Branch",
};
const DAY = 86400000;
/** Each demo branch's own spin rules (none saved = the defaults). */
const RULES = {
  [DEMO]: {
    spinTime: "21:30",
    trade: {enabled: true, mode: "manual", minEligible: 5},
    professional: {enabled: true, mode: "manual", minEligible: 5},
    rewardMode: "none", updatedBy: "demo_admin",
  },
  [AUTO]: {
    spinTime: "21:30",
    trade: {enabled: true, mode: "automatic", minEligible: 1},
    professional: {enabled: true, mode: "manual", minEligible: 3},
    rewardMode: "none", updatedBy: "seed",
  },
};

const dayKey = (ms) => new Intl.DateTimeFormat("en-CA", {
  timeZone: "Asia/Kolkata", year: "numeric", month: "2-digit",
  day: "2-digit"}).format(new Date(ms));

/**
 * Salted PIN hash in the app's format.
 * @param {string} pinCode the PIN
 * @return {{pinHash: string, pinSalt: string}} stored fields
 */
function pin(pinCode) {
  const salt = crypto.randomBytes(16).toString("base64url");
  const pinHash = crypto.createHash("sha256")
      .update(`${pinCode}::${salt}`).digest("hex");
  return {pinHash, pinSalt: salt};
}

// id, first, last, role, branch, bill: today | yesterday | pending |
// otherBranch | none, extra user fields
const MEMBERS = [
  ["9000000901", "Arjun", "Demo", "carpenter", DEMO, "today"],
  ["9000000902", "Bala", "Demo", "carpenter", DEMO, "today"],
  ["9000000903", "Chitra", "Demo", "interior_designer", DEMO, "today"],
  ["9000000904", "Dinesh", "Demo", "carpenter", DEMO, "today"],
  ["9000000905", "Esha", "Demo", "interior_designer", DEMO, "today"],
  ["9000000906", "Faizal", "Demo", "carpenter", DEMO, "today"],
  ["9000000907", "Gopi", "Yesterday", "carpenter", DEMO, "yesterday"],
  ["9000000908", "Hari", "Pending", "carpenter", DEMO, "pending"],
  ["9000000909", "Indu", "Unverified", "carpenter", DEMO, "today",
    {profile_verified: false}],
  ["9000000910", "Jai", "Deleted", "carpenter", DEMO, "today",
    {status: "deleted"}],
  ["9000000911", "Kavin", "OtherBill", "carpenter", DEMO, "otherBranch"],
  ["9000000921", "Latha", "Architect", "architect", DEMO, "today"],
  ["9000000922", "Mani", "Engineer", "engineer", DEMO, "today"],
  ["9000000923", "Nila", "Engineer", "engineer", DEMO, "yesterday"],
  ["9000000951", "Om", "Other", "carpenter", OTHER, "today"],
  ["9000000931", "Prem", "Auto", "carpenter", AUTO, "today"],
  ["9000000932", "Raja", "Auto", "carpenter", AUTO, "today"],
];
const ADMINS = [
  ["demo_admin", "9000000900", "Demo", "Admin", DEMO],
  ["demo_other_admin", "9000000950", "Other", "Admin", OTHER],
];

/**
 * Deletes every document of [collection] whose branchId is a demo branch.
 * @param {object} db Firestore
 * @param {string} collection collection name
 */
async function clearDemo(db, collection) {
  for (const branchId of Object.keys(BRANCHES)) {
    const snap = await db.collection(collection)
        .where("branchId", "==", branchId).get();
    for (let i = 0; i < snap.docs.length; i += 400) {
      const batch = db.batch();
      snap.docs.slice(i, i + 400).forEach((d) => batch.delete(d.ref));
      await batch.commit();
    }
  }
}

/**
 * Writes the demo data (clearing earlier demo data first).
 * @param {object} admin firebase-admin, initialized for the emulators
 * @param {{now?: number}} opts test clock
 * @return {Promise<object>} ids and dates used
 */
async function seedSpinDemo(admin, opts = {}) {
  if (!local(process.env.FIRESTORE_EMULATOR_HOST) ||
      !local(process.env.FIREBASE_AUTH_EMULATOR_HOST)) {
    throw new Error("Refusing to run: FIRESTORE_EMULATOR_HOST and " +
      "FIREBASE_AUTH_EMULATOR_HOST must point at local emulators.");
  }
  const {Timestamp} = require("firebase-admin/firestore");
  const db = admin.firestore();
  const now = opts.now || Date.now();
  const today = dayKey(now);
  const ts = (ms) => Timestamp.fromMillis(ms);

  for (const c of ["users", "bills", "user_points", "daily_winners",
    "daily_prize_winners", "spin_results", "spin_history", "spin_eligibility",
    "spin_notices", "notification_logs"]) {
    await clearDemo(db, c);
  }
  for (const id of Object.keys(BRANCHES)) {
    const ref = db.doc(`spin_settings/${id}`);
    if (RULES[id]) {
      await ref.set(RULES[id]);
    } else {
      await ref.delete();
    }
  }

  for (const [id, name] of Object.entries(BRANCHES)) {
    await db.doc(`branches/${id}`).set({
      name, shortName: name.replace("Sri Balaji ", ""), branchCode: id,
      isActive: true, city: "Demo", phone: "9000000000",
      createdAt: ts(now - 300 * DAY),
    });
  }

  for (const [id, phone, first, last, branchId] of ADMINS) {
    await db.doc(`users/${id}`).set({
      uid: id, userId: id, phone, phoneNumber: phone, firstName: first,
      lastName: last, role: "admin", roleId: "admin", branchId,
      branchName: BRANCHES[branchId], status: "verified",
      createdAt: ts(now - 200 * DAY), ...pin("4321"),
    });
  }

  for (const [i, m] of MEMBERS.entries()) {
    const [id, first, last, role, branchId, bill, extra = {}] = m;
    await db.doc(`users/${id}`).set({
      uid: id, userId: id, phone: id, phoneNumber: id, firstName: first,
      lastName: last, role, roleId: role, branchId,
      branchName: BRANCHES[branchId], status: "verified",
      profile_verified: true, approvalStatus: "approved",
      approvalNotifiedAt: ts(now - 100 * DAY), createdByAdmin: true,
      tier: "Bronze", totalPoints: 10, createdAt: ts(now - (150 + i) * DAY),
      ...pin("1234"), ...extra,
    });
    await db.doc(`user_points/${id}`).set({
      userId: id, branchId, totalPoints: 10, tier: "Bronze",
      pointsHistory: [], lastUpdated: ts(now - DAY),
    });
    if (bill === "none") continue;
    const approvedAt = bill === "yesterday" ? now - DAY : now - (i + 1) * 60000;
    const amount = 10000 + i * 1000;
    await db.doc(`bills/spin_demo_${id}`).set({
      billId: `spin_demo_${id}`, billNumber: `DB-${1000 + i}`,
      carpenterId: id, carpenterPhone: id, userId: id, amount,
      totalAmount: amount, pointsEarned: amount / 1000, points: amount / 1000,
      storeName: BRANCHES[branchId], siteName: "Demo site",
      status: bill === "pending" ? "pending" : "approved",
      branchId: bill === "otherBranch" ? OTHER : branchId, imageUrl: "",
      billDate: ts(approvedAt - DAY), createdAt: ts(approvedAt - 3600000),
      ...(bill === "pending" ? {} : {
        approvedAt: ts(approvedAt), approvedDate: dayKey(approvedAt),
        approvedBy: "demo_admin",
      }),
    });
  }

  return {
    today, DEMO, OTHER, AUTO, rules: RULES,
    tradeQualified: MEMBERS.slice(0, 6).map((m) => m[0]),
    professionalQualified: ["9000000921", "9000000922"],
    demoTradeMembers: MEMBERS.filter((m) => m[4] === DEMO &&
      ["carpenter", "interior_designer"].includes(m[3])).map((m) => m[0]),
  };
}

module.exports = {seedSpinDemo, BRANCHES, MEMBERS, ADMINS, RULES};

if (require.main === module) {
  const admin = require("firebase-admin");
  admin.initializeApp({projectId: "balajipoints"});
  seedSpinDemo(admin).then((r) => {
    console.log(`Seeded spin demo data for ${r.today}: ` +
      `${Object.keys(BRANCHES).length} branches, ${MEMBERS.length} members.`);
    process.exit(0);
  }).catch((e) => {
    console.error(e.message || e);
    process.exit(1);
  });
}
