/**
 * Daily spin pushes, shared by the Cloud Functions in index.js and the live
 * test script. Takes Firestore and Messaging so both can call it.
 */
const {FieldValue} = require("firebase-admin/firestore");
const {randomInt} = require("node:crypto");
const spin = require("./spin_notify");
const logic = require("./spin_logic");
const {chunk} = require("./role_broadcast");

const DEAD_TOKEN_CODES = new Set([
  "messaging/registration-token-not-registered",
  "messaging/invalid-registration-token",
]);

/**
 * Sends one push to many phones and returns counts and dead tokens.
 * @param {object} messaging - firebase-admin Messaging.
 * @param {Array<string>} tokens - Push tokens.
 * @param {{title: string, body: string}} msg - Text.
 * @param {object} data - String data payload.
 * @return {Promise<{sent: number, failed: number, dead: Set<string>}>}
 */
async function pushAll(messaging, tokens, msg, data) {
  let sent = 0;
  let failed = 0;
  const dead = new Set();
  for (const group of chunk(tokens, 500)) {
    try {
      const res = await messaging.sendEachForMulticast({
        tokens: group,
        notification: msg,
        data,
        android: {
          priority: "high",
          notification: {channelId: "balaji_points_important",
            sound: "default"},
        },
        apns: {payload: {aps: {sound: "default"}}},
      });
      sent += res.successCount;
      failed += res.failureCount;
      res.responses.forEach((r, i) => {
        if (r.error && DEAD_TOKEN_CODES.has(r.error.code)) dead.add(group[i]);
      });
    } catch (err) {
      console.error("[spin push] multicast failed:", err.message);
      failed += group.length;
    }
  }
  return {sent, failed, dead};
}

/**
 * Forgets push tokens FCM reports as gone.
 * @param {object} db - Firestore.
 * @param {Array<object>} docs - User documents that may hold them.
 * @param {Set<string>} dead - Dead tokens.
 */
async function dropDeadTokens(db, docs, dead) {
  if (dead.size === 0) return;
  const batch = db.batch();
  for (const doc of docs) {
    if (dead.has(doc.data().fcmToken)) {
      batch.update(doc.ref, {fcmToken: FieldValue.delete()});
    }
  }
  await batch.commit();
}

/**
 * Creates [ref] with [data] unless it exists. Retries of a trigger must not
 * notify twice.
 * @param {object} ref - Document reference.
 * @param {object} data - Fields.
 * @return {Promise<boolean>} true when this call created it.
 */
async function createOnce(ref, data) {
  try {
    await ref.create(data);
    return true;
  } catch (err) {
    if (err.code === 6 || /already exists/i.test(err.message)) return false;
    throw err;
  }
}

/**
 * A daily draw was saved: the winner gets "You won", the rest of the
 * winner's group in the branch gets "Today's winner is ...". Both also
 * appear in the in-app notification list.
 * @param {object} db - Firestore.
 * @param {object} messaging - Messaging.
 * @param {string} docId - daily_winners document id.
 * @param {object} rec - The record.
 * @return {Promise<object>} What was sent (for logs and tests).
 */
