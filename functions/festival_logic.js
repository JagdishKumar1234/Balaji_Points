const {FESTIVALS} = require("./festival_master");

const TIME_ZONE = "Asia/Kolkata";
const DELIVERY_START_MINUTE = 8 * 60;
const DELIVERY_END_MINUTE = 12 * 60;

/** Error for invalid calendar values or incomplete draft input. */
class FestivalValidationError extends Error {}

/**
 * Checks whether a year is in the supported calendar range.
 * @param {number} year - Calendar year.
 * @return {boolean} Whether the year is supported.
 */
function isValidYear(year) {
  return Number.isInteger(year) && year >= 2020 && year <= 2100;
}

/**
 * Formats numeric calendar parts as an ISO date key.
 * @param {number} year - Calendar year.
 * @param {number} month - One-based month.
 * @param {number} day - Day of month.
 * @return {string} ISO date key.
 */
function dateKey(year, month, day) {
  return `${year}-${String(month).padStart(2, "0")}-` +
      `${String(day).padStart(2, "0")}`;
}

/**
 * Validates that a date key is a real date within the supplied year.
 * @param {string} value - Candidate ISO date.
 * @param {number} year - Required year.
 * @return {boolean} Whether the date is valid and in the requested year.
 */
function isDateInYear(value, year) {
  if (typeof value !== "string" ||
      !/^\d{4}-\d{2}-\d{2}$/.test(value) ||
      Number(value.slice(0, 4)) !== year) return false;
  const [y, month, day] = value.split("-").map(Number);
  const parsed = new Date(Date.UTC(y, month - 1, day));
  return parsed.getUTCFullYear() === y &&
      parsed.getUTCMonth() === month - 1 &&
      parsed.getUTCDate() === day;
}

/**
 * Resolves the deterministic date rules that do not need annual review.
 * @param {number} year - Calendar year.
 * @param {object} rule - Fixed-date or weekday rule.
 * @return {?string} Resolved ISO date, or null for a variable observance.
 */
function resolveDateRule(year, rule) {
  if (!isValidYear(year)) {
    throw new FestivalValidationError("Festival year is out of range.");
  }
  if (rule.type === "fixed") return dateKey(year, rule.month, rule.day);
  if (rule.type !== "nth_weekday") return null;

  const firstDay = new Date(Date.UTC(year, rule.month - 1, 1));
  const offset = (rule.weekday - firstDay.getUTCDay() + 7) % 7;
  const day = 1 + offset + (rule.occurrence - 1) * 7;
  const candidate = new Date(Date.UTC(year, rule.month - 1, day));
  if (candidate.getUTCMonth() !== rule.month - 1) {
    throw new FestivalValidationError("Weekday rule resolves outside its month.");
  }
  return dateKey(year, rule.month, day);
}

/**
 * Creates an empty draft requiring annual observances to be reviewed.
 * @param {number} year - Calendar year.
 * @return {object} Empty draft.
 */
function emptyDraft(year) {
  if (!isValidYear(year)) {
    throw new FestivalValidationError("Festival year is out of range.");
  }
  const dates = {};
  for (const festival of FESTIVALS) {
    if (festival.dateRule.type === "annual") {
      dates[festival.id] = {date: null, skipped: false, reason: ""};
    }
  }
  return {year, status: "draft", revision: 0, dates};
}

/**
 * Validates and normalizes annual dates supplied by Super Admin.
 * @param {number} year - Calendar year.
 * @param {object} dates - Annual date choices.
 * @param {boolean} requireComplete - Whether every observance must be resolved.
 * @return {object} Normalized annual date choices.
 */
