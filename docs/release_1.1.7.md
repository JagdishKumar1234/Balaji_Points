# Release 1.1.7 (Android 42, iOS 41)

Built 2026-12-21 on branch `v1.1.6` (commit `0b683e5` plus the release fixes
below).

- Play Store had 38 (1.1.5). Codes 39 and 40 went to Apple only.
- App Store had 1.1.6 approved, so this is a new version, 1.1.7.
- **Android: 42.** Play release name: `42 (1.1.7)`.
  - The first AAB (41, 92.1 MB) was replaced.
  - 42 differs only in the festival launcher icons: 432 px WebP (1.0 MB
    for all 20) instead of 1024 px PNG (22 MB).
  - Use a new code in case 41 was already uploaded.
- **iOS: 41.** The IPA (`build/ios/ipa/balaji_points.ipa`) is still current.
  The icon change is Android-only; iOS keeps 1024 px icons, which its
  single-size app icon needs.

## Go-live order (important)

1. **Done 2026-12-21:** 11 Cloud Functions deployed (new: `conductDailySpin`,
   `updateDailySpinSettings`, `dailySpinScheduler`, `getFestivalDraft`,
   `saveFestivalDraft`, `publishFestivalCalendar`,
   `festivalNotificationScheduler`, `onFestivalTopicTokenChanged`,
   `syncFestivalTopicMembers`; changed: `spinReminder`, `onDailyWinnerCreated`).
   1.1.5 keeps working. From now on, trade-group draws (carpenters, interior
   designers) run automatically at 21:30 IST in every branch with 5 or more
   qualified members. If an admin already ran a draw that day, the scheduler
   skips it.
2. Upload the AAB and the IPA. Publish 1.1.7.
3. **When 1.1.7 is published, deploy the Firestore rules:**
   `firebase deploy --only firestore:rules --project balajipoints`.
   - Until then, admins on 1.1.7 cannot open spin settings, because live
     rules deny `spin_settings`.
   - After the deploy, admins on 1.1.5 can no longer run a draw from the
     app, so they must update.
   - Members on both versions keep seeing today's winner.
4. Raise `app_config/version` only after Play shows 100% rollout
   (see `docs/force_update_after_release.md`).

## What changed in this build

- Daily Buy Daily Win draws run on the server. Admins set the draw time,
  automatic/manual mode per group and the minimum number of qualified members.
  Skipped draws are listed. No prize is attached to a win for now.
- 9 PM push to branch admins about bills still pending (replaces the 6 PM
  "draw not done" reminder).
- Festival greeting card on Home. It appears only after the super admin
  publishes the calendar in Super Admin › Festivals. The seasonal app icon
  stays off until Remote Config enables it.
- Super Admin: branch statistics dialog, Festivals tab.
- Delete my account also on the waiting/rejected screen (from 1.1.6 on iOS).

Release fixes added 2026-12-21:
- `firestore.rules`: `daily_winners` stays publicly readable. Members who
  log in with a PIN have no Firebase Auth on live, and their Home winner card
  would otherwise go empty. Writes remain server-only.
- New `firestore-tests/spin_festival.rules.test.mjs`.
- Functions JSDoc lint fixes, needed for the deploy.
- AppLoader replaces raw spinners (Festivals tab, branch statistics).
- Placeholder on the "Minimum eligible users" field.
- A stale test was updated.
- Android festival icons are now 432 px WebP. `tool/import_festival_icons.py`
  writes them this way and needs `cwebp`.

Checks: Firestore rules 71/71, Cloud Functions 76/76 plus lint, Flutter
1059/1059.

Known, not fixed:
- The second super admin (email login) cannot use the super-admin server
  functions, including Festivals, because the functions accept only one
  email.
- Festivals tab labels are English only.

## What's new (Play Store, max 500 characters)

**English**
```
What's new in 1.1.7
• Daily Buy Daily Win: the winner is now picked on our secure server. See today's winner and the draw rules on your Home screen.
• Festival greetings on your Home screen.
• Delete my account: in Profile › Account.
• For branch admins: set the draw time and mode, see skipped draws, and get a 9 PM reminder for pending bills.
• Bug fixes and improvements.
```

**Hindi**
```
1.1.7 में नया
• डेली बाय डेली विन: विजेता अब हमारे सुरक्षित सर्वर पर चुना जाता है। आज का विजेता और ड्रॉ के नियम अपनी होम स्क्रीन पर देखें।
• त्योहारों की शुभकामनाएँ आपकी होम स्क्रीन पर।
• मेरा अकाउंट डिलीट करें: प्रोफाइल › खाता में।
• शाखा एडमिन के लिए: ड्रॉ का समय और तरीका चुनें, छूटे हुए ड्रॉ देखें, और लंबित बिलों के लिए रात 9 बजे रिमाइंडर।
• बग सुधार और बेहतरी।
```

**Tamil**
```
1.1.7 இல் புதியவை
• டெய்லி பை டெய்லி வின்: வெற்றியாளர் இப்போது எங்கள் பாதுகாப்பான சர்வரில் தேர்வு செய்யப்படுகிறார். இன்றைய வெற்றியாளரையும் குலுக்கல் விதிகளையும் முகப்புத் திரையில் பாருங்கள்.
• பண்டிகை வாழ்த்துகள் உங்கள் முகப்புத் திரையில்.
• என் கணக்கை நீக்கு: சுயவிவரம் › கணக்கு பகுதியில்.
• கிளை நிர்வாகிகளுக்கு: குலுக்கல் நேரம், முறை அமைக்கலாம்; தவறிய குலுக்கல்களைப் பார்க்கலாம்; நிலுவை பில்களுக்கு இரவு 9 மணி நினைவூட்டல்.
• பிழைத் திருத்தங்கள், மேம்பாடுகள்.
```

## What's New (App Store, English)

```
• Daily Buy Daily Win: the winner is now picked on our secure server. See today's winner and the draw rules on your Home screen.
• Festival greetings on your Home screen.
• For branch admins: set the draw time and mode, see skipped draws, and get a 9 PM reminder for pending bills.
• Bug fixes and improvements.
```
