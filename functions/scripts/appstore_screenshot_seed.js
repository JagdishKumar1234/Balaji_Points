// App Store screenshots: fills the LOCAL Firebase emulators with a believable
// day at the E Road branch. Real stores, roles, catalogs and offers are copied
// (read-only) from the live project's PUBLIC collections, which guests can
// already read. Every member, bill and notification is fictional, so no real
// customer appears in a store screenshot.
//
// Refuses to run unless both hosts point at emulators on this computer, so it
// can never write to live data.
//
//   FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:9099 \
//     FIREBASE_STORAGE_EMULATOR_HOST=127.0.0.1:9199 node scripts/appstore_screenshot_seed.js
//
// Demo logins (local only):
//   Member  Ramesh Kumar, carpenter, E Road   9000000101 / PIN 1234
//   Admin   eroad.admin@demo.local / Demo@12345 (E Road branch admin)
const crypto = require("crypto");
const admin = require("firebase-admin");
const {Timestamp, GeoPoint} = require("firebase-admin/firestore");

const local = (h) => /^(127\.0\.0\.1|localhost):\d+$/.test(h || "");
if (!local(process.env.FIRESTORE_EMULATOR_HOST) ||
    !local(process.env.FIREBASE_AUTH_EMULATOR_HOST) ||
    !local(process.env.FIREBASE_STORAGE_EMULATOR_HOST)) {
  console.error("Refusing to run: FIRESTORE_EMULATOR_HOST, " +
    "FIREBASE_AUTH_EMULATOR_HOST and FIREBASE_STORAGE_EMULATOR_HOST must " +
    "point at local emulators.");
  process.exit(1);
}

const BUCKET = "balajipoints.firebasestorage.app";
admin.initializeApp({projectId: "balajipoints", storageBucket: BUCKET});
const db = admin.firestore();
const auth = admin.auth();

/**
 * Puts the demo member's photo in the local Storage emulator and returns
 * its URL. A photo is required before a member can add bills, so without
 * one a "Profile incomplete" box covers several screens. It is a monogram,
 * not a face, so no real person appears.
 */
async function demoAvatarUrl(id) {
  const path = `profile_images/demo_${id}.png`;
  await admin.storage().bucket().upload(
      require("path").join(__dirname, "appstore_demo_avatar.png"),
      {destination: path, contentType: "image/png"});
  return `http://${process.env.FIREBASE_STORAGE_EMULATOR_HOST}/v0/b/` +
    `${BUCKET}/o/${encodeURIComponent(path)}?alt=media`;
}

// Public web API key from lib/firebase_options.dart (read-only REST access to
// collections whose rules say `allow read: if true`).
const API_KEY = "AIzaSyD8VLmXUSOFNyPHdNhi1gYTnLvQSY8zbnI";
const LIVE = "https://firestore.googleapis.com/v1/projects/balajipoints/databases/(default)/documents";

const BRANCH = "erode_main";
const DAY = 86400000;
const now = Date.now();
const ts = (ms) => Timestamp.fromMillis(ms);

/** YYYY-MM-DD in India time, the day key the app uses. */
function dayKey(ms) {
  return new Intl.DateTimeFormat("en-CA", {timeZone: "Asia/Kolkata",
    year: "numeric", month: "2-digit", day: "2-digit"}).format(new Date(ms));
}

function fromRest(v) {
  const [k, x] = Object.entries(v)[0];
  switch (k) {
    case "mapValue": return Object.fromEntries(
        Object.entries(x.fields || {}).map(([a, b]) => [a, fromRest(b)]));
    case "arrayValue": return (x.values || []).map(fromRest);
    case "integerValue": return Number(x);
    case "doubleValue": return Number(x);
    case "timestampValue": return Timestamp.fromDate(new Date(x));
    case "geoPointValue": return new GeoPoint(x.latitude || 0, x.longitude || 0);
    case "nullValue": return null;
    default: return x;
  }
}

async function livePublic(collection) {
  const out = [];
  let page = "";
  do {
    const url = `${LIVE}/${collection}?pageSize=300&key=${API_KEY}` +
      (page ? `&pageToken=${page}` : "");
    const res = await fetch(url);
    if (!res.ok) throw new Error(`${collection}: HTTP ${res.status}`);
    const body = await res.json();
    for (const d of body.documents || []) {
      out.push([d.name.split("/").pop(), fromRest({mapValue: d})]);
    }
    page = body.nextPageToken || "";
  } while (page);
  return out;
}

