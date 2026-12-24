/**
 * Balaji Points - Cloud Functions
 *
 * Triggers:
 *  1. processNotificationQueue   – FCM push on notification_queue create
 *  1b. onBillCreated             – validate bill (siteName, amount, date) + detect duplicates
 *  2. onBillStatusChanged        – points + tier + history on bill approval/rejection
 *  3. onPointsChanged            – tier recalculation safety-net on user_points write
 *  4. onUserDeleted              – cascade-delete user_points / bills / points_history
 *  5. onBranchRenamed / onRoleRenamed – copy renamed branch / role names onto users
 *  6. onMemberSignUp             – mark a new member sign-up pending + push the branch admin
 *  7. reviewMemberAccount        – the member's branch admin approves or rejects a sign-up
 *  8. onDailyWinnerCreated       – push the spin winner to the branch (4 roles + admins)
 *  9. spinReminder               – 9 PM IST: remind branch admins of pending bills
 * 10. dailySpinScheduler         – admin reminder + automatic draws, IST
 * 11. deleteMemberAccount        – branch admin deletes a member with their data
 * 12. changeMemberBranchRole     – branch admin fixes a member's branch / role
 *
 * Branch-isolation contract (applied in every trigger that touches user data):
 *   bill.branchId  must equal  user.branchId
 *   If they differ the trigger logs an error and aborts — no cross-store writes.
 */

const {onDocumentCreated, onDocumentWritten, onDocumentDeleted} =
  require("firebase-functions/v2/firestore");
const {onCall, HttpsError} = require("firebase-functions/v2/https");
const admin = require("firebase-admin");
// Modular import: `admin.firestore.FieldValue` is undefined in the local
// Functions emulator, which made every write with a timestamp crash there.
const {FieldValue, FieldPath, Timestamp} = require("firebase-admin/firestore");

admin.initializeApp();

const db = admin.firestore();
const SUPER_ADMIN_EMAIL = "aaijitechstudio@gmail.com";
const {isPointsResetMember} = require("./points_reset_members");
const {inAppRecordFor, pushImageFor} = require("./in_app_record");
const {isFutureBillDate, indiaDayBounds} = require("./bill_date");
const pinSignIn = require("./admin_pin_signin");
const approval = require("./account_approval");
const memberDelete = require("./member_delete");
const memberMove = require("./member_move");
const broadcast = require("./role_broadcast");
const spinJobs = require("./spin_jobs");
const spinLogic = require("./spin_logic");
const festivalLogic = require("./festival_logic");
const festivalAdmin = require("./festival_admin");
const festivalJobs = require("./festival_jobs");
const announcements = require("./announcements");
const {onSchedule} = require("firebase-functions/v2/scheduler");

/**
 * Verifies the authenticated caller against the configured super-admin profile.
 * @param {object} request - Callable request containing auth claims and data.
 * @return {Promise<string>} The verified super-admin UID.
 */
async function requireSuperAdmin(request) {
  const caller = request.auth;
  const email = (caller && caller.token.email || "").trim().toLowerCase();
  if (!caller || email !== SUPER_ADMIN_EMAIL ||
      caller.token.email_verified !== true) {
    throw new HttpsError("permission-denied", "Super admin access required.");
  }

  const profile = await db.collection("users").doc(caller.uid).get();
  const data = profile.data() || {};
  if (!profile.exists || data.role !== "super_admin" ||
      String(data.email || "").toLowerCase() !== SUPER_ADMIN_EMAIL) {
    throw new HttpsError("permission-denied", "Super admin access required.");
  }
  return caller.uid;
}

/**
 * Loads a branch and its point-bearing member profiles.
 * @param {string} branchId - Branch document ID.
 * @return {Promise<object>} Branch references and eligible user snapshots.
 */
async function getBranchAndMembers(branchId) {
  if (typeof branchId !== "string" || !branchId.trim()) {
    throw new HttpsError("invalid-argument", "Choose a valid branch.");
  }
  const branchRef = db.collection("branches").doc(branchId.trim());
  const branch = await branchRef.get();
  if (!branch.exists) {
    throw new HttpsError("not-found", "The selected branch no longer exists.");
  }
  const users = await db.collection("users")
      .where("branchId", "==", branchRef.id).get();
  // All member roles, including engineers and older accounts with no role.
  const members = users.docs.filter((doc) => isPointsResetMember(doc.data()));
  return {branchRef, branch: branch.data(), members};
}

/**
 * Returns canonical and legacy points-document keys for the given users.
 * @param {Array<object>} members - Branch member document snapshots.
 * @return {Array<string>} Unique user or legacy phone document IDs.
 */
function pointsUserKeys(members) {
  const keys = new Set();
  for (const member of members) {
    keys.add(member.id);
    const phone = String(member.data().phone || "").replace(/\D/g, "");
    if (phone) keys.add(phone);
  }
  return [...keys];
}

/**
 * Loads external point-history documents linked to the supplied user keys.
 * @param {Array<string>} userKeys - User UIDs and legacy phone document IDs.
 * @return {Promise<Array<object>>} Unique history document snapshots.
 */
async function getHistoryDocs(userKeys) {
  const docs = new Map();
  for (let i = 0; i < userKeys.length; i += 30) {
    const group = userKeys.slice(i, i + 30);
    for (const field of ["userId", "carpenterId"]) {
      const snapshot = await db.collection("points_history")
          .where(field, "in", group).get();
      for (const doc of snapshot.docs) docs.set(doc.ref.path, doc);
    }
  }
  return [...docs.values()];
}

exports.createBranchAdmin = onCall(async (request) => {
  const creatorId = await requireSuperAdmin(request);
  const data = request.data || {};
  const email = String(data.email || "").trim().toLowerCase();
  const password = String(data.password || "");
  const firstName = String(data.firstName || "").trim();
  const lastName = String(data.lastName || "").trim();
  const phone = String(data.phone || "").replace(/\D/g, "");
  const branchId = String(data.branchId || "").trim();

  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) ||
      password.length < 8 || !firstName || !/^\d{10}$/.test(phone)) {
    throw new HttpsError("invalid-argument", "Check the admin details.");
  }
  const branchRef = db.collection("branches").doc(branchId);
  const branch = await branchRef.get();
  if (!branch.exists || branch.data().isActive !== true) {
    throw new HttpsError("failed-precondition", "Choose an active branch.");
  }
  let authUser;
  try {
    authUser = await admin.auth().createUser({
      email,
      password,
      displayName: `${firstName} ${lastName}`.trim(),
      emailVerified: false,
      disabled: false,
    });
    const userRef = db.collection("users").doc(authUser.uid);
    await db.runTransaction(async (transaction) => {
      const currentBranch = await transaction.get(branchRef);
      const currentAdmins = await transaction.get(
          db.collection("users").where("branchId", "==", branchId));
      const alreadyAssigned = currentAdmins.docs.some((doc) =>
        (doc.data().role || doc.data().roleId) === "admin");
      if (!currentBranch.exists || currentBranch.data().isActive !== true) {
        throw new HttpsError("failed-precondition", "Choose an active branch.");
      }
      if (alreadyAssigned) {
        throw new HttpsError(
            "already-exists", "This branch already has an admin.");
      }
      transaction.create(userRef, {
        uid: authUser.uid,
        userId: authUser.uid,
        email,
        firstName,
        lastName,
        phone,
        branchCode: branch.data().branchCode || branchId,
        branchName: branch.data().name || branchId,
        branchShortName: branch.data().shortName || branch.data().name || branchId,
        role: "admin",
        roleId: "admin",
        roleName: "Branch admin",
        roleAbbreviation: "",
        branchId,
        status: "active",
        totalPoints: 0,
        tier: "Bronze",
        createdAt: FieldValue.serverTimestamp(),
        createdBy: creatorId,
        authProvider: "password",
      });
      transaction.set(branchRef, {
        adminUid: authUser.uid,
        adminAssignedAt: FieldValue.serverTimestamp(),
      }, {merge: true});
    });
  } catch (error) {
    if (authUser) await admin.auth().deleteUser(authUser.uid).catch(() => {});
    if (error instanceof HttpsError) throw error;
    if (error.code === "auth/email-already-exists") {
      throw new HttpsError("already-exists", "That email already has an account.");
    }
    console.error("createBranchAdmin failed", error);
    throw new HttpsError("internal", "Unable to create the branch admin.");
  }

  return {
    uid: authUser.uid,
    email,
    branchName: branch.data().name || branchId,
  };
});

exports.updateBranchAdminPassword = onCall(async (request) => {
  await requireSuperAdmin(request);
  const uid = String(request.data && request.data.uid || "").trim();
  const password = String(request.data && request.data.password || "");
  if (!uid || password.length < 8) {
    throw new HttpsError(
        "invalid-argument", "Enter a valid admin and a password of at least 8 characters.");
  }
  const profile = await db.collection("users").doc(uid).get();
  if (!profile.exists || profile.data().role !== "admin") {
    throw new HttpsError("not-found", "Branch admin account was not found.");
  }
  try {
    await admin.auth().updateUser(uid, {password});
    await profile.ref.update({
      passwordUpdatedAt: FieldValue.serverTimestamp(),
      passwordUpdatedBy: request.auth.uid,
    });
  } catch (error) {
    console.error("updateBranchAdminPassword failed", error);
    throw new HttpsError("internal", "Unable to update the admin password.");
  }
  return {success: true};
});

