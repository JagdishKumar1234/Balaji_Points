const {FieldValue} = require("firebase-admin/firestore");
const logic = require("./festival_logic");

/**
 * Returns the stored draft or an empty draft for the requested year.
 * @param {FirebaseFirestore.Firestore} db - Firestore database.
 * @param {number} year - Calendar year.
 * @return {Promise<object>} Draft data.
 */
async function getDraft(db, year) {
  const ref = db.collection("festival_drafts").doc(String(year));
  const snapshot = await ref.get();
  if (!snapshot.exists) return logic.emptyDraft(year);
  return snapshot.data();
}

/**
 * Saves validated annual date choices as an editable draft.
 * @param {FirebaseFirestore.Firestore} db - Firestore database.
 * @param {number} year - Calendar year.
 * @param {object} dates - Annual date choices.
 * @param {string} actorId - Super Admin UID.
 * @return {Promise<object>} Saved draft data.
 */
async function saveDraft(db, year, dates, actorId) {
  const normalized = logic.normalizeDraft(year, dates);
  const ref = db.collection("festival_drafts").doc(String(year));
  const snapshot = await ref.get();
  const revision = (snapshot.exists ? snapshot.data().revision || 0 : 0) + 1;
  const draft = {
    year,
    status: "draft",
    revision,
    dates: normalized,
    updatedBy: actorId,
    updatedAt: FieldValue.serverTimestamp(),
  };
  await ref.set(draft);
  return {
    year,
    status: draft.status,
    revision,
    dates: normalized,
  };
}

/**
 * Publishes a complete calendar and marks its draft as published atomically.
 * @param {FirebaseFirestore.Firestore} db - Firestore database.
 * @param {number} year - Calendar year.
 * @param {string} actorId - Super Admin UID.
 * @return {Promise<object>} Published calendar.
 */
async function publishCalendar(db, year, actorId) {
  const draftRef = db.collection("festival_drafts").doc(String(year));
  const publishedRef = db.collection("festival_published").doc(String(year));
  return db.runTransaction(async (transaction) => {
    const snapshot = await transaction.get(draftRef);
    const draft = snapshot.exists ? snapshot.data() : logic.emptyDraft(year);
    const revision = (draft.revision || 0) + 1;
    const calendar = logic.buildPublishedCalendar(year, draft, revision);
    transaction.set(publishedRef, {
      ...calendar,
      publishedAt: FieldValue.serverTimestamp(),
      publishedBy: actorId,
    });
    transaction.set(draftRef, {
      ...draft,
      year,
      status: "published",
      revision,
      publishedBy: actorId,
      publishedAt: FieldValue.serverTimestamp(),
      updatedBy: actorId,
      updatedAt: FieldValue.serverTimestamp(),
    });
    return calendar;
  });
}

module.exports = {getDraft, saveDraft, publishCalendar};
