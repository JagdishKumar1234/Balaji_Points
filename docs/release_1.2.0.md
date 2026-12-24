# Release 1.2.0 (43): Play Store and App Store

Both stores get the same version and build: **1.2.0 (43)**.
`pubspec.yaml`: `version: 1.2.0+43`.

| Store | Live now (checked 2026-12-25) | Next |
|---|---|---|
| Play Store | 41 (1.1.7) | 43 (1.2.0) |
| App Store | 1.0.1, released 2026-12-21 | 1.2.0 (43) |

- Play: code 42 was built for 1.1.7 and may have been uploaded somewhere
  (internal testing, a draft). Code 43 is safe either way, because Play
  rejects any code it has already seen.
- App Store: 1.2.0 is higher than every version on either store. A build
  number only has to be new within its version, and 43 is also higher than
  every earlier iOS build (39–41).
- Play release name: `43 (1.2.0)`.

## Builds (2026-12-25)

Built from `eb615b9` with only the version changed (1.2.0+43).

| File | Size | Checked |
|---|---|---|
| `build/app/outputs/bundle/release/app-release.aab` (Play) | 70.8 MB | 1.2.0 (43), targetSdk 36, minSdk 24, the usual upload key, notification icons present, no Test DB files |
| `build/app/outputs/flutter-apk/app-release.apk` | 48.9 MB | 1.2.0 (43), same key, 16 KB page alignment passes |
| `build/ios/ipa/balaji_points.ipa` (App Store) | 141 MB | 1.2.0 (43), Apple Distribution (QCCV3BM4FV), App Store profile valid to 2027-12-12, aps-environment production, iOS 26.2 SDK, minimum iOS 15.0 |

The IPA carries 43 SDK privacy manifests. `App.framework` (Dart code) and
`PDFium.framework` have none, as in the builds Apple already accepted.

## Backend: nothing to deploy

Checked 2026-12-25, read-only, live project against this branch:

- Cloud Functions: 32 in `functions/index.js`, 32 live, all ACTIVE on
  Node.js 22. All 12 functions the app calls are live.
- Firestore rules, Storage rules and the 16 Firestore indexes match the repo.
- Since the last deploy (`bdbf58c`, 2026-12-24) only app code, tests and
  Test DB scripts changed.

The backend for this release went live on 2026-12-24, so 1.1.7 and older keep
working. Until users update, 1.1.7 branch admins see an empty Offers list and
"minimum 5" where no spin rules are saved (the server uses 3).

## Go-live order

1. App Store Connect: if a 1.1.7 version is still waiting for review, remove
   it first. Only one version can be in review at a time.
2. Upload the AAB (Play) and the IPA (App Store). Publish both at 100%
   (Play: full rollout, not staged).
3. When both stores offer 1.2.0 on a real phone, raise
   `app_config/version` (see `docs/force_update_after_release.md`):
   - `androidLatestVersion` and `androidMinimumVersion`: `"1.1.4"` →
     `"1.2.0"`. `androidForceUpdate` is already `true`.
   - `iosLatestVersion` and `iosMinimumVersion`: `"1.0.12"` → `"1.2.0"`.
     `iosForceUpdate` is `false`; the minimum still blocks older versions.

## Check first: iOS minimum version 1.0.12

The live config has `iosMinimumVersion: "1.0.12"`. The app blocks every
version below the minimum, and 1.0.12 is higher than 1.0.1. If the App Store
app really reports 1.0.1, iPhone users see "Update required" and the App
Store has nothing newer to give them.

To check: on an iPhone with the App Store app, sign in as a member, open
Profile and read the line under Log out ("Version x (build)").
- It shows 1.1.6 or 1.1.7: nothing is blocked; leave the config.
- It shows 1.0.1, or the app opens on "Update required": set
  `iosMinimumVersion` and `iosLatestVersion` to `"1.0.1"` now. This changes
  nothing for any newer version.

## What changed since 1.1.7 (Play 41)

