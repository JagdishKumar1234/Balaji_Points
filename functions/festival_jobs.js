const {FieldValue} = require("firebase-admin/firestore");
const logic = require("./festival_logic");

const ALL_USERS_TOPIC = "all_users";
const LEASE_MS = 4 * 60 * 1000;
const MAX_ATTEMPTS = 5;

/**
 * Returns the stable deduplication key for one festival and date.
 * @param {object} event - Published festival event.
 * @return {string} Stable event/date key.
 */
function logId(event) {
  return `${event.id}_${event.date}`;
}

/**
 * Marks an event skipped after its notification retry window closes.
 * @param {FirebaseFirestore.Firestore} db - Firestore database.
 * @param {object} event - Published festival event.
 * @param {string} date - India date key.
 * @param {number} nowMs - Current epoch milliseconds.
 * @return {Promise<boolean>} Whether the event was marked skipped.
 */
async function recordExpired(db, event, date, nowMs) {
  const ref = db.collection("festival_notification_logs").doc(logId(event));
  return db.runTransaction(async (transaction) => {
    const snapshot = await transaction.get(ref);
    const current = snapshot.exists ? snapshot.data() : {};
    if (current.status === "sent" || current.status === "skipped" ||
        current.leaseUntilMs > nowMs) {
      return false;
    }
    transaction.set(ref, {
      eventId: event.id,
      date,
      status: "skipped",
      reason: "delivery_window_expired",
      attempts: current.attempts || 0,
      leaseUntilMs: 0,
      updatedAt: FieldValue.serverTimestamp(),
    }, {merge: true});
    return true;
  });
}

/**
 * Acquires a transaction-protected lease for one notification attempt.
 * @param {FirebaseFirestore.Firestore} db - Firestore database.
 * @param {object} event - Published festival event.
 * @param {number} nowMs - Current epoch milliseconds.
 * @return {Promise<object>} Claim result and log reference.
 */
async function claimDelivery(db, event, nowMs) {
  const ref = db.collection("festival_notification_logs").doc(logId(event));
  return db.runTransaction(async (transaction) => {
    const snapshot = await transaction.get(ref);
    const current = snapshot.exists ? snapshot.data() : {};
    if (current.status === "sent" || current.status === "skipped") {
      return {claimed: false, reason: current.status};
    }
    if (current.leaseUntilMs > nowMs) {
      return {claimed: false, reason: "leased"};
    }
    if ((current.attempts || 0) >= MAX_ATTEMPTS) {
      transaction.set(ref, {
        status: "failed",
        leaseUntilMs: 0,
        updatedAt: FieldValue.serverTimestamp(),
      }, {merge: true});
      return {claimed: false, reason: "attempt_limit"};
    }
    const attempts = (current.attempts || 0) + 1;
    transaction.set(ref, {
      eventId: event.id,
      date: event.date,
      status: "sending",
      attempts,
      leaseUntilMs: nowMs + LEASE_MS,
      updatedAt: FieldValue.serverTimestamp(),
      lastError: FieldValue.delete(),
    }, {merge: true});
    return {claimed: true, ref, attempts};
  });
}

/**
 * Creates the public, bilingual topic notification payload.
 * @param {object} event - Published festival event.
 * @param {string} date - India date key.
 * @return {object} Firebase Cloud Messaging payload.
 */
function makeMessage(event, date) {
  const eventId = logId(event);
  return {
    topic: ALL_USERS_TOPIC,
    notification: {
      title: `Happy ${event.nameEn}!`,
      body: `${event.greetingEn} ${event.greetingTa}`,
    },
    data: {
      type: "festivalGreeting",
      category: "festival",
      screen: "/",
      festivalId: event.id,
      eventId,
      date,
    },
    android: {
      priority: "high",
      notification: {
        channelId: "balaji_points_default",
        sound: "default",
      },
    },
    apns: {payload: {aps: {sound: "default"}}},
  };
}

/**
 * Sends due festival notifications with retries and idempotent delivery logs.
 * @param {FirebaseFirestore.Firestore} db - Firestore database.
 * @param {FirebaseMessaging.Messaging} messaging - Admin messaging client.
 * @param {object} options - Optional clock override for tests.
 * @return {Promise<object>} Delivery counts and event results.
 */
