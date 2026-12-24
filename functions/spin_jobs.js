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
 * A daily draw was saved: the winner gets "You won"; every other member of
 * the branch, in all 4 roles, gets "Today's winner is ..."; the branch
 * admins get the winner too. All of them also appear in the in-app lists.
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
      users.docs.map((d) => ({id: d.id, data: d.data()})), winnerId);
  const data = {category: "dailySpin", screen: "/notifications",
    date: String(rec.date || ""), group};

  const result = {winner: 0, others: 0, admins: 0,
    otherMembers: audience.otherIds.length};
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

  // Everyone else in the branch (all 4 roles): one shared record for the
  // branch that leaves the winner out, and the branch admins' own record.
  // spin_notices/{docId} makes sure a retried trigger sends them once.
  if (await createOnce(db.collection("spin_notices").doc(docId), {
    branchId, group, winnerId, recipients: audience.otherIds.length,
    admins: audience.adminTokens.length,
    createdAt: FieldValue.serverTimestamp(),
  })) {
    const othersLog = db.collection("notification_logs")
        .doc(`spinResult_${docId}`);
    await othersLog.set({
      type: "spinResult", category: "dailySpin", isBroadcast: true,
      title: texts.others.title, body: texts.others.body, branchId,
      excludeUserIds: [winnerId], data,
      recipients: audience.otherIds.length,
      sentAt: FieldValue.serverTimestamp(),
    });
    const r = await pushAll(messaging, audience.otherTokens, texts.others,
        {...data, type: "spinResult", logId: othersLog.id});
    r.dead.forEach((t) => dead.add(t));
    result.others = r.sent;

    const adminLog = db.collection("notification_logs")
        .doc(`spinResultAdmin_${docId}`);
    await adminLog.set({
      // Not a member id: member apps never show it.
      userId: "branch_admins", type: "spinResultAdmin", isBroadcast: true,
      title: texts.admins.title, body: texts.admins.body, branchId,
      data: {...data, section: "spin"}, winnerId,
      sentAt: FieldValue.serverTimestamp(),
    });
    const ra = await pushAll(messaging, audience.adminTokens, texts.admins,
        {...data, type: "spinResultAdmin", section: "spin",
          logId: adminLog.id});
    ra.dead.forEach((t) => dead.add(t));
    result.admins = ra.sent;
  }

  await dropDeadTokens(db, users.docs, dead);
  return result;
}

/**
 * The branch's admins (users with role admin) and their push tokens.
 * @param {Array<object>} userDocs - The branch's user documents.
 * @return {{docs: Array<object>, tokens: Array<string>}} Admins.
 */
function branchAdmins(userDocs) {
  const docs = userDocs.filter((d) => d.data().role === "admin");
  const tokens = [...new Set(docs.map((d) => d.data().fcmToken)
      .filter((t) => typeof t === "string" && t))];
  return {docs, tokens};
}

/**
 * Active branches, or just [ids] (tests).
 * @param {object} db - Firestore.
 * @param {?Array<string>} ids - Branch ids to use instead.
 * @return {Promise<Array<string>>} Branch ids.
 */
async function activeBranchIds(db, ids) {
  if (ids) return ids;
  return (await db.collection("branches").get()).docs
      .filter((doc) => doc.data().isActive !== false)
      .map((doc) => doc.id);
}

/**
 * A branch's spin rules, with defaults filled in.
 * @param {object} db - Firestore.
 * @param {string} branchId - Branch.
 * @return {Promise<object>} Normalized settings.
 */
async function loadBranchSettings(db, branchId) {
  const doc = await db.collection("spin_settings").doc(branchId).get();
  return logic.settingsForBranch(doc.exists ? doc.data() : {});
}

