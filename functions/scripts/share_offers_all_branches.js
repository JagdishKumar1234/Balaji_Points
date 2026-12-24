// Makes every branch show the same offers.
//
// The offers of <sourceBranchId> become shared offers (their branch is
// removed, so every branch's members see them, in the same order). Offers
// that other branches hold as copies of those (same title) are deleted with
// their own banner files. Any other branch-only offer is listed and left
// alone; the app no longer shows offers that have a branch.
//
// Dry run by default: prints what it would do and changes nothing.
//
//   node scripts/share_offers_all_branches.js <sourceBranchId> [--apply]
const admin = require("firebase-admin");
const {FieldValue} = require("firebase-admin/firestore");

/**
 * Storage path inside a Firebase download URL, or null.
 * @param {string} url download URL
 * @return {?string} object path
 */
function storagePath(url) {
  const m = /\/o\/([^?]+)/.exec(url || "");
  return m ? decodeURIComponent(m[1]) : null;
}

const norm = (t) => String(t || "").trim().toLowerCase();

async function main() {
  const [source, ...flags] = process.argv.slice(2);
  if (!source || source.startsWith("--")) {
    throw new Error("Usage: share_offers_all_branches.js <sourceBranchId> [--apply]");
  }
  const apply = flags.includes("--apply");

  admin.initializeApp({projectId: "balajipoints",
    storageBucket: "balajipoints.firebasestorage.app"});
  const db = admin.firestore();
  const bucket = admin.storage().bucket();

  const branch = await db.doc(`branches/${source}`).get();
  if (!branch.exists) throw new Error(`Branch ${source} not found`);
  console.log(`Source: ${branch.data().name} (${source})`);
  console.log(`Mode:   ${apply ? "APPLY" : "dry run (add --apply to change)"}\n`);

  const all = (await db.collection("offers").get()).docs;
  const branchOf = (d) => String(d.data().branchId || "").trim();
  const sourceOffers = all.filter((d) => branchOf(d) === source)
      .sort((a, b) => (a.data().sortOrder || 0) - (b.data().sortOrder || 0));
  const alreadyShared = all.filter((d) => branchOf(d) === "");
  if (sourceOffers.length === 0) {
    throw new Error(`${source} has no offers to share`);
  }

  // 1. The source branch's offers become shared, numbered 1, 2, 3...
  console.log("Share with every branch:");
  const sharedTitles = new Set(alreadyShared.map((d) => norm(d.data().title)));
  const keptBanners = new Set();
  let order = alreadyShared.length;
  for (const d of sourceOffers) {
    const o = d.data();
    if (sharedTitles.has(norm(o.title))) {
      throw new Error(`"${o.title}" is already shared; resolve it by hand first`);
    }
    order += 1;
    sharedTitles.add(norm(o.title));
    keptBanners.add(storagePath(o.bannerUrl));
    console.log(`  ${order}. ${o.title}  target ${o.points}  ${d.id}`);
    if (apply) {
      await d.ref.update({
        branchId: FieldValue.delete(),
        sortOrder: order,
        sharedAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
    }
  }

  // 2. Other branches' copies of those offers go, with their own banners.
  console.log("\nDelete copies held by other branches:");
  let deleted = 0;
  const leftOver = [];
  for (const d of all) {
    const b = branchOf(d);
    if (b === "" || b === source) continue;
    const o = d.data();
    if (!sharedTitles.has(norm(o.title))) {
      leftOver.push(`${b}: ${o.title} (${d.id})`);
      continue;
    }
    const banner = storagePath(o.bannerUrl);
    const deleteBanner = banner && !keptBanners.has(banner);
    console.log(`  ${b}: ${o.title}  ${d.id}` +
      (deleteBanner ? `  + ${banner}` : ""));
    deleted += 1;
    if (!apply) continue;
    if (deleteBanner) {
      await bucket.file(banner).delete({ignoreNotFound: true});
    }
    await d.ref.delete();
  }
  if (deleted === 0) console.log("  (none)");

  if (leftOver.length) {
    console.log("\nLeft alone (branch-only, no shared match; the app hides them):");
    for (const l of leftOver) console.log(`  ${l}`);
  }
  console.log(`\n${apply ? "Done" : "Would do"}: ${sourceOffers.length} shared, ` +
    `${deleted} copies deleted, ${leftOver.length} left alone.`);
}

main().then(() => process.exit(0)).catch((e) => {
  console.error(e.message || e);
  process.exit(1);
});
