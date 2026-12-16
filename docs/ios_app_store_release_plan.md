# iOS App Store release plan — Balaji Points

Prepared 2026-12-12 on branch `v1.1.6`. Proposed first iOS version: **1.1.6 (39)**.
Rules checked against Apple's live pages on 2026-12-12 (App Review Guidelines
"Last Updated: October 16, 2026", and the App Store Connect screenshot
specifications).

---

## 1. At a glance

| Area | State |
|---|---|
| App code (Flutter) | Builds for iOS. **2026-12-12:** the Apple-only gaps that code can fix are fixed (section 3, B1–B11 except B9). Not committed yet. |
| Apple Developer account | Team `QCCV3BM4FV` ("Jagdish Kumar", **individual**) is set in Xcode. Its development certificate on this Mac **expired Feb 2025**. No distribution certificate is on this Mac. |
| Firebase iOS app | Exists: `1:53571317085:ios:4149180898927b5f158cb4`, bundle ID **`com.balaji.points`**. |
| Xcode bundle ID | Changed to **`com.balaji.points`** on 2026-12-12 (working tree, not committed yet), which matches Firebase. A `flutter build ios --release` with it succeeded the same night. |
| Push notifications on iOS | Project side done 2026-12-12 (`Runner.entitlements` with `aps-environment`). **Still needed (you):** Push on the App ID and the APNs key uploaded to Firebase (section 2, item 5). |
| Force-update config (live) | Safe: `iosMinimumVersion 1.0.12`, `iosForceUpdate false`, `iosUpdateUrl` empty. |
| Screenshots | **Done 2026-12-12:** 10 each for iPhone 6.9", iPhone 6.3" and iPad 13" in `docs/app_store_screenshots/` (section 6). Apple scales these for the smaller sizes. |

---

## 2. Information and access I need from you

Tick each one off. Items marked **Decide** are your call.

| # | What | Why | Notes |
|---|---|---|---|
| 1 | **Apple Developer Program membership** is active (US$99 a year; Apple shows the local price in rupees) | Needed to publish | Team `QCCV3BM4FV` is enrolled as an individual. Check at developer.apple.com/account → Membership. |
| 2 | **Decide: seller name** | The App Store shows the account holder as the seller | Individual account → seller shows **"Jagdish Kumar"**. To show **"Balaji Points"**, enroll as an **organization**. That needs a legal entity plus a **D-U-N-S number** (free; can take 1–2 weeks). The account can be migrated later, but the first listing shows whatever is active on submit day. |
| 3 | Apple ID with **Account Holder or Admin** role in App Store Connect | To create the app record, certificates and keys | Add me / your Mac's Xcode account under Xcode → Settings → Accounts. |
| 4 | **Decide: bundle ID** | Must be unique and matches Firebase | Recommend **`com.balaji.points`** (same as Android and the existing Firebase iOS app). Confirm it is free in Certificates, IDs & Profiles. |
| 5 | **APNs Authentication Key (.p8)** + its Key ID + Team ID | Push notifications on iPhone | Create once at developer.apple.com → Keys → "+" → Apple Push Notifications service. Upload to Firebase Console → Project settings → Cloud Messaging → Apple app configuration. Keep the .p8 file safe (download is one-time). |
| 6 | **Demo accounts for App Review** (live data) | Guideline 2.1: apps with login must give a working demo login | **Provided 2026-12-12:** E Road carpenter **9758888477** and E Road admin **9600609121** (Login with PIN). PINs are **not** kept in this repo; type them into App Store Connect → App Review Information → Sign-in required. **Set up 2026-12-12:** 9758888477 is now "Demo Member" (carpenter, E Road, approved, monogram profile photo so Add Bill is not blocked) with a new PIN, given to the owner in chat. No bills or points were added, so live reports stay clean. Log in once on a phone before submitting. Tell E Road staff to reject any bill from Demo Member during review. Keep the account while the app is on the App Store: every update is reviewed with it again. |
| 7 | **Public privacy policy URL** | Required in metadata and inside the app (5.1.1(i)) | **`https://balajipoints.web.app/privacy`** once the page is on Hosting. Built 2026-12-12: `web/privacy.html` is made from the in-app policy (`dart run tool/legal_web_pages.dart`; `test/legal_web_pages_test.dart` fails if they drift). **Live since 2026-12-12.** |
| 8 | **Support URL** | Required field | **`https://balajipoints.web.app/support`** once on Hosting. Built 2026-12-12: `web/support.html` (email, both phones, Forgot PIN, Delete my account, privacy link). **Live since 2026-12-12.** |
| 9 | **App Review contact** | Required field | First name, last name, phone and email Apple can call during review. |
| 10 | **Decide: iPad** | Supporting iPad requires iPad screenshots and iPad-friendly layouts | The project targets iPhone **and** iPad (`TARGETED_DEVICE_FAMILY = 1,2`). iPad 13" screenshots are captured (section 6). Recommend keeping iPad. |
| 11 | **Decide: countries** | Availability | Recommend **India only** at first. |
| 12 | **Decide: languages** | Store listing languages | English first. The app also has Hindi and Tamil. Add a Hindi listing if wanted; check whether Tamil is offered in App Store Connect when you create the listing. |

