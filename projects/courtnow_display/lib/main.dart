import 'package:flutter/material.dart';
import 'package:courtnow_shared/courtnow_api.dart';
import 'dart:async';

// =========================================================
// 진입점
// =========================================================
void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const DisplayApp());
}

class DisplayApp extends StatelessWidget {
  const DisplayApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'CourtNow 현황판',
      theme: ThemeData(scaffoldBackgroundColor: const Color(0xFF0A0A0F)),
      home: const DisplayScreen(),
    );
  }
}

// =========================================================
// 색상
// =========================================================
class DColors {
  static const bg          = Color(0xFF0A0A0F);
  static const surface     = Color(0xFF14141C);
  static const border      = Color(0xFF1E1E2E);
  static const available   = Color(0xFF00E676);
  static const reserved    = Color(0xFFFF9100);
  static const inUse       = Color(0xFFFF1744);
  static const accent      = Color(0xFF448AFF);
  static const textPrimary = Color(0xFFEEEEFF);
  static const textDim     = Color(0xFF5A5A7A);
}

String statusText(int s) {
  switch (s) {
    case 0: return '사용가능';
    case 1: return '예약됨';
    case 2: return '경기중';
    default: return '-';
  }
}

Color statusColor(int s) {
  switch (s) {
    case 0: return DColors.available;
    case 1: return DColors.reserved;
    case 2: return DColors.inUse;
    default: return DColors.textDim;
  }
}

// =========================================================
// 현황판 메인 화면
// =========================================================
class DisplayScreen extends StatefulWidget {
  const DisplayScreen({super.key});

  @override
  State<DisplayScreen> createState() => _DisplayScreenState();
}

class _DisplayScreenState extends State<DisplayScreen> {
  static const gymId = 'CYzgOAjqJcaKUqq8Z9Uq';

  @override
  void initState() {
    super.initState();
  }

  @override
  void dispose() {
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DColors.bg,
      body: StreamBuilder<DocumentSnapshot>(
        stream: CourtDatabase.instance
            .collection('gyms').doc(gymId).snapshots(),
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(
              child: CircularProgressIndicator(color: DColors.accent));
          }

          final data = snapshot.data!.data() as Map<String, dynamic>? ?? {};
          final gymName     = data['name'] as String? ?? '체육관';
          final courtCount  = data['courtCount'] as int? ?? 0;
          final courtStatus = List<int>.from(
              data['courtStatus'] ?? List.filled(courtCount, 0));
          final courtTickets = Map<String, dynamic>.from(
            data['courtTickets'] as Map? ?? {});

          final availableCount = courtStatus.where((s) => s == 0).length;
          final inUseCount     = courtStatus.where((s) => s == 2).length;
          final reservedCount  = courtStatus.where((s) => s == 1).length;

          return StreamBuilder<QuerySnapshot>(
            stream: CourtDatabase.instance
                .collection('gyms').doc(gymId)
                .collection('queue')
                .snapshots(),
            builder: (context, queueSnap) {
              // 코트별 대기 티켓번호 목록
              final queueTickets = <int, List<String>>{};
              final calledByCourt = <int, Map<String, dynamic>>{};
              if (queueSnap.hasData) {
                for (final doc in queueSnap.data!.docs) {
                  final d = doc.data() as Map<String, dynamic>;
                  final courtIdx = d['courtIndex'] as int? ?? -1;
                  final ticket   = d['ticketNumber']?.toString() ?? '';
                  if (d['status'] == 'waiting' && courtIdx >= 0 && ticket.isNotEmpty) {
                    queueTickets.putIfAbsent(courtIdx, () => []).add(ticket);
                  } else if (d['status'] == 'called' && courtIdx >= 0) {
                    calledByCourt[courtIdx] = d;
                  }
                }
              }

              return Column(
                children: [
                  // 헤더
                  _buildHeader(gymName, availableCount, reservedCount, inUseCount),

                  // 호출 배너
                  ..._buildCallBanners(calledByCourt),

                  // 코트 그리드
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: _buildCourtGrid(
                        courtStatus, courtTickets, courtCount, queueTickets,
                        calledByCourt),
                    ),
                  ),

                  // 하단 범례
                  _buildLegend(),
                ],
              );
            },
          );
        },
      ),
    );
  }

  // ── 헤더 ────────────────────────────────────────────────
  Widget _buildHeader(String name, int avail, int reserved, int inUse) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 20),
      decoration: const BoxDecoration(
        color: DColors.surface,
        border: Border(bottom: BorderSide(color: DColors.border, width: 1))),
      child: Row(
        children: [
          // 로고 + 체육관 이름
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('CourtNow', style: TextStyle(
                fontSize: 14, fontWeight: FontWeight.w700,
                color: DColors.accent, letterSpacing: 2)),
              const SizedBox(height: 2),
              Text(name, style: const TextStyle(
                fontSize: 28, fontWeight: FontWeight.w800,
                color: DColors.textPrimary, letterSpacing: -0.5)),
            ],
          ),
          const Spacer(),

          // 요약 통계
          _StatChip(label: '사용가능', count: avail, color: DColors.available),
          const SizedBox(width: 12),
          _StatChip(label: '예약됨', count: reserved, color: DColors.reserved),
          const SizedBox(width: 12),
          _StatChip(label: '경기중', count: inUse, color: DColors.inUse),
          const SizedBox(width: 24),

          // 실시간 시계
          _ClockWidget(),
        ],
      ),
    );
  }

  // ── 호출 배너 ────────────────────────────────────────────
  List<Widget> _buildCallBanners(Map<int, Map<String, dynamic>> calledByCourt) {
    final banners = <Widget>[];
    for (final entry in calledByCourt.entries) {
      banners.add(_CallBanner(
        courtNumber: entry.key + 1,
        ticketNumber: entry.value['ticketNumber']?.toString() ?? '',
      ));
    }
    return banners;
  }

  // ── 코트 그리드 ──────────────────────────────────────────
  Widget _buildCourtGrid(
      List<int> courtStatus,
      Map<String, dynamic> courtTickets,
      int courtCount,
      Map<int, List<String>> queueTickets,
      Map<int, Map<String, dynamic>> calledByCourt) {

    final crossCount = courtCount <= 4 ? 2
                     : courtCount <= 6 ? 3
                     : courtCount <= 9 ? 3 : 4;

    return GridView.builder(
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossCount,
        crossAxisSpacing: 16,
        mainAxisSpacing: 16,
        childAspectRatio: 1.2,
      ),
      itemCount: courtCount,
      itemBuilder: (context, i) {
        final status = i < courtStatus.length ? courtStatus[i] : 0;
        final ticket = courtTickets['$i']?.toString() ?? '';
        final isCall = calledByCourt.containsKey(i);
        final waitingTickets = queueTickets[i] ?? [];

        return _CourtCard(
          courtNumber: i + 1,
          status: status,
          ticketNumber: ticket,
          isCallActive: isCall,
          waitingTickets: waitingTickets,
        );
      },
    );
  }

  // ── 하단 범례 ─────────────────────────────────────────────
  Widget _buildLegend() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 14),
      decoration: const BoxDecoration(
        color: DColors.surface,
        border: Border(top: BorderSide(color: DColors.border, width: 1))),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _LegendDot(color: DColors.available, label: '사용가능'),
          const SizedBox(width: 32),
          _LegendDot(color: DColors.reserved, label: '예약됨'),
          const SizedBox(width: 32),
          _LegendDot(color: DColors.inUse, label: '경기중'),
        ],
      ),
    );
  }
}

