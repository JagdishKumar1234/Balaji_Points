// Firestore rules tests for the server-side daily spin and the festival
// calendar (release 1.1.7). Each read mirrors a query the app makes.
// Run:  cd firestore-tests && firebase emulators:exec --only firestore \
//         --project demo-balaji-rules "node --test spin_festival.rules.test.mjs"
import { readFileSync } from 'node:fs';
import { test, before, after, beforeEach } from 'node:test';
import {
  initializeTestEnvironment,
  assertSucceeds,
  assertFails,
} from '@firebase/rules-unit-testing';
import {
  doc, getDoc, getDocs, collection, setDoc, addDoc, query, where,
} from 'firebase/firestore';

const SUPER_EMAIL = 'aaijitechstudio@gmail.com';
const SECOND_SUPER_EMAIL = 'sribalajihardwares1008@gmail.com';
const DATE = '2026-12-21';
const TRADE_ID = `b1_trade_${DATE}`;
let env;

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-balaji-rules',
    firestore: { rules: readFileSync('../firestore.rules', 'utf8') },
  });
});
after(async () => env.cleanup());

const winner = (branchId, group) => ({
  branchId, group, date: DATE, carpenterId: 'm1', carpenterName: 'Member One',
  role: group === 'trade' ? 'carpenter' : 'engineer', source: 'automatic',
});

beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'users/sa'), { role: 'super_admin', email: SUPER_EMAIL });
    await setDoc(doc(db, 'users/sa2'), { role: 'super_admin', email: SECOND_SUPER_EMAIL });
    await setDoc(doc(db, 'users/admin1'), { role: 'admin', branchId: 'b1' });
    await setDoc(doc(db, 'users/admin2'), { role: 'admin', branchId: 'b2' });
    await setDoc(doc(db, 'users/m1'), { role: 'carpenter', branchId: 'b1' });
    await setDoc(doc(db, 'users/eng1'), { role: 'engineer', branchId: 'b1' });
    for (const [id, data] of [
      [TRADE_ID, winner('b1', 'trade')],
      [`b1_professional_${DATE}`, winner('b1', 'professional')],
      [`b2_trade_${DATE}`, winner('b2', 'trade')],
    ]) {
      await setDoc(doc(db, `daily_winners/${id}`), data);
      await setDoc(doc(db, `daily_prize_winners/${id}`), data);
      await setDoc(doc(db, `spin_results/${id}`), data);
      await setDoc(doc(db, `spin_history/${id}`), { ...data, status: 'completed' });
      await setDoc(doc(db, `spin_eligibility/${id}`), { ...data, status: 'completed' });
    }
    await setDoc(doc(db, 'spin_settings/b1'), { spinTime: '21:30' });
    await setDoc(doc(db, 'spin_settings/b2'), { spinTime: '21:30' });
    await setDoc(doc(db, 'festival_published/2027'), { year: 2027, events: [] });
    await setDoc(doc(db, 'festival_drafts/2027'), { status: 'draft' });
    await setDoc(doc(db, 'festival_notification_logs/x'), { status: 'sent' });
  });
});

const as = (uid, email) =>
  env.authenticatedContext(uid, email ? { email, email_verified: true } : {}).firestore();
const pinMember = () => env.unauthenticatedContext().firestore(); // no Firebase Auth on live
const superAdmin = () => as('sa', SUPER_EMAIL);
const secondSuperAdmin = () => as('sa2', SECOND_SUPER_EMAIL);
const branchAdmin = () => as('admin1');
const otherBranchAdmin = () => as('admin2');
const emailMember = () => as('m1', 'member@example.com');

const byBranch = (db, name, branchId) =>
  query(collection(db, name), where('branchId', '==', branchId));

// ── Home: today's winner card (members on 1.1.5 and 1.1.7) ────────────────
test('PIN member without Firebase Auth reads today\'s winner on Home', async () => {
  await assertSucceeds(getDoc(doc(pinMember(), `daily_winners/${TRADE_ID}`)));
});
test('signed-in member reads today\'s winner', async () => {
  await assertSucceeds(getDoc(doc(emailMember(), `daily_winners/${TRADE_ID}`)));
});
test('missing winner doc (no draw yet) is readable as empty', async () => {
  const snap = await assertSucceeds(
    getDoc(doc(pinMember(), `daily_winners/b1_trade_2026-12-22`)));
  if (snap.exists()) throw new Error('expected no doc');
});