async function dispatchFestivalNotifications(db, messaging, options = {}) {
  const now = options.now || new Date();
  const local = logic.indiaDateTime(now);
  const year = Number(local.date.slice(0, 4));
  const publishedSnap = await db.collection("festival_published")
      .doc(String(year)).get();
  if (!publishedSnap.exists) return {status: "unpublished", sent: 0};

  const calendar = publishedSnap.data();
  const events = (calendar.events || []).filter((event) =>
    event.date === local.date && event.notificationEnabled !== false);
  if (!events.length) return {status: "no_events", sent: 0};

  const window = logic.notificationWindowState(now);
  if (window === "early") return {status: "early", sent: 0};
  if (window === "expired") {
    let skipped = 0;
    for (const event of events) {
      if (await recordExpired(db, event, local.date, now.getTime())) skipped++;
    }
    return {status: "expired", skipped, sent: 0};
  }

  const results = [];
  for (const event of events) {
    const claim = await claimDelivery(db, event, now.getTime());
    if (!claim.claimed) {
      results.push({
        eventId: event.id,
        status: claim.reason === "sent" ? "already_sent" : claim.reason,
      });
      continue;
    }
    try {
      const messageId = await messaging.send(makeMessage(event, local.date));
      await claim.ref.update({
        status: "sent",
        messageId,
        sentAt: FieldValue.serverTimestamp(),
        leaseUntilMs: 0,
        updatedAt: FieldValue.serverTimestamp(),
      });
      results.push({eventId: event.id, status: "sent", messageId});
    } catch (error) {
      const status = claim.attempts >= MAX_ATTEMPTS ? "failed" : "retryable";
      await claim.ref.update({
        status,
        lastError: String(error.message || error).slice(0, 500),
        leaseUntilMs: 0,
        updatedAt: FieldValue.serverTimestamp(),
      });
      console.error(`[festival notification] ${event.id} failed`, error);
      results.push({eventId: event.id, status});
    }
  }
  return {
    status: "processed",
    sent: results.filter((result) => result.status === "sent").length,
    results,
  };
}

/**
 * Keeps one changed user's FCM token enrolled in the public greeting topic.
 * @param {FirebaseMessaging.Messaging} messaging - Admin messaging client.
 * @param {string} beforeToken - Previously stored FCM token.
 * @param {string} afterToken - Current FCM token.
 * @return {Promise<object>} Topic enrollment result.
 */
async function syncAllUsersTopic(messaging, beforeToken, afterToken) {
  const before = typeof beforeToken === "string" ? beforeToken.trim() : "";
  const after = typeof afterToken === "string" ? afterToken.trim() : "";
  if (before === after) return {changed: false};

  if (before) {
    const response = await messaging.unsubscribeFromTopic(
        [before], ALL_USERS_TOPIC);
    if (response.failureCount) {
      throw new Error(`Could not remove ${response.failureCount} old topic token(s).`);
    }
  }
  if (after) {
    const response = await messaging.subscribeToTopic(
        [after], ALL_USERS_TOPIC);
    if (response.failureCount) {
      throw new Error(`Could not subscribe ${response.failureCount} topic token(s).`);
    }
  }
  return {changed: true, subscribed: Boolean(after)};
}

/**
 * Subscribes unique tokens in Firebase's supported request batch size.
 * @param {FirebaseMessaging.Messaging} messaging - Admin messaging client.
 * @param {Array<string>} tokens - FCM tokens to enroll.
 * @return {Promise<object>} Enrollment counts.
 */
async function subscribeTokens(messaging, tokens) {
  const unique = [...new Set(tokens.filter((token) =>
    typeof token === "string" && token.trim()).map((token) => token.trim()))];
  let subscribed = 0;
  for (let i = 0; i < unique.length; i += 1000) {
    const response = await messaging.subscribeToTopic(
        unique.slice(i, i + 1000), ALL_USERS_TOPIC);
    subscribed += response.successCount;
    if (response.failureCount) {
      throw new Error(`Could not subscribe ${response.failureCount} topic token(s).`);
    }
  }
  return {tokens: unique.length, subscribed};
}

module.exports = {
  ALL_USERS_TOPIC,
  dispatchFestivalNotifications,
  syncAllUsersTopic,
  subscribeTokens,
  makeMessage,
};
