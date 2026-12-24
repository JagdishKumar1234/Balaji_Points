import 'dart:async';

import 'package:balaji_points/services/auth/admin_sign_in_check.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeUser implements User {
  _FakeUser(this.uid);
  @override
  final String uid;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAuth implements FirebaseAuth {
  _FakeAuth({this.currentUser, Stream<User?>? changes})
    : _changes = changes ?? const Stream<User?>.empty();
  @override
  final User? currentUser;
  final Stream<User?> _changes;
  @override
  Stream<User?> authStateChanges() => _changes;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

FirebaseFunctionsException _fnError(String code) =>
    FirebaseFunctionsException(code: code, message: code);
FirebaseException _firestoreError(String code) =>
    FirebaseException(plugin: 'cloud_firestore', code: code);

void main() {
  group('needsFreshLogin', () {
    test('branch admin with no Firebase sign-in must log in again', () {
      expect(
        AdminSignInCheck.needsFreshLogin(role: 'admin', firebaseUid: null),
        isTrue,
      );
      expect(
        AdminSignInCheck.needsFreshLogin(role: ' Admin ', firebaseUid: ''),
        isTrue,
      );
    });

    test('super admin with no Firebase sign-in must log in again', () {
      expect(
        AdminSignInCheck.needsFreshLogin(
          role: 'super_admin',
          firebaseUid: null,
        ),
        isTrue,
      );
    });

    test('signed-in admins keep their session', () {
      expect(
        AdminSignInCheck.needsFreshLogin(role: 'admin', firebaseUid: 'a1'),
        isFalse,
      );
      expect(
        AdminSignInCheck.needsFreshLogin(role: 'super_admin', firebaseUid: 's'),
        isFalse,
      );
    });

    test('members are never sent back (PIN members have no sign-in)', () {
      for (final role in [
        'carpenter',
        'interior_designer',
        'architect',
        'engineer',
        null,
        '',
      ]) {
        expect(
          AdminSignInCheck.needsFreshLogin(role: role, firebaseUid: null),
          isFalse,
          reason: '$role',
        );
      }
    });
  });

  group('restoredUid', () {
    test('uses the current user when already restored', () async {
      final check = AdminSignInCheck(
        auth: _FakeAuth(currentUser: _FakeUser('a1')),
      );
      expect(await check.restoredUid(), 'a1');
    });

    test('waits for the first auth event (web restores it later)', () async {
      final changes = StreamController<User?>();
      final check = AdminSignInCheck(auth: _FakeAuth(changes: changes.stream));
      final uid = check.restoredUid();
      changes.add(_FakeUser('a1'));
      expect(await uid, 'a1');
      await changes.close();
    });

    test('null when the first auth event says nobody is signed in', () async {
      final check = AdminSignInCheck(
        auth: _FakeAuth(changes: Stream<User?>.value(null)),
      );
      expect(await check.restoredUid(), isNull);
    });

    test('times out instead of guessing when auth never answers', () async {
      final changes = StreamController<User?>();
      final check = AdminSignInCheck(auth: _FakeAuth(changes: changes.stream));
      await expectLater(
        check.restoredUid(timeout: const Duration(milliseconds: 10)),
        throwsA(isA<TimeoutException>()),
      );
      await changes.close();
    });
  });

  group('needsLoginAgain', () {
    test('unauthenticated from a function always means log in again', () {
      expect(
        AdminSignInCheck.needsLoginAgain(
          _fnError('unauthenticated'),
          signedIn: false,
        ),
        isTrue,
      );
      expect(
        AdminSignInCheck.needsLoginAgain(
          _fnError('unauthenticated'),
          signedIn: true,
        ),
        isTrue,
      );
    });

    test('permission-denied without a sign-in means log in again', () {
      expect(
        AdminSignInCheck.needsLoginAgain(
          _firestoreError('permission-denied'),
          signedIn: false,
        ),
        isTrue,
      );
      expect(
        AdminSignInCheck.needsLoginAgain(
          _fnError('permission-denied'),
          signedIn: false,
        ),
        isTrue,
      );
    });

    test('permission-denied while signed in is the server\'s own answer', () {
      expect(
        AdminSignInCheck.needsLoginAgain(
          _fnError('permission-denied'),
          signedIn: true,
        ),
        isFalse,
      );
    });

    test('other errors are shown as they are', () {
      expect(
        AdminSignInCheck.needsLoginAgain(
          _fnError('failed-precondition'),
          signedIn: false,
        ),
        isFalse,
      );
      expect(
        AdminSignInCheck.needsLoginAgain(StateError('x'), signedIn: false),
        isFalse,
      );
    });
  });
}
