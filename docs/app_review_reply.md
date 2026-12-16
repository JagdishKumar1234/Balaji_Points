# App Review reply — Guideline 2.1 Information Needed

Apple asked for this on 2026-12-13 (version 1.1.6 (39)). The answer goes
with **build 1.1.6 (40)**, which adds Delete my account to the "Request
sent" / "Waiting for approval" screen.

Order of work:

1. Upload build **1.1.6 (40)** and select it in version 1.1.6 (replacing 39).
2. Paste the text between the lines into **both** places:
   - App Store Connect → the app → App Review → the 1.1.6 submission →
     Messages → Reply (attach the video here).
   - App Store Connect → the app → version 1.1.6 → App Review Information →
     **Notes** (also attach the video in the **Attachment** box there).
     Keep it there for every future version.
3. Press **Resubmit to App Review**.

The video: `build/review_video/balaji_points_app_review.mp4`, recorded on
the iOS Simulator by `tool/appstore_review_video.sh` (see the end of this
file). Apple asked for a physical device, so the reply says plainly that
this one is from the Simulator. If Apple asks again, record on an iPhone
with the checklist at the end.

Type the two PINs in App Store Connect only. Never write them in this file.
The text below is about 3,400 characters with the PINs typed in; the
Notes box allows 4,000.

---

```
Hello App Review team,

Thank you. Our answers are below and the screen recording is attached. We also uploaded build 1.1.6 (40), which adds Delete my account to the "Request sent" and "Waiting for approval" screens, so a new account can be deleted even before it is approved.

1. SCREEN RECORDING
Recorded on the iOS Simulator (iPhone 16 Pro Max, iOS 26.3) with build 1.1.6 (40), on a test copy of our servers with sample data, so no real customer appears. Photos are sample images, as the Simulator has no camera. It starts at app launch and shows: guest browsing, creating an account, the "Request sent" screen, the branch admin approving it, the new member signing in, adding a profile photo and a bill, wallet, catalogs, notifications, the lucky draw rules, Report an issue and Delete my account. If you need a recording from a physical iPhone, please tell us.

2. PURPOSE AND AUDIENCE
Balaji Points is the loyalty app of Sri Balaji Plywood & Hardware, a building-materials retailer with branches in Tamil Nadu, India. It is for carpenters, interior designers, architects and engineers who buy from our stores. A member uploads a photo of each bill, the branch checks it, and points go to the member's wallet. Members also see their branch rank, a free daily lucky draw for tool prizes, product catalogs and our branches. Anyone can browse as a guest or create an account. Our branch staff use the same app, with a staff login, to approve accounts and bills.

3. HOW TO USE IT
Member: tap "Login with PIN". Phone 9758888477, PIN ____
Branch admin (staff): tap "Login with PIN". Phone 9600609121, PIN ____
No login: tap "Continue as guest" (catalogs, branches, contact form).
Member: Home > Add Bill; Wallet; Catalogs; Notifications; Home > Today's Winner > Draw rules; Profile > Report an issue; Profile > Delete my account.
Branch admin: Pending Bills; Account requests (approve or reject).
A new account can sign in only after its branch approves it, so please use the demo logins. You may delete the demo member; we will recreate it.

4. EXTERNAL SERVICES
Firebase (Google): Authentication, Cloud Firestore, Cloud Storage (bill, profile and catalog files), Cloud Functions (sign-in, points, account deletion), Cloud Messaging with APNs (notifications), Analytics and Crashlytics (usage and crash reports), Hosting (privacy and support pages). The app also opens Maps, Phone, Mail and WhatsApp. No payment, advertising or AI services.

5. REGIONS
The app works the same everywhere. It is offered in India, where our stores are, in English, Hindi and Tamil.

6. REGULATED INDUSTRY AND THIRD-PARTY MATERIAL
Not a regulated industry (no finance, health, gambling or crypto). The catalogs are the manufacturers' own catalogs for brands we sell as their dealer. The daily lucky draw is free to enter and run by us; its rules are in the app and state that Apple is not a sponsor.

7. IN-APP PURCHASE
None. Nothing is sold in the app. Points come from purchases in our stores, and rewards are physical goods given at the store.

USER CONTENT
No chat, posts or comments. Bill photos, issue reports and enquiries go only to the member's branch staff. Other members see only a member's name and points on the branch leaderboard, and the daily winner's name and photo. Branch staff approve every account before it can sign in.

Support: aaijitechstudio@gmail.com, +91 96807 77735
```

---

## Recording on a physical iPhone (if Apple asks again)

Apple wants it on a **real iPhone on the latest iOS**, starting from app
launch. Aim for 3–6 minutes.

**Before you start**

