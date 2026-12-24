// Daily spin, end to end, on the LOCAL emulators with the fictional Demo
// branches from functions/scripts/spin_demo_seed.js. Calls the real callable
// functions (adminPinSignIn, updateDailySpinSettings, conductDailySpin) with a
// real PIN sign-in, runs the automatic scheduler, the admin reminder and the
// winner notification job, and checks every document and security rule the
// app relies on. Each branch admin sets their own branch's spin rules and
// may spin an automatic group by hand before its draw time.
//
// Needs (from the project root; nothing here can reach live data):
//   1. Auth + Firestore emulators (Java 17 is enough for firebase-tools 14.9):
//        GOOGLE_APPLICATION_CREDENTIALS=<throwaway key> firebase \
//          emulators:start --only auth,firestore,storage --project balajipoints
//   2. Functions emulator (firebase-tools 15, Node 22, no Java needed):
//        GOOGLE_APPLICATION_CREDENTIALS=<throwaway key> \
//        FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 \
//        FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:9099 \
//          npx -y firebase-tools@15 emulators:start --config firebase.video.json \
//          --only functions --project balajipoints
//   3. cd firestore-tests && node --test spin_demo_branch.e2e.test.mjs
import { test, before } from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';

process.env.FIRESTORE_EMULATOR_HOST ??= '127.0.0.1:8080';
process.env.FIREBASE_AUTH_EMULATOR_HOST ??= '127.0.0.1:9099';
const local = (h) => /^(127\.0\.0\.1|localhost):\d+$/.test(h || '');
if (!local(process.env.FIRESTORE_EMULATOR_HOST) ||
    !local(process.env.FIREBASE_AUTH_EMULATOR_HOST)) {
  throw new Error('Refusing to run against anything but local emulators.');
}

const require = createRequire(new URL('../functions/package.json', import.meta.url));
const admin = require('firebase-admin');
const spinJobs = require('./spin_jobs.js');
const { seedSpinDemo } = require('./scripts/spin_demo_seed.js');

admin.initializeApp({ projectId: 'balajipoints' });
const db = admin.firestore();

const PROJECT = 'balajipoints';
const FN = `http://127.0.0.1:5001/${PROJECT}/us-central1`;
const FS = `http://${process.env.FIRESTORE_EMULATOR_HOST}/v1/projects/${PROJECT}/databases/(default)/documents`;
const AUTH = `http://${process.env.FIREBASE_AUTH_EMULATOR_HOST}/identitytoolkit.googleapis.com/v1`;

/** Calls a callable function; returns {result} or {error: {status}}. */
async function call(name, data, idToken) {
  const res = await fetch(`${FN}/${name}`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      ...(idToken ? { Authorization: `Bearer ${idToken}` } : {}),
    },
    body: JSON.stringify({ data }),
  });
  return res.json();
}

/** The app's admin PIN login: adminPinSignIn, then a Firebase sign-in. */
async function pinSignIn(phone, pin) {
  const r = await call('adminPinSignIn', { phone, pin });
  assert.ok(r.result?.token, `adminPinSignIn failed: ${JSON.stringify(r)}`);
  const res = await fetch(`${AUTH}/accounts:signInWithCustomToken?key=local`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ token: r.result.token, returnSecureToken: true }),
  });
  const body = await res.json();
  assert.ok(body.idToken, `sign-in failed: ${JSON.stringify(body)}`);
  return { idToken: body.idToken, uid: r.result.uid };
}

/** A client read through the security rules: true when allowed. */
async function canGet(path, idToken) {
  const res = await fetch(`${FS}/${path}`, {
    headers: idToken ? { Authorization: `Bearer ${idToken}` } : {},
  });
  return res.status === 200 || res.status === 404;
}
async function canQueryBranch(collection, branchId, idToken) {
  const res = await fetch(`${FS}:runQuery`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      ...(idToken ? { Authorization: `Bearer ${idToken}` } : {}),
    },
    body: JSON.stringify({ structuredQuery: {
      from: [{ collectionId: collection }],
      where: { fieldFilter: { field: { fieldPath: 'branchId' }, op: 'EQUAL',
        value: { stringValue: branchId } } },
    } }),
  });
  const body = await res.json();
  return !JSON.stringify(body).includes('PERMISSION_DENIED');
}

const doc = async (path) => (await db.doc(path).get());
const indiaTime = (dateKey, hhmm) => new Date(`${dateKey}T${hhmm}:00+05:30`);
const settings = (trade, professional, spinTime = '21:30') =>
  ({ spinTime, trade, professional });