/**
 * The reminder before the draw: 30 minutes before each branch's own draw
 * time, its admins get one push (once per branch per day) with how many
 * members qualify in each switched-on group not drawn yet, against the
 * minimum, and how many of today's bills still wait for approval. Nothing
 * is sent on Sundays (no draws) or when there is nothing to do.
 * @param {object} db - Firestore.
 * @param {object} messaging - Messaging.
 * @param {object} opts - For tests: `now` (Date) and `branchIds`.
 * @return {Promise<Array<object>>} One entry per branch reminded.
 */
async function sendSpinReminders(db, messaging, opts = {}) {
  const now = opts.now || new Date();
  if (logic.isSundayInIndia(now)) return [];
  const day = spin.istDayKey(now);
  const out = [];
  for (const branchId of await activeBranchIds(db, opts.branchIds)) {
    const settings = await loadBranchSettings(db, branchId);
    const remindAt = logic.minutesBefore(settings.spinTime,
        logic.REMINDER_LEAD_MINUTES);
    if (!logic.isConfiguredTime(now, remindAt)) continue;

    const [approved, pending, users, winners] = await Promise.all([
      db.collection("bills").where("branchId", "==", branchId)
          .where("status", "==", "approved")
          .where("approvedDate", "==", day).get(),
      db.collection("bills").where("branchId", "==", branchId)
          .where("status", "==", "pending").get(),
      db.collection("users").where("branchId", "==", branchId).get(),
      db.collection("daily_winners").where("branchId", "==", branchId)
          .where("date", "==", day).get(),
    ]);
    const usersById = new Map(users.docs.map((d) => [d.id, d.data()]));
    const counts = spin.qualifiedCounts(
        approved.docs.map((d) => d.data()), usersById);
    const done = new Set(winners.docs.map((d) => d.data().group));
    const groups = ["trade", "professional"]
        .filter((g) => settings[g].enabled && !done.has(g))
        .map((g) => ({group: g, qualified: counts[g],
          minEligible: settings[g].minEligible, mode: settings[g].mode}));
    const pendingBills = pending.docs.filter((d) =>
      logic.timestampDayKey(d.data().createdAt) === day).length;
    const msg = spin.reminderMessage(
        {spinTime: settings.spinTime, groups, pendingBills});
    if (!msg) continue;

    const log = db.collection("notification_logs")
        .doc(`spinReminder_${branchId}_${day}`);
    const created = await createOnce(log, {
      // Not a member id: member apps never show it.
      userId: "branch_admins",
      type: "spinReminder", isBroadcast: true, branchId,
      title: msg.title, body: msg.body, status: "admin_broadcast",
      data: {section: "spin", date: day},
      pending: groups.map((g) => g.group), pendingBills,
      sentAt: FieldValue.serverTimestamp(),
    });
    if (!created) continue;

    const admins = branchAdmins(users.docs);
    const r = await pushAll(messaging, admins.tokens, msg,
        {type: "spinReminder", section: "spin", screen: "/notifications",
          logId: log.id});
    await log.update({adminsQueued: r.sent});
    await dropDeadTokens(db, admins.docs, r.dead);
    out.push({branchId, groups: groups.map((g) => g.group), pendingBills,
      admins: admins.tokens.length, pushed: r.sent});
  }
  return out;
}

/**
 * Tells a branch's admins that an automatic draw did not run because too
 * few members qualified (once per branch, group and day).
 * @param {object} db - Firestore.
 * @param {object} messaging - Messaging.
 * @param {object} draw - branchId, group, date, eligibleCount, minEligible.
 * @return {Promise<number>} Pushes sent.
 */
async function notifyAdminsSkipped(db, messaging, draw) {
  const {branchId, group, date, eligibleCount, minEligible} = draw;
  const msg = spin.skippedMessage(group, eligibleCount, minEligible);
  const log = db.collection("notification_logs")
      .doc(`spinSkipped_${branchId}_${group}_${date}`);
  if (!await createOnce(log, {
    userId: "branch_admins", type: "spinResultAdmin", isBroadcast: true,
    branchId, title: msg.title, body: msg.body,
    data: {section: "spin", date, group, status: "skipped"},
    sentAt: FieldValue.serverTimestamp(),
  })) return 0;
  const users = await db.collection("users")
      .where("branchId", "==", branchId).get();
  const admins = branchAdmins(users.docs);
  const r = await pushAll(messaging, admins.tokens, msg,
      {type: "spinResultAdmin", section: "spin", screen: "/notifications",
        logId: log.id});
  await dropDeadTokens(db, admins.docs, r.dead);
  return r.sent;
}

