// Read-only report of the "Test DB - for testing" branch on the LIVE
// project: members, points consistency, bills, what the live triggers did,
// announcements, notifications and spins. Writes nothing.
//
//   cd functions && node scripts/testdb_check.js [--json out.json]
const admin = require("firebase-admin");

const BRANCH_ID = "JBrsumRy5j6MSB0Jlu3w";

const dayKey = (ms) => new Intl.DateTimeFormat("en-CA", {
  timeZone: "Asia/Kolkata", year: "numeric", month: "2-digit",
  day: "2-digit"}).format(new Date(ms));
const count = (list, key) => list.reduce((m, x) => {
  const k = typeof key === "function" ? key(x) : x[key];
  m[k] = (m[k] || 0) + 1;
  return m;
}, {});
const round2 = (n) => Math.round(n * 100) / 100;
const iso = (t) => t && typeof t.toDate === "function" ?
  t.toDate().toISOString() : null;

/** Prints the report. */
async function main() {
  admin.initializeApp({projectId: "balajipoints"});
  const db = admin.firestore();
  const q = async (c, ...where) => {
    let ref = db.collection(c).where("branchId", "==", BRANCH_ID);
    for (const [f, op, v] of where) ref = ref.where(f, op, v);
    return (await ref.get()).docs.map((d) => ({id: d.id, ...d.data()}));
  };
  const out = {at: new Date().toISOString(), today: dayKey(Date.now())};

  const users = await q("users");
  const members = users.filter((u) => u.role !== "admin");
  out.members = {
    total: members.length,
    byRole: count(members, "role"),
    byApproval: count(members, (u) => u.approvalStatus || "(none)"),
    byTier: count(members.filter((u) => u.approvalStatus === "approved"), "tier"),
    pendingNotified: members.filter((u) => u.approvalStatus === "pending" &&
      u.approvalNotifiedAt).length,
  };
  out.admins = users.filter((u) => u.role === "admin")
      .map((u) => ({id: u.id, email: u.email, hasPushToken: !!u.fcmToken}));

  // Points: users.totalPoints, user_points.totalPoints and the history sum
  // must agree for every member.
  const mismatches = [];
  for (const u of members) {
    const p = (await db.doc(`user_points/${u.id}`).get()).data();
    if (!p) {
      if (u.approvalStatus === "approved") mismatches.push(`${u.id}: no user_points`);
      continue;
    }
    const sum = round2((p.pointsHistory || []).reduce((s, h) => s + (Number(h.points) || 0), 0));
    const a = round2(Number(u.totalPoints) || 0);
    const b = round2(Number(p.totalPoints) || 0);
    if (a !== b || b !== sum) {
      mismatches.push(`${u.id} ${u.firstName}: users=${a} user_points=${b} history=${sum}`);
    }
    const tier = b >= 10000 ? "Platinum" : b >= 5000 ? "Gold" : b >= 2000 ? "Silver" : "Bronze";
    if ((u.tier || "Bronze") !== tier) mismatches.push(`${u.id}: tier ${u.tier} != ${tier}`);
  }
  out.pointsMismatches = mismatches;

  const bills = await q("bills");
  out.bills = {
    total: bills.length,
    byStatus: count(bills, "status"),
    validated: bills.filter((b) => b.validatedAt).length,
    duplicatesFlagged: bills.filter((b) => b.isDuplicate)
        .map((b) => `${b.id} -> ${b.duplicateOf}`),
    validationErrors: bills.filter((b) => b.validationError)
        .map((b) => `${b.id}: ${b.validationError}`),
    approvedToday: bills.filter((b) => b.status === "approved" &&
      b.approvedDate === out.today).length,
    notFromSeed: bills.filter((b) => !b.seedTag).map((b) =>
      `${b.id} ${b.status} ₹${b.amount} ${b.carpenterId} ${b.siteName}`),
  };

  out.greetings = (await q("greetings")).map((g) => ({id: g.id,
    active: g.active, expiresAt: iso(g.expiresAt), expiredAt: iso(g.expiredAt),
    hasPhoto: !!g.imageUrl, message: String(g.message).slice(0, 50)}));

  const logs = await q("notification_logs");
  out.notificationLogs = {total: logs.length, byType: count(logs, "type"),
    toAdmins: logs.filter((l) => l.userId === "branch_admins" ||
      out.admins.some((a) => a.id === l.userId)).map((l) =>
      `${l.type}: ${l.title}`)};
  const queue = await q("notification_queue");
  out.notificationQueue = {total: queue.length, byStatus: count(queue, "status"),
    byType: count(queue, "type")};

  const settings = (await db.doc(`spin_settings/${BRANCH_ID}`).get()).data();
  out.spin = {
    settings: settings ? {spinTime: settings.spinTime, trade: settings.trade,
      professional: settings.professional, updatedBy: settings.updatedBy} :
      "(none: defaults)",
    winners: (await q("daily_winners")).map((w) =>
      `${w.date} ${w.group} ${w.carpenterName} (${w.source}, ${w.eligibleCount} eligible)`),
    history: count(await q("spin_history"), (h) => `${h.status}:${h.reason || h.source || ""}`),
  };
  out.issueReports = (await q("issue_reports")).length;
  out.enquiries = (await q("enquiries")).length;
  const ids = members.map((m) => m.id);
  let redemptions = 0;
  for (let i = 0; i < ids.length; i += 30) {
    redemptions += (await db.collection("offer_redemptions")
        .where("carpenterId", "in", ids.slice(i, i + 30)).get()).size;
  }
  out.redemptions = redemptions;

  const json = process.argv.indexOf("--json");
  if (json > 0) require("fs").writeFileSync(process.argv[json + 1], JSON.stringify(out, null, 2));
  console.log(JSON.stringify(out, null, 2));
}

main().then(() => process.exit(0)).catch((e) => {
  console.error(e.message || e);
  process.exit(1);
});