const manual = (minEligible) => ({ enabled: true, mode: 'manual', minEligible });

let seed;
let demoAdmin;
let otherAdmin;
let tradeWinner;

before(async () => {
  seed = await seedSpinDemo(admin);
});

// ── Admin PIN sign-in ──────────────────────────────────────────────────────
test('wrong admin PIN is refused', async () => {
  const r = await call('adminPinSignIn', { phone: '9000000900', pin: '9999' });
  assert.equal(r.error?.status, 'PERMISSION_DENIED');
});
test('a member PIN never gives an admin sign-in', async () => {
  const r = await call('adminPinSignIn', { phone: '9000000901', pin: '1234' });
  assert.equal(r.error?.status, 'PERMISSION_DENIED');
});
test('branch admins sign in with their PIN', async () => {
  demoAdmin = await pinSignIn('9000000900', '4321');
  otherAdmin = await pinSignIn('9000000950', '4321');
  assert.equal(demoAdmin.uid, 'demo_admin');
  assert.equal(otherAdmin.uid, 'demo_other_admin');
});

// ── Spin rules: each branch admin, their own branch only ─────────────────
const saveRules = (branchId, rules, idToken) =>
  call('updateDailySpinSettings', { branchId, settings: rules }, idToken);

test('rules: signed out is refused', async () => {
  const r = await saveRules(seed.DEMO, settings(manual(5), manual(1)));
  assert.equal(r.error?.status, 'UNAUTHENTICATED');
});
test('rules: a branch must be named', async () => {
  const r = await saveRules('', settings(manual(5), manual(1)), demoAdmin.idToken);
  assert.equal(r.error?.status, 'INVALID_ARGUMENT');
});
test('rules: an admin cannot change another branch', async () => {
  const r = await saveRules(seed.DEMO, settings(manual(1), manual(1)),
      otherAdmin.idToken);
  assert.equal(r.error?.status, 'PERMISSION_DENIED');
  assert.deepEqual((await doc(`spin_settings/${seed.DEMO}`)).data().trade,
      manual(5));
});
test('rules: invalid time or minimum is refused', async () => {
  for (const bad of [settings(manual(5), manual(1), '21:32'),
    settings(manual(0), manual(1))]) {
    const r = await saveRules(seed.DEMO, bad, demoAdmin.idToken);
    assert.equal(r.error?.status, 'INVALID_ARGUMENT', JSON.stringify(bad));
  }
});
test('rules: a branch with none saved starts at minimum 3', async (t) => {
  assert.equal((await doc(`spin_settings/${seed.OTHER}`)).exists, false);
  // Default professional group: admin manual, minimum 3. Demo Other Branch
  // has no architects or engineers, so the draw is skipped and reports it.
  const r = await call('conductDailySpin',
      { branchId: seed.OTHER, group: 'professional', date: seed.today },
      otherAdmin.idToken);
  if (r.result?.reason === 'sunday') {
    t.skip('no spin on Sundays');
    return;
  }
  assert.equal(r.result?.reason, 'minimum_not_met', JSON.stringify(r));
  assert.equal(r.result.minEligible, 3);
  assert.equal(r.result.eligibleCount, 0);
});
test('rules: the branch admin saves their own branch only', async () => {
  const r = await saveRules(seed.DEMO, settings(manual(7), manual(1)),
      demoAdmin.idToken);
  assert.ok(r.result, JSON.stringify(r));
  const saved = (await doc(`spin_settings/${seed.DEMO}`)).data();
  assert.deepEqual(saved.trade, manual(7));
  assert.deepEqual(saved.professional, manual(1));
  assert.equal(saved.updatedBy, 'demo_admin');
  // Other branches keep their own rules.
  assert.equal((await doc(`spin_settings/${seed.OTHER}`)).exists, false);
  assert.deepEqual((await doc(`spin_settings/${seed.AUTO}`)).data().trade,
      seed.rules[seed.AUTO].trade);
  // The 2026-12-24 bug: an admin with no Firebase sign-in must still load it.
  assert.ok(await canGet(`spin_settings/${seed.DEMO}`));
});

