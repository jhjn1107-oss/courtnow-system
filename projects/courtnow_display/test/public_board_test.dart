import 'package:courtnow_display/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'single-court typography scales proportionally from 1080p to 4K',
    (tester) async {
      final fonts = <double>[];
      for (final size in [const Size(1920, 1080), const Size(3840, 2160)]) {
        await tester.binding.setSurfaceSize(size);
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: PublicCourtTile(
                number: 1,
                visual: CourtVisual.available,
                waitingCount: 2,
              ),
            ),
          ),
        );
        fonts.add(
          tester
              .widget<Text>(find.byKey(const ValueKey('court-1-status')))
              .style!
              .fontSize!,
        );
      }
      expect(fonts[1] / fonts[0], closeTo(2, .1));
      await tester.binding.setSurfaceSize(null);
    },
  );
  test('accents and neutral text meet WCAG AA on tinted slate', () {
    for (final visual in [
      CourtVisual.available,
      CourtVisual.occupied,
      CourtVisual.checking,
    ]) {
      for (final foreground in [
        visual.color,
        const Color(0xFFF1F5F9),
        const Color(0xFFCBD5E1),
      ]) {
        final contrast =
            (foreground.computeLuminance() + .05) /
            (visual.background.computeLuminance() + .05);
        expect(contrast, greaterThanOrEqualTo(4.5), reason: visual.label);
      }
    }
  });

  test(
    'three visual states preserve original reservation and match values',
    () {
      expect(CourtVisual.forCourt(0, false), CourtVisual.available);
      expect(CourtVisual.forCourt(1, false), CourtVisual.reserved);
      expect(CourtVisual.forCourt(2, false), CourtVisual.occupied);
      expect(CourtVisual.forCourt(0, true), CourtVisual.available);
      expect(CourtVisual.forCourt(1, true), CourtVisual.reserved);
      expect(CourtVisual.forCourt(2, true), CourtVisual.occupied);
      expect(CourtVisual.forCourt(-1, false), CourtVisual.checking);
    },
  );

  for (final size in [
    const Size(1920, 1080),
    const Size(3840, 2160),
    const Size(360, 640),
  ]) {
    for (final count in [1, 4, 12, 15]) {
      testWidgets('$count courts adapt to ${size.width} x ${size.height}', (
        tester,
      ) async {
        await tester.binding.setSurfaceSize(size);
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              backgroundColor: DColors.bg,
              body: Padding(
                padding: const EdgeInsets.all(24),
                child: ResponsiveCourtGrid(
                  itemCount: count,
                  itemBuilder: (_, i) => PublicCourtTile(
                    number: i + 1,
                    visual: [
                      CourtVisual.available,
                      CourtVisual.occupied,
                      CourtVisual.checking,
                    ][i % 3],
                    waitingCount: i,
                    calledTicket: i == 0 ? 'A123' : null,
                  ),
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        final grid = tester.widget<GridView>(find.byType(GridView));
        final delegate =
            grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
        expect(delegate.crossAxisCount, size.width >= size.height ? 4 : 3);
        expect(find.byKey(const ValueKey('public-court-13')), findsNothing);
        expect(find.text('대기 없음'), findsOneWidget);
        expect(find.byKey(const ValueKey('public-court-1')), findsOneWidget);
        if (size.width >= 1920) {
          expect(
            find.byType(PublicCourtTile),
            findsNWidgets(count > 12 ? 12 : count),
          );
          final first = tester.getSize(
            find.byKey(const ValueKey('public-court-1')),
          );
          expect(first.height, greaterThan(size.height * .25));
        }
      });
    }
  }

  testWidgets('server warning shows last update; healthy header stays small', (
    tester,
  ) async {
    final timestamp = DateTime(2026, 10, 23, 14, 15, 16);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CourtConnectionBanner(
            connected: false,
            lastUpdatedAt: timestamp,
          ),
        ),
      ),
    );
    expect(find.byKey(const ValueKey('connection-warning')), findsOneWidget);
    expect(find.text('마지막 갱신 시각 14:15:16'), findsOneWidget);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CourtConnectionBanner(
            connected: true,
            lastUpdatedAt: DateTime.now(),
          ),
        ),
      ),
    );
    expect(find.text('서버 연결됨'), findsNothing);
    expect(find.textContaining('마지막 갱신'), findsNothing);
  });

  testWidgets('ten seconds without a UI update shows stale banner', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CourtConnectionBanner(
            connected: true,
            lastUpdatedAt: DateTime.now().subtract(const Duration(seconds: 11)),
          ),
        ),
      ),
    );
    expect(find.text('화면 갱신이 지연되고 있어요'), findsOneWidget);
    expect(find.byKey(const ValueKey('connection-warning')), findsOneWidget);
  });

  testWidgets('waiting count and called ticket use existing queue data only', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: PublicCourtTile(
            number: 1,
            visual: CourtVisual.occupied,
            waitingCount: 4,
            calledTicket: 'B052',
          ),
        ),
      ),
    );
    expect(find.text('대기 4팀'), findsOneWidget);
    expect(find.text('B052번 티켓 입장하세요'), findsOneWidget);
    expect(find.textContaining('사용 경과'), findsNothing);
  });
}