function pin(pinCode) {
  const salt = crypto.randomBytes(16).toString("base64url");
  const pinHash = crypto.createHash("sha256").update(`${pinCode}::${salt}`)
      .digest("hex");
  return {pinHash, pinSalt: salt};
}

const tierOf = (p) => p >= 10000 ? "Platinum" : p >= 5000 ? "Gold" :
  p >= 2000 ? "Silver" : "Bronze";

const ROLE_NAME = {carpenter: "Carpenter", interior_designer: "Interior designer",
  architect: "Architect", engineer: "Engineer"};
const RATE = {carpenter: 1000, interior_designer: 1000,
  architect: 2000, engineer: 2000};

// Fictional members. Points are the sum of their approved bills below.
const DEMO = "9000000101";
const MEMBERS = [
  {id: DEMO, first: "Ramesh", last: "Kumar", role: "carpenter"},
  {id: "9000000102", first: "Suresh", last: "Babu", role: "carpenter"},
  {id: "9000000103", first: "Anitha", last: "Devi", role: "interior_designer"},
  {id: "9000000104", first: "Murugan", last: "S", role: "carpenter"},
  {id: "9000000105", first: "Karthik", last: "Raja", role: "carpenter"},
  {id: "9000000106", first: "Vignesh", last: "P", role: "interior_designer"},
  {id: "9000000107", first: "Senthil", last: "Kumar", role: "carpenter"},
  {id: "9000000108", first: "Priya", last: "Sundaram", role: "architect"},
  {id: "9000000109", first: "Arun", last: "Prakash", role: "engineer"},
];
// Approved bill amounts (₹) per member, newest first. Day offsets are spread
// over the last four months.
const BILLS = {
  [DEMO]: [348000, 425000, 186500, 512000, 274000, 398000, 455000, 226000,
    389500, 507000, 318000, 442000, 359000, 233000],
  "9000000102": [612000, 548000, 705000, 466000, 590000, 655000, 720000,
    533000, 610000, 576000, 620000],
  "9000000103": [415000, 388000, 512000, 470000, 365000, 402000, 498000,
    455000, 512000, 465000, 498000],
  "9000000104": [298000, 344000, 412000, 365000, 287000, 401000, 356000,
    322000, 398000, 287000],
  "9000000105": [265000, 318000, 297000, 344000, 276000, 312000, 286000,
    297000, 250000, 300000],
  "9000000106": [210000, 188000, 245000, 196000, 232000, 205000, 228000,
    256000],
  "9000000107": [145000, 162000, 138000, 171000, 152000, 168000, 149000,
    145000],
  "9000000108": [880000, 765000, 640000, 935000, 720000, 810000],
  "9000000109": [690000, 720000, 585000, 655000, 610000, 700000],
};
const SITES = ["Perundurai Road villa", "Gandhi Nagar apartment",
  "Thindal duplex", "Surampatti office", "Brough Road showroom",
  "Kollampalayam house", "Moolapalayam kitchen", "Veerappanchatram flats",
  "Chennimalai Road bungalow", "Solar residence", "Nasiyanur Road clinic",
  "Karungalpalayam shop", "Periyar Nagar home", "RN Pudur wardrobes"];

async function wipe(collection) {
  const snap = await db.collection(collection).get();
  for (let i = 0; i < snap.docs.length; i += 400) {
    const b = db.batch();
    snap.docs.slice(i, i + 400).forEach((d) => b.delete(d.ref));
    await b.commit();
  }
}

