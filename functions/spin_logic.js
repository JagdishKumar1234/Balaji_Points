const {groupOfRole} = require("./spin_notify");

const DEFAULT_SETTINGS = {
  spinTime: "21:30",
  trade: {enabled: true, mode: "automatic", minEligible: 5},
  professional: {enabled: true, mode: "manual", minEligible: 5},
  rewardMode: "none",
};

/**
 * Fills a branch's spin settings with defaults and drops invalid values.
 * @param {object} data - Stored spin_settings document, if any.
 * @return {object} Normalized settings (spinTime, trade, professional).
 */
function settingsForBranch(data = {}) {
  const normalizeGroup = (group, fallback) => ({
    enabled: typeof group.enabled === "boolean" ? group.enabled :
      fallback.enabled,
    mode: group.mode === "manual" || group.mode === "automatic" ?
      group.mode : fallback.mode,
    minEligible: Number.isInteger(group.minEligible) &&
      group.minEligible >= 1 && group.minEligible <= 1000 ?
      group.minEligible : fallback.minEligible,
  });
  const spinTime = /^([01]\d|2[0-3]):([0-5]\d)$/.test(data.spinTime || "") &&
    Number(data.spinTime.split(":")[1]) % 5 === 0 ?
    data.spinTime : DEFAULT_SETTINGS.spinTime;
  return {
    spinTime,
    trade: normalizeGroup(data.trade || {}, DEFAULT_SETTINGS.trade),
    professional: normalizeGroup(
        data.professional || {}, DEFAULT_SETTINGS.professional),
    rewardMode: "none",
  };
}

/**
 * Whether [date] falls on a Sunday in India time.
 * @param {Date} date - Moment to check.
 * @return {boolean} True on Sundays (Asia/Kolkata).
 */
function isSundayInIndia(date) {
  return new Intl.DateTimeFormat("en-US", {
    timeZone: "Asia/Kolkata",
    weekday: "short",
  }).format(date) === "Sun";
}

/**
 * Whether [date] is exactly [time] (HH:mm) in India time.
 * @param {Date} date - Moment to check.
 * @param {string} time - Configured HH:mm slot.
 * @return {boolean} True when the India clock shows [time].
 */
function isConfiguredTime(date, time) {
  const parts = new Intl.DateTimeFormat("en-GB", {
    timeZone: "Asia/Kolkata",
    hour: "2-digit",
    minute: "2-digit",
    hourCycle: "h23",
  }).formatToParts(date);
  const hour = parts.find((p) => p.type === "hour").value;
  const minute = parts.find((p) => p.type === "minute").value;
  return `${hour}:${minute}` === time;
}

/**
 * YYYY-MM-DD day key of a timestamp in India time.
 * @param {*} value - Firestore Timestamp, Date, string or number.
 * @return {?string} Day key, or null for an empty or invalid value.
 */
function timestampDayKey(value) {
  if (!value) return null;
  const date = value.toDate ? value.toDate() : new Date(value);
  if (Number.isNaN(date.getTime())) return null;
  return new Intl.DateTimeFormat("en-CA", {
    timeZone: "Asia/Kolkata",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).format(date);
}

/**
 * Members of [group] in [branchId] with a bill approved on [date].
 * @param {Array<object>} bills - Approved bill documents.
 * @param {Map<string, object>} usersById - Branch member profiles.
 * @param {string} branchId - Branch document ID.
 * @param {string} group - trade or professional.
 * @param {string} date - YYYY-MM-DD day key.
 * @return {Array<object>} Qualified candidates.
 */
function eligibleCandidates(bills, usersById, branchId, group, date) {
  const candidates = new Map();
  for (const bill of bills) {
    if (bill.branchId !== branchId || bill.status !== "approved" ||
        bill.approvedDate !== date) continue;
    const userId = String(bill.carpenterId || bill.userId || "").trim();
    const user = userId && usersById.get(userId);
    if (!user || String(user.branchId || "").trim() !== branchId ||
        user.status === "deleted" || user.profile_verified !== true ||
        groupOfRole(user.role) !== group) continue;

    const candidate = candidates.get(userId) || {
      userId,
      name: `${user.firstName || ""} ${user.lastName || ""}`.trim() ||
        String(user.displayName || "Member").trim(),
      role: String(user.role || "").trim().toLowerCase(),
      photo: String(user.profileImage || ""),
      billsCount: 0,
      todaySales: 0,
    };
    candidate.billsCount += 1;
    candidate.todaySales += Number(bill.amount || bill.totalAmount || 0) || 0;
    candidates.set(userId, candidate);
  }
  return [...candidates.values()].sort((a, b) =>
    a.name.localeCompare(b.name));
}

module.exports = {
  DEFAULT_SETTINGS,
  settingsForBranch,
  isSundayInIndia,
  isConfiguredTime,
  timestampDayKey,
  eligibleCandidates,
};
