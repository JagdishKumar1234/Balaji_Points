import 'package:balaji_points/services/notifications/pending_token_save.dart';
import 'package:flutter_test/flutter_test.dart';

/// The iOS case: a member signs in before Apple has given the app its APNs
/// token, so there is no push token yet. It must still end up on the
/// member's record, and never on a record after logout.
void main() {
  String? phoneToken; // null: the phone has no push token yet
  late List<String> saved;
  late PendingTokenSave pending;

  Future<void> Function(String) saveAs(String who) =>
      (token) async => saved.add('$who:$token');

  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 40));

  setUp(() {
    phoneToken = null;
    saved = [];
    pending = PendingTokenSave(
      readToken: () async => phoneToken,
      interval: const Duration(milliseconds: 2),
      attempts: 50,
    );
  });

  test('a token that exists is saved at sign-in', () async {
    phoneToken = 'tok-1';
    expect(await pending.saveNowOrLater(saveAs('murugan')), isTrue);
    expect(saved, ['murugan:tok-1']);
    expect(pending.isPending, isFalse);
  });

  test('no token at sign-in: saved by a retry once the token exists', () async {
    expect(await pending.saveNowOrLater(saveAs('murugan')), isFalse);
    expect(pending.isPending, isTrue);
    await settle();
    expect(saved, isEmpty, reason: 'no token yet, nothing saved');

    phoneToken = 'tok-late';
    await settle();
    expect(saved, ['murugan:tok-late']);
    expect(pending.isPending, isFalse);
  });

  test('the refresh event saves it first, and only once', () async {
    await pending.saveNowOrLater(saveAs('murugan'));
    expect(await pending.tokenArrived('tok-event'), isTrue);
    phoneToken = 'tok-event';
    await settle();
    expect(saved, ['murugan:tok-event']);
    expect(await pending.tokenArrived('tok-again'), isFalse);
  });

  test('logout cancels it: the token never reaches that record', () async {
    await pending.saveNowOrLater(saveAs('murugan'));
    pending.cancel();
    phoneToken = 'tok-after-logout';
    await settle();
    expect(await pending.tokenArrived('tok-after-logout'), isFalse);
    expect(saved, isEmpty);
  });

  test('a newer sign-in replaces the waiting one', () async {
    await pending.saveNowOrLater(saveAs('murugan'));
    await pending.saveNowOrLater(saveAs('admin'));
    phoneToken = 'tok';
    await settle();
    expect(saved, ['admin:tok']);
  });

  test('after the last retry the refresh event can still save it', () async {
    pending = PendingTokenSave(
      readToken: () async => phoneToken,
      interval: const Duration(milliseconds: 1),
      attempts: 3,
    );
    await pending.saveNowOrLater(saveAs('murugan'));
    await settle();
    expect(pending.isPending, isTrue);
    expect(await pending.tokenArrived('tok-much-later'), isTrue);
    expect(saved, ['murugan:tok-much-later']);
  });

  test('a failing save does not throw or leave it pending', () async {
    phoneToken = 'tok';
    final ok = await pending.saveNowOrLater((_) async => throw Exception('x'));
    expect(ok, isTrue);
    expect(pending.isPending, isFalse);
  });
}
