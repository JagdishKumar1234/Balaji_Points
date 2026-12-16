import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:intl/intl.dart';

class FestivalService {
  FestivalService({FirebaseFirestore? firestore, FirebaseFunctions? functions})
    : _firestore = firestore ?? FirebaseFirestore.instance,
      _providedFunctions = functions;

  final FirebaseFirestore _firestore;
  final FirebaseFunctions? _providedFunctions;
  FirebaseFunctions get _functions =>
      _providedFunctions ??
      FirebaseFunctions.instanceFor(region: 'us-central1');

  static String indiaDateKey([DateTime? now]) {
    final indiaNow = (now ?? DateTime.now()).toUtc().add(
      const Duration(hours: 5, minutes: 30),
    );
    return DateFormat('yyyy-MM-dd').format(indiaNow);
  }

  Future<FestivalDraft> getDraft(int year) async {
    final response = await _functions.httpsCallable('getFestivalDraft').call({
      'year': year,
    });
    final data = Map<String, dynamic>.from(response.data as Map);
    return FestivalDraft.fromMap(data);
  }

  Future<void> saveDraft({
    required int year,
    required Map<String, FestivalDateChoice> dates,
  }) async {
    await _functions.httpsCallable('saveFestivalDraft').call({
      'year': year,
      'dates': dates.map((key, value) => MapEntry(key, value.toMap())),
    });
  }

  Future<void> publishCalendar(int year) async {
    await _functions.httpsCallable('publishFestivalCalendar').call({
      'year': year,
    });
  }

  Future<int> syncExistingDeviceTokens() async {
    final response = await _functions
        .httpsCallable(
          'syncFestivalTopicMembers',
          options: HttpsCallableOptions(timeout: const Duration(minutes: 9)),
        )
        .call();
    final data = Map<String, dynamic>.from(response.data as Map);
    return (data['subscribed'] as num?)?.toInt() ?? 0;
  }

  Stream<List<PublishedFestival>> watchToday(int year) {
    final date = indiaDateKey();
    return _firestore
        .collection('festival_published')
        .doc('$year')
        .snapshots()
        .map((snapshot) {
          if (!snapshot.exists) return const <PublishedFestival>[];
          final data = snapshot.data() ?? const <String, dynamic>{};
          final events = (data['events'] as List<dynamic>? ?? const [])
              .whereType<Map>()
              .map(
                (event) =>
                    PublishedFestival.fromMap(Map<String, dynamic>.from(event)),
              )
              .where((event) => event.date == date && event.homeCardEnabled)
              .toList();
          return events;
        });
  }
}

class FestivalDateChoice {
  const FestivalDateChoice({this.date, this.skipped = false, this.reason = ''});

  final String? date;
  final bool skipped;
  final String reason;

  factory FestivalDateChoice.fromMap(Map<String, dynamic>? data) {
    return FestivalDateChoice(
      date: data?['date'] as String?,
      skipped: data?['skipped'] as bool? ?? false,
      reason: data?['reason'] as String? ?? '',
    );
  }

  Map<String, dynamic> toMap() => {
    'date': date,
    'skipped': skipped,
    'reason': reason,
  };
}

class FestivalCatalogItem {
  const FestivalCatalogItem({
    required this.id,
    required this.nameEn,
    required this.nameTa,
    required this.automaticDate,
    required this.isAnnual,
  });

  final String id;
  final String nameEn;
  final String nameTa;
  final String? automaticDate;
  final bool isAnnual;

  factory FestivalCatalogItem.fromMap(Map<String, dynamic> data) {
    final dateRule = Map<String, dynamic>.from(
      data['dateRule'] as Map? ?? const {},
    );
    return FestivalCatalogItem(
      id: data['id'] as String? ?? '',
      nameEn: data['nameEn'] as String? ?? '',
      nameTa: data['nameTa'] as String? ?? '',
      automaticDate: data['automaticDate'] as String?,
      isAnnual: dateRule['type'] == 'annual',
    );
  }
}

class FestivalDraft {
  const FestivalDraft({
    required this.year,
    required this.status,
    required this.catalog,
    required this.dates,
  });

  final int year;
  final String status;
  final List<FestivalCatalogItem> catalog;
  final Map<String, FestivalDateChoice> dates;

  factory FestivalDraft.fromMap(Map<String, dynamic> data) {
    final draft = Map<String, dynamic>.from(data['draft'] as Map);
    final rawDates = Map<String, dynamic>.from(
      draft['dates'] as Map? ?? const {},
    );
    return FestivalDraft(
      year: (draft['year'] as num?)?.toInt() ?? 0,
      status: draft['status'] as String? ?? 'draft',
      catalog: (data['catalog'] as List<dynamic>? ?? const [])
          .whereType<Map>()
          .map(
            (item) =>
                FestivalCatalogItem.fromMap(Map<String, dynamic>.from(item)),
          )
          .toList(),
      dates: rawDates.map(
        (key, value) => MapEntry(
          key,
          FestivalDateChoice.fromMap(Map<String, dynamic>.from(value as Map)),
        ),
      ),
    );
  }
}

class PublishedFestival {
  const PublishedFestival({
    required this.id,
    required this.date,
    required this.nameEn,
    required this.nameTa,
    required this.greetingEn,
    required this.greetingTa,
    required this.homeCardEnabled,
  });

  final String id;
  final String date;
  final String nameEn;
  final String nameTa;
  final String greetingEn;
  final String greetingTa;
  final bool homeCardEnabled;

  factory PublishedFestival.fromMap(Map<String, dynamic> data) {
    return PublishedFestival(
      id: data['id'] as String? ?? '',
      date: data['date'] as String? ?? '',
      nameEn: data['nameEn'] as String? ?? '',
      nameTa: data['nameTa'] as String? ?? '',
      greetingEn: data['greetingEn'] as String? ?? '',
      greetingTa: data['greetingTa'] as String? ?? '',
      homeCardEnabled: data['homeCardEnabled'] as bool? ?? true,
    );
  }
}
