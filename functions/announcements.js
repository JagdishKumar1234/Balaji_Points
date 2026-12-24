/**
 * Branch admins' announcements (`greetings`): each is shown on members'
 * Home for 24 hours after it is posted, then switched off.
 *
 * The app checks the time itself from 1.1.8; the hourly job here switches
 * off older announcements so that earlier app versions, which show any
 * active one, stop showing them too.
 */

/** How long an announcement is shown after it is posted. */
const VALID_FOR_MS = 24 * 60 * 60 * 1000;

/**
 * Converts a Firestore Timestamp (or a Date) to a Date.
 * @param {*} value - The stored value.
 * @return {Date|null} The date, or null when there is none.
 */
function toDate(value) {
  if (!value) return null;
  if (value instanceof Date) return value;
  if (typeof value.toDate === "function") return value.toDate();
  return null;
}

/**
 * When an announcement stops showing: its `expiresAt`, or 24 hours after
 * `createdAt` for one saved before expiry was recorded.
 * @param {object} data - The greetings document.
 * @return {Date|null} The end time, or null when neither time is stored.
 */
function expiryOf(data) {
  const expires = toDate(data && data.expiresAt);
  if (expires) return expires;
  const created = toDate(data && data.createdAt);
  return created ? new Date(created.getTime() + VALID_FOR_MS) : null;
}

/**
 * Whether an announcement is still shown at [now].
 * @param {object} data - The greetings document.
 * @param {Date} now - The time to check.
 * @return {boolean} True while it is active and not yet expired.
 */
function isLive(data, now) {
  if (!data || data.active !== true) return false;
  const end = expiryOf(data);
  return end !== null && now.getTime() < end.getTime();
}

/**
 * Switches off every active announcement whose 24 hours are over.
 * @param {object} db - Firestore.
 * @param {Date} [now] - The time to check (now by default).
 * @return {Promise<{expired: string[]}>} The IDs switched off.
 */
async function expireAnnouncements(db, now = new Date()) {
  const snap = await db.collection("greetings")
      .where("active", "==", true).get();
  const expired = [];
  for (const doc of snap.docs) {
    if (isLive(doc.data(), now)) continue;
    await doc.ref.update({active: false, expiredAt: now});
    expired.push(doc.id);
  }
  return {expired};
}

module.exports = {VALID_FOR_MS, expiryOf, isLive, expireAnnouncements};
