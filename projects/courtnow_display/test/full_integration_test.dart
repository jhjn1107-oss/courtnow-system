import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:courtnow_shared/courtnow_api.dart';
import 'package:courtnow_display/main.dart';

void main() {
  const path = String.fromEnvironment('COURTNOW_TEST_PAYLOAD_FILE');
  testWidgets(
    'isolated FastAPI JSON reaches Flutter with exact counts and states',
    (tester) async {
      final payloads = jsonDecode(File(path).readAsStringSync()) as Map;
      for (final entry in payloads.entries) {
        final gym = Map<String, dynamic>.from(entry.value as Map);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: DemoCourtStatusPanel(gym: gym)),
          ),
        );
        await tester.pumpAndSettle();
        final count = int.tryParse(entry.key as String);
        final expected = (gym['courtStatus'] as List).first == 0
            ? '사용 가능'
            : '사용 중';
        expect(find.text(expected), findsOneWidget);
        if (count != null) {
          expect(find.textContaining('전체 감지 인원'), findsNothing);
          expect(find.textContaining('코트 내부 인원'), findsNothing);
        }
        expect(find.textContaining('코트 2'), findsNothing);
        expect(tester.takeException(), isNull);
      }
    },
    skip: path.isEmpty,
  );

  test(
    'API loss invalidates cached counts without changing stored court arrays',
    () {
      final original = <String, dynamic>{
        'courtCount': 6,
        'demoMode': true,
        'courtStatus': [2, 1, 0, 0, 0, 0],
        'courtObservation': {
          '0': {'status': 'active', 'personCount': 4, 'totalPersonCount': 5},
        },
      };
      final offline = CourtDemo.offlineGym(original);
      expect(offline['apiConnected'], false);
      expect(
        CourtDemo.personCount((offline['courtObservation'] as Map)['0']),
        isNull,
      );
      expect((original['courtObservation'] as Map)['0']['personCount'], 4);
      expect((offline['courtStatus'] as List).length, 6);
    },
  );
}
