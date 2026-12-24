const {test} = require("node:test");
const assert = require("node:assert");
const logic = require("../spin_logic");

test("every branch starts with minimum 3 in both groups", () => {
  assert.deepStrictEqual(logic.settingsForBranch(), {
    spinTime: "21:30",
    trade: {enabled: true, mode: "automatic", minEligible: 3},
    professional: {enabled: true, mode: "manual", minEligible: 3},
    rewardMode: "none",
  });
  const settings = logic.settingsForBranch({
    spinTime: "21:33",
    trade: {enabled: false, mode: "manual", minEligible: 8},
  });
  assert.strictEqual(settings.spinTime, "21:30");
  assert.deepStrictEqual(settings.trade,
      {enabled: false, mode: "manual", minEligible: 8});
});

test("schedule helpers use Asia/Kolkata and skip Sundays", () => {
  const drawTime = new Date("2026-12-15T16:00:00Z");
  assert.strictEqual(logic.isConfiguredTime(drawTime, "21:30"), true);
  assert.strictEqual(logic.isConfiguredTime(drawTime, "21:25"), false);
  assert.strictEqual(logic.isSundayInIndia(
      new Date("2026-12-12T20:00:00Z")), true);
  assert.strictEqual(logic.isSundayInIndia(
      new Date("2026-12-13T20:00:00Z")), false);
});

test("eligibility counts distinct active members with approved bills today", () => {
  const users = new Map([
    ["c1", {branchId: "b1", role: "carpenter", profile_verified: true,
      firstName: "Ravi"}],
    ["i1", {branchId: "b1", role: "interior_designer",
      profile_verified: true, firstName: "Uma"}],
    ["e1", {branchId: "b1", role: "engineer", profile_verified: true}],
    ["pending", {branchId: "b1", role: "carpenter",
      profile_verified: false}],
  ]);
  const bills = [
    {carpenterId: "c1", branchId: "b1", status: "approved",
      approvedDate: "2026-12-15", amount: 100},
    {carpenterId: "c1", branchId: "b1", status: "approved",
      approvedDate: "2026-12-15", amount: 200},
    {carpenterId: "i1", branchId: "b1", status: "approved",
      approvedDate: "2026-12-15", amount: 50},
    {carpenterId: "e1", branchId: "b1", status: "approved",
      approvedDate: "2026-12-15", amount: 300},
    {carpenterId: "pending", branchId: "b1", status: "approved",
      approvedDate: "2026-12-15", amount: 400},
  ];
  const candidates = logic.eligibleCandidates(
      bills, users, "b1", "trade", "2026-12-15");
  assert.strictEqual(candidates.length, 2);
  assert.strictEqual(candidates.find((u) => u.userId === "c1").billsCount, 2);
  assert.strictEqual(candidates.find((u) => u.userId === "c1").todaySales, 300);
  assert.strictEqual(logic.eligibleCandidates(
      bills, users, "b1", "professional", "2026-12-15").length, 1);
});

test("an automatic group may be drawn by hand only before its time", () => {
  // 21:29 and 21:30 IST on 15 Dec.
  assert.strictEqual(logic.isBeforeTime(
      new Date("2026-12-15T15:59:00Z"), "21:30"), true);
  assert.strictEqual(logic.isBeforeTime(
      new Date("2026-12-15T16:00:00Z"), "21:30"), false);
  assert.strictEqual(logic.isBeforeTime(
      new Date("2026-12-15T04:30:00Z"), "21:30"), true); // 10:00 IST
});

test("the admin reminder goes 30 minutes before the draw time", () => {
  assert.strictEqual(logic.REMINDER_LEAD_MINUTES, 30);
  assert.strictEqual(logic.minutesBefore("21:30", 30), "21:00");
  assert.strictEqual(logic.minutesBefore("21:15", 30), "20:45");
  assert.strictEqual(logic.minutesBefore("00:10", 30), "23:40");
});