async function main() {
  for (const c of ["branches", "roles", "catalog_categories", "catalogs",
    "offers", "users", "user_points", "bills", "daily_winners",
    "daily_prize_winners", "notification_logs", "greetings"]) {
    await wipe(c);
  }

  // Public live data, copied as is.
  const branches = await livePublic("branches");
  const branchName = {};
  for (const [id, d] of branches) {
    if (!d.isActive) continue;
    branchName[id] = d;
    await db.doc(`branches/${id}`).set({...d, diwaliCelebrationEnabled: false});
  }
  if (!branchName[BRANCH]) throw new Error("live branch erode_main not found");
  for (const [id, d] of await livePublic("roles")) {
    await db.doc(`roles/${id}`).set(d);
  }
  let cats = 0; let cards = 0;
  for (const [id, d] of await livePublic("catalog_categories")) {
    await db.doc(`catalog_categories/${id}`).set(d); cats++;
  }
  for (const [id, d] of await livePublic("catalogs")) {
    await db.doc(`catalogs/${id}`).set(d); cards++;
  }
  // Offers for E Road only, without Apple products (see the iOS plan, B11)
  // and without the zero-point festival scheme.
  let offers = 0;
  for (const [id, d] of await livePublic("offers")) {
    const text = `${d.title} ${d.description}`.toLowerCase();
    if (d.branchId !== BRANCH || !d.isActive || !(d.points > 0)) continue;
    if (text.includes("apple") || text.includes("iphone")) continue;
    await db.doc(`offers/${id}`).set(d); offers++;
  }

  await db.doc("app_config/version").set({
    androidLatestVersion: "1.1.5", androidMinimumVersion: "1.1.4",
    androidForceUpdate: false, androidUpdateUrl: "",
    iosLatestVersion: "1.0.12", iosMinimumVersion: "1.0.12",
    iosForceUpdate: false, iosUpdateUrl: "",
  });

  const br = branchName[BRANCH];
  const today = dayKey(now);
  const demoPhoto = await demoAvatarUrl(DEMO);

  // Members, their bills and points.
  for (const [mi, m] of MEMBERS.entries()) {
    const amounts = BILLS[m.id] || [];
    let total = 0;
    for (const [i, amount] of amounts.entries()) {
      // Newest bill: today for everyone but the demo member (so the draw has
      // people who qualified today); then roughly every 8–9 days.
      const ageDays = i === 0 && m.id !== DEMO ? 0 : 1 + i * 8 + (mi % 3);
      const created = now - ageDays * DAY - (mi * 37 + 3) * 60000;
      const pts = Math.round((amount / RATE[m.role]) * 100) / 100;
      total += pts;
      const id = `demo_${m.id}_${i}`;
      await db.doc(`bills/${id}`).set({
        billId: id, billNumber: `EB-${26000 + 731 - mi * 40 - i * 3}`,
        carpenterId: m.id, carpenterPhone: m.id, userId: m.id,
        amount, totalAmount: amount, pointsEarned: pts, points: pts,
        storeName: br.name, siteName: SITES[(i + mi) % SITES.length],
        status: "approved", branchId: BRANCH, imageUrl: "",
        billDate: ts(created - DAY), createdAt: ts(created),
        approvedAt: ts(created + 3 * 3600000), approvedDate: dayKey(created + 3 * 3600000),
        approvedBy: "eroad_admin",
      });
    }
    total = Math.round(total * 100) / 100;
    await db.doc(`users/${m.id}`).set({
      uid: m.id, userId: m.id, phone: m.id, phoneNumber: m.id,
      firstName: m.first, lastName: m.last, role: m.role, roleId: m.role,
      roleName: ROLE_NAME[m.role], branchId: BRANCH, branchName: br.name,
      branchShortName: br.shortName, status: "verified", tier: tierOf(total),
      totalPoints: total, profile_verified: true, approvalStatus: "approved",
      approvalNotifiedAt: ts(now - 120 * DAY), createdByAdmin: true,
      fcmToken: `demo-token-${m.id}`, createdAt: ts(now - (150 + mi) * DAY),
      ...(m.id === DEMO ? {profileImage: demoPhoto} : {}),
      ...pin("1234"),
    });
    await db.doc(`user_points/${m.id}`).set({
      userId: m.id, branchId: BRANCH, totalPoints: total, tier: tierOf(total),
      pointsHistory: [], lastUpdated: ts(now - DAY),
    });
  }

  // The demo member's bill waiting for review, sent this morning.
  await db.doc("bills/demo_pending_1").set({
    billId: "demo_pending_1", billNumber: "EB-26745", carpenterId: DEMO,
    carpenterPhone: DEMO, userId: DEMO, amount: 264000, totalAmount: 264000,
    storeName: br.name, siteName: "Teachers Colony kitchen", status: "pending",
    branchId: BRANCH, imageUrl: "", billDate: ts(now - DAY),
    createdAt: ts(now - 2 * 3600000),
  });
  // Two more waiting bills for the admin's queue.
  for (const [i, [who, amount, site]] of [
    ["9000000106", 182000, "Kumalankuttai wardrobes"],
    ["9000000108", 455000, "Villarasampatti residence"]].entries()) {
    await db.doc(`bills/demo_pending_${i + 2}`).set({
      billId: `demo_pending_${i + 2}`, billNumber: `EB-2674${6 + i}`,
      carpenterId: who, carpenterPhone: who, userId: who, amount,
      totalAmount: amount, storeName: br.name, siteName: site,
      status: "pending", branchId: BRANCH, imageUrl: "",
      billDate: ts(now - DAY), createdAt: ts(now - (3 + i) * 3600000),
    });
  }

  // Today's draw for carpenters + interior designers is done.
  const winner = MEMBERS.find((m) => m.id === "9000000105");
  const win = {
    branchId: BRANCH, group: "trade", date: today,
    carpenterId: winner.id, carpenterName: `${winner.first} ${winner.last}`,
    carpenterPhone: winner.id, carpenterPhoto: "",
    prizeId: "power_drill", prizeName: "Power Drill Machine",
    drawnBy: "eroad_admin", createdAt: ts(now - 50 * 60000),
  };
  await db.doc(`daily_winners/${BRANCH}_trade_${today}`).set(win);
  await db.collection("daily_prize_winners").add(win);
  // Earlier winners, for the history list.
  for (const [d, id, prize, name] of [
    [1, "9000000103", "tool_box", "Tool Box"],
    [2, "9000000104", "measuring_tape", "Measuring Tape"],
    [3, DEMO, "circular_saw", "Circular Saw Machine"]]) {
    const m = MEMBERS.find((x) => x.id === id);
    const day = dayKey(now - d * DAY);
    const rec = {...win, date: day, carpenterId: id,
      carpenterName: `${m.first} ${m.last}`, carpenterPhone: id,
      prizeId: prize, prizeName: name, createdAt: ts(now - d * DAY)};
    await db.doc(`daily_winners/${BRANCH}_trade_${day}`).set(rec);
    await db.collection("daily_prize_winners").add(rec);
  }

  // The demo member's notifications.
  const logs = [
    [50, "spinResult", "🏆 Today's winner: Karthik Raja",
      "Karthik Raja won Power Drill Machine in today's Daily Buy Daily Win " +
      "draw. Add a bill today for your chance tomorrow!", {category: "dailySpin"}],
    [26 * 60, "billApproved", "Bill Approved ✅",
      "Your bill of ₹348000 has been approved. +348 points added!", {}],
    [3 * 24 * 60, "spinWinner", "🎉 You won today's spin!",
      "Congratulations! You won Circular Saw Machine in today's Daily Buy " +
      "Daily Win draw. Collect it at your branch.", {category: "dailySpin"}],
    [9 * 24 * 60, "billApproved", "Bill Approved ✅",
      "Your bill of ₹425000 has been approved. +425 points added!", {}],
    [9 * 24 * 60 + 1, "tierUpgraded", "Tier Upgraded! 🎉",
      "Congratulations! You've reached Gold tier.", {}],
    [17 * 24 * 60, "billApproved", "Bill Approved ✅",
      "Your bill of ₹186500 has been approved. +186.5 points added!", {}],
  ];
  for (const [mins, type, title, body, data] of logs) {
    await db.collection("notification_logs").add({
      userId: DEMO, type, title, body, data, branchId: BRANCH,
      isBroadcast: false, status: "sent", sentAt: ts(now - mins * 60000),
    });
  }

  // E Road branch admin (email login).
  const email = "eroad.admin@demo.local";
  let uid;
  try {
    uid = (await auth.getUserByEmail(email)).uid;
  } catch (_) {
    uid = (await auth.createUser({email, password: "Demo@12345",
      displayName: "E Road Admin", emailVerified: true})).uid;
  }
  await db.doc(`users/${uid}`).set({
    uid, userId: uid, email, firstName: "Branch", lastName: "Admin",
    phone: "9000000100", role: "admin", roleId: "admin", branchId: BRANCH,
    branchName: br.name, status: "verified", createdAt: ts(now - 200 * DAY),
  });
  await db.doc(`branches/${BRANCH}`).set({adminUid: uid}, {merge: true});

  console.log(`Seeded screenshot data for ${today}: ${Object.keys(branchName).length} ` +
    `branches, ${cats} catalog categories, ${cards} catalogs, ${offers} offers, ` +
    `${MEMBERS.length} demo members.`);
}

main().then(() => process.exit(0)).catch((e) => {
  console.error(e.message || e);
  process.exit(1);
});