- Update the iPhone to the latest iOS. Install **1.1.6 (39) from TestFlight**
  (the same build that is in review).
- Have a **spare phone number and email** that are not registered yet, for
  the new account. It will be deleted at the end.
- Turn on Do Not Disturb, so personal notifications do not appear.
- Add Screen Recording to Control Center (Settings → Control Center).
- Close Balaji Points fully (swipe it away), so the recording starts with
  the launch.

**Record, in this order**

1. Start Screen Recording, go to the Home Screen, tap **Balaji Points**.
2. **Continue as guest**: open the Catalogs, Branches and Contact tabs. Go back
   to sign in.
3. **Create Account**: name, spare phone, email, password, role Carpenter,
   branch E Road → finish. Show the "Request sent" screen.
4. **Login with PIN** as the branch admin (9600609121) → **Account requests**
   → approve the new account. Show **Pending Bills**. Log out.
5. Sign in as the **new member**.
6. Profile → **Edit Profile** → add a photo (Add Bill needs one).
7. Home → **Add Bill** → take a photo with the camera → submit.
8. **Wallet** (the new bill shows as pending), **Catalogs** (open one,
   zoom), **Notifications**.
9. Home → **Today's Winner** → **Draw rules**.
10. Profile → **Report an issue** (open it; sending is optional).
11. Profile → **Delete my account** → confirm → you are back at sign in.
12. Stop recording.

The test bill is deleted with the account, so E Road staff have nothing to
clean up. If the video is too large to attach, upload it to Google Drive or
YouTube (unlisted, anyone with the link) and put the link in the reply and
in Notes.

**Then:** upload build 1.1.6 (40), update Notes, reply in Messages, and
press **Resubmit to App Review**.

## Making the Simulator video again

`tool/appstore_review_video.sh` uninstalls the app, starts recording, and
runs `integration_test/appstore_review_video_test.dart`, which taps through
the flow at a person's pace on local Firebase emulators with fictional
data (nothing touches live data). Output:
`build/review_video/balaji_points_app_review.mp4`.

The functions emulator needs firebase-tools 15 (firebase-functions v7), and
firebase-tools 15 needs Java 21 for the Firestore emulator. This Mac has an
older Java, so run two emulator sets, both with a throwaway Google key so
nothing can reach live services (a key Google has never seen:
`openssl genrsa 2048` wrapped in a service-account JSON):

```bash
export PATH=$HOME/.nvm/versions/node/v22.15.0/bin:$PATH
export GOOGLE_APPLICATION_CREDENTIALS=/path/to/offline-credentials.json
# 1. Data, sign-in, storage (firebase-tools 14, older Java is fine):
firebase emulators:start --only auth,firestore,storage --project balajipoints
# 2. Functions only (firebase-tools 15), in another terminal, with:
#    firebase.video.json = {"functions":{"source":"functions"},
#      "emulators":{"functions":{"port":5001},"hub":{"port":4401},
#      "logging":{"port":4501},"ui":{"enabled":false},"singleProjectMode":true}}
FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:9099 \
  FIREBASE_STORAGE_EMULATOR_HOST=127.0.0.1:9199 \
  npx -y firebase-tools@15 --config firebase.video.json \
  emulators:start --only functions --project balajipoints
# 3. Seed (functions/), then record:
tool/appstore_review_video.sh "iPhone 16 Pro Max (iOS 26)" build/review_video
```

Firestore triggers (sign-up and bill pushes) do not run in this setup; the
callable functions the video needs (approve, delete) do.

Before recording:

- Reset and re-seed the emulator data each time (the run creates and
  deletes Suresh Babu):
  `curl -X DELETE "http://127.0.0.1:8080/emulator/v1/projects/balajipoints/databases/(default)/documents"`
  and `curl -X DELETE http://127.0.0.1:9099/emulator/v1/projects/balajipoints/accounts`,
  then `node scripts/appstore_screenshot_seed.js` in `functions/`.
- Keep the Mac awake: lid open, screen unlocked, on power. A locked screen
  slows the Simulator to a crawl, and a closed lid on battery puts the Mac
  to sleep mid-run.
- If the Xcode build stalls (Xcode open and indexing the same project),
  reuse the last build instead: `flutter run -d <udid>
  --use-application-binary build/ios/iphonesimulator/Runner.app -t
  integration_test/appstore_review_video_test.dart
  --dart-define=USE_FIREBASE_EMULATORS=true --dart-define=SCREENSHOTS=true`,
  start `xcrun simctl io <udid> recordVideo` once it is attached, then press
  **R** (hot restart) to start the test.

The test ends with "Some tests failed" only because a spin prize photo
(`assets/images/spin_prizes/power_drill.png`) are not added yet; the app
shows a tool icon in their place, and the video is not affected.
