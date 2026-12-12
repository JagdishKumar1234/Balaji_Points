// Writes the public web pages App Store Connect asks for, from the same text
// the app shows (lib/core/legal/legal_documents.dart), so they never differ:
//   web/privacy.html  -> https://balajipoints.web.app/privacy.html
//   web/support.html  -> https://balajipoints.web.app/support.html
// They are plain static pages (no Flutter), so they open instantly for App
// Review. `flutter build web` copies them into build/web for Hosting.
//
//   dart run tool/legal_web_pages.dart
//
// test/legal_web_pages_test.dart fails when the files are out of date.
import 'dart:io';

import 'package:balaji_points/core/constants/app_constants.dart';
import 'package:balaji_points/core/legal/legal_documents.dart';

const privacyPath = 'web/privacy.html';
const supportPath = 'web/support.html';

void main() {
  File(privacyPath).writeAsStringSync(privacyHtml());
  File(supportPath).writeAsStringSync(supportHtml());
  stdout.writeln('Wrote $privacyPath and $supportPath');
}

String _esc(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

/// A section body: lines starting with "• " become a list.
String _body(String text) {
  final out = StringBuffer();
  var inList = false;
  for (final line in text.split('\n')) {
    final item = line.startsWith('• ');
    if (item && !inList) out.write('<ul>');
    if (!item && inList) out.write('</ul>');
    inList = item;
    out.write(
      item ? '<li>${_esc(line.substring(2))}</li>' : '<p>${_esc(line)}</p>',
    );
  }
  if (inList) out.write('</ul>');
  return out.toString();
}

String _page(String title, String content) =>
    '''<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${_esc(title)} · ${_esc(AppConstants.companyName)}</title>
<style>
  :root { --navy: #0B1F3A; --gold: #C9A24B; --text: #1B2433; --muted: #5B6578; }
  * { box-sizing: border-box; }
  body { margin: 0; font: 16px/1.6 -apple-system, BlinkMacSystemFont, "Segoe UI",
    Roboto, "Noto Sans", sans-serif; color: var(--text); background: #F4F6F9; }
  header { background: var(--navy); color: #fff; padding: 28px 20px 24px; }
  header .brand { color: var(--gold); font-weight: 700; letter-spacing: .02em; }
  header h1 { margin: 6px 0 0; font-size: 28px; line-height: 1.2; }
  main { max-width: 760px; margin: 0 auto; padding: 24px 20px 48px; }
  section { background: #fff; border-radius: 14px; padding: 18px 20px;
    margin: 0 0 14px; box-shadow: 0 1px 2px rgba(11,31,58,.06); }
  h2 { font-size: 18px; margin: 0 0 8px; color: var(--navy); }
  p { margin: 0 0 8px; } p:last-child { margin-bottom: 0; }
  ul { margin: 4px 0 8px; padding-left: 22px; } li { margin: 4px 0; }
  .meta { color: var(--muted); font-size: 14px; margin: 0 0 16px; }
  a { color: var(--navy); font-weight: 600; }
  footer { color: var(--muted); font-size: 13px; text-align: center; padding: 0 20px 32px; }
</style>
</head>
<body>
<header><div class="brand">${_esc(AppConstants.companyName)}</div><h1>${_esc(title)}</h1></header>
<main>
$content
</main>
<footer>&copy; ${_esc(AppConstants.companyName)} · <a href="privacy.html">Privacy Policy</a> · <a href="support.html">Support</a></footer>
</body>
</html>
''';

String privacyHtml() {
  final sections = LegalDocuments.privacy
      .map(
        (s) => '<section><h2>${_esc(s.title)}</h2>${_body(s.body)}</section>',
      )
      .join('\n');
  return _page(
    'Privacy Policy',
    '<p class="meta">Effective ${_esc(LegalDocuments.effectiveDate)}</p>\n'
        '$sections',
  );
}

String supportHtml() {
  final email = AppConstants.supportEmail;
  final phones = AppConstants.supportPhones
      .map((p) => '<li><a href="tel:${_esc(p.$2)}">+91 ${_esc(p.$1)}</a></li>')
      .join();
  return _page(
    'Support',
    '''<section><h2>About the app</h2><p>${_esc(AppConstants.companyName)} is the rewards app for carpenters, interior designers, architects and engineers who buy from our stores. Members earn points on approved bills, track them in the app, take part in the daily lucky draw and browse product catalogs.</p></section>
<section><h2>Contact us</h2><p>Email: <a href="mailto:${_esc(email)}">${_esc(email)}</a></p><p>Phone:</p><ul>$phones</ul><p>In the app you can also use Profile › Contact Us or Profile › Report an issue.</p></section>
<section><h2>Your account</h2><ul><li>Forgot your PIN? Tap “Forgot PIN?” on the PIN login screen, or contact us or your branch.</li><li>Delete your account at any time in Profile › Delete my account. This removes your profile, points and bills.</li></ul></section>
<section><h2>Privacy</h2><p>How we use your data: <a href="privacy.html">Privacy Policy</a>.</p></section>''',
  );
}
