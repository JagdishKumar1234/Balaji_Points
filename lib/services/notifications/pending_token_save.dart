import 'dart:async';

import '../../core/logger.dart';

/// Saves this phone's push token on a signed-in user's record, also when
/// the token does not exist yet.
///
/// On iOS the push (FCM) token only exists once Apple has given the app its
/// APNs token, which can take a while after a fresh install. A member who
/// signed in before that got `apns-token-not-set`, nothing tried again, and
/// their record kept the token of an earlier install, so every push to them
/// was lost. Now a sign-in that finds no token keeps its save pending and
/// runs it as soon as there is a token: on a retry every [interval], or on
/// the token-refresh event, whichever comes first. Logout cancels it, and a
/// newer sign-in replaces it.
class PendingTokenSave {
  PendingTokenSave({
    required this.readToken,
    this.interval = const Duration(seconds: 2),
    this.attempts = 150,
  });

  /// This phone's token, or null while it has none. Must not throw.
  final Future<String?> Function() readToken;

  /// Time between retries, and how many. After the last retry the save
  /// stays pending for [tokenArrived].
  final Duration interval;
  final int attempts;

  Future<void> Function(String token)? _save;
  int _generation = 0;

  /// Whether a sign-in is still waiting for a token.
  bool get isPending => _save != null;

  /// Runs [save] with the token now if there is one (returns true), or as
  /// soon as there is one (returns false).
  Future<bool> saveNowOrLater(Future<void> Function(String token) save) async {
    final generation = ++_generation;
    _save = save;
    final token = await readToken();
    // Replaced by a newer sign-in, cancelled, or taken by the refresh event
    // while the token was read.
    if (generation != _generation) return false;
    if (token != null) {
      await _run(token);
      return true;
    }
    unawaited(_retry(generation));
    return false;
  }

  /// A token from the plugin's refresh event. Returns true if a pending save
  /// took it.
  Future<bool> tokenArrived(String token) async {
    if (_save == null) return false;
    await _run(token);
    return true;
  }

  /// At logout: the token must not reach the signed-out user's record.
  void cancel() {
    _save = null;
    _generation++;
  }

  Future<void> _run(String token) async {
    final save = _save;
    _save = null;
    _generation++;
    if (save == null) return;
    try {
      await save(token);
    } catch (e) {
      AppLogger.warning('Saving the push token failed: $e');
    }
  }

  Future<void> _retry(int generation) async {
    for (var i = 0; i < attempts; i++) {
      await Future<void>.delayed(interval);
      if (generation != _generation) return;
      final token = await readToken();
      if (generation != _generation) return;
      if (token != null) {
        await _run(token);
        return;
      }
    }
  }
}