Not needed: a paid-apps agreement, bank or tax forms. The app is free with no in-app purchases (rewards are physical goods redeemed at the store, which 3.1.3(e) keeps outside In-App Purchase).

---

## 3. Blockers in the app (fix before the first upload)

| # | Apple rule | Problem found | Fix |
|---|---|---|---|
| **B1** ✅ | 5.1.1(v): "If your app supports account creation, you must also offer account deletion within the app." | Members can sign up in the app (Register, Google), but only an **admin** can delete a member. There is no self-delete. | Add **Profile → Delete my account**, with a Yes/No confirm and clear text on what is deleted and when. It must start in the app; email or phone is not enough. Server side: reuse `deleteMemberAccount`, which is built but not deployed, with a "self" path. **Done 2026-12-12:** Profile → Account → **Delete my account** (Yes/No; PIN members re-enter the PIN). New callable `deleteMyAccount` (members only, PIN lockout, deletes profile, points, history, redemptions, bills, sign-in). Tested on emulators (20/20). **Deployed 2026-12-12** (with the refactored `deleteMemberAccount`). Privacy policy updated to say so. |
| **B2** ✅ | 4.8 Login Services | The login screen offers **Google Sign-In** for creating a member account. Then **Sign in with Apple** (or an equivalent) is required. On iOS, Google Sign-In is also **not configured**: no `GIDClientID` or URL scheme in `Info.plist`, so tapping it fails. | **Recommended:** hide the Google button on iOS. Members use phone + PIN; admins use email + password. Then 4.8 does not apply. Otherwise add Sign in with Apple **and** configure Google for iOS. **Done:** the Google button is hidden on iOS (web and Android keep it). |
| **B3** ✅ | Crash on Face ID devices | `local_auth` is used (biometric login) but `NSFaceIDUsageDescription` is missing from `Info.plist`. iOS kills the app when Face ID is requested. | Add `NSFaceIDUsageDescription` ("Use Face ID to sign in to Balaji Points quickly."). **Done.** |
| **B4** ✅ code · ⏳ wording | 5.3.1 / 5.3.2: contests must be run by the developer; official rules must be **in the app** and say **Apple is not a sponsor** | The **Daily Spin / lucky draw** gives real prizes. No rules or Apple disclaimer exist in the app. | Add a "Lucky draw rules" sheet on the spin screens (who qualifies, how winners are picked, prizes, how to claim) ending with: "Apple is not a sponsor of, and is not involved in, this lucky draw." **Done:** members open it from **Home → daily winner card → Draw rules** (en/hi/ta). **You:** confirm the wording matches how the stores really run the draw. |
| **B5** ✅ | Firebase / push | Xcode bundle ID was `com.balaji.balajiPoints`, not the Firebase iOS app's `com.balaji.points`. | **Done 2026-12-12** in the working tree: Runner is now `com.balaji.points`. Commit it with the other iOS changes. The unit-test target is still `com.balaji.balajiPoints.RunnerTests`: harmless (it is never uploaded), but rename it to `com.balaji.points.RunnerTests` for tidiness. **Renamed 2026-12-12.** |
| **B6** ✅ project · ⏳ you | Push notifications | No Push Notifications capability, no `Runner.entitlements`, no APNs key in Firebase. | Xcode → Runner → Signing & Capabilities → **+ Push Notifications** (creates `aps-environment`). Background Modes are already on (fetch, remote-notification). Upload the APNs key (section 2, item 5). Test on a real iPhone. The simulator cannot receive FCM pushes. **Done in the project:** `ios/Runner/Runner.entitlements` (`aps-environment`) is linked in all three Runner configs. Xcode switches it to production when archiving. **You:** Push on the App ID, APNs key to Firebase, real-iPhone test. |
| **B7** ✅ | Build settings | `IPHONEOS_DEPLOYMENT_TARGET = 13.0` in Xcode but the Podfile says 15.0 (Firebase 12 needs 15). | Set Runner to **15.0**. **Done.** |
| **B8** ✅ | Export compliance | Not declared, so App Store Connect asks on every build. | Add `ITSAppUsesNonExemptEncryption = NO` to `Info.plist` (the app only uses standard HTTPS). **Done.** |
| **B9** | Signing | Development certificate expired; no Apple Distribution certificate. | With Xcode's automatic signing and the account added, Xcode creates both when you archive. |
| **B10** ✅ | iPad multitasking | `Info.plist` was edited on 2026-12-12 (likely in Xcode, not by me) to **portrait only**, and the iPad orientation list was removed. | If the upload is rejected with "iPad Multitasking support requires these orientations…", either restore all four iPad orientations or add `UIRequiresFullScreen = YES`. Check this at the first upload. **Done:** all four iPad orientations restored; iPhone stays portrait. |
| **B11** ✅ | Trademarks (5.2.1) and the 5.3 rules | Live offers include **"Apple 18 Pro Max"** and **"Apple iPhone Duo"** as rewards. Apple products as contest prizes draw extra review attention. | Keep Apple-product rewards out of screenshots and store text (done in section 6). Where they appear in the app, add "Apple is not a sponsor…" (same text as B4). **Done:** any offer that names Apple, iPhone, iPad, MacBook or AirPods shows that line in its details. |