function normalizeDraft(year, dates, requireComplete = false) {
  if (!isValidYear(year)) {
    throw new FestivalValidationError("Festival year is out of range.");
  }
  if (!dates || typeof dates !== "object" || Array.isArray(dates)) {
    throw new FestivalValidationError("Annual dates must be an object.");
  }
  const masterIds = new Set(FESTIVALS.map((festival) => festival.id));
  for (const id of Object.keys(dates)) {
    if (!masterIds.has(id)) {
      throw new FestivalValidationError(`Unknown festival: ${id}`);
    }
  }

  const normalized = {};
  const missing = [];
  for (const festival of FESTIVALS) {
    if (festival.dateRule.type !== "annual") continue;
    const entry = dates[festival.id] || {};
    const date = entry.date || null;
    const skipped = entry.skipped === true;
    const reason = typeof entry.reason === "string" ? entry.reason.trim() : "";
    if (date && !isDateInYear(date, year)) {
      throw new FestivalValidationError(
          `${festival.nameEn} must have a valid date in ${year}.`);
    }
    if (skipped && date) {
      throw new FestivalValidationError(
          `${festival.nameEn} cannot have both a date and a skip.`);
    }
    if (skipped && !reason) {
      throw new FestivalValidationError(
          `${festival.nameEn} needs a reason when skipped.`);
    }
    if (!date && !skipped) missing.push(festival.id);
    normalized[festival.id] = {date, skipped, reason};
  }
  if (requireComplete && missing.length) {
    throw new FestivalValidationError(
        "Complete every annual date or skip before publishing.");
  }
  return normalized;
}

/**
 * Builds the member-readable calendar after all annual dates are reviewed.
 * @param {number} year - Calendar year.
 * @param {object} draft - Annual date draft.
 * @param {number} revision - Published revision.
 * @return {object} Calendar suitable for member reads.
 */
function buildPublishedCalendar(year, draft, revision) {
  const dates = normalizeDraft(year, draft.dates || {}, true);
  const events = [];
  for (const festival of FESTIVALS) {
    if (!festival.enabled) continue;
    const date = festival.dateRule.type === "annual" ?
      dates[festival.id].date :
      resolveDateRule(year, festival.dateRule);
    if (!date) continue;
    events.push({
      id: festival.id,
      date,
      nameEn: festival.nameEn,
      nameTa: festival.nameTa,
      greetingEn: festival.greetingEn,
      greetingTa: festival.greetingTa,
      iconKey: festival.iconKey,
      priority: festival.priority,
      notificationEnabled: festival.notificationEnabled,
      homeCardEnabled: festival.homeCardEnabled,
    });
  }
  events.sort((a, b) => a.date.localeCompare(b.date) ||
      b.priority - a.priority);
  return {
    year,
    revision,
    timezone: TIME_ZONE,
    events,
  };
}

/**
 * Reads the current India date and minute from a JavaScript date.
 * @param {Date} date - Instant to convert.
 * @return {object} India date key and minute of day.
 */
function indiaDateTime(date) {
  const parts = new Intl.DateTimeFormat("en-GB", {
    timeZone: TIME_ZONE,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
    hourCycle: "h23",
  }).formatToParts(date);
  const value = (type) => parts.find((part) => part.type === type).value;
  return {
    date: `${value("year")}-${value("month")}-${value("day")}`,
    minuteOfDay: Number(value("hour")) * 60 + Number(value("minute")),
  };
}

/**
 * Returns whether festival delivery is early, open, or past its retry window.
 * @param {Date} date - Instant to classify.
 * @return {string} Delivery window state.
 */
function notificationWindowState(date) {
  const local = indiaDateTime(date);
  if (local.minuteOfDay < DELIVERY_START_MINUTE) return "early";
  if (local.minuteOfDay <= DELIVERY_END_MINUTE) return "open";
  return "expired";
}

module.exports = {
  TIME_ZONE,
  DELIVERY_START_MINUTE,
  DELIVERY_END_MINUTE,
  FESTIVALS,
  isValidYear,
  isDateInYear,
  resolveDateRule,
  emptyDraft,
  normalizeDraft,
  buildPublishedCalendar,
  indiaDateTime,
  notificationWindowState,
  FestivalValidationError,
};