// ── Manual draw: carpenters + interior designers ──────────────────────────
test('draw: minimum not met is skipped and recorded, no winner', async () => {
  const r = await call('conductDailySpin',
      { branchId: seed.DEMO, group: 'trade', date: seed.today },
      demoAdmin.idToken);
  assert.equal(r.result?.status, 'skipped', JSON.stringify(r));
  assert.equal(r.result.reason, 'minimum_not_met');
  assert.equal(r.result.eligibleCount, 6);
  const id = `${seed.DEMO}_trade_${seed.today}`;
  assert.equal((await doc(`daily_winners/${id}`)).exists, false);
  const skip = await doc(`spin_history/${id}_skip_manual_demo_admin`);
  assert.equal(skip.data()?.reason, 'minimum_not_met');
  // Exactly the six who qualified today: not yesterday's bill, a pending
  // bill, an unverified or deleted account, or a bill from another branch.
  const elig = (await doc(`spin_eligibility/${id}`)).data();
  assert.deepEqual([...elig.eligibleUserIds].sort(), [...seed.tradeQualified].sort());
});
test('draw: signed out and other branch admins cannot draw', async () => {
  const body = { branchId: seed.DEMO, group: 'trade', date: seed.today };
  assert.equal((await call('conductDailySpin', body)).error?.status, 'UNAUTHENTICATED');
  assert.equal((await call('conductDailySpin', body, otherAdmin.idToken)).error?.status,
      'PERMISSION_DENIED');
});
test('draw: picks one qualified member and saves the result everywhere', async () => {
  const s = await saveRules(seed.DEMO, settings(manual(5), manual(1)),
      demoAdmin.idToken);
  assert.ok(s.result, JSON.stringify(s));
  const r = await call('conductDailySpin',
      { branchId: seed.DEMO, group: 'trade', date: seed.today },
      demoAdmin.idToken);
  assert.equal(r.result?.status, 'completed', JSON.stringify(r));
  tradeWinner = r.result.winner;
  assert.ok(seed.tradeQualified.includes(tradeWinner.carpenterId),
      `winner ${tradeWinner.carpenterId} did not qualify`);
  assert.ok(['carpenter', 'interior_designer'].includes(tradeWinner.role));
  assert.equal(tradeWinner.eligibleCount, 6);
  const id = `${seed.DEMO}_trade_${seed.today}`;
  for (const c of ['daily_winners', 'daily_prize_winners', 'spin_results']) {
    const d = (await doc(`${c}/${id}`)).data();
    assert.equal(d?.carpenterId, tradeWinner.carpenterId, c);
    assert.equal(d.branchId, seed.DEMO, c);
    assert.equal(d.group, 'trade', c);
    assert.equal(d.date, seed.today, c);
  }
  assert.equal((await doc(`spin_history/${id}`)).data()?.status, 'completed');
  assert.equal((await doc(`spin_eligibility/${id}`)).data()?.status, 'completed');
});
test('draw: only one draw per group per day', async () => {
  const r = await call('conductDailySpin',
      { branchId: seed.DEMO, group: 'trade', date: seed.today },
      demoAdmin.idToken);
  assert.equal(r.result?.status, 'already_drawn', JSON.stringify(r));
  const id = `${seed.DEMO}_trade_${seed.today}`;
  assert.equal((await doc(`daily_winners/${id}`)).data().carpenterId,
      tradeWinner.carpenterId);
});
test('draw: a stale app date is refused', async () => {
  const r = await call('conductDailySpin',
      { branchId: seed.DEMO, group: 'professional', date: '2020-01-01' },
      demoAdmin.idToken);
  assert.equal(r.error?.status, 'FAILED_PRECONDITION');
});

// ── Manual draw: architects + engineers ───────────────────────────────────
test('professional draw picks an architect or engineer who qualified', async () => {
  const r = await call('conductDailySpin',
      { branchId: seed.DEMO, group: 'professional', date: seed.today },
      demoAdmin.idToken);
  assert.equal(r.result?.status, 'completed', JSON.stringify(r));
  assert.ok(seed.professionalQualified.includes(r.result.winner.carpenterId));
  assert.ok(['architect', 'engineer'].includes(r.result.winner.role));
  assert.equal(r.result.winner.eligibleCount, 2);
});

// ── Disabled groups, and automatic groups after their time ───────────────
const auto = (minEligible = 1) =>
  ({ enabled: true, mode: 'automatic', minEligible });
const off = { enabled: false, mode: 'manual', minEligible: 1 };
const indiaMinutesNow = () => {
  const [h, m] = new Intl.DateTimeFormat('en-GB', { timeZone: 'Asia/Kolkata',
    hour: '2-digit', minute: '2-digit', hourCycle: 'h23' })
      .format(new Date()).split(':').map(Number);
  return h * 60 + m;
};