Smaller checks (not blockers):

- **Privacy manifest:** Firebase and the Flutter plugins ship their own `PrivacyInfo.xcprivacy`. After the first upload, read Apple's email for any "Missing API declaration" warning and add an app-level manifest if asked.
- **App icon:** `AppIcon.appiconset` uses a single 1024×1024 `appstore.png`. Confirm it has **no transparency** (Apple rejects alpha in the app icon).
- **`CFBundleName`** is `balaji_points`. The home-screen name comes from `CFBundleDisplayName` = "Balaji Points", which is correct. Optional tidy-up only.
- **Firebase plist:** `ios/Runner/GoogleService-Info.plist` is not added to the Xcode target. The app uses `firebase_options.dart`, which is fine. If Google Sign-In is kept, its `REVERSED_CLIENT_ID` is needed as a URL scheme.

---

## 4. App Store Connect listing (drafts)

| Field | Limit | Draft |
|---|---|---|
| App name | 30 | **Balaji Points** (if taken: "Balaji Points Rewards") |
| Subtitle | 30 | **Rewards for carpenters & pros** |
| Primary category | | **Business** (Xcode already has `public.app-category.business`) |
| Secondary category | | Shopping |
| Price | | Free |
| Copyright | | 2026 Balaji Points |
| Privacy policy URL | | see section 2, item 7 |
| Support URL | | see section 2, item 8 |
| Marketing URL | optional | https://balajipoints.web.app |

**Promotional text (170):**
> Earn Balaji Points on every bill at Sri Balaji stores. Track your points, win the daily lucky draw and browse product catalogs, all in one place.

**Keywords (100, comma-separated, no spaces):**
> carpenter,rewards,loyalty,points,plywood,hardware,laminates,doors,catalog,architect,interior,engineer

(No competitor or brand names. The app name is already indexed, so "Balaji" is not repeated.)

**Description (4000):**
> Balaji Points is the rewards app for carpenters, interior designers, architects and engineers who buy from Sri Balaji Plywood and Hardware stores.
>
> EARN POINTS ON EVERY BILL
> Add your bill with a photo. Your branch checks it, and the points reach your wallet.
>
> TRACK YOUR WALLET
> See every bill, its status and the points you earned.
>
> DAILY LUCKY DRAW
> Members with a bill approved that day join the branch's daily draw for tool prizes.
>
> LEADERBOARD AND REWARDS
> See your rank in your branch and the rewards you are working towards.
>
> PRODUCT CATALOGS
> Browse laminates, doors, plywood, hardware and more, with zoom.
>
> FIND A STORE
> See every branch with address, phone and directions. No login needed.
>
> Available in English, Hindi and Tamil.
>
> Support: aaijitechstudio@gmail.com · 96807 77735 · 89470 38661