exports.updateBranchAdmin = onCall(async (request) => {
  const editorId = await requireSuperAdmin(request);
  const data = request.data || {};
  const uid = String(data.uid || "").trim();
  const email = String(data.email || "").trim().toLowerCase();
  const firstName = String(data.firstName || "").trim();
  const lastName = String(data.lastName || "").trim();
  const phone = String(data.phone || "").replace(/\D/g, "");
  const branchId = String(data.branchId || "").trim();

  if (!uid || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) || !firstName ||
      firstName.length > 60 || lastName.length > 60 || !/^\d{10}$/.test(phone) || !branchId) {
    throw new HttpsError("invalid-argument", "Check the admin details.");
  }
  const userRef = db.collection("users").doc(uid);
  const profile = await userRef.get();
  if (!profile.exists || profile.data().role !== "admin") {
    throw new HttpsError("not-found", "Branch admin account was not found.");
  }
  const before = profile.data();
  const previousEmail = String(before.email || "").toLowerCase();
  const displayName = `${firstName} ${lastName}`.trim();

  // 1. Firebase Auth (sign-in email + display name).
  try {
    const authUpdate = {displayName};
    if (email !== previousEmail) authUpdate.email = email;
    await admin.auth().updateUser(uid, authUpdate);
  } catch (error) {
    if (error.code === "auth/email-already-exists") {
      throw new HttpsError("already-exists", "That email already has an account.");
    }
    if (error.code !== "auth/user-not-found") {
      console.error("updateBranchAdmin auth update failed", error);
      throw new HttpsError("internal", "Unable to update the admin account.");
    }
  }

  // 2. Profile + branch assignment, atomically. One admin per branch.
  let branchName = before.branchName || branchId;
  try {
    await db.runTransaction(async (transaction) => {
      const current = await transaction.get(userRef);
      if (!current.exists || current.data().role !== "admin") {
        throw new HttpsError("failed-precondition", "Admin account changed during update.");
      }
      const oldBranchId = String(current.data().branchId || "");
      const newBranchRef = db.collection("branches").doc(branchId);
      const newBranch = await transaction.get(newBranchRef);
      if (!newBranch.exists) {
        throw new HttpsError("failed-precondition", "Choose an existing branch.");
      }
      const update = {
        firstName,
        lastName,
        phone,
        email,
        updatedAt: FieldValue.serverTimestamp(),
        updatedBy: editorId,
      };
      const branch = newBranch.data();
      branchName = branch.name || branchId;
      if (branchId !== oldBranchId) {
        if (branch.isActive !== true) {
          throw new HttpsError("failed-precondition", "Choose an active branch.");
        }
        const members = await transaction.get(
            db.collection("users").where("branchId", "==", branchId));
        const taken = members.docs.some((doc) => doc.id !== uid &&
          (doc.data().role || doc.data().roleId) === "admin");
        if (taken) {
          throw new HttpsError("already-exists", "This branch already has an admin.");
        }
        let oldBranch;
        const oldBranchRef = oldBranchId ? db.collection("branches").doc(oldBranchId) : null;
        if (oldBranchRef) oldBranch = await transaction.get(oldBranchRef);
        Object.assign(update, {
          branchId,
          branchCode: branch.branchCode || branchId,
          branchName,
          branchShortName: branch.shortName || branch.name || branchId,
        });
        if (oldBranch && oldBranch.exists && oldBranch.data().adminUid === uid) {
          transaction.update(oldBranchRef, {
            adminUid: FieldValue.delete(),
            adminAssignedAt: FieldValue.delete(),
          });
        }
        transaction.set(newBranchRef, {
          adminUid: uid,
          adminAssignedAt: FieldValue.serverTimestamp(),
        }, {merge: true});
      }
      transaction.update(userRef, update);
    });
  } catch (error) {
    // Keep Auth and Firestore consistent: undo the email change.
    if (email !== previousEmail && previousEmail) {
      await admin.auth().updateUser(uid, {email: previousEmail}).catch(() => {});
    }
    if (error instanceof HttpsError) throw error;
    console.error("updateBranchAdmin failed", error);
    throw new HttpsError("internal", "Unable to update the admin account.");
  }
  return {uid, email, branchName};
});

/**
 * Writes the same field values to every user matching a query, in batches.
 * @param {object} query - Firestore query selecting the users.
 * @param {object} values - Field values to set.
 * @return {Promise<number>} Number of updated documents.
 */
async function updateUsersWhere(query, values) {
  const snapshot = await query.get();
  let count = 0;
  for (let i = 0; i < snapshot.docs.length; i += 450) {
    const batch = db.batch();
    for (const doc of snapshot.docs.slice(i, i + 450)) {
      batch.update(doc.ref, values);
      count++;
    }
    await batch.commit();
  }
  return count;
}

// Users keep a copy of their branch name for fast display. When a super admin
// renames a branch, copy the new name onto every member of that branch.
exports.onBranchRenamed = onDocumentWritten("branches/{branchId}", async (event) => {
  const before = event.data.before.exists ? event.data.before.data() : null;
  const after = event.data.after.exists ? event.data.after.data() : null;
  if (!before || !after) return;
  if (before.name === after.name && before.shortName === after.shortName) return;
  const branchId = event.params.branchId;
  const count = await updateUsersWhere(
      db.collection("users").where("branchId", "==", branchId), {
        branchName: after.name || branchId,
        branchShortName: after.shortName || after.name || branchId,
      });
  console.log(`onBranchRenamed: ${branchId} → updated ${count} users`);
});

// Users keep a copy of their role name. When a role is renamed, copy it.
exports.onRoleRenamed = onDocumentWritten("roles/{roleId}", async (event) => {
  const before = event.data.before.exists ? event.data.before.data() : null;
  const after = event.data.after.exists ? event.data.after.data() : null;
  if (!after) return;
  if (before && before.name === after.name &&
      (before.abbreviation || "") === (after.abbreviation || "")) return;
  const roleId = event.params.roleId;
  if (roleId === "admin" || roleId === "super_admin") return;
  const count = await updateUsersWhere(
      db.collection("users").where("roleId", "==", roleId), {
        roleName: after.name,
        roleAbbreviation: after.abbreviation || "",
      });
  console.log(`onRoleRenamed: ${roleId} → updated ${count} users`);
});

exports.deleteBranchAdmin = onCall(async (request) => {
  await requireSuperAdmin(request);
  const uid = String(request.data && request.data.uid || "").trim();
  if (!uid) throw new HttpsError("invalid-argument", "Admin UID is required.");
  const userRef = db.collection("users").doc(uid);
  const profile = await userRef.get();
  if (!profile.exists || profile.data().role !== "admin") {
    throw new HttpsError("not-found", "Branch admin account was not found.");
  }
  const branchId = String(profile.data().branchId || "");
  try {
    try {
      await admin.auth().deleteUser(uid);
    } catch (error) {
      if (error.code !== "auth/user-not-found") throw error;
    }
    await db.runTransaction(async (transaction) => {
      const currentProfile = await transaction.get(userRef);
      if (!currentProfile.exists || currentProfile.data().role !== "admin") {
        throw new HttpsError("failed-precondition", "Admin account changed during deletion.");
      }
      let branchRef;
      let branch;
      if (branchId) {
        branchRef = db.collection("branches").doc(branchId);
        branch = await transaction.get(branchRef);
      }
      transaction.delete(userRef);
      if (branch && branch.exists && branch.data().adminUid === uid) {
        transaction.update(branchRef, {
          adminUid: FieldValue.delete(),
          adminAssignedAt: FieldValue.delete(),
        });
      }
    });
  } catch (error) {
    if (error instanceof HttpsError) throw error;
    console.error("deleteBranchAdmin failed", error);
    throw new HttpsError("internal", "Unable to delete the admin account.");
  }
  return {success: true};
});

exports.previewBranchPointsReset = onCall({
  timeoutSeconds: 180,
  memory: "512MiB",
}, async (request) => {
  await requireSuperAdmin(request);
  const branchId = String((request.data || {}).branchId || "").trim();
  const {branchRef, branch, members} = await getBranchAndMembers(branchId);
  const keys = pointsUserKeys(members);
  const historyDocs = await getHistoryDocs(keys);
  let currentPoints = 0;
  let embeddedHistoryEntries = 0;
  const pointsRefs = keys.map((key) => db.collection("user_points").doc(key));
  const pointsById = new Map();
  for (let i = 0; i < pointsRefs.length; i += 300) {
    const snapshots = await db.getAll(...pointsRefs.slice(i, i + 300));
    for (const snapshot of snapshots) {
      if (snapshot.exists) pointsById.set(snapshot.id, snapshot.data());
    }
  }
  for (const member of members) {
    const userData = member.data();
    const phone = String(userData.phone || "").replace(/\D/g, "");
    const pointsData = pointsById.get(member.id) || pointsById.get(phone);
    currentPoints += Math.max(
        Number(userData.totalPoints || 0),
        Number(pointsData ? pointsData.totalPoints || 0 : 0));
    embeddedHistoryEntries += Array.isArray(userData.pointsHistory) ?
      userData.pointsHistory.length : 0;
    embeddedHistoryEntries += pointsData &&
        Array.isArray(pointsData.pointsHistory) ?
      pointsData.pointsHistory.length : 0;
  }
  return {
    branchId: branchRef.id,
    branchName: branch.name || branchRef.id,
    eligibleUsers: members.length,
    pointsDocuments: pointsById.size,
    historyDocuments: historyDocs.length,
    embeddedHistoryEntries,
    currentPoints,
  };
});

