import 'package:balaji_points/core/logger.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

abstract interface class FestivalIconRemoteConfig {
  Future<void> fetchAndActivate();
  bool getBool(String key);
  String getString(String key);
}

class FirebaseFestivalIconRemoteConfig implements FestivalIconRemoteConfig {
  FirebaseFestivalIconRemoteConfig(this._remoteConfig);

  final FirebaseRemoteConfig _remoteConfig;

  @override
  Future<void> fetchAndActivate() async {
    await _remoteConfig.setConfigSettings(
      RemoteConfigSettings(
        fetchTimeout: const Duration(seconds: 5),
        minimumFetchInterval: const Duration(hours: 1),
      ),
    );
    await _remoteConfig.setDefaults({
      FestivalAppIconService.enabledParameter: false,
      FestivalAppIconService.selectionParameter: 'auto',
    });
    await _remoteConfig.fetchAndActivate();
  }

  @override
  bool getBool(String key) => _remoteConfig.getBool(key);

  @override
  String getString(String key) => _remoteConfig.getString(key);
}

abstract interface class FestivalAppIconPlatform {
  Future<void> setIcon(String? iconKey);
}

class MethodChannelFestivalAppIconPlatform implements FestivalAppIconPlatform {
  static const _channel = MethodChannel('com.balaji.points/app_icon');

  @override
  Future<void> setIcon(String? iconKey) =>
      _channel.invokeMethod<void>('setAppIcon', {'iconKey': iconKey});
}

typedef FestivalEventsReader =
    Future<List<Map<String, dynamic>>> Function(DateTime now);

class FestivalAppIconService {
  FestivalAppIconService({
    FestivalIconRemoteConfig? remoteConfig,
    FestivalAppIconPlatform? platform,
    FestivalEventsReader? readEvents,
    DateTime Function()? clock,
    bool? isSupportedPlatform,
  }) : _providedRemoteConfig = remoteConfig,
       _platform = platform ?? MethodChannelFestivalAppIconPlatform(),
       _readEvents = readEvents ?? _readPublishedEvents,
       _clock = clock ?? DateTime.now,
       _isSupportedPlatform =
           isSupportedPlatform ??
           (!kIsWeb &&
               (defaultTargetPlatform == TargetPlatform.iOS ||
                   defaultTargetPlatform == TargetPlatform.android));

  static const enabledParameter = 'festival_app_icons_enabled';
  static const selectionParameter = 'festival_app_icon';

  static const supportedIconKeys = <String>{
    'aadi_perukku',
    'ayudha_pooja',
    'bhogi',
    'christmas',
    'deepavali',
    'holi',
    'independence_day',
    'kaanum_pongal',
    'karthigai_deepam',
    'maha_shivaratri',
    'mattu_pongal',
    'navaratri',
    'new_year',
    'republic_day',
    'tamil_new_year',
    'thai_pongal',
    'thaipusam',
    'vaikasi_visakam',
    'vijayadashami',
    'vinayagar_chaturthi',
  };

  static const _indiaOffset = Duration(hours: 5, minutes: 30);

  final FestivalIconRemoteConfig? _providedRemoteConfig;
  final FestivalAppIconPlatform _platform;
  final FestivalEventsReader _readEvents;
  final DateTime Function() _clock;
  final bool _isSupportedPlatform;

  FestivalIconRemoteConfig get _remoteConfig =>
      _providedRemoteConfig ??
      FirebaseFestivalIconRemoteConfig(FirebaseRemoteConfig.instance);

  Future<void> refresh() async {
    if (!_isSupportedPlatform) return;

    late final bool enabled;
    late final String selection;
    try {
      final config = _remoteConfig;
      await config.fetchAndActivate();
      enabled = config.getBool(enabledParameter);
      selection = config.getString(selectionParameter);
    } catch (error, stackTrace) {
      AppLogger.error(
        'Festival app icon config unavailable',
        error,
        stackTrace,
      );
      return;
    }

    String? iconKey;
    if (enabled) {
      final normalizedSelection = selection.trim().toLowerCase();
      if (supportedIconKeys.contains(normalizedSelection)) {
        iconKey = normalizedSelection;
      } else if (normalizedSelection.isEmpty || normalizedSelection == 'auto') {
        final now = _clock();
        late final List<Map<String, dynamic>> events;
        try {
          events = await _readEvents(now).timeout(const Duration(seconds: 3));
        } catch (error, stackTrace) {
          AppLogger.error(
            'Published festival calendar unavailable for app icon',
            error,
            stackTrace,
          );
          return;
        }
        iconKey = selectIconKey(selection: 'auto', events: events, now: now);
      } else if (normalizedSelection != 'default') {
        AppLogger.warning(
          'Unknown festival app icon "$selection"; using the default icon.',
        );
      }
    }

    try {
      await _platform.setIcon(iconKey);
    } catch (error, stackTrace) {
      AppLogger.error('Failed to apply festival app icon', error, stackTrace);
    }
  }

  static String? selectIconKey({
    required String selection,
    required List<Map<String, dynamic>> events,
    required DateTime now,
  }) {
    final normalizedSelection = selection.trim().toLowerCase();
    if (normalizedSelection == 'default') return null;
    if (supportedIconKeys.contains(normalizedSelection)) {
      return normalizedSelection;
    }
    if (normalizedSelection.isNotEmpty && normalizedSelection != 'auto') {
      return null;
    }

    final date = indiaDateKey(now);
    final todaysEvents = events.where((event) {
      final iconKey = event['iconKey'];
      return event['date'] == date &&
          iconKey is String &&
          supportedIconKeys.contains(iconKey);
    }).toList();
    todaysEvents.sort((left, right) {
      final leftPriority = left['priority'];
      final rightPriority = right['priority'];
      final leftValue = leftPriority is num ? leftPriority : 0;
      final rightValue = rightPriority is num ? rightPriority : 0;
      return rightValue.compareTo(leftValue);
    });

    return todaysEvents.isEmpty
        ? null
        : todaysEvents.first['iconKey'] as String;
  }

  static String indiaDateKey(DateTime now) {
    final indiaNow = now.toUtc().add(_indiaOffset);
    final year = indiaNow.year.toString().padLeft(4, '0');
    final month = indiaNow.month.toString().padLeft(2, '0');
    final day = indiaNow.day.toString().padLeft(2, '0');
    return '$year-$month-$day';
  }

  static Future<List<Map<String, dynamic>>> _readPublishedEvents(
    DateTime now,
  ) async {
    final year = int.parse(indiaDateKey(now).substring(0, 4));
    final snapshot = await FirebaseFirestore.instance
        .collection('festival_published')
        .doc('$year')
        .get();
    if (!snapshot.exists) return const [];

    final events = snapshot.data()?['events'];
    if (events is! List) return const [];
    return events
        .whereType<Map>()
        .map((event) => Map<String, dynamic>.from(event))
        .toList();
  }
}