async function notifySpinResult(db, messaging, docId, rec) {
  const branchId = String(rec.branchId || "").trim();
  const group = String(rec.group || "").trim();
  const winnerId = String(rec.carpenterId || "").trim();
  if (!branchId || !spin.GROUP_ROLES[group] || !winnerId) {
    return {skipped: "legacy or incomplete record"};
  }
  const texts = spin.winnerMessages(rec);
  const users = await db.collection("users")
      .where("branchId", "==", branchId).get();
  const audience = spin.splitAudience(
      users.docs.map((d) => ({id: d.id, data: d.data()})), group, winnerId);
  const data = {category: "dailySpin", screen: "/notifications",
    date: String(rec.date || "")};

  const result = {winner: 0, others: 0, otherMembers: audience.otherIds.length};
  const dead = new Set();

  // The winner: a personal notification.
  const winLog = db.collection("notification_logs").doc(`spinWin_${docId}`);
  if (await createOnce(winLog, {
    userId: winnerId, type: "spinWinner", category: "dailySpin",
    title: texts.winner.title, body: texts.winner.body, branchId,
    data, sentAt: FieldValue.serverTimestamp(),
    pushStatus: audience.winnerToken ? "sending" : "no_token",
  })) {
    if (audience.winnerToken) {
      const r = await pushAll(messaging, [audience.winnerToken], texts.winner,
          {...data, type: "spinWinner", logId: winLog.id});
      r.dead.forEach((t) => dead.add(t));
      result.winner = r.sent;
      await winLog.update({pushStatus: r.sent ? "sent" : "failed"});
    }
  } else {
    result.duplicate = true;
  }

  // Everyone else in the group: a personal record each, so every app
  // version (also those from before role filtering) shows it only to them.
  // spin_notices/{docId} makes sure a retried trigger sends it once.
  if (await createOnce(db.collection("spin_notices").doc(docId), {
    branchId, group, winnerId, recipients: audience.otherIds.length,
    createdAt: FieldValue.serverTimestamp(),
  })) {
    for (const ids of chunk(audience.otherIds, 400)) {
      const batch = db.batch();
      for (const uid of ids) {
        batch.set(db.collection("notification_logs")
            .doc(`spinResult_${docId}_${uid}`), {
          userId: uid, type: "spinResult", category: "dailySpin",
          title: texts.others.title, body: texts.others.body, branchId,
          data, sentAt: FieldValue.serverTimestamp(),
        });
      }
      await batch.commit();
    }
    const r = await pushAll(messaging, audience.otherTokens, texts.others,
        {...data, type: "spinResult"});
    r.dead.forEach((t) => dead.add(t));
    result.others = r.sent;
  }

  await dropDeadTokens(db, users.docs, dead);
  return result;
}

/**
 * Evening reminder: for each branch, the groups with qualified members but
 * no draw yet; their branch admins get one push (once per branch per day).
 * @param {object} db - Firestore.
 * @param {object} messaging - Messaging.
 * @param {object} opts - For tests: `now` (Date) and `branchIds` (which
 *   branches to check; default every active branch).
 * @return {Promise<Array<object>>} One entry per branch reminded.
 */
async function sendSpinReminders(db, messaging, opts = {}) {
  const day = spin.istDayKey(opts.now || new Date());
  let branchIds = opts.branchIds;
  if (!branchIds) {
    const branches = await db.collection("branches").get();
    branchIds = branches.docs
        .filter((b) => b.data().isActive !== false)
        .map((b) => b.id);
  }
  const out = [];
  for (const branchId of branchIds) {
    const [bills, users, winners] = await Promise.all([
      db.collection("bills").where("branchId", "==", branchId)
          .where("status", "==", "approved")
          .where("approvedDate", "==", day).get(),
      db.collection("users").where("branchId", "==", branchId).get(),
      db.collection("daily_winners").where("branchId", "==", branchId)
          .where("date", "==", day).get(),
    ]);
    const usersById = new Map(users.docs.map((d) => [d.id, d.data()]));
    const done = new Set(winners.docs.map((d) => d.data().group));
    const pending = spin.pendingDraws(bills.docs.map((d) => d.data()),
        usersById, done);
    if (pending.length === 0) continue;

    const msg = spin.reminderMessage(pending);
    const log = db.collection("notification_logs")
        .doc(`spinReminder_${branchId}_${day}`);
    const created = await createOnce(log, {
      // Not a member id: app versions from before admin reminders hide it
      // from members; the admin list shows it by type and branch.
      userId: "branch_admins",
      type: "spinReminder", isBroadcast: true, branchId,
      title: msg.title, body: msg.body, status: "admin_broadcast",
      data: {section: "spin", date: day},
      pending: pending.map((p) => p.group),
      sentAt: FieldValue.serverTimestamp(),
    });
    if (!created) continue;

    const adminDocs = users.docs.filter((d) => d.data().role === "admin");
    const tokens = [...new Set(adminDocs.map((d) => d.data().fcmToken)
        .filter((t) => typeof t === "string" && t))];
    const r = await pushAll(messaging, tokens, msg,
        {type: "spinReminder", section: "spin", screen: "/notifications",
          logId: log.id});
    await log.update({adminsQueued: r.sent});
    await dropDeadTokens(db, adminDocs, r.dead);
    out.push({branchId, pending, admins: tokens.length, pushed: r.sent});
  }
  return out;
}

