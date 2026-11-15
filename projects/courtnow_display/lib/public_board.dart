import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Presentation only: never changes the court's stored status or observations.
class CourtVisual {
  final String label;
  final Color color;
  final IconData icon;
  const CourtVisual(this.label, this.color, this.icon);

  // Accent colors meet WCAG AA against the neutral slate surface.
  static const available = CourtVisual(
    '사용 가능',
    Color(0xFF4ADE80),
    Icons.check_circle_outline,
  );
  static const occupied = CourtVisual(
    '사용 중',
    Color(0xFFF87171),
    Icons.sports_tennis,
  );
  static const reserved = CourtVisual(
    '입장 대기',
    Color(0xFFFBBF24),
    Icons.confirmation_number_outlined,
  );
  static const checking = CourtVisual(
    '연결 대기',
    Color(0xFFFBBF24),
    Icons.hourglass_top,
  );

  Color get background => const Color(0xFF273449);

  static CourtVisual forCourt(int status, bool unknown) {
    if (status == 0) return available;
    if (status == 1) return reserved;
    if (status == 2) return occupied;
    return checking;
  }
}

class CourtConnectionBanner extends StatefulWidget {
  final bool connected;
  final DateTime? lastUpdatedAt;
  const CourtConnectionBanner({
    super.key,
    required this.connected,
    this.lastUpdatedAt,
  });

  @override
  State<CourtConnectionBanner> createState() => _CourtConnectionBannerState();
}

class _CourtConnectionBannerState extends State<CourtConnectionBanner> {
  Timer? _timer;
  DateTime? _lastUpdatedAt;