test('a disabled group, or an automatic one after its time, refuses a draw', async () => {
  // 00:00 has always passed today.
  const s = await saveRules(seed.OTHER, settings(off, auto(), '00:00'),
      otherAdmin.idToken);
  assert.ok(s.result, JSON.stringify(s));
  for (const group of ['trade', 'professional']) {
    const r = await call('conductDailySpin',
        { branchId: seed.OTHER, group, date: seed.today }, otherAdmin.idToken);
    assert.equal(r.error?.status, 'FAILED_PRECONDITION', group);
  }
});
test('the admin may spin an automatic group before its draw time', async (t) => {
  if (indiaMinutesNow() >= 23 * 60 + 50) {
    t.skip('too close to midnight in India to pick a later draw time');
    return;
  }
  const s = await saveRules(seed.OTHER, settings(auto(), off, '23:55'),
      otherAdmin.idToken);
  assert.ok(s.result, JSON.stringify(s));
  const r = await call('conductDailySpin',
      { branchId: seed.OTHER, group: 'trade', date: seed.today },
      otherAdmin.idToken);
  assert.equal(r.result?.status, 'completed', JSON.stringify(r));
  assert.equal(r.result.winner.carpenterId, '9000000951');
  assert.equal(r.result.winner.source, 'manual');
  // At the draw time the scheduler leaves it alone: one winner a day.
  await spinJobs.runScheduledDraws(db,
      { now: indiaTime(seed.today, '23:55'), branchIds: [seed.OTHER] });
  const winner = (await doc(`daily_winners/${seed.OTHER}_trade_${seed.today}`)).data();
  assert.equal(winner.source, 'manual');
  assert.equal(winner.carpenterId, '9000000951');
});

// ── Winner notifications (the onDailyWinnerCreated job) ───────────────────
test('winner, all 4 roles of the branch and its admins are told', async () => {
  const id = `${seed.DEMO}_trade_${seed.today}`;
  const rec = (await doc(`daily_winners/${id}`)).data();
  let pushes = 0;
  const messaging = { sendEachForMulticast: async () => { pushes += 1; return { responses: [] }; } };
  const res = await spinJobs.notifySpinResult(db, messaging, id, rec);
  const win = (await doc(`notification_logs/spinWin_${id}`)).data();
  assert.equal(win.userId, tradeWinner.carpenterId);
  assert.equal(win.type, 'spinWinner');
  assert.equal(win.pushStatus, 'no_token');
  // One record for the rest of Demo Branch (every role, verified and not
  // deleted), which leaves the winner out. Not the other branch.
  const others = (await doc(`notification_logs/spinResult_${id}`)).data();
  assert.equal(others.branchId, seed.DEMO);
  assert.equal(others.category, 'dailySpin');
  assert.deepEqual(others.excludeUserIds, [tradeWinner.carpenterId]);
  assert.ok(others.body.includes(tradeWinner.carpenterName), others.body);
  // 901-908, 911 and 921-923, less the winner; not 909 (unverified),
  // 910 (deleted) or 951 (other branch).
  assert.equal(res.otherMembers, 11);
  assert.equal(others.recipients, 11);
  // The branch admins' own record, for their Spin inbox.
  const admins = (await doc(`notification_logs/spinResultAdmin_${id}`)).data();
  assert.equal(admins.userId, 'branch_admins');
  assert.equal(admins.type, 'spinResultAdmin');
  assert.equal(admins.branchId, seed.DEMO);
  assert.equal(admins.winnerId, tradeWinner.carpenterId);
  assert.equal(pushes, 0, 'demo members have no tokens: nothing is pushed');
  // A retried trigger sends nothing twice.
  const again = await spinJobs.notifySpinResult(db, messaging, id, rec);
  assert.equal(again.duplicate, true);
});

