import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../tool/legal_web_pages.dart' as pages;

/// The public privacy and support pages (App Store Connect URLs) must match
/// the text the app shows. If this fails, run:
///   dart run tool/legal_web_pages.dart
void main() {
  test('web/privacy.html is up to date with the in-app policy', () {
    expect(File(pages.privacyPath).readAsStringSync(), pages.privacyHtml());
  });

  test('web/support.html is up to date', () {
    expect(File(pages.supportPath).readAsStringSync(), pages.supportHtml());
  });

  test('the pages carry the contacts and account deletion', () {
    final privacy = pages.privacyHtml();
    final support = pages.supportHtml();
    for (final html in [privacy, support]) {
      expect(html, contains('aaijitechstudio@gmail.com'));
      expect(html, contains('Delete my account'));
    }
    expect(support, contains('tel:+919680777735'));
    expect(support, contains('tel:+918947038661'));
    expect(privacy, isNot(contains('<script')));
  });
}