/**
 * Collects today's approved-bill participants and records a single winner.
 * Firestore transaction is the idempotency boundary for manual and scheduled
 * invocations alike.
 * @param {object} db - Firestore.
 * @param {{branchId: string, group: string, date: string,
 *   minEligible: number, source: string, actorId?: string}} options - Draw.
 * @return {Promise<object>} Draw status and winner summary when completed.
 */
async function conductSpin(db, options) {
  const {branchId, group, date, minEligible, source, actorId} = options;
  const [bills, users] = await Promise.all([
    db.collection("bills").where("branchId", "==", branchId)
        .where("status", "==", "approved")
        .where("approvedDate", "==", date).get(),
    db.collection("users").where("branchId", "==", branchId).get(),
  ]);
  const usersById = new Map(users.docs.map((doc) => [doc.id, doc.data()]));
  const candidates = logic.eligibleCandidates(
      bills.docs.map((doc) => doc.data()), usersById, branchId, group, date);
  const docId = `${branchId}_${group}_${date}`;
  const winnerRef = db.collection("daily_winners").doc(docId);
  const historyRef = db.collection("spin_history").doc(docId);
  const eligibilityRef = db.collection("spin_eligibility").doc(docId);
  const capturedAt = FieldValue.serverTimestamp();

  if (candidates.length < minEligible) {
    const skipId = `${docId}_skip_${source}_${actorId || "system"}`;
    await createOnce(db.collection("spin_history").doc(skipId), {
      branchId, group, date, status: "skipped",
      reason: "minimum_not_met", eligibleCount: candidates.length,
      minEligible, source, actorId: actorId || null,
      createdAt: capturedAt,
    });
    await eligibilityRef.set({
      branchId, group, date, status: "skipped",
      eligibleCount: candidates.length,
      minEligible,
      eligibleUserIds: candidates.map((candidate) => candidate.userId),
      capturedAt,
    });
    return {
      status: "skipped",
      reason: "minimum_not_met",
      eligibleCount: candidates.length,
      minEligible,
    };
  }

  const selected = candidates[randomInt(candidates.length)];
  const winner = {
    branchId,
    group,
    date,
    role: selected.role,
    carpenterId: selected.userId,
    carpenterName: selected.name,
    carpenterPhoto: selected.photo,
    billsCount: selected.billsCount,
    todaySales: selected.todaySales,
    eligibleCount: candidates.length,
    minEligible,
    source,
    timestamp: capturedAt,
  };
  const created = await db.runTransaction(async (transaction) => {
    const existing = await transaction.get(winnerRef);
    if (existing.exists) return false;
    transaction.create(winnerRef, winner);
    transaction.set(historyRef, {...winner, status: "completed"});
    transaction.set(db.collection("spin_results").doc(docId), winner);
    transaction.set(db.collection("daily_prize_winners").doc(docId), winner);
    transaction.set(eligibilityRef, {
      branchId, group, date, status: "completed",
      eligibleCount: candidates.length,
      minEligible,
      eligibleUserIds: candidates.map((candidate) => candidate.userId),
      capturedAt,
    });
    return true;
  });
  if (!created) return {status: "already_drawn"};
  return {status: "completed", winner};
}

/**
 * Executes any branch/category configured for automatic drawing at its
 * configured five-minute time slot.
 * @param {object} db - Firestore.
 * @param {object} opts - Optional test clock.
 * @return {Promise<Array<object>>} Per-category outcomes.
 */
