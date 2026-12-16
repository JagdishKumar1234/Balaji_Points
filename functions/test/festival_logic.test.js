const {test} = require("node:test");
const assert = require("node:assert");
const logic = require("../festival_logic");

test("master registry contains the 47 specified occasions", () => {
  assert.strictEqual(logic.FESTIVALS.length, 47);
  assert.strictEqual(
      logic.FESTIVALS.filter((festival) =>
        festival.dateRule.type === "annual").length, 35);
});

test("master registry maps exactly the 20 supplied festival icons", () => {
  const iconKeys = logic.FESTIVALS
      .map((festival) => festival.iconKey)
      .filter(Boolean)
      .sort();
  assert.deepStrictEqual(iconKeys, [
    "aadi_perukku",
    "ayudha_pooja",
    "bhogi",
    "christmas",
    "deepavali",
    "holi",
    "independence_day",
    "kaanum_pongal",
    "karthigai_deepam",
    "maha_shivaratri",
    "mattu_pongal",
    "navaratri",
    "new_year",
    "republic_day",
    "tamil_new_year",
    "thai_pongal",
    "thaipusam",
    "vaikasi_visakam",
    "vijayadashami",
    "vinayagar_chaturthi",
  ]);
});

test("automatic dates resolve fixed and weekday rules in the chosen year", () => {
  assert.strictEqual(
      logic.resolveDateRule(2027, {type: "fixed", month: 1, day: 1}),
      "2027-01-01");
  assert.strictEqual(
      logic.resolveDateRule(2027, {
        type: "nth_weekday", month: 5, weekday: 0, occurrence: 2,
      }),
      "2027-05-09");
  assert.strictEqual(
      logic.resolveDateRule(2028, {
        type: "nth_weekday", month: 6, weekday: 0, occurrence: 3,
      }),
      "2028-06-18");
});

test("annual dates require valid same-year dates or an explicit skip reason", () => {
  const draft = logic.emptyDraft(2027);
  const firstVariable = logic.FESTIVALS.find((festival) =>
    festival.dateRule.type === "annual");
  assert.throws(
      () => logic.buildPublishedCalendar(2027, draft, 1),
      /Complete every annual date or skip/);

  draft.dates[firstVariable.id] = {date: "2027-02-29"};
  assert.throws(
      () => logic.normalizeDraft(2027, draft.dates),
      /valid date in 2027/);
  for (const festival of logic.FESTIVALS) {
    if (festival.dateRule.type === "annual") {
      draft.dates[festival.id] = {
        date: null, skipped: true, reason: "Date pending verification",
      };
    }
  }
  assert.doesNotThrow(
      () => logic.normalizeDraft(2027, draft.dates, true));
});

test("notification window uses Asia/Kolkata time", () => {
  assert.strictEqual(
      logic.notificationWindowState(new Date("2027-01-01T02:29:00Z")),
      "early");
  assert.strictEqual(
      logic.notificationWindowState(new Date("2027-01-01T02:30:00Z")),
      "open");
  assert.strictEqual(
      logic.notificationWindowState(new Date("2027-01-01T06:31:00Z")),
      "expired");
});