// =========================================================
// 호출 배너 (코트가 빈 순간 표시)
// =========================================================
class _CallBanner extends StatefulWidget {
  final int courtNumber;
  final String ticketNumber;
  const _CallBanner({
    required this.courtNumber,
    required this.ticketNumber,
  });

  @override
  State<_CallBanner> createState() => _CallBannerState();
}

class _CallBannerState extends State<_CallBanner>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _anim;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 600));
    _anim = CurvedAnimation(parent: _ctrl, curve: Curves.easeOutBack);
    _ctrl.forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ScaleTransition(
      scale: _anim,
      child: Container(
        margin: const EdgeInsets.fromLTRB(24, 12, 24, 0),
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
        decoration: BoxDecoration(
          color: DColors.available.withOpacity(0.15),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: DColors.available, width: 2)),
        child: Row(
          children: [
            // 깜빡이는 아이콘
            _PulsingDot(color: DColors.available),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${widget.courtNumber}번 코트 입장하세요!',
                    style: const TextStyle(
                      fontSize: 22, fontWeight: FontWeight.w800,
                      color: DColors.available, letterSpacing: -0.3),
                  ),
                  Text(
                    '티켓 ${widget.ticketNumber}번',
                    style: TextStyle(
                      fontSize: 14,
                      color: DColors.available.withOpacity(0.8),
                      fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// =========================================================
// 코트 카드
// =========================================================
class _CourtCard extends StatelessWidget {
  final int courtNumber;
  final int status;
  final String ticketNumber;
  final bool isCallActive;
  final List<String> waitingTickets;

  const _CourtCard({
    required this.courtNumber,
    required this.status,
    required this.ticketNumber,
    required this.isCallActive,
    required this.waitingTickets,
  });

  @override
  Widget build(BuildContext context) {
    final color = statusColor(status);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 400),
      decoration: BoxDecoration(
        color: DColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isCallActive ? DColors.available : color.withOpacity(0.4),
          width: isCallActive ? 2.5 : 1.5),
        boxShadow: isCallActive ? [
          BoxShadow(color: DColors.available.withOpacity(0.3),
            blurRadius: 20, spreadRadius: 2)
        ] : [],
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 코트 번호 + 상태 뱃지
            Row(
              children: [
                Text('코트 $courtNumber', style: const TextStyle(
                  fontSize: 16, fontWeight: FontWeight.w600,
                  color: DColors.textPrimary)),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: color.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: color.withOpacity(0.5))),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(width: 6, height: 6,
                        decoration: BoxDecoration(
                          color: color, shape: BoxShape.circle)),
                      const SizedBox(width: 5),
                      Text(statusText(status), style: TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w700,
                        color: color)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),

            // 입장 안내 or 상태
            if (isCallActive) ...[
              const Text('입장하세요!', style: TextStyle(
                fontSize: 24, fontWeight: FontWeight.w900,
                color: DColors.available, letterSpacing: -0.5)),
              const SizedBox(height: 2),
              Text('다음 순서 호출', style: TextStyle(
                fontSize: 12, color: DColors.available.withOpacity(0.7))),
            ] else if (status == 2) ...[
              const Text('경기 중', style: TextStyle(
                fontSize: 24, fontWeight: FontWeight.w900,
                color: DColors.inUse, letterSpacing: -0.5)),
              const SizedBox(height: 2),
              const Text('코트 사용 중', style: TextStyle(
                fontSize: 12, color: DColors.textDim)),
            ] else ...[
              const Text('사용가능', style: TextStyle(
                fontSize: 24, fontWeight: FontWeight.w900,
                color: DColors.available, letterSpacing: -0.5)),
              const SizedBox(height: 2),
              const Text('즉시 입장 가능', style: TextStyle(
                fontSize: 12, color: DColors.textDim)),
            ],

            // 대기 티켓 목록
            if (waitingTickets.isNotEmpty) ...[
              const SizedBox(height: 10),
              const Divider(color: Color(0xFF1E1E2E), height: 1),
              const SizedBox(height: 8),
              Text('대기 ${waitingTickets.length}팀',
                style: const TextStyle(
                  fontSize: 11, color: DColors.textDim,
                  fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: waitingTickets.map((t) => Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: DColors.reserved.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: DColors.reserved.withOpacity(0.4))),
                  child: Text('티켓 $t',
                    style: const TextStyle(
                      fontSize: 11, color: DColors.reserved,
                      fontWeight: FontWeight.w600)),
                )).toList(),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// =========================================================
// 깜빡이는 점
// =========================================================
class _PulsingDot extends StatefulWidget {
  final Color color;
  const _PulsingDot({required this.color});

  @override
  State<_PulsingDot> createState() => _PulsingDotState();
}

class _PulsingDotState extends State<_PulsingDot>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800))
      ..repeat(reverse: true);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, __) => Container(
        width: 16, height: 16,
        decoration: BoxDecoration(
          color: widget.color.withOpacity(0.5 + _ctrl.value * 0.5),
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(color: widget.color.withOpacity(_ctrl.value * 0.6),
              blurRadius: 8 + _ctrl.value * 8)
          ],
        ),
      ),
    );
  }
}