- Offers are shared by all branches. Only the super admin edits them; branch
  admins see them read-only. (1.1.7 admins saw an empty list.)
- Spin rules are set per branch by the branch admin: draw time, mode and
  minimum members (default 3). An automatic group can be drawn by hand before
  its draw time. The winner, every member of the branch in all 4 roles and the
  branch admins are told; admins get a reminder 30 minutes before the draw.
- Announcements show for 24 hours. The photo opens full screen.
- Catalogs: category names first, as cards or a list (the choice is kept on
  the device). The catalog count shows in full ("15 catalogs").
- Android notifications show the white Balaji Points logo in the status bar,
  tinted navy.
- iPhone: the push token is saved as soon as iOS provides it, not only at
  sign-in, so pushes reach iPhones right after a fresh install.
- Fixes: admin Spin screen "permission denied"; admin badges no longer query
  before the branch is known; logout works when the user record is missing.

## What's new (Play Store, max 500 characters)

Line 5 differs per store: use the Play line on Play, the iPhone line on the
App Store.

**English**
```
What's new in 1.2.0
• Offers: the same offers in every branch.
• Daily Buy Daily Win: everyone in your branch hears who won. Branch admins set their own draw rules and get a reminder 30 minutes before the draw.
• Announcements stay for 24 hours. Tap a photo to see it full screen.
• Catalogs are grouped by category.
• Play: Notifications now show the Balaji Points logo.
  App Store: Notifications reach your iPhone right after you sign in.
• Bug fixes and improvements.
```

**Hindi**
```
1.2.0 में नया
• ऑफ़र: हर शाखा में एक जैसे ऑफ़र।
• डेली बाय डेली विन: आपकी शाखा में सभी को विजेता की सूचना मिलती है। शाखा एडमिन अपनी शाखा के ड्रॉ नियम खुद तय करते हैं और ड्रॉ से 30 मिनट पहले रिमाइंडर पाते हैं।
• घोषणाएँ 24 घंटे तक दिखती हैं। फ़ोटो पर टैप करके पूरी स्क्रीन पर देखें।
• कैटलॉग अब श्रेणी के अनुसार।
• Play: सूचनाओं में अब बालाजी पॉइंट्स का लोगो।
  App Store: iPhone पर साइन इन के तुरंत बाद सूचनाएँ मिलती हैं।
• बग सुधार और बेहतरी।
```

**Tamil**
```
1.2.0 இல் புதியவை
• சலுகைகள்: எல்லா கிளைகளிலும் ஒரே சலுகைகள்.
• டெய்லி பை டெய்லி வின்: உங்கள் கிளையில் அனைவருக்கும் வெற்றியாளர் அறிவிப்பு. கிளை நிர்வாகிகள் தங்கள் கிளையின் குலுக்கல் விதிகளை அமைக்கலாம்; குலுக்கலுக்கு 30 நிமிடம் முன் நினைவூட்டல்.
• அறிவிப்புகள் 24 மணி நேரம் தெரியும். புகைப்படத்தைத் தொட்டு முழுத் திரையில் பாருங்கள்.
• கேட்டலாக்குகள் இப்போது வகை வாரியாக.
• Play: அறிவிப்புகளில் இப்போது பாலாஜி பாயிண்ட்ஸ் லோகோ.
  App Store: iPhone இல் உள்நுழைந்தவுடன் அறிவிப்புகள் வரும்.
• பிழைத் திருத்தங்கள், மேம்பாடுகள்.
```

## Checks (2026-12-25)

- `flutter analyze`: 0 errors, 0 warnings in `lib/`.
- `flutter test`: 1103/1103 passed.
- Build tools: targetSdk 36, AGP 8.6, NDK 28; Xcode 26.3 with the iOS 26.2
  SDK. `pubspec.lock` and `ios/` are unchanged since 1.1.7, so the native
  libraries are the ones both stores already accepted.
- Release builds: the logger is silent, and test mode (Firebase emulators)
  refuses to start.
- The App Review demo member (9758888477) exists, is verified and has a PIN.
