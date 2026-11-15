import 'package:courtnow_display/main.dart';
import 'package:courtnow_shared/courtnow_api.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> fixture({String state = 'active', int? count = 2}) => {
  'demoMode': true,
  'name': 'CourtNow',
  'courtCount': 6,
  'courtStatus': [2, 1, 2, 0, 0, 0],
  'courtObservation': {
    '0': {'status': state, 'personCount': count},
  },
};

void main() {
  testWidgets('reservation calls ticket with unknown camera and lists waiting tickets', (tester) async {
    final gym = fixture(state: 'unknown')..['courtStatus'] = [1, 0, 0, 0, 0, 0];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: DemoCourtStatusPanel(
      gym: gym,
      queueItems: const [
        {'courtIndex': 0, 'status': 'called', 'ticketNumber': '101'},
        {'courtIndex': 0, 'status': 'waiting', 'ticketNumber': '102'},
        {'courtIndex': 0, 'status': 'waiting', 'ticketNumber': '103'},
        {'courtIndex': -1, 'status': 'waiting', 'ticketNumber': '104'},
      ],
    ))));
    expect(find.text('입장 대기'), findsOneWidget);
    expect(find.text('사용 중'), findsNothing);
    expect(find.text('101번 티켓 입장하세요'), findsOneWidget);
    expect(find.text('대기 3팀'), findsOneWidget);
    expect(find.text('대기 티켓: 102번, 103번, 104번'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('occlusion keeps playing state and shows count confirming', (
    tester,
  ) async {
    final gym = fixture();
    gym['courtObservation'] = {
      '0': {
        'status': 'active',
        'reason': 'feet_occluded',
        'occupancy': 'playing',
        'personCount': null,
        'insidePersonCount': null,
        'totalPersonCount': 4,
      },
    };
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: DemoCourtStatusPanel(gym: gym)),
      ),
    );
    expect(find.text('사용 중'), findsOneWidget);
    expect(find.textContaining('코트 내부 인원'), findsNothing);
    expect(find.text('AI 확인 불가'), findsNothing);
  });
  testWidgets('actual total and ROI counts and playing state are distinct', (
    tester,
  ) async {
    final gym = fixture();
    gym['courtObservation'] = {
      '0': {
        'status': 'active',
        'personCount': 3,
        'insidePersonCount': 3,
        'totalPersonCount': 5,
        'occupancy': 'playing',
      },
    };
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: DemoCourtStatusPanel(gym: gym)),
      ),
    );
    expect(find.text('사용 중'), findsOneWidget);
    expect(find.textContaining('전체 감지 인원'), findsNothing);
    expect(find.textContaining('코트 내부 인원'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('demo displays only court one and filters hidden queues', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DemoCourtStatusPanel(
            gym: fixture(),
            queueItems: const [
              {'courtIndex': 0, 'status': 'waiting'},
              {'courtIndex': -1, 'status': 'waiting'},
              {'courtIndex': 5, 'status': 'waiting'},
              {'courtIndex': 4, 'status': 'called', 'ticketNumber': 'hidden'},
            ],
          ),
        ),
      ),
    );
    expect(find.text('코트 1'), findsOneWidget);
    expect(find.text('사용 중'), findsOneWidget);
    expect(find.text('2명'), findsNothing);
    expect(find.text('대기 2팀'), findsOneWidget);
    expect(find.textContaining('코트 2'), findsNothing);
    expect(find.textContaining('hidden'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('unknown analysis preserves stored court usage without checking label', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DemoCourtStatusPanel(gym: fixture(state: 'unknown', count: 7)),
        ),
      ),
    );
    expect(find.text('AI 확인 불가'), findsNothing);
    expect(find.text('확인 중'), findsNothing);
    expect(find.text('사용 중'), findsOneWidget);
    expect(find.text('0명'), findsNothing);
    expect(find.text('7명'), findsNothing);
  });

  testWidgets('known empty court displays zero people', (tester) async {
    final gym = fixture(count: 0)..['courtStatus'] = [0, 2, 2, 2, 2, 2];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: DemoCourtStatusPanel(gym: gym)),
      ),
    );
    expect(find.text('사용 가능'), findsOneWidget);
    expect(find.text('0명'), findsNothing);
  });

  testWidgets('zero people and unknown analysis keep a free court available', (tester) async {
    final gym = fixture(state: 'unknown', count: 0)
      ..['courtStatus'] = [0, 2, 2, 2, 2, 2];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: DemoCourtStatusPanel(gym: gym))));
    expect(find.text('사용 가능'), findsOneWidget);
    expect(find.text('확인 중'), findsNothing);
    expect(find.text('연결 대기'), findsNothing);
  });

  testWidgets('single court layout fits a narrow viewport', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: DemoCourtStatusPanel(gym: fixture())),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  test(
    'server metadata toggles visibility without truncating the original data',
    () {
      final gym = fixture();
      expect(CourtDemo.indices(gym), [0]);
      expect((gym['courtStatus'] as List).length, 6);
      gym['demoMode'] = false;
      expect(CourtDemo.indices(gym), [0, 1, 2, 3, 4, 5]);
      expect(CourtDemo.includesQueue(gym, {'courtIndex': 5}), isTrue);
    },
  );

  test('missing observation or missing count remains unknown', () {
    expect(CourtDemo.personCount(null), isNull);
    expect(CourtDemo.personCount({'status': 'active'}), isNull);
    expect(
      CourtDemo.personCount({'status': 'unknown', 'personCount': 0}),
      isNull,
    );
  });
}
