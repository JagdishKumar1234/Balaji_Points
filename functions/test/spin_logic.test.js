const {test} = require("node:test");
const assert = require("node:assert");
const logic = require("../spin_logic");

test("branch settings default to the confirmed category modes and minimum", () => {
  assert.deepStrictEqual(logic.settingsForBranch(), {
    spinTime: "21:30",
    trade: {enabled: true, mode: "automatic", minEligible: 5},
    professional: {enabled: true, mode: "manual", minEligible: 5},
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
