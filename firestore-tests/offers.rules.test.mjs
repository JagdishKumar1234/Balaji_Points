// Firestore rules tests for `offers`: every branch shows the same offers, so
// only a super admin adds, changes or deletes them, and no offer may belong
// to a single branch.
// Run:  npx -y firebase-tools@14.9.0 emulators:exec --only firestore \
//         --project demo-balaji-rules "node --test offers.rules.test.mjs"
import { readFileSync } from 'node:fs';
import { test, before, after, beforeEach } from 'node:test';
import {
  initializeTestEnvironment,
  assertSucceeds,
  assertFails,
} from '@firebase/rules-unit-testing';
import {
  doc, getDoc, getDocs, collection, setDoc, updateDoc, deleteDoc,
} from 'firebase/firestore';

const SUPER_EMAIL = 'aaijitechstudio@gmail.com';
const STORE_OWNER_EMAIL = 'sribalajihardwares1008@gmail.com';
let env;

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-balaji-rules',
    firestore: { rules: readFileSync('../firestore.rules', 'utf8') },
  });
});
after(async () => env.cleanup());

beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'users/sa'), { role: 'super_admin', email: SUPER_EMAIL });
    await setDoc(doc(db, 'users/owner'), { role: 'super_admin', email: STORE_OWNER_EMAIL });
    await setDoc(doc(db, 'users/admin1'), { role: 'admin', branchId: 'b1' });
    await setDoc(doc(db, 'users/m1'), { role: 'carpenter', branchId: 'b1' });
    await setDoc(doc(db, 'offers/shared'), offer());
  });
});

const offer = (over = {}) => ({
  title: 'Honda Activa (Gold)', description: 'Gold reward', points: 12000,
  isActive: true, bannerUrl: '', sortOrder: 1, ...over,
});

const superAdmin = () =>
  env.authenticatedContext('sa', { email: SUPER_EMAIL, email_verified: true }).firestore();
const storeOwner = () =>
  env.authenticatedContext('owner', { email: STORE_OWNER_EMAIL, email_verified: true }).firestore();
const branchAdmin = () => env.authenticatedContext('admin1', {}).firestore();
const member = () => env.authenticatedContext('m1', {}).firestore();
const guest = () => env.unauthenticatedContext().firestore();

test('anyone can read offers, even before login', async () => {
  await assertSucceeds(getDocs(collection(guest(), 'offers')));
  await assertSucceeds(getDoc(doc(member(), 'offers/shared')));
});

test('both super admins can add, change, reorder and delete offers', async () => {
  for (const db of [superAdmin(), storeOwner()]) {
    await assertSucceeds(setDoc(doc(db, 'offers/new'), offer({ title: 'Tata Aeris' })));
    await assertSucceeds(updateDoc(doc(db, 'offers/new'), { points: 65000 }));
    await assertSucceeds(updateDoc(doc(db, 'offers/shared'), { sortOrder: 2 }));
    await assertSucceeds(deleteDoc(doc(db, 'offers/new')));
  }
});

test('an offer can never belong to one branch', async () => {
  await assertFails(setDoc(doc(superAdmin(), 'offers/b'), offer({ branchId: 'b1' })));
  await assertFails(updateDoc(doc(superAdmin(), 'offers/shared'), { branchId: 'b1' }));
  // An empty branch means "every branch".
  await assertSucceeds(setDoc(doc(superAdmin(), 'offers/e'), offer({ branchId: '' })));
});

test('an offer still needs its title, description, points and active flag', async () => {
  const { description, ...noDescription } = offer();
  await assertFails(setDoc(doc(superAdmin(), 'offers/x'), noDescription));
});

for (const [who, db] of [
  ['a branch admin', branchAdmin],
  ['a member', member],
  ['a signed-out user', guest],
]) {
  test(`${who} cannot add, change or delete offers`, async () => {
    await assertFails(setDoc(doc(db(), 'offers/new'), offer()));
    await assertFails(setDoc(doc(db(), 'offers/new2'), offer({ branchId: 'b1' })));
    await assertFails(updateDoc(doc(db(), 'offers/shared'), { points: 1 }));
    await assertFails(updateDoc(doc(db(), 'offers/shared'), { sortOrder: 9 }));
    await assertFails(deleteDoc(doc(db(), 'offers/shared')));
  });
}

test('an unverified email on a super admin profile is refused', async () => {
  const db = env.authenticatedContext('sa', { email: SUPER_EMAIL, email_verified: false }).firestore();
  await assertFails(setDoc(doc(db, 'offers/new'), offer()));
});