// =========================================================
// 실시간 시계
// =========================================================
class _ClockWidget extends StatefulWidget {
  @override
  State<_ClockWidget> createState() => _ClockWidgetState();
}

class _ClockWidgetState extends State<_ClockWidget> {
  late Timer _timer;
  late DateTime _now;

  @override
  void initState() {
    super.initState();
    _now = DateTime.now();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final h = _now.hour.toString().padLeft(2, '0');
    final m = _now.minute.toString().padLeft(2, '0');
    final s = _now.second.toString().padLeft(2, '0');
    return Text('$h:$m:$s', style: const TextStyle(
      fontSize: 22, fontWeight: FontWeight.w700,
      color: DColors.textPrimary, fontFeatures: [FontFeature.tabularFigures()],
      letterSpacing: 2));
  }
}

// =========================================================
// 통계 칩
// =========================================================
class _StatChip extends StatelessWidget {
  final String label;
  final int count;
  final Color color;
  const _StatChip({required this.label, required this.count, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(0.3))),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 8, height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 8),
          Text(label, style: TextStyle(
            fontSize: 13, color: color.withOpacity(0.8))),
          const SizedBox(width: 6),
          Text('$count', style: TextStyle(
            fontSize: 16, fontWeight: FontWeight.w800, color: color)),
        ],
      ),
    );
  }
}

// =========================================================
// 범례 점
// =========================================================
class _LegendDot extends StatelessWidget {
  final Color color;
  final String label;
  const _LegendDot({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Container(width: 10, height: 10,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
      const SizedBox(width: 8),
      Text(label, style: const TextStyle(
        fontSize: 13, color: DColors.textDim)),
    ]);
  }
}