// ── Automatic draw (dailySpinScheduler) ────────────────────────────────────
test('admins get a reminder 30 minutes before the draw, once', async (t) => {
  const isSunday = new Intl.DateTimeFormat('en-US',
      { timeZone: 'Asia/Kolkata', weekday: 'short' })
      .format(indiaTime(seed.today, '21:00')) === 'Sun';
  if (isSunday) {
    t.skip('no spin on Sundays');
    return;
  }
  const messaging = { sendEachForMulticast: async () => ({ responses: [] }) };
  const early = await spinJobs.sendSpinReminders(db, messaging,
      { now: indiaTime(seed.today, '20:55'), branchIds: [seed.AUTO] });
  assert.deepEqual(early, []);
  const out = await spinJobs.sendSpinReminders(db, messaging,
      { now: indiaTime(seed.today, '21:00'), branchIds: [seed.AUTO] });
  assert.equal(out.length, 1, JSON.stringify(out));
  const log = (await doc(`notification_logs/spinReminder_${seed.AUTO}_${seed.today}`)).data();
  assert.equal(log.userId, 'branch_admins');
  assert.equal(log.type, 'spinReminder');
  assert.ok(log.title.includes('9:30 PM'), log.title);
  assert.ok(log.body.includes('2 qualified'), log.body);
  const again = await spinJobs.sendSpinReminders(db, messaging,
      { now: indiaTime(seed.today, '21:00'), branchIds: [seed.AUTO] });
  assert.deepEqual(again, []);
});
test('scheduler draws automatic groups only at the branch time, once', async () => {
  // Demo Auto Branch: trade automatic at 21:30, minimum 1.
  const notYet = await spinJobs.runScheduledDraws(db,
      { now: indiaTime(seed.today, '21:25'), branchIds: [seed.AUTO] });
  assert.deepEqual(notYet, []);
  const isSunday = new Intl.DateTimeFormat('en-US',
      { timeZone: 'Asia/Kolkata', weekday: 'short' })
      .format(indiaTime(seed.today, '21:30')) === 'Sun';
  const first = await spinJobs.runScheduledDraws(db,
      { now: indiaTime(seed.today, '21:30'), branchIds: [seed.AUTO] });
  const trade = first.find((o) => o.group === 'trade');
  assert.equal(trade.status, isSunday ? 'skipped' : 'completed', JSON.stringify(first));
  assert.equal(first.some((o) => o.group === 'professional'), false,
      'manual groups are never drawn by the scheduler');
  if (!isSunday) {
    assert.ok(['9000000931', '9000000932'].includes(trade.winner.carpenterId));
    assert.equal(trade.winner.source, 'automatic');
    const again = await spinJobs.runScheduledDraws(db,
        { now: indiaTime(seed.today, '21:30'), branchIds: [seed.AUTO] });
    assert.equal(again[0].status, 'already_drawn');
  }
});
test('scheduler skips Sundays and records why', async () => {
  // The next Sunday in India.
  let d = new Date(`${seed.today}T12:00:00+05:30`);
  while (new Intl.DateTimeFormat('en-US', { timeZone: 'Asia/Kolkata',
    weekday: 'short' }).format(d) !== 'Sun') d = new Date(d.getTime() + 86400000);
  const sunday = new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Kolkata',
    year: 'numeric', month: '2-digit', day: '2-digit' }).format(d);
  const out = await spinJobs.runScheduledDraws(db,
      { now: indiaTime(sunday, '21:30'), branchIds: [seed.AUTO] });
  assert.equal(out[0].reason, 'sunday');
  const skip = (await doc(`spin_history/${seed.AUTO}_trade_${sunday}_skip_sunday`)).data();
  assert.equal(skip.status, 'skipped');
  assert.equal((await doc(`daily_winners/${seed.AUTO}_trade_${sunday}`)).exists, false);
});

// ── What the app reads, through the security rules ────────────────────────
test('rules: Spin screen data loads even with no Firebase sign-in', async () => {
  const id = `${seed.DEMO}_trade_${seed.today}`;
  assert.ok(await canGet(`daily_winners/${id}`));
  assert.ok(await canGet(`spin_settings/${seed.DEMO}`));
  assert.ok(await canQueryBranch('daily_prize_winners', seed.DEMO));
  assert.ok(await canQueryBranch('spin_history', seed.DEMO));
});
test('rules: eligibility (member IDs) is for that branch\'s admin only', async () => {
  const id = `${seed.DEMO}_trade_${seed.today}`;
  assert.ok(await canGet(`spin_eligibility/${id}`, demoAdmin.idToken));
  assert.equal(await canGet(`spin_eligibility/${id}`), false);
  assert.equal(await canGet(`spin_eligibility/${id}`, otherAdmin.idToken), false);
  assert.equal(await canQueryBranch('spin_eligibility', seed.DEMO, otherAdmin.idToken), false);
});
test('rules: no client writes the spin rules directly, even the branch admin', async () => {
  for (const token of [demoAdmin.idToken, otherAdmin.idToken]) {
    const res = await fetch(`${FS}/spin_settings/${seed.DEMO}`, {
      method: 'PATCH',
      headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}` },
      body: JSON.stringify({ fields: { spinTime: { stringValue: '10:00' } } }),
    });
    assert.equal(res.status, 403);
  }
});
test('rules: no client can write a winner, even the branch admin', async () => {
  const res = await fetch(`${FS}/daily_winners/${seed.DEMO}_trade_2099-01-01`, {
    method: 'PATCH',
    headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${demoAdmin.idToken}` },
    body: JSON.stringify({ fields: { carpenterId: { stringValue: '9000000901' } } }),
  });
  assert.equal(res.status, 403);
});