  @override
  void initState() {
    super.initState();
    _lastUpdatedAt =
        widget.lastUpdatedAt ?? (widget.connected ? DateTime.now() : null);
    // This timer rebuilds only the banner, never the API StreamBuilder.
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didUpdateWidget(covariant CourtConnectionBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.lastUpdatedAt != null) _lastUpdatedAt = widget.lastUpdatedAt;
    if (!oldWidget.connected &&
        widget.connected &&
        widget.lastUpdatedAt == null) {
      _lastUpdatedAt = DateTime.now();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final stale =
        _lastUpdatedAt != null &&
        DateTime.now().difference(_lastUpdatedAt!) >=
            const Duration(seconds: 10);
    final warning = !widget.connected || stale;
    if (!warning) return const SizedBox.shrink();
    final width = MediaQuery.sizeOf(context).width;
    final scale = (width / 1920).clamp(.8, 2.0);
    final last = _lastUpdatedAt?.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    final timestamp = last == null
        ? null
        : '${two(last.hour)}:${two(last.minute)}:${two(last.second)}';
    return Semantics(
      liveRegion: warning,
      child: Container(
        key: ValueKey(warning ? 'connection-warning' : 'connection-healthy'),
        width: double.infinity,
        padding: EdgeInsets.symmetric(
          horizontal: 24 * scale,
          vertical: (warning ? 18 : 12) * scale,
        ),
        decoration: BoxDecoration(
          color: warning
              ? CourtVisual.checking.background
              : const Color(0xFF1E293B),
          border: warning
              ? Border.all(color: CourtVisual.checking.color, width: 2)
              : null,
          borderRadius: BorderRadius.circular(16 * scale),
        ),
        child: Wrap(
          alignment: warning ? WrapAlignment.center : WrapAlignment.end,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12 * scale,
          runSpacing: 8,
          children: [
            Icon(
              warning ? Icons.wifi_off : Icons.check_circle_outline,
              color: warning
                  ? CourtVisual.checking.color
                  : const Color(0xFFCBD5E1),
              size: (warning ? 28 : 20) * scale,
            ),
            Text(
              warning
                  ? (widget.connected ? '화면 갱신이 지연되고 있어요' : '서버 연결이 끊겼어요')
                  : '서버 연결됨',
              style: TextStyle(
                color: warning
                    ? CourtVisual.checking.color
                    : const Color(0xFFCBD5E1),
                fontSize: (warning ? 24 : 16) * scale,
                fontWeight: warning ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
            if (warning && timestamp != null)
              Text(
                '마지막 갱신 시각 $timestamp',
                style: TextStyle(
                  color: const Color(0xFFF1F5F9),
                  fontSize: 20 * scale,
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class ResponsiveCourtGrid extends StatelessWidget {
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  const ResponsiveCourtGrid({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
  });

  @override
  Widget build(BuildContext context) {
    if (itemCount == 0) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, bounds) {
        final landscape = bounds.maxWidth >= bounds.maxHeight;
        final columns = landscape ? 4 : 3;
        final rows = landscape ? 3 : 4;
        final gap = (bounds.maxWidth * .01).clamp(16.0, 24.0);
        final tileHeight = math.max(
          0.0,
          (bounds.maxHeight - gap * (rows - 1)) / rows,
        );
        return GridView.builder(
          key: ValueKey('court-grid-$columns-columns'),
          padding: EdgeInsets.zero,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisExtent: tileHeight,
            mainAxisSpacing: gap,
            crossAxisSpacing: gap,
          ),
          itemCount: math.min(itemCount, 12),
          itemBuilder: itemBuilder,
        );
      },
    );
  }
}

class PublicCourtTile extends StatelessWidget {
  final int number;
  final CourtVisual visual;
  final int? waitingCount;
  final String? calledTicket;
  final List<String> waitingTickets;
  const PublicCourtTile({
    super.key,
    required this.number,
    required this.visual,
    this.waitingCount,
    this.calledTicket,
    this.waitingTickets = const [],
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, bounds) {
        final short = math.min(bounds.maxWidth, bounds.maxHeight);
        final pad = short * .07;
        final statusSize = math.min(
          bounds.maxWidth / 5.8,
          bounds.maxHeight * .23,
        );
        final numberSize = short * .10;
        final queueSize = short * .105;
        final ticket = calledTicket;
        return Semantics(
          container: true,
          label: '코트 $number, ${visual.label}',
          child: Container(
            key: ValueKey('public-court-$number'),
            padding: EdgeInsets.all(pad),
            decoration: BoxDecoration(
              color: visual.background,
              borderRadius: BorderRadius.circular(short * .06),
              border: Border.all(color: visual.color, width: 2),
              boxShadow: [
                BoxShadow(
                  color: visual.color.withValues(alpha: .12),
                  blurRadius: 24,
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.topLeft,
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: short * .04,
                      vertical: short * .018,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF334155),
                      borderRadius: BorderRadius.circular(short * .03),
                    ),
                    child: Text(
                      '코트 $number',
                      style: TextStyle(
                        color: const Color(0xFFF1F5F9),
                        fontSize: numberSize,
                        fontWeight: FontWeight.w700,
                        height: 1.2,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            visual.icon,
                            color: visual.color,
                            size: statusSize * .85,
                          ),
                          SizedBox(width: statusSize * .22),
                          Text(
                            visual.label,
                            key: ValueKey('court-$number-status'),
                            style: TextStyle(
                              color: visual.color,
                              fontSize: statusSize,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -statusSize * .02,
                              height: 1.15,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (waitingCount != null)
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.center,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.groups_outlined,
                          color: const Color(0xFFCBD5E1),
                          size: queueSize,
                        ),
                        SizedBox(width: queueSize * .25),
                        Text(
                          waitingCount == 0 ? '대기 없음' : '대기 $waitingCount팀',
                          style: TextStyle(
                            color: const Color(0xFFCBD5E1),
                            fontSize: queueSize,
                            fontWeight: FontWeight.w700,
                            height: 1.25,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (waitingCount != null && waitingTickets.isNotEmpty) ...[
                  SizedBox(height: short * .025),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '대기 티켓: ${waitingTickets.map((t) => '$t번').join(', ')}',
                      style: TextStyle(
                        color: const Color(0xFFCBD5E1),
                        fontSize: queueSize * .75,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
                if (ticket != null && ticket.isNotEmpty) ...[
                  SizedBox(height: short * .025),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.center,
                    child: Text(
                      '$ticket번 티켓 입장하세요',
                      style: TextStyle(
                        color: const Color(0xFFF1F5F9),
                        fontSize: queueSize * .75,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
