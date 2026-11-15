import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:courtnow_kiosk/court_chooser.dart';
import 'package:courtnow_shared/courtnow_api.dart';

void main() {
  const path = String.fromEnvironment('COURTNOW_TEST_PAYLOAD_FILE');
  testWidgets(
    'kiosk renders isolated API states and counts through fault recovery',
    (tester) async {
      final payloads = jsonDecode(File(path).readAsStringSync()) as Map;
      for (final entry in payloads.entries) {
        final gym = Map<String, dynamic>.from(entry.value as Map);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: KioskCourtChooser(
                courtCount: CourtDemo.indices(gym).length,
                statuses: List<int>.from(gym['courtStatus']),
                observations: CourtDemo.observations(gym),
                queueCounts: const {},
                selected: null,
                connected: gym['apiConnected'] != false,
                onSelect: (_) {},
                onReserve: null,
                onWait: null,
                onBack: () {},
                onIdle: () {},
              ),
            ),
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
}
