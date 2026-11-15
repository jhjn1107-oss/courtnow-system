import 'package:courtnow_kiosk/kiosk_screen.dart';
import 'package:courtnow_shared/courtnow_api.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> fixture(bool demo) => {
  'demoMode': demo, 'courtCount': 6, 'courtStatus': [0, 1, 2, 0, 0, 0],
  'courtPositions': List.generate(6, (i) => {'row': i ~/ 3 + 2, 'col': i % 3 + 4, 'vertical': false}),
  'courtObservation': {'0': {'status': 'active', 'personCount': 0}},
};

void main() {
  testWidgets('occlusion keeps court occupied with confirming count', (tester) async {
    final gym=fixture(true);
    gym['courtStatus']=[2,0,0,0,0,0];
    gym['courtObservation']={'0':{'status':'active','reason':'feet_recovering',
      'occupancy':'occupied','personCount':null,'totalPersonCount':3}};
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:DemoKioskCourtPanel(gym:gym,onTap:(){}))));
    expect(find.text('사용 중'),findsOneWidget);
    expect(find.textContaining('코트 내부 인원: 0명'),findsOneWidget);
    expect(find.text('AI 확인 불가'),findsNothing);
  });
  testWidgets('kiosk displays server analysis counts and playing state', (tester) async {
    final gym = fixture(true);
    gym['courtStatus'] = [2, 0, 0, 0, 0, 0];
    gym['courtObservation'] = {'0': {'status': 'active', 'personCount': 4,
      'insidePersonCount': 4, 'totalPersonCount': 5, 'occupancy': 'playing'}};
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: DemoKioskCourtPanel(gym: gym, onTap: () {}))));
    expect(find.text('경기 시작'), findsOneWidget);
    expect(find.textContaining('전체 감지 인원: 5명'), findsOneWidget);
    expect(find.textContaining('코트 내부 인원: 4명'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('demo grid only renders court one without layout gaps', (tester) async {
    final gym = fixture(true);
    final positions = parseCourtPositions(gym);
    expect(positions.length, 1);
    expect(positions.first.row, 0);
    expect(positions.first.col, 0);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: CourtLayoutGrid(
      positions: positions, courtStatus: List<int>.from(gym['courtStatus']), showLabels: true,
    ))));
    expect(tester.widgetList<CourtCell>(find.byType(CourtCell)).map((c) => c.courtNumber), [1]);
  });

  testWidgets('normal mode restores six original court positions', (tester) async {
    final gym = fixture(false);
    final positions = parseCourtPositions(gym);
    expect(positions.length, 6);
    expect(positions.first.row, 2);
    expect(positions.first.col, 4);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      scrollDirection: Axis.horizontal, child: CourtLayoutGrid(
        positions: positions, courtStatus: List<int>.from(gym['courtStatus']), cellSize: 32,
      ),
    ))));
    expect(find.byType(CourtCell), findsNWidgets(6));
  });

  testWidgets('single court panel remains tappable for waiting registration', (tester) async {
    var tapped = 0;
    final gym = fixture(true)..['courtStatus'] = [2, 0, 0, 0, 0, 0];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: DemoKioskCourtPanel(
      gym: gym, waitingCount: 2, onTap: () => tapped++,
    ))));
    expect(find.text('전시 모드 · 코트 1'), findsOneWidget);
    expect(find.text('사용 중'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('demo-kiosk-court-1')));
    expect(tapped, 1);
  });

  testWidgets('single court panel fits a narrow viewport', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: DemoKioskCourtPanel(
      gym: fixture(true), onTap: () {},
    ))));
    expect(tester.takeException(), isNull);
  });

  test('demo queue scope includes first-available requests and excludes hidden courts', () {
    final gym = fixture(true);
    expect(CourtDemo.includesQueue(gym, {'courtIndex': -1}), isTrue);
    expect(CourtDemo.includesQueue(gym, {'courtIndex': 0}), isTrue);
    for (var i = 1; i < 6; i++) {
      expect(CourtDemo.includesQueue(gym, {'courtIndex': i}), isFalse);
    }
    expect((gym['courtStatus'] as List).length, 6);
  });

  test('missing AI observation is unknown in demo mode without changing input', () {
    final gym = fixture(true)..remove('courtObservation');
    expect((CourtDemo.observations(gym)['0'] as Map)['status'], 'unknown');
    expect(gym.containsKey('courtObservation'), isFalse);
    gym['demoMode'] = false;
    expect(CourtDemo.observations(gym), isEmpty);
  });
}
