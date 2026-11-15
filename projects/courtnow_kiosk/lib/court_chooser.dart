import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Presentation only. Reservation eligibility and callbacks belong to the caller.
class KioskCourtChooser extends StatefulWidget {
  final int courtCount;
  final List<int> statuses;
  final Map<String, dynamic> observations;
  final Map<int, int> queueCounts;
  final int? selected;
  final bool connected;
  final ValueChanged<int> onSelect;
  final VoidCallback? onReserve;
  final VoidCallback? onWait;
  final VoidCallback onBack;
  final VoidCallback onIdle;
  final ValueNotifier<int>? activity;
  const KioskCourtChooser({
    super.key,
    required this.courtCount,
    required this.statuses,
    required this.observations,
    required this.queueCounts,
    required this.selected,
    required this.connected,
    required this.onSelect,
    required this.onReserve,
    required this.onWait,
    required this.onBack,
    required this.onIdle,
    this.activity,
  });

  @override
  State<KioskCourtChooser> createState() => _KioskCourtChooserState();
}

class _KioskCourtChooserState extends State<KioskCourtChooser> {
  Timer? _idle;
  void _resetIdle() {
    _idle?.cancel();
    _idle = Timer(const Duration(seconds: 60), widget.onIdle);
  }

  @override
  void initState() {
    super.initState();
    widget.activity?.addListener(_resetIdle);
    _resetIdle();
  }