**Age rating questionnaire (suggested answers):** no violence, sexual content, profanity, drugs, horror or medical content. No unrestricted web browsing. No user-to-user chat. **Contests: Yes** (free daily lucky draw, no payment). Gambling: No. Let App Store Connect calculate the rating.

**App Privacy ("nutrition label") — data linked to the user, not used for tracking:**

| Apple data type | Why the app collects it |
|---|---|
| Contact Info → Name, Phone Number, Email Address | Account, login, branch contact |
| User Content → Photos | Bill photos, profile photo |
| User Content → Customer Support | Report an issue, Contact Us enquiries |
| Purchases → Purchase History | Bill amounts used to award points |
| Identifiers → User ID | Account ID (phone / Firebase UID) |
| Identifiers → Device ID | Firebase Analytics / Crashlytics installation IDs |
| Usage Data → Product Interaction | Firebase Analytics |
| Diagnostics → Crash Data, Performance Data | Firebase Crashlytics |

Tracking: **No** (no ads, no cross-app tracking, no ATT prompt).

**App Review notes:** superseded on 2026-12-13 by `docs/app_review_reply.md` (the full answer to Apple's 2.1 request; paste it into Notes). The older template below says "Explore as guest"; the button is "Continue as guest".
```
Balaji Points is a loyalty app for customers (carpenters, interior designers,
architects, engineers) of Sri Balaji Plywood and Hardware stores in Tamil Nadu.

Demo member login (Login with PIN):
  Phone: 9758888477
  PIN:   <type the PIN here, not in the repo>

Demo branch admin login (Login with PIN) - approves bills, runs the draw:
  Phone: 9600609121
  PIN:   <type the PIN here, not in the repo>

Without login: tap "Explore as guest" on the login screen to see catalogs,
branches, careers and the contact form.

Points are earned on purchases made in our physical stores; rewards are
physical goods given at the store, so no in-app purchase is involved.
The daily lucky draw is free, run by us, and its rules are on the Home
screen: tap "Draw rules" on the daily winner card.
Apple is not a sponsor of the draw.

Account deletion: Profile > Delete my account.
```

---

## 5. Step-by-step deployment plan

**Phase 0 — Decisions and access (you)**
1. Confirm the Apple Developer membership is active. Choose individual or organization (section 2, item 2).
2. Confirm the bundle ID `com.balaji.points`.
3. Add the Apple ID to Xcode → Settings → Accounts.

**Phase 1 — App fixes (code, on `v1.1.6`)**
1. B1 member self-delete (app + Cloud Function, deployed **before** review).
2. B2 hide Google Sign-In on iOS.
3. B3 Face ID text, B7 deployment target 15.0, B8 encryption flag.
4. B4 lucky draw rules + Apple disclaimer.
5. B5 bundle ID, B6 Push capability.
6. Static `web/privacy.html` and `web/support.html` (built 2026-12-12), **live since 2026-12-12**. They were added to the live Hosting version on their own (clone of the live version + 2 files), so the web app stayed at **1.1.3 (35)**. Redeploying the whole web app from this branch later keeps them, because `flutter build web` copies `web/*.html`.
7. Run all tests, then check on a real iPhone: login, add bill with camera, catalogs, spin, push.

**Phase 2 — Apple setup (developer.apple.com)**
1. Register App ID `com.balaji.points` with **Push Notifications** on.
2. Create the APNs key (.p8). Upload it to Firebase Cloud Messaging.
3. Xcode creates the Apple Distribution certificate and profile automatically on first archive.

**Phase 3 — App Store Connect record**
1. My Apps → "+" → New App: iOS, name, primary language English, bundle ID, SKU `balaji-points-ios`.
2. Fill in section 4: listing, privacy label, age rating, review notes, URLs.
3. Upload the screenshots from section 6.
4. Pricing: Free. Availability: India.

**Phase 4 — Build and upload**
```bash
flutter clean && flutter pub get
cd ios && LANG=en_US.UTF-8 pod install --repo-update && cd ..
flutter build ipa --release --build-name 1.1.6 --build-number 39
# Upload build/ios/ipa/*.ipa with the Transporter app, or open
# build/ios/archive/Runner.xcarchive in Xcode → Distribute App → App Store Connect.
```
Notes from this Mac: run `pod install` with `LANG=en_US.UTF-8` (CocoaPods otherwise fails with "Unicode Normalization not appropriate for ASCII-8BIT"). The CocoaPods CDN sometimes fails here with "HTTP2 framing layer"; just retry.

**Phase 5 — TestFlight (internal)**
1. Add yourself and the store team as internal testers. No review is needed for internal testing.
2. Test on at least one iPhone and one iPad: login, PIN, Face ID, add bill (camera + gallery), wallet, catalogs (large PDFs), spin, push (approve a bill → push arrives), report issue, delete account (on a throwaway account).

**Phase 6 — Submit for review**
1. Create the demo account in live data (section 2, item 6) and test it once.
2. Select the build, answer export compliance (handled by B8), and submit.
3. Review usually takes 1–3 days. Answer any rejection in Resolution Center.

**Phase 7 — After approval**
1. Release manually (recommended for the first release).
2. Set `app_config/version`: `iosLatestVersion 1.1.6`, `iosUpdateUrl https://apps.apple.com/app/id<APP_ID>`. Keep `iosForceUpdate false` and the minimum at 1.0.12 for now. Raise the minimum only once most iPhone users have updated (same rule as Android).
3. Add the App Store link next to the Play Store link (website, WhatsApp messages).
4. Watch Crashlytics for iOS crashes in the first week.

---

## 6. Screenshots

### 6.1 Apple's current size rules (checked 2026-12-12)

| Size class (Apple's name) | Example devices | Accepted portrait sizes | Required? | Ours |
|---|---|---|---|---|
| iPhone, Dynamic Island, **large** | 17 Pro Max, 16 Pro Max, Air | 1320×2868, 1290×2796, 1260×2736 | Provide this **or** Face ID large | ✅ 1320×2868 (10) |
| iPhone, Face ID, large (6.5") | 14 Plus, 11 Pro Max | 1284×2778, 1242×2688 | Only if Dynamic Island large is missing | not needed |
| iPhone, Dynamic Island, **medium** | 17 Pro, 17, 16 | 1206×2622, 1179×2556 | **REQUIRED** (at least one) | ✅ 1206×2622 (10) |
| iPhone, Face ID, medium | 16e, 14, 13 | 1170×2532, 1125×2436, 1080×2340 | No (scaled from Dynamic Island medium) | scaled by Apple |
| iPhone, Home Button | SE (3rd gen), 8 | 750×1334 | No | scaled by Apple |
| iPad **13"** | iPad Pro M5/M4, iPad Air 13" | 2064×2752, 2048×2732 | **REQUIRED** if the app runs on iPad | ✅ 2064×2752 (10) |
| iPad 11" | iPad Pro 11", Air 11", iPad (A16), mini | 1668×2420, 1668×2388, 1640×2360, 1488×2266, 1512×2316 | No (scaled from 13") | scaled by Apple |
| iPhone Duo (outer / inner) | iPhone Duo | 1398×2034 / 2007×2853 | Not yet. Required from **April 2027** for apps built with the iOS 27.1 SDK | not needed now |

Rules every screenshot follows:
- `.png`, **no alpha channel / transparency**, exact pixel size from the table, portrait.
- 1 to 10 per size class. The **first 3** are the ones people see in **App Store search results**, so the strongest screens go first.
- Shows the **app in use** (2.3.3), not just the splash or login screen.
- No Android or Google Play imagery or words (2.3.10). No prices (2.3.7).
- No Apple-product rewards (B11). No real member names, phones or bills: every screenshot uses **fictional demo members** on a local test copy of Firebase. Real branches, catalogs and offers are used so the screens look like the real app.
- Clean status bar: 9:41, full battery, full signal.

### 6.2 What was captured (2026-12-12)

Upload-ready files are in `docs/app_store_screenshots/`, already numbered in
upload order. Upload each folder to its size class in App Store Connect →
the app → iOS App → version 1.1.6 → Previews and Screenshots:

| Folder | Simulator | App Store Connect slot |
|---|---|---|
| `iphone_6_9/` | iPhone 17 Pro Max (iOS 26.3) | iPhone 6.9" display |
| `iphone_6_3/` | iPhone 17 Pro (iOS 26.3) | iPhone 6.3" display |
| `ipad_13/` | iPad Pro 13-inch (M5) (iOS 26.3) | iPad 13" display |

All 30 are PNG, RGB with no alpha, at the exact sizes in 6.1.

### 6.2a Framed marketing set (upload these)

`docs/app_store_screenshots_framed/` has the same 30 screens inside iPhone
and iPad frames, on the app's navy and gold, with a short headline above
each (Nunito, the app's font). Same folders, file names and pixel sizes as
the plain set, RGB with no alpha: upload these instead of the plain ones.

Slides 1–3 share one continuous background (a gold wave that runs across
all three), because App Store search results show the first three side by
side; they read as one banner there. See
`docs/app_store_screenshots_framed/_previews/` for how each size looks in
search. **Do not upload the previews.**

| # | Headline (iPhone) | Headline (iPad, where different) |
|---|---|---|
| 1 | Earn points on every bill | |
| 2 | Browse every catalog | |
| 3 | Track every bill | |
| 4 | Zoom into every page | |
| 5 | Win the daily lucky draw | |
| 6 | Add a bill in seconds | Explore without signing in |
| 7 | Never miss an update | Add a bill in seconds |
| 8 | Built for store teams | Built for store teams |
| 9 | Find any member fast | Never miss an update |
| 10 | Find a store near you | Your account in one place |

The frames are drawn by the script (not Apple's product images). To change
a headline, edit `CAPTIONS` in `tool/appstore_marketing.py` and run
`python3 tool/appstore_marketing.py` (needs Pillow; about 2 minutes).

### 6.3 Order

| # | iPhone (both sizes) | iPad 13" |
|---|---|---|
| 1 | Home: points card, rank, Add Bill, offers | Home |
| 2 | Catalogs | Catalogs |
| 3 | Wallet: totals and bill history | Wallet |
| 4 | Catalog reader (Kan-B Avatar Series) | Catalog reader |
| 5 | Home lower: today's draw winner, your rank, leaderboard | Home lower |
| 6 | Add Bill form | Guest home (no login) |
| 7 | Notifications | Add Bill form |
| 8 | Branch admin dashboard | Branch admin dashboard |
| 9 | Branch admin member search | Notifications |
| 10 | Our branches (guest) | Profile |

Not used: `/daily-spin`. It is an old "spin and win points" screen that no
menu or button opens. Members see the draw as the "Today's winner" card on
Home (shot 5). Leave it out of screenshots and review notes, or delete the
route.

Known small details: the iPad shots show iPadOS 26's window-resize mark in
the bottom-right corner (drawn by the system), and the date in the iPad
status bar is the capture date.

### 6.4 Taking them again

Needed after any visible change to these screens. About 5 minutes a device
once the first build (about 25 minutes, cold) is done.

```bash
# 1. Local Firebase copy (Node 22), in its own terminal:
firebase emulators:start --only auth,firestore,storage --project balajipoints
# 2. Demo data (fictional members; copies public branches/catalogs/offers):
cd functions && FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 \
  FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:9099 \
  FIREBASE_STORAGE_EMULATOR_HOST=127.0.0.1:9199 \
  node scripts/appstore_screenshot_seed.js && cd ..
# 3. One device at a time (they share one build folder):
tool/appstore_screenshots.sh "iPhone 17 Pro Max" build/appstore_raw/iphone_6_9
tool/appstore_screenshots.sh "iPhone 17 Pro" build/appstore_raw/iphone_6_3
tool/appstore_screenshots.sh "iPad Pro 13-inch (M5)" build/appstore_raw/ipad_13
# 4. Check sizes, drop alpha, number them (needs Pillow):
python3 tool/appstore_screenshots_finish.py build/appstore_raw
# 5. Frames and headlines:
python3 tool/appstore_marketing.py
```

If a "Would like to send you notifications" box shows in a shot, it is left
over from an earlier run on that simulator: `xcrun simctl shutdown <device>`
and run again. Screenshot runs never ask for notification permission.