async function runScheduledDraws(db, opts = {}) {
  const now = opts.now || new Date();
  const date = spin.istDayKey(now);
  const branches = opts.branchIds ?
    opts.branchIds.map((id) => ({id})) :
    (await db.collection("branches").get()).docs
        .filter((doc) => doc.data().isActive !== false);
  const outcomes = [];
  for (const branch of branches) {
    const branchId = branch.id;
    const settingsDoc = await db.collection("spin_settings").doc(branchId).get();
    const settings = logic.settingsForBranch(
        settingsDoc.exists ? settingsDoc.data() : {});
    if (!logic.isConfiguredTime(now, settings.spinTime)) continue;

    for (const group of ["trade", "professional"]) {
      const config = settings[group];
      if (!config.enabled || config.mode !== "automatic") continue;
      if (logic.isSundayInIndia(now)) {
        const skipId = `${branchId}_${group}_${date}_skip_sunday`;
        await createOnce(db.collection("spin_history").doc(skipId), {
          branchId, group, date, status: "skipped", reason: "sunday",
          eligibleCount: 0, minEligible: config.minEligible,
          source: "automatic", createdAt: FieldValue.serverTimestamp(),
        });
        outcomes.push({branchId, group, status: "skipped", reason: "sunday"});
        continue;
      }
      const result = await conductSpin(db, {
        branchId, group, date, minEligible: config.minEligible,
        source: "automatic",
      });
      outcomes.push({branchId, group, ...result});
    }
  }
  return outcomes;
}

/**
 * Sends the 9 PM reminder only to branch admins who still have bills submitted
 * today awaiting approval.
 * @param {object} db - Firestore.
 * @param {object} messaging - Messaging.
 * @param {object} opts - Optional test clock and branch IDs.
 * @return {Promise<Array<object>>} Per-branch reminder counts.
 */
async function sendPendingBillReminders(db, messaging, opts = {}) {
  const date = spin.istDayKey(opts.now || new Date());
  const branches = opts.branchIds ?
    opts.branchIds.map((id) => ({id})) :
    (await db.collection("branches").get()).docs
        .filter((doc) => doc.data().isActive !== false);
  const results = [];
  for (const branch of branches) {
    const [bills, users] = await Promise.all([
      db.collection("bills").where("branchId", "==", branch.id)
          .where("status", "==", "pending").get(),
      db.collection("users").where("branchId", "==", branch.id).get(),
    ]);
    const pendingToday = bills.docs.filter((doc) =>
      logic.timestampDayKey(doc.data().createdAt) === date);
    if (pendingToday.length === 0) continue;

    const admins = users.docs.filter((doc) => doc.data().role === "admin");
    const tokens = [...new Set(admins.map((doc) => doc.data().fcmToken)
        .filter((token) => typeof token === "string" && token))];
    const logRef = db.collection("notification_logs")
        .doc(`billApprovalReminder_${branch.id}_${date}`);
    const created = await createOnce(logRef, {
      userId: "branch_admins",
      type: "billApprovalReminder",
      isBroadcast: true,
      branchId: branch.id,
      title: "Pending bills need approval",
      body: "Please approve all of today's pending bills.",
      pendingBills: pendingToday.length,
      data: {section: "bills", date},
      sentAt: FieldValue.serverTimestamp(),
      pushStatus: tokens.length ? "sending" : "no_token",
    });
    if (!created) continue;

    const pushed = await pushAll(messaging, tokens, {
      title: "Pending bills need approval",
      body: "Please approve all of today's pending bills.",
    }, {
      type: "billApprovalReminder",
      section: "bills",
      screen: "/notifications",
      logId: logRef.id,
    });
    await logRef.update({
      pushStatus: pushed.sent ? "sent" : "failed",
      pushSent: pushed.sent,
      pushFailed: pushed.failed,
      pendingBills: pendingToday.length,
    });
    await dropDeadTokens(db, admins, pushed.dead);
    results.push({
      branchId: branch.id,
      pendingBills: pendingToday.length,
      admins: tokens.length,
      pushed: pushed.sent,
    });
  }
  return results;
}

module.exports = {
  notifySpinResult,
  sendSpinReminders,
  conductSpin,
  runScheduledDraws,
  sendPendingBillReminders,
};