/**
 * Collects today's approved-bill participants and records a single winner.
 * Firestore transaction is the idempotency boundary for manual and scheduled
 * invocations alike.
 * @param {object} db - Firestore.
 * @param {object} options - Draw: branchId, group, date, minEligible,
 *   source and (optional) actorId.
 * @return {Promise<object>} Draw status and winner summary when completed.
 */
async function conductSpin(db, options) {
  const {branchId, group, date, minEligible, source, actorId} = options;
  const docId = `${branchId}_${group}_${date}`;
  const winnerRef = db.collection("daily_winners").doc(docId);
  // Drawn already today (by hand or automatically): nothing more to do.
  if ((await winnerRef.get()).exists) return {status: "already_drawn"};
  const [bills, users] = await Promise.all([
    db.collection("bills").where("branchId", "==", branchId)
        .where("status", "==", "approved")
        .where("approvedDate", "==", date).get(),
    db.collection("users").where("branchId", "==", branchId).get(),
  ]);
  const usersById = new Map(users.docs.map((doc) => [doc.id, doc.data()]));
  const candidates = logic.eligibleCandidates(
      bills.docs.map((doc) => doc.data()), usersById, branchId, group, date);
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
 * Runs each branch's automatic draws at that branch's own five-minute time
 * slot. A group an admin already drew by hand earlier in the day is not
 * drawn again. When too few members qualify, the admins are told (if
 * [opts.messaging] is given).
 * @param {object} db - Firestore.
 * @param {object} opts - `now` (test clock), `branchIds`, `messaging`.
 * @return {Promise<Array<object>>} Per-category outcomes.
 */
async function runScheduledDraws(db, opts = {}) {
  const now = opts.now || new Date();
  const date = spin.istDayKey(now);
  const outcomes = [];
  for (const branchId of await activeBranchIds(db, opts.branchIds)) {
    const settings = await loadBranchSettings(db, branchId);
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
      if (opts.messaging && result.status === "skipped" &&
          result.reason === "minimum_not_met") {
        await notifyAdminsSkipped(db, opts.messaging, {branchId, group, date,
          eligibleCount: result.eligibleCount,
          minEligible: result.minEligible});
      }
    }
  }
  return outcomes;
}

/**
 * Sends the 9 PM reminder only to branch admins who still have bills submitted
 * today awaiting approval. Skips a branch whose spin reminder goes out at
 * the same minute, since that one already says how many bills wait.
 * @param {object} db - Firestore.
 * @param {object} messaging - Messaging.
 * @param {object} opts - Optional test clock and branch IDs.
 * @return {Promise<Array<object>>} Per-branch reminder counts.
 */
async function sendPendingBillReminders(db, messaging, opts = {}) {
  const now = opts.now || new Date();
  const date = spin.istDayKey(now);
  const branches = (await activeBranchIds(db, opts.branchIds))
      .map((id) => ({id}));
  const results = [];
  for (const branch of branches) {
    // The spin reminder at this same minute already counts waiting bills.
    const settings = await loadBranchSettings(db, branch.id);
    if (!logic.isSundayInIndia(now) && logic.isConfiguredTime(now,
        logic.minutesBefore(settings.spinTime, logic.REMINDER_LEAD_MINUTES))) {
      continue;
    }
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
  loadBranchSettings,
  notifyAdminsSkipped,
  notifySpinResult,
  sendSpinReminders,
  conductSpin,
  runScheduledDraws,
  sendPendingBillReminders,
};