exports.clearBranchPoints = onCall({
  timeoutSeconds: 540,
  memory: "1GiB",
}, async (request) => {
  const creatorId = await requireSuperAdmin(request);
  const data = request.data || {};
  const branchId = String(data.branchId || "").trim();
  if (data.confirmBranchId !== branchId || !branchId) {
    throw new HttpsError("failed-precondition", "Branch confirmation did not match.");
  }

  const {branchRef, branch, members} = await getBranchAndMembers(branchId);
  if (Number(data.expectedUsers) !== members.length) {
    throw new HttpsError(
        "aborted", "Branch users changed. Preview the cleanup again.");
  }

  const keys = pointsUserKeys(members);
  const historyDocs = await getHistoryDocs(keys);
  const now = FieldValue.serverTimestamp();
  const writer = db.bulkWriter();
  writer.onWriteError((error) => error.failedAttempts < 3);

  for (const member of members) {
    const userData = member.data();
    const update = {totalPoints: 0, tier: "Bronze", lastUpdated: now};
    if (Array.isArray(userData.pointsHistory)) update.pointsHistory = [];
    writer.set(member.ref, update, {merge: true});
  }
  let pointsDocumentsReset = 0;
  const pointsRefs = keys.map((key) => db.collection("user_points").doc(key));
  for (let i = 0; i < pointsRefs.length; i += 300) {
    const snapshots = await db.getAll(...pointsRefs.slice(i, i + 300));
    for (const pointsDoc of snapshots) {
      if (pointsDoc.exists) {
        pointsDocumentsReset++;
        const pointsRef = pointsDoc.ref;
        writer.set(pointsRef, {
          totalPoints: 0,
          tier: "Bronze",
          pointsHistory: [],
          lastUpdated: now,
        }, {merge: true});
      }
    }
  }
  for (const history of historyDocs) writer.delete(history.ref);

  try {
    await writer.close();
  } catch (error) {
    console.error("clearBranchPoints had write failures", error);
    throw new HttpsError(
        "internal", "Cleanup was incomplete. Review the branch before retrying.");
  }

  const summary = {
    branchId: branchRef.id,
    branchName: branch.name || branchRef.id,
    usersReset: members.length,
    pointsDocumentsReset,
    historyDocumentsDeleted: historyDocs.length,
    completedAt: FieldValue.serverTimestamp(),
    createdBy: creatorId,
    usersDeleted: 0,
    billsDeleted: 0,
  };
  try {
    await db.collection("branch_points_cleanup_logs").add(summary);
  } catch (error) {
    console.error("Unable to write branch points cleanup audit log", error);
  }
  return {
    branchId: summary.branchId,
    branchName: summary.branchName,
    usersReset: summary.usersReset,
    pointsDocumentsReset: summary.pointsDocumentsReset,
    historyDocumentsDeleted: summary.historyDocumentsDeleted,
    usersDeleted: 0,
    billsDeleted: 0,
  };
});

// ─────────────────────────────────────────────────────────────────────────────
// Helpers
// ─────────────────────────────────────────────────────────────────────────────

/**
 * Return loyalty tier name for a given points total.
 * @param {number} points - Total accumulated points.
 * @return {string} Tier name.
 */
function calculateTier(points) {
  if (points >= 10000) return "Platinum";
  if (points >= 5000) return "Gold";
  if (points >= 2000) return "Silver";
  return "Bronze";
}

const DEFAULT_RUPEES_PER_POINT = {
  carpenter: 1000, interior_designer: 1000, architect: 5000, engineer: 5000,
};

/**
 * Rupees of approved purchases per point for a role: the role record's
 * `rupeesPerPoint`, else the built-in default for that role, else 1000.
 * @param {string|undefined} role - The member's role ID.
 * @return {Promise<number>} Rupees per point.
 */
async function rupeesPerPointForRole(role) {
  const id = String(role || "").trim().toLowerCase();
  const fallback = DEFAULT_RUPEES_PER_POINT[id] || 1000;
  if (!id) return fallback;
  try {
    const doc = await db.collection("roles").doc(id).get();
    const n = Number(doc.exists ? doc.data().rupeesPerPoint : NaN);
    return Number.isFinite(n) && n >= 1 && n <= 1000000 ? n : fallback;
  } catch (e) {
    return fallback;
  }
}

/**
 * Resolve the canonical user document for a carpenterId.
 * carpenterId may be a UID or a phone number (legacy).
 * Returns { ref, data } or null.
 * @param {string} carpenterId - UID or phone number of the carpenter.
 * @return {Promise<{ref: FirebaseFirestore.DocumentReference, data: object}|null>}
 */
async function resolveUserDoc(carpenterId) {
  // Try direct doc lookup first (UID-based)
  const direct = await db.collection("users").doc(carpenterId).get();
  if (direct.exists) return {ref: direct.ref, data: direct.data()};

  // Fall back to phone query
  const q = await db.collection("users")
      .where("phone", "==", carpenterId)
      .limit(1)
      .get();
  if (!q.empty) return {ref: q.docs[0].ref, data: q.docs[0].data()};

  return null;
}

/**
 * Saves a queued notification to `notification_logs`, the list the app shows
 * on the Notifications screen, whether or not the push was delivered.
 * @param {string} queueId - The notification_queue document ID.
 * @param {object} doc - The queued notification.
 * @param {string} pushStatus - "sent", "failed" or "no_token".
 * @return {Promise<void>}
 */
