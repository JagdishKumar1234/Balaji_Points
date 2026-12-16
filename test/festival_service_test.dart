import 'package:balaji_points/core/design/app_theme.dart';
import 'package:balaji_points/presentation/screens/carpenter/home/widgets/festival_greeting_card.dart';
import 'package:balaji_points/services/festival/festival_service.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('India date key remains independent of device timezone', () {
    expect(
      FestivalService.indiaDateKey(DateTime.utc(2027, 1, 1, 18, 30)),
      '2027-01-02',
    );
  });

  testWidgets(
    'today festival greeting stays compact and bilingual data loads',
    (tester) async {
      final firestore = FakeFirebaseFirestore();
      final today = FestivalService.indiaDateKey();
      final year = int.parse(today.substring(0, 4));
      await firestore.collection('festival_published').doc('$year').set({
        'events': [
          {
            'id': 'new_year',
            'date': today,
            'nameEn': 'New Year',
            'nameTa': 'புத்தாண்டு',
            'greetingEn': 'Wishing you joy.',
            'greetingTa': 'மகிழ்ச்சி கிடைக்க வாழ்த்துகள்.',
            'homeCardEnabled': true,
          },
        ],
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: AppThemeData.light(),
          home: Scaffold(
            body: FestivalGreetingCard(
              service: FestivalService(firestore: firestore),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('New Year'), findsOneWidget);
      expect(find.text('Wishing you joy.'), findsOneWidget);
      expect(tester.getSize(find.byType(PageView)).height, 108);
      expect(tester.takeException(), isNull);
    },
  );
}