  @override
  void dispose() {
    widget.activity?.removeListener(_resetIdle);
    _idle?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _resetIdle(),
      onPointerSignal: (_) => _resetIdle(),
      child: LayoutBuilder(
        builder: (context, bounds) {
          // Preserve minimum touch/type sizes on small windows with scrolling.
          final height = math.max(1000.0, bounds.maxHeight);
          final width = math.max(1200.0, bounds.maxWidth);
          return SingleChildScrollView(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: width,
                height: height,
                child: ColoredBox(
                  color: Colors.white,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(32, 24, 32, 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            IconButton(
                              onPressed: widget.onBack,
                              tooltip: '관리자 메뉴',
                              constraints: const BoxConstraints(
                                minWidth: 56,
                                minHeight: 56,
                              ),
                              icon: const Icon(
                                Icons.settings_outlined,
                                size: 28,
                                color: Color(0xFF64748B),
                              ),
                            ),
                            const SizedBox(width: 16),
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '이용할 코트를 선택해 주세요',
                                    style: TextStyle(
                                      fontSize: 34,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF16352B),
                                    ),
                                  ),
                                  SizedBox(height: 6),
                                  Text(
                                    '빈 코트를 누르면 바로 예약할 수 있어요',
                                    style: TextStyle(
                                      fontSize: 22,
                                      color: Color(0xFF52635C),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        if (!widget.connected)
                          Container(
                            margin: const EdgeInsets.only(top: 16),
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFF7DB),
                              borderRadius: BorderRadius.circular(24),
                            ),
                            child: const Text(
                              '연결이 불안정해요. 잠시 후 다시 시도해 주세요',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 22,
                                color: Color(0xFF754D00),
                              ),
                            ),
                          ),
                        const SizedBox(height: 24),
                        Expanded(
                          child: LayoutBuilder(
                            builder: (_, grid) {
                              const gap = 20.0;
                              return GridView.builder(
                                physics: const NeverScrollableScrollPhysics(),
                                padding: EdgeInsets.zero,
                                gridDelegate:
                                    SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: 4,
                                      mainAxisExtent:
                                          (grid.maxHeight - gap * 2) / 3,
                                      mainAxisSpacing: gap,
                                      crossAxisSpacing: gap,
                                    ),
                                itemCount: math.min(widget.courtCount, 12),
                                itemBuilder: (_, i) => FriendlyCourtCard(
                                  number: i + 1,
                                  status: i < widget.statuses.length
                                      ? widget.statuses[i]
                                      : -1,
                                  unknown:
                                      (widget.observations['$i']
                                          as Map?)?['status'] ==
                                      'unknown',
                                  waiting: widget.queueCounts[i] ?? 0,
                                  selected: widget.selected == i,
                                  onTap: () => widget.onSelect(i),
                                ),
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          widget.selected == null
                              ? '코트를 먼저 선택해 주세요'
                              : '${widget.selected! + 1}번 코트를 선택했어요',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 22,
                            color: Color(0xFF52635C),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              flex: 2,
                              child: SizedBox(
                                height: 76,
                                child: ElevatedButton(
                                  onPressed: widget.onReserve,
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: const Color(0xFF167340),
                                    foregroundColor: Colors.white,
                                    disabledBackgroundColor: const Color(
                                      0xFFE2E8E6,
                                    ),
                                    disabledForegroundColor: const Color(
                                      0xFF52635C,
                                    ),
                                    elevation: 0,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(24),
                                    ),
                                  ),
                                  child: const Text(
                                    '이 코트로 예약하기',
                                    style: TextStyle(
                                      fontSize: 26,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 20),
                            Expanded(
                              child: SizedBox(
                                height: 76,
                                child: OutlinedButton(
                                  onPressed: widget.onWait,
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: const Color(0xFF24523D),
                                    disabledForegroundColor: const Color(
                                      0xFF64746C,
                                    ),
                                    side: const BorderSide(
                                      color: Color(0xFF9DB4A7),
                                      width: 2,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(24),
                                    ),
                                  ),
                                  child: const Text(
                                    '대기 등록하기',
                                    style: TextStyle(
                                      fontSize: 24,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class FriendlyCourtCard extends StatefulWidget {
  final int number, status, waiting;
  final bool unknown, selected;
  final VoidCallback onTap;
  const FriendlyCourtCard({
    super.key,
    required this.number,
    required this.status,
    required this.waiting,
    required this.unknown,
    required this.selected,
    required this.onTap,
  });
  @override
  State<FriendlyCourtCard> createState() => _FriendlyCourtCardState();
}

class _FriendlyCourtCardState extends State<FriendlyCourtCard> {
  bool _pressed = false;
  @override
  Widget build(BuildContext context) {
    final checking = widget.status < 0;
    final available = !checking && widget.status == 0;
    final label = checking
        ? '연결 대기'
        : available
        ? '사용 가능'
        : widget.status == 1
        ? '예약됨'
        : '사용 중';
    final icon = checking
        ? Icons.help_outline_rounded
        : available
        ? Icons.check_circle_outline_rounded
        : widget.status == 1
        ? Icons.schedule_rounded
        : Icons.people_alt_outlined;
    final color = checking
        ? const Color(0xFF805F18)
        : available
        ? const Color(0xFF166534)
        : const Color(0xFF52635C);
    final background = checking
        ? const Color(0xFFFCFAF2)
        : available
        ? const Color(0xFFEDF9EF)
        : const Color(0xFFF3F5F4);
    return Semantics(
      button: true,
      selected: widget.selected,
      label: '${widget.number}번 코트, $label',
      child: AnimatedScale(
        scale: _pressed ? .98 : 1,
        duration: const Duration(milliseconds: 100),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: ValueKey('friendly-court-${widget.number}'),
            borderRadius: BorderRadius.circular(28),
            onTap: widget.onTap,
            onHighlightChanged: (value) => setState(() => _pressed = value),
            child: Ink(
              decoration: BoxDecoration(
                color: background,
                borderRadius: BorderRadius.circular(28),
                border: Border.all(
                  color: widget.selected
                      ? const Color(0xFF2563EB)
                      : available
                      ? color
                      : const Color(0xFFCCD8D0),
                  width: widget.selected || available ? 3 : 1.5,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${widget.number}번 코트',
                            style: const TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF243C30),
                            ),
                          ),
                        ),
                        if (widget.selected)
                          const Icon(
                            Icons.check_circle,
                            color: Color(0xFF2563EB),
                            size: 30,
                          ),
                      ],
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(icon, color: color, size: 30),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            label,
                            style: TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.w800,
                              color: color,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Text(
                      checking
                          ? ''
                          : widget.waiting > 0
                          ? '대기 ${widget.waiting}팀'
                          : available
                          ? '바로 이용할 수 있어요'
                          : '대기 없음',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 20,
                        color: Color(0xFF52635C),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