async function saveInAppRecord(queueId, doc, pushStatus) {
  try {
    await db.collection("notification_logs").add(
        inAppRecordFor(queueId, doc, pushStatus, FieldValue.serverTimestamp()));
  } catch (err) {
    console.error(`[notifQueue/${queueId}] in-app log failed:`, err.message);
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// 1. processNotificationQueue
// ─────────────────────────────────────────────────────────────────────────────

exports.processNotificationQueue = onDocumentCreated(
    "notification_queue/{queueId}",
    async (event) => {
      const queueId = event.params.queueId;
      const snap = event.data;
      const doc = snap.data();

      const {fcmToken, title, body, status, type} = doc;
      const rawData = doc.data || {};

      if (status !== "pending") {
        console.log(`[notifQueue/${queueId}] skip – status: ${status}`);
        return null;
      }

      if (!fcmToken || typeof fcmToken !== "string" || fcmToken.length === 0) {
        console.error(`[notifQueue/${queueId}] no fcmToken – marking failed`);
        await snap.ref.update({status: "failed", error: "Missing fcmToken"});
        await saveInAppRecord(queueId, doc, "no_token");
        return null;
      }

      try {
        const dataPayload = {type: type || ""};
        if (rawData && typeof rawData === "object") {
          for (const [k, v] of Object.entries(rawData)) {
            if (v === null || v === undefined) continue;
            if (typeof v === "object" && typeof v.toDate === "function") {
              dataPayload[k] = v.toDate().toISOString();
            } else {
              dataPayload[k] = String(v);
            }
          }
        }

        const isHighPriority = type === "billApproved" ||
          type === "pointsWithdrawn" || type === "tierUpgraded";
        const channelId = isHighPriority ?
          "balaji_points_important" : "balaji_points_default";

        // An announcement's photo shows in the push (Android big picture;
        // iOS needs mutable-content for a notification service extension).
        const image = pushImageFor(doc);
        await admin.messaging().send({
          token: fcmToken,
          notification: {
            title: title || "Balaji Points",
            body: body || "",
            ...(image ? {imageUrl: image} : {}),
          },
          data: dataPayload,
          android: {
            priority: doc.priority === "high" ? "high" : "normal",
            notification: {channelId, sound: "default"},
          },
          apns: {
            payload: {
              aps: {sound: "default", ...(image ? {"mutable-content": 1} : {})},
            },
            fcmOptions: image ? {imageUrl: image} : {},
          },
        });

        await snap.ref.update({
          status: "sent",
          sentAt: FieldValue.serverTimestamp(),
        });
        await saveInAppRecord(queueId, doc, "sent");
        console.log(`[notifQueue/${queueId}] FCM sent + logged`);
        return null;
      } catch (err) {
        console.error(`[notifQueue/${queueId}] FCM error:`, err.message);
        await snap.ref.update({
          status: "failed",
          error: err.message || String(err),
          failedAt: FieldValue.serverTimestamp(),
        });
        // The push failed (e.g. an old or missing token), but the member
        // still sees the notification in the app.
        await saveInAppRecord(queueId, doc, "failed");
        return null;
      }
    },
);

// ─────────────────────────────────────────────────────────────────────────────
// 1b. onBillCreated  –  validate bill on creation (siteName, amount, date)
//                     –  check for duplicates
// ─────────────────────────────────────────────────────────────────────────────

exports.onBillCreated = onDocumentCreated(
    "bills/{billId}",
    async (event) => {
      const billId = event.params.billId;
      const bill = event.data.data();

      console.log(`[bill/${billId}] created – validating...`);

      try {
        // 1. Validate required fields
        if (!bill.siteName || typeof bill.siteName !== "string" || bill.siteName.trim() === "") {
          console.error(`[bill/${billId}] validation failed: siteName is required`);
          await event.data.ref.update({
            validationError: "Site name is required",
            validatedAt: FieldValue.serverTimestamp(),
          });
          return null;
        }

        if (!bill.amount || typeof bill.amount !== "number" || bill.amount <= 0) {
          console.error(`[bill/${billId}] validation failed: invalid amount`);
          await event.data.ref.update({
            validationError: "Bill amount must be greater than 0",
            validatedAt: FieldValue.serverTimestamp(),
          });
          return null;
        }

        // 2. Validate bill date not in future
        if (bill.billDate) {
          const billDate = bill.billDate.toDate ? bill.billDate.toDate() : new Date(bill.billDate);

          // Compares calendar days in India time, so a bill dated today
          // is accepted whatever its time of day.
          if (isFutureBillDate(billDate, new Date())) {
            console.error(`[bill/${billId}] validation failed: bill date is in future`);
            await event.data.ref.update({
              validationError: "Bill date cannot be in the future",
              validatedAt: FieldValue.serverTimestamp(),
            });
            return null;
          }
        }

        // 3. Check for duplicate bill
        const {start, end} = indiaDayBounds(bill.billDate ?
          (bill.billDate.toDate ? bill.billDate.toDate() : new Date(bill.billDate)) :
          new Date());

        const carpenterId = bill.carpenterId || bill.carpenterPhone;
        const siteName = bill.siteName.trim();
        const amount = bill.amount;

        const duplicateQuery = await db.collection("bills")
            .where("carpenterId", "==", carpenterId)
            .where("siteName", "==", siteName)
            .where("amount", "==", amount)
            .where("billDate", ">=", Timestamp.fromDate(start))
            .where("billDate", "<", Timestamp.fromDate(end))
            .get();

        // The new bill matches its own search, so it is left out.
        const duplicates = duplicateQuery.docs.filter((d) =>
          d.id !== billId && d.data().status !== "withdrawn");

        if (duplicates.length > 0) {
          // Found a duplicate
          const duplicateBill = duplicates[0];
          console.warn(
              `[bill/${billId}] duplicate detected: matches bill ${duplicateBill.id} ` +
              `(site: ${siteName}, amount: ${amount})`,
          );

          // Mark bill as having a duplicate (but still allow it)
          await event.data.ref.update({
            isDuplicate: true,
            duplicateOf: duplicateBill.id,
            duplicateDetectedAt: FieldValue.serverTimestamp(),
          });
          return null;
        }

        // 4. All validations passed
        console.log(`[bill/${billId}] validation passed ✓`);
        await event.data.ref.update({
          validatedAt: FieldValue.serverTimestamp(),
        });

        return null;
      } catch (err) {
        console.error(`[bill/${billId}] validation error:`, err.message);
        await event.data.ref.update({
          validationError: err.message || "Validation failed",
          validatedAt: FieldValue.serverTimestamp(),
        }).catch(() => {});
        return null;
      }
    },
);

// ─────────────────────────────────────────────────────────────────────────────
// 2. onBillStatusChanged  –  bill approved → points + tier + history
//                          –  bill rejected → FCM to carpenter
// ─────────────────────────────────────────────────────────────────────────────

exports.onBillStatusChanged = onDocumentWritten(
    "bills/{billId}",
    async (event) => {
      const billId = event.params.billId;
      const before = event.data.before.data();
      const after = event.data.after.data();

      // Only react to status transitions
      if (!before || !after) return null;
      if (before.status === after.status) return null;

      const newStatus = after.status;

      // ── APPROVED ──────────────────────────────────────────────────────────
      if (newStatus === "approved" && before.status === "pending") {
        const billBranchId = after.branchId;
        const carpenterId = after.carpenterId;
        const amount = after.amount;

        if (!carpenterId || !amount) {
          console.error(`[bill/${billId}] approved – missing carpenterId or amount`);
          return null;
        }

        // Client-side BillService.approveBill() already credits points, writes
        // history, and queues notifications in one Firestore transaction.
        // Skip server-side credit to avoid duplicate history / wrong totals.
        if (after.approvedBy) {
          console.log(
              `[bill/${billId}] approved – client handled points/notifications, skipping`,
          );
          return null;
        }

        const user = await resolveUserDoc(carpenterId);
        if (!user) {
          console.error(`[bill/${billId}] user not found for carpenter ${carpenterId}`);
          return null;
        }

        // ── Branch isolation check ──────────────────────────────────────────
        const userBranchId = user.data.branchId;
        if (billBranchId && userBranchId && billBranchId !== userBranchId) {
          console.error(
              `[bill/${billId}] BRANCH MISMATCH – ` +
              `bill.branchId=${billBranchId} vs user.branchId=${userBranchId}. ` +
              `Aborting to prevent cross-store data corruption.`,
          );
          return null;
        }

        const uid = user.ref.id;
        const pointsRef = db.collection("user_points").doc(uid);
        const pointsSnap = await pointsRef.get();

        // Idempotency: bill may already be credited via another path.
        if (pointsSnap.exists) {
          const history = pointsSnap.data().pointsHistory || [];
          if (history.some((entry) => entry.billId === billId)) {
            console.log(`[bill/${billId}] already in pointsHistory – skipping`);
            return null;
          }
        }

        // Points at the member's role rate (rupees per point, set per role
        // by the super admin), with decimals (₹2500 at 1000 → 2.5 pts).
        // Rate locked at submission (bill.rupeesPerPoint), else role rate.
        const savedRate = Number(after.rupeesPerPoint);
        const rate = Number.isFinite(savedRate) && savedRate >= 1 && savedRate <= 1000000 ?
          savedRate :
          await rupeesPerPointForRole(user.data.role);
        const pointsEarned = Number(after.pointsEarned) > 0 ?
          Number(after.pointsEarned) :
          amount / rate;
        const currentPoints = pointsSnap.exists ?
          (pointsSnap.data().totalPoints || 0) :
          (user.data.totalPoints || 0);
        const newTotalPoints = currentPoints + pointsEarned;
        const oldTier = user.data.tier || "Bronze";
        const newTier = calculateTier(newTotalPoints);

        const batch = db.batch();

        // 1. Update users doc
        batch.set(user.ref, {
          totalPoints: newTotalPoints,
          tier: newTier,
          lastUpdated: FieldValue.serverTimestamp(),
        }, {merge: true});

        // 2. Update user_points doc
        const historyEntry = {
          points: pointsEarned,
          reason: "Bill approval",
          date: Timestamp.now(),
          billId,
          amount,
          branchId: billBranchId || userBranchId || null,
        };

        if (pointsSnap.exists) {
          batch.update(pointsRef, {
            totalPoints: newTotalPoints,
            tier: newTier,
            lastUpdated: FieldValue.serverTimestamp(),
            pointsHistory: FieldValue.arrayUnion(historyEntry),
          });
        } else {
          batch.set(pointsRef, {
            userId: uid,
            branchId: userBranchId || billBranchId || null,
            totalPoints: newTotalPoints,
            tier: newTier,
            lastUpdated: FieldValue.serverTimestamp(),
            pointsHistory: [historyEntry],
          });
        }

        // 3. Write points_history doc
        const histRef = db.collection("points_history").doc();
        batch.set(histRef, {
          userId: uid,
          carpenterId,
          branchId: billBranchId || userBranchId || null,
          points: pointsEarned,
          reason: "Bill approval",
          billId,
          amount,
          createdAt: FieldValue.serverTimestamp(),
        });

        await batch.commit();
        console.log(`[bill/${billId}] approved – +${pointsEarned} pts → ${uid} (${newTier})`);

        // 4. Tier upgrade notification
        if (newTier !== oldTier) {
          const fcmToken = user.data.fcmToken;
          if (fcmToken) {
            await db.collection("notification_queue").add({
              userId: uid,
              fcmToken,
              type: "tierUpgraded",
              title: "Tier Upgraded! 🎉",
              body: `Congratulations! You've reached ${newTier} tier.`,
              data: {oldTier, newTier, totalPoints: String(newTotalPoints)},
              status: "pending",
              priority: "high",
              branchId: userBranchId || billBranchId || null,
              createdAt: FieldValue.serverTimestamp(),
            });
          }
        }

        // 5. Bill approved notification
        const fcmToken = user.data.fcmToken;
        if (fcmToken) {
          await db.collection("notification_queue").add({
            userId: uid,
            fcmToken,
            type: "billApproved",
            title: "Bill Approved ✅",
            body: `Your bill of ₹${amount} has been approved. +${pointsEarned} points added!`,
            data: {billId, points: String(pointsEarned), totalPoints: String(newTotalPoints)},
            status: "pending",
            priority: "high",
            branchId: userBranchId || billBranchId || null,
            createdAt: FieldValue.serverTimestamp(),
          });
        }

        return null;
      }

      // ── REJECTED ──────────────────────────────────────────────────────────
      if (newStatus === "rejected" && before.status === "pending") {
        const billBranchId = after.branchId;
        const carpenterId = after.carpenterId;
        const amount = after.amount;

        if (!carpenterId) return null;

        // Like approvals: the app already notified the member when it
        // rejected the bill, so a second push would be a duplicate.
        if (after.rejectedBy) {
          console.log(
              `[bill/${billId}] rejected – client handled notification, skipping`,
          );
          return null;
        }

        const user = await resolveUserDoc(carpenterId);
        if (!user) return null;

        // Branch isolation check
        const userBranchId = user.data.branchId;
        if (billBranchId && userBranchId && billBranchId !== userBranchId) {
          console.error(
              `[bill/${billId}] BRANCH MISMATCH on reject – aborting notification`,
          );
          return null;
        }

        const fcmToken = user.data.fcmToken;
        if (fcmToken) {
          await db.collection("notification_queue").add({
            userId: user.ref.id,
            fcmToken,
            type: "billRejected",
            title: "Bill Rejected",
            body: `Your bill of ₹${amount} was rejected. Contact your branch admin for details.`,
            data: {billId, amount: String(amount)},
            status: "pending",
            priority: "normal",
            branchId: userBranchId || billBranchId || null,
            createdAt: FieldValue.serverTimestamp(),
          });
        }

        console.log(`[bill/${billId}] rejected – notification queued for ${carpenterId}`);
        return null;
      }

      return null;
    },
);

// ─────────────────────────────────────────────────────────────────────────────
// 3. onPointsChanged  –  tier recalculation safety-net
//    Runs whenever user_points is written.  If the tier stored doesn't match
//    the tier computed from totalPoints, it corrects it.
//    This catches any client-side write that updates points but forgets tier.
// ─────────────────────────────────────────────────────────────────────────────

exports.onPointsChanged = onDocumentWritten(
    "user_points/{userId}",
    async (event) => {
      const userId = event.params.userId;
      const after = event.data.after.data();
      if (!after) return null; // deleted

      const totalPoints = after.totalPoints || 0;
      const storedTier = after.tier;
      const correctTier = calculateTier(totalPoints);

      if (storedTier === correctTier) return null; // already consistent

      // Verify user exists and branchId matches
      const userSnap = await db.collection("users").doc(userId).get();
      if (!userSnap.exists) {
        console.warn(`[userPoints/${userId}] user doc not found – skipping tier fix`);
        return null;
      }

      const userBranchId = userSnap.data().branchId;
      const pointsBranchId = after.branchId;

      if (userBranchId && pointsBranchId && userBranchId !== pointsBranchId) {
        console.error(
            `[userPoints/${userId}] BRANCH MISMATCH – ` +
            `user.branchId=${userBranchId} vs user_points.branchId=${pointsBranchId}. ` +
            `Skipping tier correction.`,
        );
        return null;
      }

      await event.data.after.ref.update({tier: correctTier});
      await db.collection("users").doc(userId).set(
          {tier: correctTier, lastUpdated: FieldValue.serverTimestamp()},
          {merge: true},
      );

      console.log(`[userPoints/${userId}] tier corrected: ${storedTier} → ${correctTier}`);
      return null;
    },
);

// ─────────────────────────────────────────────────────────────────────────────
// 4. onUserDeleted  –  cascade-delete related data when a user doc is deleted
// ─────────────────────────────────────────────────────────────────────────────

exports.onUserDeleted = onDocumentDeleted(
    "users/{userId}",
    async (event) => {
      const userId = event.params.userId;
      const userData = event.data.data();
      const branchId = userData ? userData.branchId : null;
      const phone = userData ? userData.phone : null;

      if (userData && userData.role === "admin" && branchId) {
        const branchRef = db.collection("branches").doc(branchId);
        await db.runTransaction(async (transaction) => {
          const branch = await transaction.get(branchRef);
          if (branch.exists && branch.data().adminUid === userId) {
            transaction.update(branchRef, {
              adminUid: FieldValue.delete(),
              adminAssignedAt: FieldValue.delete(),
            });
          }
        });
      }

      // Removing a branch admin must not run member cleanup by phone number.
      // Their account is administrative and does not own carpenter points or bills.
      if (userData && userData.role === "admin") {
        console.log(`[admin/${userId}] deleted – skipped member data cleanup`);
        return null;
      }

      console.log(`[user/${userId}] deleted – cascading cleanup (branch: ${branchId})`);

      // 1. Delete user_points
      await db.collection("user_points").doc(userId).delete().catch(() => {});

      // 2. Delete points_history docs for this user
      const histSnap = await db.collection("points_history")
          .where("userId", "==", userId)
          .get();
      const histBatch = db.batch();
      histSnap.docs.forEach((d) => histBatch.delete(d.ref));
      if (!histSnap.empty) await histBatch.commit();

      // 3. Delete bills – verify branchId to avoid touching other stores
      const billsQuery = phone ?
        db.collection("bills").where("carpenterPhone", "==", phone) :
        db.collection("bills").where("carpenterId", "==", userId);

      const billsSnap = await billsQuery.get();
      const billsBatch = db.batch();
      let billCount = 0;
      billsSnap.docs.forEach((d) => {
        const billBranch = d.data().branchId;
        // Only delete bills that belong to the same branch as the user
        if (!branchId || !billBranch || branchId === billBranch) {
          billsBatch.delete(d.ref);
          billCount++;
        } else {
          console.warn(
              `[user/${userId}] skipping bill ${d.id} – ` +
              `bill.branchId=${billBranch} != user.branchId=${branchId}`,
          );
        }
      });
      if (billCount > 0) await billsBatch.commit();

      console.log(
          `[user/${userId}] cleanup done – ` +
          `${histSnap.size} history, ${billCount} bills deleted`,
      );
      return null;
    },
);

/**
 * PIN login for branch admins. A PIN login has no Firebase sign-in, so the
 * security rules cannot tell an admin from anyone else and admin-only data
 * (enquiries, catalog editing) is refused. The app calls this once during
 * an admin's PIN login with the PIN just typed; the PIN is checked here on
 * the server (never a hash from the phone, since user records are public)
 * and a Firebase sign-in token for the admin's own user document is
 * returned. Five wrong PINs lock the phone for 15 minutes.
 */
exports.adminPinSignIn = onCall({
  // Runs as the Firebase Admin SDK service account, which can sign custom
  // tokens (the default compute account cannot: signBlob was denied).
  serviceAccount: "firebase-adminsdk-fbsvc@balajipoints.iam.gserviceaccount.com",
}, async (request) => {
  const phone = pinSignIn.normalizePhone(request.data && request.data.phone);
  const pin = String((request.data && request.data.pin) || "");
  if (phone.length !== 10 || !/^\d{4,6}$/.test(pin)) {
    throw new HttpsError("invalid-argument", "Phone and PIN are required.");
  }

  const attemptsRef = db.doc(`pin_signin_attempts/${phone}`);
  const now = Date.now();
  const attempts = (await attemptsRef.get()).data();
  if (pinSignIn.isLocked(attempts, now)) {
    throw new HttpsError("resource-exhausted",
        "Too many wrong PINs. Try again in 15 minutes.");
  }

  const byField = await db.collection("users")
      .where("phone", "==", phone).get();
  let docs = byField.docs.map((d) => ({id: d.id, data: d.data()}));
  if (docs.length === 0) {
    const byId = await db.doc(`users/${phone}`).get();
    if (byId.exists) docs = [{id: byId.id, data: byId.data()}];
  }

  const match = pinSignIn.matchAdmin(docs, pin);
  if (!match) {
    await attemptsRef.set(pinSignIn.afterFailure(attempts, now));
    throw new HttpsError("permission-denied", "Not a branch admin PIN.");
  }

  await attemptsRef.delete();
  const token = await admin.auth().createCustomToken(match.id, {
    role: "admin",
    branchId: match.branchId,
    loginMethod: "pin",
  });
  return {token, uid: match.id};
});

// ─────────────────────────────────────────────────────────────────────────────
// 6. onMemberSignUp  –  a member who signs up themselves waits for approval
// ─────────────────────────────────────────────────────────────────────────────

exports.onMemberSignUp = onDocumentWritten("users/{userId}", async (event) => {
  const before = event.data.before.exists ? event.data.before.data() : undefined;
  const after = event.data.after.exists ? event.data.after.data() : undefined;
  if (!approval.isNewMemberSignUp(before, after)) return null;

  const userId = event.params.userId;
  const branchId = String(after.branchId).trim();
  await event.data.after.ref.set({
    profile_verified: false,
    approvalStatus: after.approvalStatus === "rejected" ? "rejected" : "pending",
    approvalRequestedAt: after.approvalRequestedAt ||
      FieldValue.serverTimestamp(),
    approvalNotifiedAt: FieldValue.serverTimestamp(),
  }, {merge: true});

  // Push every admin of this branch (the in-app record is saved by
  // processNotificationQueue even when a push cannot be delivered).
  const name = `${after.firstName || ""} ${after.lastName || ""}`.trim() ||
    after.displayName || after.phone || "New member";
  const roleName = after.roleName || after.role || "Member";
  const admins = await db.collection("users")
      .where("branchId", "==", branchId).where("role", "==", "admin").get();
  const batch = db.batch();
  let queued = 0;
  for (const adminDoc of admins.docs) {
    const token = adminDoc.data().fcmToken;
    batch.set(db.collection("notification_queue").doc(), {
      userId: adminDoc.id,
      fcmToken: typeof token === "string" ? token : "",
      branchId,
      type: "newUserRegistered",
      title: "New account request",
      body: `${name} · ${roleName}`,
      data: {
        userId,
        userPhone: after.phone || "",
        screen: "/account-requests",
      },
      priority: "high",
      status: "pending",
      createdAt: FieldValue.serverTimestamp(),
    });
    queued++;
  }
  if (queued > 0) await batch.commit();
  console.log(`[onMemberSignUp/${userId}] pending; ${queued} admin(s) notified`);
  return null;
});

// ─────────────────────────────────────────────────────────────────────────────
// 7. reviewMemberAccount  –  approve or reject a member sign-up
// ─────────────────────────────────────────────────────────────────────────────

exports.reviewMemberAccount = onCall(async (request) => {
  const caller = request.auth;
  if (!caller) {
    throw new HttpsError("unauthenticated", "Please sign in again.");
  }
  const data = request.data || {};
  const userId = String(data.userId || "").trim();
  const action = data.action;
  if (!userId || (action !== "approve" && action !== "reject")) {
    throw new HttpsError("invalid-argument", "Choose an account and action.");
  }

  // Only the admin of the member's own branch (never the super admin).
  const callerSnap = await db.collection("users").doc(caller.uid).get();
  const callerData = callerSnap.exists ? callerSnap.data() : null;
  const targetRef = db.collection("users").doc(userId);
  const targetSnap = await targetRef.get();
  const target = targetSnap.exists ? targetSnap.data() : null;

  const denied = approval.reviewDenied(callerData, target);
  if (denied) throw new HttpsError("permission-denied", denied);

  const name = callerData ?
    `${callerData.firstName || ""} ${callerData.lastName || ""}`.trim() : "";
  const fields = approval.reviewFields(action,
      {uid: caller.uid, name: name || "Branch admin"},
      data.reason, FieldValue.serverTimestamp());
  await targetRef.set(fields, {merge: true});

  // Tell the member when they are approved and have a push token.
  if (action === "approve" && typeof target.fcmToken === "string" &&
      target.fcmToken) {
    await db.collection("notification_queue").add({
      userId,
      fcmToken: target.fcmToken,
      branchId: target.branchId || null,
      type: "accountApproved",
      title: "Account approved",
      body: "Your Balaji Points account is approved. You can sign in now.",
      data: {screen: "/login"},
      priority: "high",
      status: "pending",
      createdAt: FieldValue.serverTimestamp(),
    });
  }
  console.log(`[reviewMemberAccount] ${caller.uid} ${action}d ${userId}`);
  return {ok: true, status: fields.approvalStatus};
});

// ─────────────────────────────────────────────────────────────────────────────
// 8. sendRoleBroadcast  –  admin sends one notification to chosen roles
// ─────────────────────────────────────────────────────────────────────────────

exports.sendRoleBroadcast = onCall(async (request) => {
  const caller = request.auth;
  if (!caller) {
    throw new HttpsError("unauthenticated", "Please sign in again.");
  }
  const {error, value} = broadcast.parseRequest(request.data);
  if (error) throw new HttpsError("invalid-argument", error);
  const {branchId, title, body, category, roles} = value;

  const callerSnap = await db.collection("users").doc(caller.uid).get();
  const callerData = callerSnap.exists ? callerSnap.data() : null;
  const denied = broadcast.sendDenied(callerData, caller.token, branchId);
  if (denied) throw new HttpsError("permission-denied", denied);

  const users = await db.collection("users")
      .where("branchId", "==", branchId).get();
  const {userIds, tokens} = broadcast.pickRecipients(
      users.docs.map((d) => ({id: d.id, data: d.data()})), roles);

  // One inbox record for the whole audience; the app shows it to members
  // of this branch whose role is in targetRoles.
  const logRef = db.collection("notification_logs").doc();
  const name = callerData ?
    `${callerData.firstName || ""} ${callerData.lastName || ""}`.trim() : "";
  await logRef.set({
    userId: null,
    isBroadcast: true,
    type: "announcement",
    category,
    title,
    body,
    branchId,
    targetRoles: roles,
    data: {category, screen: "/notifications"},
    recipients: userIds.length,
    sentBy: caller.uid,
    sentByName: name || "Admin",
    sentAt: FieldValue.serverTimestamp(),
    pushStatus: "sending",
  });

  let sent = 0;
  let failed = 0;
  const deadTokens = new Set();
  for (const group of broadcast.chunk(tokens, 500)) {
    try {
      const res = await admin.messaging().sendEachForMulticast({
        tokens: group,
        notification: {title, body},
        data: {type: "announcement", category, screen: "/notifications",
          logId: logRef.id},
        android: {
          priority: "high",
          notification: {channelId: "balaji_points_default", sound: "default"},
        },
        apns: {payload: {aps: {sound: "default"}}},
      });
      sent += res.successCount;
      failed += res.failureCount;
      res.responses.forEach((r, i) => {
        const code = r.error && r.error.code;
        if (code === "messaging/registration-token-not-registered" ||
            code === "messaging/invalid-registration-token") {
          deadTokens.add(group[i]);
        }
      });
    } catch (err) {
      console.error("[sendRoleBroadcast] multicast failed:", err.message);
      failed += group.length;
    }
  }

  // Forget tokens FCM says are gone, so later sends skip them.
  if (deadTokens.size > 0) {
    const batch = db.batch();
    for (const doc of users.docs) {
      if (deadTokens.has(doc.data().fcmToken)) {
        batch.update(doc.ref, {fcmToken: FieldValue.delete()});
      }
    }
    await batch.commit();
  }

  await logRef.update({pushStatus: "sent", pushSent: sent, pushFailed: failed});
  console.log(`[sendRoleBroadcast] ${caller.uid} → ${branchId} ` +
    `[${roles.join(",")}] ${userIds.length} members, ${sent} pushed`);
  return {recipients: userIds.length, pushed: sent, failed};
});

// ─────────────────────────────────────────────────────────────────────────────
// 8. onDailyWinnerCreated – a daily draw was saved: the winner gets "You won
//    today's spin!"; every member of the branch (all 4 roles) and the
//    branch admins get "Today's winner: ...".
// ─────────────────────────────────────────────────────────────────────────────
exports.onDailyWinnerCreated = onDocumentCreated(
    "daily_winners/{docId}",
    async (event) => {
      const rec = event.data && event.data.data();
      if (!rec) return null;
      const res = await spinJobs.notifySpinResult(
          db, admin.messaging(), event.params.docId, rec);
      console.log(`[onDailyWinnerCreated] ${event.params.docId}`,
          JSON.stringify(res));
      return null;
    },
);

// ─────────────────────────────────────────────────────────────────────────────
// 9. spinReminder – 9 PM IST: remind branch admins about today's pending bills.
// ─────────────────────────────────────────────────────────────────────────────
exports.spinReminder = onSchedule(
    {schedule: "0 21 * * *", timeZone: "Asia/Kolkata"},
    async () => {
      const res = await spinJobs.sendPendingBillReminders(
          db, admin.messaging());
      console.log("[billApprovalReminder]", JSON.stringify(res));
    },
);

/**
 * Every five minutes: reminds each branch's admins 30 minutes before that
 * branch's draw time, then runs the automatic draws due now (each branch
 * picks its own India-time slot; a draw is idempotent). Admins are told
 * when an automatic draw could not run.
 */
exports.dailySpinScheduler = onSchedule(
    {schedule: "*/5 * * * *", timeZone: "Asia/Kolkata"},
    async () => {
      const messaging = admin.messaging();
      const reminders = await spinJobs.sendSpinReminders(db, messaging);
      const draws = await spinJobs.runScheduledDraws(db, {messaging});
      if (reminders.length || draws.length) {
        console.log("[dailySpinScheduler]",
            JSON.stringify({reminders, draws}));
      }
    },
);

exports.getFestivalDraft = onCall(async (request) => {
  await requireSuperAdmin(request);
  const year = Number(request.data && request.data.year);
  if (!festivalLogic.isValidYear(year)) {
    throw new HttpsError("invalid-argument", "Choose a valid calendar year.");
  }
  const storedDraft = await festivalAdmin.getDraft(db, year);
  const draft = {
    year,
    status: storedDraft.status || "draft",
    revision: storedDraft.revision || 0,
    dates: storedDraft.dates || {},
  };
  const catalog = festivalLogic.FESTIVALS.map((festival) => ({
    ...festival,
    automaticDate: festival.dateRule.type === "annual" ? null :
      festivalLogic.resolveDateRule(year, festival.dateRule),
  }));
  return {catalog, draft};
});

exports.saveFestivalDraft = onCall(async (request) => {
  const actorId = await requireSuperAdmin(request);
  const year = Number(request.data && request.data.year);
  if (!festivalLogic.isValidYear(year)) {
    throw new HttpsError("invalid-argument", "Choose a valid calendar year.");
  }
  try {
    return await festivalAdmin.saveDraft(
        db, year, request.data && request.data.dates, actorId);
  } catch (error) {
    if (error instanceof festivalLogic.FestivalValidationError) {
      throw new HttpsError("invalid-argument", error.message);
    }
    throw error;
  }
});

exports.publishFestivalCalendar = onCall(async (request) => {
  const actorId = await requireSuperAdmin(request);
  const year = Number(request.data && request.data.year);
  if (!festivalLogic.isValidYear(year)) {
    throw new HttpsError("invalid-argument", "Choose a valid calendar year.");
  }
  try {
    return await festivalAdmin.publishCalendar(db, year, actorId);
  } catch (error) {
    if (error instanceof festivalLogic.FestivalValidationError) {
      throw new HttpsError("failed-precondition", error.message);
    }
    throw error;
  }
});

exports.festivalNotificationScheduler = onSchedule(
    {schedule: "*/15 8-12 * * *", timeZone: "Asia/Kolkata"},
    async () => {
      const result = await festivalJobs.dispatchFestivalNotifications(
          db, admin.messaging());
      console.log("[festivalNotificationScheduler]", JSON.stringify(result));
    },
);

// A branch admin's announcement shows for 24 hours. The app checks the time
// itself; this switches older ones off for app versions that do not.
exports.expireAnnouncements = onSchedule(
    {schedule: "every 60 minutes", timeZone: "Asia/Kolkata"},
    async () => {
      const result = await announcements.expireAnnouncements(db);
      if (result.expired.length > 0) {
        console.log("[expireAnnouncements]", JSON.stringify(result));
      }
    },
);

exports.onFestivalTopicTokenChanged = onDocumentWritten(
    "users/{userId}",
    async (event) => {
      const before = event.data.before.exists ?
        event.data.before.data().fcmToken : "";
      const eventAfter = event.data.after.exists ?
        event.data.after.data().fcmToken : "";
      if (before === eventAfter) return;
      const currentUser = await db.collection("users")
          .doc(event.params.userId).get();
      const after = currentUser.exists ? currentUser.data().fcmToken : "";
      const result = await festivalJobs.syncAllUsersTopic(
          admin.messaging(), before, after);
      if (result.changed) {
        console.log(`[festivalTopic] ${event.params.userId}`,
            JSON.stringify(result));
      }
    },
);

exports.syncFestivalTopicMembers = onCall(
    {timeoutSeconds: 540, memory: "512MiB"},
    async (request) => {
      await requireSuperAdmin(request);
      const tokens = [];
      let query = db.collection("users")
          .orderBy(FieldPath.documentId())
          .limit(500);
      while (query) {
        const snapshot = await query.get();
        if (snapshot.empty) break;
        for (const user of snapshot.docs) {
          const token = user.data().fcmToken;
          if (typeof token === "string" && token.trim()) tokens.push(token);
        }
        if (snapshot.size < 500) break;
        query = db.collection("users")
            .orderBy(FieldPath.documentId())
            .startAfter(snapshot.docs[snapshot.docs.length - 1])
            .limit(500);
      }
      return await festivalJobs.subscribeTokens(admin.messaging(), tokens);
    },
);

/**
 * The branch's own admin, or the super admin, may run a branch's draw.
 * @param {object} request - Callable request.
 * @param {string} branchId - Branch document ID.
 * @return {Promise<object>} Saved settings.
 */
async function requireSpinAdmin(request, branchId) {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Sign in to manage daily spins.");
  }
  const profile = await db.collection("users").doc(request.auth.uid).get();
  const user = profile.data() || {};
  const isSuperAdmin = user.role === "super_admin" &&
      String(user.email || "").toLowerCase() === SUPER_ADMIN_EMAIL;
  const isBranchAdmin = user.role === "admin" &&
      String(user.branchId || "").trim() === branchId;
  if (!profile.exists || (!isSuperAdmin && !isBranchAdmin)) {
    throw new HttpsError("permission-denied", "Branch admin access required.");
  }
  const branch = await db.collection("branches").doc(branchId).get();
  if (!branch.exists) {
    throw new HttpsError("not-found", "The selected branch was not found.");
  }
  return {uid: request.auth.uid, isSuperAdmin};
}

/**
 * Saves one branch's spin rules: draw time, and each group's on/off,
 * automatic/manual and minimum. Each branch admin sets their own branch's
 * rules as they need.
 */
exports.updateDailySpinSettings = onCall(async (request) => {
  const branchId = String(request.data && request.data.branchId || "").trim();
  if (!branchId) {
    throw new HttpsError("invalid-argument", "Choose a branch.");
  }
  await requireSpinAdmin(request, branchId);
  const input = request.data.settings || {};
  const validateGroup = (group) => {
    if (!group || typeof group.enabled !== "boolean" ||
        !["automatic", "manual"].includes(group.mode) ||
        !Number.isInteger(group.minEligible) ||
        group.minEligible < 1 || group.minEligible > 1000) {
      throw new HttpsError("invalid-argument",
          "Check each category's enabled state, mode, and minimum.");
    }
    return {
      enabled: group.enabled,
      mode: group.mode,
      minEligible: group.minEligible,
    };
  };
  const spinTime = String(input.spinTime || "");
  if (!/^([01]\d|2[0-3]):([0-5]\d)$/.test(spinTime) ||
      Number(spinTime.split(":")[1]) % 5 !== 0) {
    throw new HttpsError("invalid-argument",
        "Choose a spin time in five-minute intervals.");
  }
  const settings = {
    spinTime,
    trade: validateGroup(input.trade),
    professional: validateGroup(input.professional),
    rewardMode: "none",
    updatedAt: FieldValue.serverTimestamp(),
    updatedBy: request.auth.uid,
  };
  await db.collection("spin_settings").doc(branchId).set(settings);
  return {branchId, ...spinLogic.settingsForBranch(settings)};
});

exports.conductDailySpin = onCall(async (request) => {
  const data = request.data || {};
  const branchId = String(data.branchId || "").trim();
  const group = String(data.group || "").trim();
  if (!branchId || !["trade", "professional"].includes(group)) {
    throw new HttpsError("invalid-argument", "Choose a valid branch and group.");
  }
  const actor = await requireSpinAdmin(request, branchId);
  const settings = await spinJobs.loadBranchSettings(db, branchId);
  const category = settings[group];
  if (!category.enabled) {
    throw new HttpsError("failed-precondition",
        "This spin category is currently disabled.");
  }
  const now = new Date();
  // An automatic group can still be drawn by hand before its draw time.
  if (category.mode !== "manual" &&
      !spinLogic.isBeforeTime(now, settings.spinTime)) {
    throw new HttpsError("failed-precondition",
        "Today's automatic draw time has passed.");
  }
  const date = spinLogic.timestampDayKey(now);
  if (data.date && data.date !== date) {
    throw new HttpsError("failed-precondition",
        "The app date does not match today's India date. Refresh and retry.");
  }
  if (spinLogic.isSundayInIndia(now)) {
    const sundaySkipId =
        `${branchId}_${group}_${date}_skip_sunday_manual_${actor.uid}`;
    await db.collection("spin_history").doc(sundaySkipId).set({
      branchId, group, date, status: "skipped", reason: "sunday",
      eligibleCount: 0, minEligible: category.minEligible,
      source: "manual", actorId: actor.uid,
      createdAt: FieldValue.serverTimestamp(),
    }, {merge: true});
    return {status: "skipped", reason: "sunday"};
  }
  return spinJobs.conductSpin(db, {
    branchId,
    group,
    date,
    minEligible: category.minEligible,
    source: "manual",
    actorId: actor.uid,
  });
});

// ─────────────────────────────────────────────────────────────────────────────
// 9. deleteMemberAccount  –  admin permanently deletes a member account
// ─────────────────────────────────────────────────────────────────────────────

/**
 * Deletes every document in [refs] in batches.
 * @param {Array<object>} refs - Document references.
 * @return {Promise<number>} How many were deleted.
 */
async function deleteRefs(refs) {
  const unique = [...new Map(refs.map((r) => [r.path, r])).values()];
  for (let i = 0; i < unique.length; i += 450) {
    const batch = db.batch();
    for (const ref of unique.slice(i, i + 450)) batch.delete(ref);
    await batch.commit();
  }
  return unique.length;
}

/**
 * Documents in [collection] whose [field] is one of [values].
 * @param {string} collection - Collection name.
 * @param {string} field - Field to match.
 * @param {Array<string>} values - Values (any count).
 * @return {Promise<Array<object>>} Matching document snapshots.
 */
async function docsWhereIn(collection, field, values) {
  const docs = [];
  for (let i = 0; i < values.length; i += 30) {
    const snap = await db.collection(collection)
        .where(field, "in", values.slice(i, i + 30)).get();
    docs.push(...snap.docs);
  }
  return docs;
}

/**
 * Deletes a member account and everything stored for it: points, history,
 * redemptions, this branch's bills, the waiting sign-up, Firebase sign-ins
 * and last the profile itself. Used by an admin (deleteMemberAccount) and by
 * the member themselves (deleteMyAccount).
 * @param {string} userId - users/{userId}.
 * @param {object} target - The member's data.
 * @param {?string} keepUid - A sign-in uid never to delete (the admin's).
 * @return {Promise<object>} How many of each were deleted.
 */
async function deleteMemberData(userId, target, keepUid) {
  const targetRef = db.collection("users").doc(userId);
  const branchId = String(target.branchId || "").trim();
  const phone = memberDelete.normalizePhone(target.phone);
  const keys = memberDelete.memberKeys(userId, target);
  // Points, history, redemptions: keyed by doc id, phone or uid.
  const pointsRefs = keys.map((k) => db.collection("user_points").doc(k));
  const pointsSnaps = await db.getAll(...pointsRefs);
  const history = [
    ...await docsWhereIn("points_history", "userId", keys),
    ...await docsWhereIn("points_history", "carpenterId", keys),
  ];
  const redemptions =
    await docsWhereIn("offer_redemptions", "carpenterId", keys);

  // Bills of this branch only (the phone may also exist in another one).
  const billDocs = [...await docsWhereIn("bills", "carpenterId", keys)];
  if (phone) {
    const byPhone = await db.collection("bills")
        .where("carpenterPhone", "==", phone).get();
    billDocs.push(...byPhone.docs);
  }
  const bills = billDocs.filter(
      (d) => memberDelete.billBelongsToBranch(d.data(), branchId));

  const counts = {
    points: await deleteRefs(
        pointsSnaps.filter((s) => s.exists).map((s) => s.ref)),
    history: await deleteRefs(history.map((d) => d.ref)),
    redemptions: await deleteRefs(redemptions.map((d) => d.ref)),
    bills: await deleteRefs(bills.map((d) => d.ref)),
  };
  if (phone) {
    await db.collection("pending_users").doc(phone).delete().catch(() => {});
  }

  // Firebase sign-in accounts (email / Google members). PIN-only members
  // have none. Only uids that belong to this member are touched.
  let signIns = 0;
  for (const uid of new Set([userId, String(target.uid || "").trim()])) {
    if (!uid || uid === keepUid) continue;
    try {
      await admin.auth().deleteUser(uid);
      signIns++;
    } catch (error) {
      if (error.code !== "auth/user-not-found" &&
          error.code !== "auth/invalid-uid") {
        throw error;
      }
    }
  }
  counts.signIns = signIns;

  // Last: the profile itself (onUserDeleted then finds nothing left).
  await targetRef.delete();

  return counts;
}

exports.deleteMemberAccount = onCall({timeoutSeconds: 120}, async (request) => {
  const caller = request.auth;
  if (!caller) {
    throw new HttpsError("unauthenticated", "Please sign in again.");
  }
  const userId = String((request.data || {}).userId || "").trim();
  if (!userId || userId.includes("/")) {
    throw new HttpsError("invalid-argument", "Choose an account to delete.");
  }

  let isSuper = false;
  try {
    await requireSuperAdmin(request);
    isSuper = true;
  } catch (_) {
    isSuper = false;
  }
  const callerSnap = await db.collection("users").doc(caller.uid).get();
  const callerData = callerSnap.exists ? callerSnap.data() : null;
  const targetRef = db.collection("users").doc(userId);
  const targetSnap = await targetRef.get();
  const target = targetSnap.exists ? targetSnap.data() : null;

  const denied = memberDelete.deleteDenied(callerData, target, isSuper);
  if (denied) {
    const code = target ? "permission-denied" : "not-found";
    throw new HttpsError(code, denied);
  }

  const branchId = String(target.branchId || "").trim();
  try {
    const counts = await deleteMemberData(userId, target, caller.uid);
    console.log(`[deleteMemberAccount] ${caller.uid} deleted ${userId} ` +
        `(branch ${branchId}) ${JSON.stringify(counts)}`);
    return {ok: true, ...counts};
  } catch (error) {
    if (error instanceof HttpsError) throw error;
    console.error("deleteMemberAccount failed", error);
    throw new HttpsError("internal", "Unable to delete the account.");
  }
});

/**
 * A member deletes their own account (App Store rule 5.1.1(v): an app that
 * lets people sign up must let them delete their account in the app).
 * PIN members have no Firebase sign-in, so they send their phone and PIN,
 * checked here like adminPinSignIn (five wrong PINs lock the phone for 15
 * minutes). Email and Google members are known by their sign-in. Staff
 * accounts are refused.
 */
exports.deleteMyAccount = onCall({timeoutSeconds: 120}, async (request) => {
  const data = request.data || {};
  const phone = pinSignIn.normalizePhone(data.phone);
  const pin = String(data.pin || "");
  let userId = null;
  let target = null;

  if (phone || pin) {
    if (phone.length !== 10 || !/^\d{4,6}$/.test(pin)) {
      throw new HttpsError("invalid-argument", "Phone and PIN are required.");
    }
    const attemptsRef = db.doc(`pin_signin_attempts/${phone}`);
    const now = Date.now();
    const attempts = (await attemptsRef.get()).data();
    if (pinSignIn.isLocked(attempts, now)) {
      throw new HttpsError("resource-exhausted",
          "Too many wrong PINs. Try again in 15 minutes.");
    }
    const byField = await db.collection("users")
        .where("phone", "==", phone).get();
    let docs = byField.docs.map((d) => ({id: d.id, data: d.data()}));
    if (docs.length === 0) {
      const byId = await db.doc(`users/${phone}`).get();
      if (byId.exists) docs = [{id: byId.id, data: byId.data()}];
    }
    const match = pinSignIn.matchMember(docs, pin);
    if (!match) {
      await attemptsRef.set(pinSignIn.afterFailure(attempts, now));
      throw new HttpsError("permission-denied", "Wrong PIN.");
    }
    await attemptsRef.delete();
    userId = match.id;
    target = match.data;
  } else if (request.auth) {
    const uid = request.auth.uid;
    const own = await db.collection("users").doc(uid).get();
    if (own.exists) {
      userId = own.id;
      target = own.data();
    } else {
      const byUid = await db.collection("users")
          .where("uid", "==", uid).limit(1).get();
      if (!byUid.empty) {
        userId = byUid.docs[0].id;
        target = byUid.docs[0].data();
      }
    }
  } else {
    throw new HttpsError("unauthenticated", "Please sign in again.");
  }

  const denied = memberDelete.selfDeleteDenied(target);
  if (denied) {
    throw new HttpsError(target ? "permission-denied" : "not-found", denied);
  }
  try {
    const counts = await deleteMemberData(userId, target, null);
    console.log(`[deleteMyAccount] ${userId} deleted their account ` +
        `(branch ${target.branchId || ""}) ${JSON.stringify(counts)}`);
    return {ok: true};
  } catch (error) {
    if (error instanceof HttpsError) throw error;
    console.error("deleteMyAccount failed", error);
    throw new HttpsError("internal", "Unable to delete the account.");
  }
});

// ─────────────────────────────────────────────────────────────────────────────
// 10. changeMemberBranchRole  –  branch admin changes a member's branch/role
// ─────────────────────────────────────────────────────────────────────────────
// For members who picked the wrong branch or role at sign-up. Only the
// member's own branch admin may call it (not the super admin).
// - New role (same branch): every bill is recalculated at the new role's
//   rate, and the total changes by the difference.
// - New branch: the member starts at 0 points. Approved/rejected bills and
//   history stay with the old branch as its records; pending bills move
//   (at the new role's rate if the role changed too).
// The users doc is written last, so a failed call can simply be repeated.

exports.changeMemberBranchRole = onCall({timeoutSeconds: 120}, async (request) => {
  const caller = request.auth;
  if (!caller) {
    throw new HttpsError("unauthenticated", "Please sign in again.");
  }
  const data = request.data || {};
  const userId = String(data.userId || "").trim();
  if (!userId || userId.includes("/")) {
    throw new HttpsError("invalid-argument", "Choose an account to change.");
  }

  const callerSnap = await db.collection("users").doc(caller.uid).get();
  const callerData = callerSnap.exists ? callerSnap.data() : null;
  const targetRef = db.collection("users").doc(userId);
  const targetSnap = await targetRef.get();
  const target = targetSnap.exists ? targetSnap.data() : null;

  const denied = memberMove.changeDenied(callerData, target);
  if (denied) {
    throw new HttpsError(target ? "permission-denied" : "not-found", denied);
  }
  const plan = memberMove.planChange(target, data.branchId, data.role);
  if (plan.error) throw new HttpsError("invalid-argument", plan.error);

  const oldBranch = String(target.branchId || "").trim();
  const newBranch = String(data.branchId).trim();
  const newRole = String(data.role).trim().toLowerCase();
  const userFields = {};

  if (plan.branchChanged) {
    const branchSnap = await db.collection("branches").doc(newBranch).get();
    const branch = branchSnap.exists ? branchSnap.data() : null;
    if (!branch || branch.isActive !== true) {
      throw new HttpsError("invalid-argument", "That branch is not active.");
    }
    const name = branch.name || newBranch;
    Object.assign(userFields, {
      branchId: newBranch,
      branchCode: String(branch.branchCode || "").trim() || newBranch,
      branchName: name,
      branchShortName: branch.shortName || name,
    });
  }

  let rate = null;
  if (plan.roleChanged) {
    const roleSnap = await db.collection("roles").doc(newRole).get();
    const roleDoc = roleSnap.exists ? roleSnap.data() : null;
    if (roleDoc && roleDoc.isActive === false && newRole !== "carpenter") {
      throw new HttpsError("invalid-argument", "That role is not active.");
    }
    const defaults = {
      carpenter: ["Carpenter", ""], interior_designer: ["Interior designer", ""],
      architect: ["Architect", "Ar."], engineer: ["Engineer", "Er."],
    }[newRole];
    Object.assign(userFields, {
      role: newRole,
      roleId: newRole,
      roleName: (roleDoc && roleDoc.name) || defaults[0],
      roleAbbreviation: roleDoc && typeof roleDoc.abbreviation === "string" ?
        roleDoc.abbreviation : defaults[1],
    });
    rate = await rupeesPerPointForRole(newRole);
  }

  const phone = memberDelete.normalizePhone(target.phone);
  const keys = memberDelete.memberKeys(userId, target);

  try {
    // Bills of this member in the current branch (or, when a branch move
    // is repeated after a failure, pending bills already moved).
    const billDocs = [...await docsWhereIn("bills", "carpenterId", keys)];
    if (phone) {
      const byPhone = await db.collection("bills")
          .where("carpenterPhone", "==", phone).get();
      billDocs.push(...byPhone.docs);
    }
    const bills = [...new Map(billDocs.map((d) => [d.id, d])).values()]
        .filter((d) => memberDelete.billBelongsToBranch(d.data(), oldBranch) ||
          (plan.branchChanged &&
            String(d.data().branchId || "").trim() === newBranch));

    const writes = []; // [ref, fields]
    const newPointsByBill = new Map();
    let billsRecalculated = 0;
    let oldBillPoints = 0;
    let newBillPoints = 0;
    for (const doc of bills) {
      const bill = doc.data();
      const status = String(bill.status || "pending").toLowerCase();
      // A branch move starts the member at 0: approved and rejected bills
      // stay with the old branch as its records; only pending bills move
      // so the new branch admin can approve them.
      if (plan.branchChanged && status !== "pending") continue;
      const fields = {};
      if (rate) {
        const r = memberMove.billForRate(bill, rate);
        if (r.fields) {
          Object.assign(fields, r.fields);
          billsRecalculated++;
        }
        if (status === "approved") {
          newPointsByBill.set(doc.id, r.points);
          oldBillPoints += Number(bill.pointsEarned) || 0;
          newBillPoints += r.points;
        }
      }
      if (plan.branchChanged) fields.branchId = newBranch;
      if (Object.keys(fields).length) writes.push([doc.ref, fields]);
    }

    // user_points (keyed by doc id, phone or uid).
    const pointsSnaps = (await db.getAll(
        ...keys.map((k) => db.collection("user_points").doc(k))))
        .filter((s) => s.exists);
    let primaryTotal = null;
    let previousPoints = 0;
    for (const snap of pointsSnaps) {
      const d = snap.data();
      let fields;
      if (plan.branchChanged) {
        // New branch: 0 points. The old total is kept for the record
        // (not again on a repeat, when it is already 0 here).
        const alreadyMoved = String(d.branchId || "").trim() === newBranch;
        if (!alreadyMoved && primaryTotal === null) {
          previousPoints = Number(d.totalPoints) || 0;
        }
        fields = {
          pointsHistory: [],
          totalPoints: 0,
          tier: memberMove.tierFor(0),
          branchId: newBranch,
          lastUpdated: FieldValue.serverTimestamp(),
        };
        if (!alreadyMoved) {
          fields.previousBranchPoints = {
            branchId: oldBranch,
            totalPoints: Number(d.totalPoints) || 0,
            movedAt: FieldValue.serverTimestamp(),
          };
        }
        if (primaryTotal === null) primaryTotal = 0;
      } else {
        // Same branch, new role: re-point every approved bill entry.
        const {history, delta} = memberMove.rewriteHistory(
            d.pointsHistory, newPointsByBill, null);
        const total = memberMove.newTotal(d.totalPoints, delta);
        fields = {
          pointsHistory: history,
          totalPoints: total,
          tier: memberMove.tierFor(total),
          lastUpdated: FieldValue.serverTimestamp(),
        };
        if (primaryTotal === null) primaryTotal = total;
      }
      writes.push([snap.ref, fields]);
    }

    // points_history documents get the recalculated points (role change in
    // the same branch). On a branch move they stay as the old branch's log.
    if (!plan.branchChanged && newPointsByBill.size) {
      const historyDocs = [
        ...await docsWhereIn("points_history", "userId", keys),
        ...await docsWhereIn("points_history", "carpenterId", keys),
      ];
      for (const doc of new Map(historyDocs.map((d) => [d.id, d])).values()) {
        const h = doc.data();
        if (h.billId && newPointsByBill.has(h.billId)) {
          writes.push([doc.ref, {points: newPointsByBill.get(h.billId)}]);
        }
      }
    }

    for (let i = 0; i < writes.length; i += 450) {
      const batch = db.batch();
      for (const [ref, fields] of writes.slice(i, i + 450)) {
        batch.update(ref, fields);
      }
      await batch.commit();
    }

    // Last: the profile itself.
    if (plan.branchChanged) {
      if (primaryTotal === null) {
        previousPoints = Number(target.totalPoints) || 0;
      }
      userFields.totalPoints = 0;
      userFields.tier = memberMove.tierFor(0);
    } else if (rate) {
      const total = primaryTotal !== null ? primaryTotal :
        memberMove.newTotal(target.totalPoints, newBillPoints - oldBillPoints);
      userFields.totalPoints = total;
      userFields.tier = memberMove.tierFor(total);
    }
    const name = callerData ?
      `${callerData.firstName || ""} ${callerData.lastName || ""}`.trim() : "";
    userFields.lastBranchRoleChange = {
      by: caller.uid,
      byName: name || "Branch admin",
      at: FieldValue.serverTimestamp(),
      fromBranchId: oldBranch,
      toBranchId: plan.branchChanged ? newBranch : oldBranch,
      fromRole: String(target.role || "carpenter").trim().toLowerCase(),
      toRole: plan.roleChanged ? newRole :
        String(target.role || "carpenter").trim().toLowerCase(),
      ...(plan.branchChanged ? {previousPoints} : {}),
    };
    userFields.lastUpdated = FieldValue.serverTimestamp();
    await targetRef.update(userFields);

    const result = {
      ok: true,
      branchChanged: plan.branchChanged,
      roleChanged: plan.roleChanged,
      bills: bills.length,
      billsRecalculated,
      totalPoints: userFields.totalPoints !== undefined ?
        userFields.totalPoints : null,
      rupeesPerPoint: rate,
    };
    console.log(`[changeMemberBranchRole] ${caller.uid} changed ${userId} ` +
        JSON.stringify({from: [oldBranch, target.role],
          to: [newBranch, newRole], ...result}));
    return result;
  } catch (error) {
    if (error instanceof HttpsError) throw error;
    console.error("changeMemberBranchRole failed", error);
    throw new HttpsError("internal", "Unable to change the account.");
  }
});
