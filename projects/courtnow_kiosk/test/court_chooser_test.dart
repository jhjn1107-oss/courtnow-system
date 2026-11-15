import 'package:courtnow_kiosk/court_chooser.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget panel({
    int count = 4,
    int? selected,
    VoidCallback? reserve,
    VoidCallback? wait,
    VoidCallback? idle,
    ValueChanged<int>? select,
    bool connected = true,
    ValueNotifier<int>? activity,
  }) => MaterialApp(
    home: Scaffold(
      body: KioskCourtChooser(
        courtCount: count,
        statuses: const [0, 1, 2, 0],
        observations: const {
          '3': {'status': 'unknown'},
        },
        queueCounts: const {1: 2},
        selected: selected,
        connected: connected,
        onSelect: select ?? (_) {},
        onReserve: reserve,
        onWait: wait,
        onBack: () {},
        onIdle: idle ?? () {},
        activity: activity,
      ),
    ),
  );

  for (final count in [1, 4, 12, 15]) {
    testWidgets('$count courts use fixed grid without placeholders', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1920, 1080));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(panel(count: count));
      expect(
        find.byType(FriendlyCourtCard),
        findsNWidgets(count > 12 ? 12 : count),
      );
      expect(find.textContaining('전시 모드'), findsNothing);
      expect(find.textContaining('감지 인원'), findsNothing);
      expect(find.text('서버 연결됨'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('friendly state labels and existing callbacks', (tester) async {
    var tapped = -1, reserved = 0, waited = 0;
    await tester.binding.setSurfaceSize(const Size(1920, 1080));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      panel(
        selected: 0,
        reserve: () => reserved++,
        wait: () => waited++,
        select: (i) => tapped = i,
      ),
    );
    for (final label in [
      '예약됨',
      '사용 중',
      '대기 2팀',
      '대기 없음',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text('사용 가능'), findsNWidgets(2));
    expect(find.text('확인 중'), findsNothing);
    expect(find.text('직원에게 문의해 주세요'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('friendly-court-1')));
    expect(tapped, 0);
    await tester.tap(find.text('이 코트로 예약하기'));
    await tester.tap(find.text('대기 등록하기'));
    expect(reserved, 1);
    expect(waited, 1);
  });
  testWidgets('reserve disabled without selection and outage only warning', (
    tester,
  ) async {
    await tester.pumpWidget(panel(connected: false));
    expect(
      tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
      isNull,
    );
    expect(find.text('연결이 불안정해요. 잠시 후 다시 시도해 주세요'), findsOneWidget);
  });
  testWidgets('unknown analysis keeps a free selected court reservable', (tester) async {
    var reserved = false;
    await tester.binding.setSurfaceSize(const Size(1920, 1080));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(panel(selected: 3, reserve: () => reserved = true));
    expect(find.text('사용 가능'), findsNWidgets(2));
    expect(find.text('확인 중'), findsNothing);
    await tester.tap(find.text('이 코트로 예약하기'));
    expect(reserved, isTrue);
  });
  testWidgets('idle resets after 60 seconds and activity extends timeout', (
    tester,
  ) async {
    var idle = 0;
    final activity = ValueNotifier(0);
    await tester.pumpWidget(panel(idle: () => idle++, activity: activity));
    await tester.pump(const Duration(seconds: 59));
    expect(idle, 0);
    activity.value++;
    await tester.pump(const Duration(seconds: 59));
    expect(idle, 0);
    await tester.pump(const Duration(seconds: 1));
    expect(idle, 1);
    await tester.pumpWidget(const SizedBox());
    activity.dispose();
  });
  testWidgets('card presses to 0.98 and returns on release', (tester) async {
    await tester.pumpWidget(panel());
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('friendly-court-1'))),
    );
    await tester.pump(const Duration(milliseconds: 150));
    expect(
      tester.widgetList<AnimatedScale>(find.byType(AnimatedScale)).first.scale,
      .98,
    );
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 150));
    expect(
      tester.widgetList<AnimatedScale>(find.byType(AnimatedScale)).first.scale,
      1,
    );
  });
}
