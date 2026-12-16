import 'package:balaji_points/services/festival/festival_app_icon_service.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeRemoteConfig implements FestivalIconRemoteConfig {
  _FakeRemoteConfig({
    this.enabled = false,
    this.selection = 'auto',
    this.fetchError,
  });

  bool enabled;
  String selection;
  Object? fetchError;
  int fetchCount = 0;

  @override
  Future<void> fetchAndActivate() async {
    fetchCount++;
    if (fetchError case final error?) throw error;
  }

  @override
  bool getBool(String key) => enabled;

  @override
  String getString(String key) => selection;
}

class _FakePlatform implements FestivalAppIconPlatform {
  final List<String?> appliedIcons = [];

  @override
  Future<void> setIcon(String? iconKey) async {
    appliedIcons.add(iconKey);
  }
}

void main() {
  test('supports exactly the 20 supplied festival icon keys', () {
    expect(FestivalAppIconService.supportedIconKeys, {
      'new_year',
      'republic_day',
      'independence_day',
      'holi',
      'deepavali',
      'christmas',
      'thai_pongal',
      'bhogi',
      'mattu_pongal',
      'kaanum_pongal',
      'tamil_new_year',
      'thaipusam',
      'maha_shivaratri',
      'vinayagar_chaturthi',
      'navaratri',
      'ayudha_pooja',
      'vijayadashami',
      'karthigai_deepam',
      'aadi_perukku',
      'vaikasi_visakam',
    });
  });

  test(
    'remote config disabled restores the original icon without calendar IO',
    () async {
      final remoteConfig = _FakeRemoteConfig();
      final platform = _FakePlatform();
      var calendarReads = 0;
      final service = FestivalAppIconService(
        remoteConfig: remoteConfig,
        platform: platform,
        isSupportedPlatform: true,
        readEvents: (_) async {
          calendarReads++;
          return const [];
        },
      );

      await service.refresh();

      expect(platform.appliedIcons, [null]);
      expect(calendarReads, 0);
      expect(remoteConfig.fetchCount, 1);
    },
  );

  test('valid remote override selects only a bundled icon', () async {
    final platform = _FakePlatform();
    final service = FestivalAppIconService(
      remoteConfig: _FakeRemoteConfig(enabled: true, selection: 'Thai_Pongal'),
      platform: platform,
      isSupportedPlatform: true,
      readEvents: (_) async => throw StateError('override must not read'),
    );

    await service.refresh();

    expect(platform.appliedIcons, ['thai_pongal']);
  });

  test(
    'automatic selection uses India date and the highest priority event',
    () {
      const date = '2027-01-01';
      final selection = FestivalAppIconService.selectIconKey(
        selection: 'auto',
        now: DateTime.utc(2026, 12, 31, 20),
        events: [
          {'date': date, 'iconKey': 'new_year', 'priority': 2},
          {'date': date, 'iconKey': 'republic_day', 'priority': 10},
          {'date': '2026-12-31', 'iconKey': 'deepavali', 'priority': 100},
          {'date': date, 'iconKey': 'unknown', 'priority': 1000},
        ],
      );

      expect(selection, 'republic_day');
    },
  );

  test('default override and dates without an icon keep the primary icon', () {
    final events = [
      {'date': '2027-01-01', 'iconKey': 'new_year', 'priority': 2},
    ];

    expect(
      FestivalAppIconService.selectIconKey(
        selection: 'default',
        events: events,
        now: DateTime.utc(2026, 12, 31, 20),
      ),
      isNull,
    );
    expect(
      FestivalAppIconService.selectIconKey(
        selection: 'auto',
        events: events,
        now: DateTime.utc(2027, 1, 1, 20),
      ),
      isNull,
    );
  });

  test('invalid override falls back to the original icon', () async {
    final platform = _FakePlatform();
    final service = FestivalAppIconService(
      remoteConfig: _FakeRemoteConfig(enabled: true, selection: 'remote-file'),
      platform: platform,
      isSupportedPlatform: true,
    );

    await service.refresh();

    expect(platform.appliedIcons, [null]);
  });

  test('remote fetch failure preserves the currently installed icon', () async {
    final platform = _FakePlatform();
    final service = FestivalAppIconService(
      remoteConfig: _FakeRemoteConfig(fetchError: StateError('offline')),
      platform: platform,
      isSupportedPlatform: true,
    );

    await service.refresh();

    expect(platform.appliedIcons, isEmpty);
  });

  test(
    'calendar read failure preserves the currently installed icon',
    () async {
      final platform = _FakePlatform();
      final service = FestivalAppIconService(
        remoteConfig: _FakeRemoteConfig(enabled: true),
        platform: platform,
        isSupportedPlatform: true,
        readEvents: (_) async => throw StateError('offline'),
      );

      await service.refresh();

      expect(platform.appliedIcons, isEmpty);
    },
  );

  test(
    'unsupported platforms do not fetch config or invoke native channels',
    () async {
      final remoteConfig = _FakeRemoteConfig(enabled: true);
      final platform = _FakePlatform();
      final service = FestivalAppIconService(
        remoteConfig: remoteConfig,
        platform: platform,
        isSupportedPlatform: false,
      );

      await service.refresh();

      expect(remoteConfig.fetchCount, 0);
      expect(platform.appliedIcons, isEmpty);
    },
  );
}