// ── Writes are server-only ─────────────────────────────────────────────────
for (const name of ['daily_winners', 'daily_prize_winners', 'daily_spins',
  'spin_results', 'spin_history', 'spin_eligibility', 'spin_settings']) {
  test(`${name}: no client writes, even from admins`, async () => {
    await assertFails(setDoc(doc(branchAdmin(), `${name}/b1_new`), winner('b1', 'trade')));
    await assertFails(setDoc(doc(superAdmin(), `${name}/b1_new`), winner('b1', 'trade')));
    await assertFails(setDoc(doc(pinMember(), `${name}/b1_new`), winner('b1', 'trade')));
  });
}
test('1.1.5 admin spin write (addDoc to daily_prize_winners) is now denied', async () => {
  await assertFails(addDoc(collection(branchAdmin(), 'daily_prize_winners'), winner('b1', 'trade')));
});

// ── Admin Daily Spin screen queries ────────────────────────────────────────
test('branch admin lists own branch winners, history, settings', async () => {
  const db = branchAdmin();
  await assertSucceeds(getDocs(byBranch(db, 'daily_prize_winners', 'b1')));
  await assertSucceeds(getDocs(byBranch(db, 'spin_history', 'b1')));
  await assertSucceeds(getDoc(doc(db, 'spin_settings/b1')));
  await assertSucceeds(getDoc(doc(db, `daily_winners/${TRADE_ID}`)));
});
test('branch admin cannot read another branch\'s spin data', async () => {
  const db = branchAdmin();
  await assertFails(getDocs(byBranch(db, 'daily_prize_winners', 'b2')));
  await assertFails(getDocs(byBranch(db, 'spin_history', 'b2')));
  await assertFails(getDoc(doc(db, 'spin_settings/b2')));
  await assertFails(getDocs(byBranch(otherBranchAdmin(), 'spin_history', 'b1')));
});
test('admin queries without a branch filter are denied', async () => {
  await assertFails(getDocs(collection(branchAdmin(), 'daily_prize_winners')));
  await assertFails(getDocs(collection(branchAdmin(), 'spin_history')));
});
test('both super admins read any branch', async () => {
  for (const db of [superAdmin(), secondSuperAdmin()]) {
    await assertSucceeds(getDocs(byBranch(db, 'daily_prize_winners', 'b2')));
    await assertSucceeds(getDocs(byBranch(db, 'spin_history', 'b2')));
    await assertSucceeds(getDoc(doc(db, 'spin_settings/b2')));
  }
});
test('members cannot read spin settings, history or eligibility', async () => {
  for (const db of [pinMember(), emailMember()]) {
    await assertFails(getDoc(doc(db, 'spin_settings/b1')));
    await assertFails(getDoc(doc(db, `spin_history/${TRADE_ID}`)));
    await assertFails(getDoc(doc(db, `spin_eligibility/${TRADE_ID}`)));
  }
});
test('signed-in member reads own group result only', async () => {
  await assertSucceeds(getDoc(doc(emailMember(), `spin_results/${TRADE_ID}`)));
  await assertFails(getDoc(doc(emailMember(), `spin_results/b1_professional_${DATE}`)));
  await assertSucceeds(getDoc(doc(as('eng1'), `spin_results/b1_professional_${DATE}`)));
  await assertFails(getDoc(doc(emailMember(), `spin_results/b2_trade_${DATE}`)));
});

// ── Festival calendar ──────────────────────────────────────────────────────
test('anyone reads the published festival calendar; nobody writes it', async () => {
  await assertSucceeds(getDoc(doc(pinMember(), 'festival_published/2027')));
  await assertFails(setDoc(doc(superAdmin(), 'festival_published/2027'), { year: 2027 }));
  await assertFails(setDoc(doc(pinMember(), 'festival_published/2027'), { year: 2027 }));
});
test('festival drafts and delivery logs are server-only', async () => {
  await assertFails(getDoc(doc(superAdmin(), 'festival_drafts/2027')));
  await assertFails(setDoc(doc(superAdmin(), 'festival_drafts/2027'), { status: 'draft' }));
  await assertFails(getDoc(doc(superAdmin(), 'festival_notification_logs/x')));
});
