/**
 * Pure helpers for the daily spin pushes (see index.js):
 *  - onDailyWinnerCreated: the winner gets "You won"; every other member of
 *    the branch (all 4 roles) and the branch admins get "Today's winner".
 *  - dailySpinScheduler: 30 minutes before a branch's draw time its admins
 *    get a reminder (who qualifies, bills still waiting), and a notice when
 *    an automatic draw could not run.
 * Kept free of Firebase so they can be unit-tested.
 */
const {memberRoleOf} = require("./role_broadcast");

const GROUP_ROLES = {
  trade: ["carpenter", "interior_designer"],
  professional: ["architect", "engineer"],
};

const GROUP_LABEL = {
  trade: "Carpenter & Interior",
  professional: "Architect & Engineer",
};

/**
 * The member group of a role, or null for admins and unknown roles.
 * @param {*} role - Stored role (empty = carpenter).
 * @return {?string} "trade", "professional" or null.
 */
function groupOfRole(role) {
  const r = memberRoleOf(role);
  if (!r) return null;
  return GROUP_ROLES.trade.includes(r) ? "trade" : "professional";
}

/**
 * "9:30 PM" for "21:30".
 * @param {string} hhmm - 24-hour time.
 * @return {string} 12-hour time.
 */
function timeLabel(hhmm) {
  const [h, m] = String(hhmm || "21:30").split(":").map(Number);
  const h12 = h % 12 === 0 ? 12 : h % 12;
  return `${h12}:${String(m || 0).padStart(2, "0")} ${h < 12 ? "AM" : "PM"}`;
}

/**
 * The texts for one draw.
 * @param {object} rec - The daily_winners record.
 * @return {{winner: {title: string, body: string},
 *   others: {title: string, body: string},
 *   admins: {title: string, body: string}}} Push texts.
 */
function winnerMessages(rec) {
  const name = String(rec.carpenterName || "").trim() || "A member";
  const label = GROUP_LABEL[rec.group];
  const draw = label ? `today's ${label} spin` : "today's spin";
  const count = Number(rec.eligibleCount) || 0;
  return {
    winner: {
      title: "🎉 You won today's spin!",
      body: "Congratulations! You are today's lucky winner.",
    },
    others: {
      title: `🏆 Today's winner: ${name}`,
      body: `${name} won ${draw}. Congratulations!`,
    },
    admins: {
      title: `🏆 Spin winner: ${name}`,
      body: `${name} won ${draw}` +
        (count ? ` (${count} qualified).` : "."),
    },
  };
}

/**
 * Who hears about a draw in the branch: the winner; every other approved,
 * non-deleted member in any of the 4 roles; and the branch admins.
 * @param {Array<{id: string, data: object}>} users - Users of the branch.
 * @param {string} winnerId - The winner's user id.
 * @return {{winnerToken: ?string, otherIds: Array<string>,
 *   otherTokens: Array<string>, adminTokens: Array<string>}} Who gets which
 *   push.
 */
function splitAudience(users, winnerId) {
  let winnerToken = null;
  const otherIds = [];
  const tokens = new Set();
  const adminTokens = new Set();
  for (const u of users) {
    const d = u.data || {};
    const token = typeof d.fcmToken === "string" && d.fcmToken ?
      d.fcmToken : null;
    if (u.id === winnerId) {
      winnerToken = token;
      continue;
    }
    if (d.role === "admin") {
      if (token) adminTokens.add(token);
      continue;
    }
    if (!groupOfRole(d.role)) continue;
    if (d.status === "deleted" || d.profile_verified !== true) continue;
    otherIds.push(u.id);
    if (token) tokens.add(token);
  }
  // One push per phone: the winner's message wins, then the admin's.
  if (winnerToken) {
    tokens.delete(winnerToken);
    adminTokens.delete(winnerToken);
  }
  for (const t of adminTokens) tokens.delete(t);
  return {winnerToken, otherIds, otherTokens: [...tokens],
    adminTokens: [...adminTokens]};
}

/**
 * Approved members of each group with a bill approved today.
 * @param {Array<object>} bills - Today's approved bills of the branch.
 * @param {Map<string, object>} usersById - Branch users by id.
 * @return {{trade: number, professional: number}} Qualified counts.
 */
function qualifiedCounts(bills, usersById) {
  const qualified = {trade: new Set(), professional: new Set()};
  for (const b of bills) {
    const id = String(b.carpenterId || b.userId || "").trim();
    const u = id && usersById.get(id);
    if (!u) continue;
    if (u.status === "deleted" || u.profile_verified !== true) continue;
    const g = groupOfRole(u.role);
    if (g) qualified[g].add(id);
  }
  return {trade: qualified.trade.size,
    professional: qualified.professional.size};
}

/**
 * The branch admins' reminder before the draw, or null when there is
 * nothing to do (every switched-on group drawn and no bills waiting).
 * @param {object} input - spinTime (HH:mm); groups: [{group, qualified,
 *   minEligible, mode}] for switched-on groups not drawn yet;
 *   pendingBills: bills still waiting for approval today.
 * @return {?{title: string, body: string}} Push text.
 */
function reminderMessage({spinTime, groups, pendingBills = 0}) {
  if (groups.length === 0 && pendingBills === 0) return null;
  const parts = groups.map((g) =>
    `${GROUP_LABEL[g.group]}: ${g.qualified} qualified (min ${g.minEligible})`);
  const bills = pendingBills === 1 ? "1 bill is" : `${pendingBills} bills are`;
  const lines = [];
  if (parts.length) lines.push(`${parts.join(" · ")}.`);
  if (pendingBills) {
    lines.push(`${bills} waiting for approval; approve them so those ` +
      "members qualify.");
  }
  if (groups.some((g) => g.mode === "automatic")) {
    lines.push(`Spin now, or it draws automatically at ${timeLabel(spinTime)}.`);
  } else if (groups.length) {
    lines.push("Open Spin to pick the winner.");
  }
  return {
    title: `🎡 Daily spin at ${timeLabel(spinTime)}`,
    body: lines.join(" "),
  };
}

/**
 * The branch admins' notice when an automatic draw could not run.
 * @param {string} group - trade or professional.
 * @param {number} eligible - Members who qualified.
 * @param {number} minEligible - The branch's minimum.
 * @return {{title: string, body: string}} Push text.
 */
function skippedMessage(group, eligible, minEligible) {
  return {
    title: `No ${GROUP_LABEL[group]} winner today`,
    body: `Only ${eligible} qualified; the minimum is ${minEligible}, so ` +
      "today's automatic draw did not run.",
  };
}

/**
 * YYYY-MM-DD in India time: the day key the app uses.
 * @param {Date} date - The moment.
 * @return {string} Day key.
 */
function istDayKey(date) {
  return new Intl.DateTimeFormat("en-CA", {timeZone: "Asia/Kolkata",
    year: "numeric", month: "2-digit", day: "2-digit"}).format(date);
}

module.exports = {GROUP_ROLES, GROUP_LABEL, groupOfRole, timeLabel,
  winnerMessages, splitAudience, qualifiedCounts, reminderMessage,
  skippedMessage, istDayKey};
