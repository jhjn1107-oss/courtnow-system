import 'package:flutter/material.dart';
import 'package:courtnow_shared/courtnow_api.dart';
import 'dart:convert';
import 'dart:io';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const CourtNowApp());
}

class AppColors {
  static const Color bg            = Color(0xFFF5F5F5);
  static const Color surface       = Colors.white;
  static const Color textPrimary   = Color(0xFF1A1A1A);
  static const Color textSecondary = Color(0xFF888888);
  static const Color textTertiary  = Color(0xFFBBBBBB);
  static const Color border        = Color(0xFFEEEEEE);
  static const Color divider       = Color(0xFFF0F0F0);
  static const Color available     = Color(0xFF34C759);
  static const Color reserved      = Color(0xFFFF9500);
  static const Color inUse         = Color(0xFFFF3B30);
  static const Color waiting       = Color(0xFF8E8E93);
  static const Color accent        = Color(0xFF007AFF);
}

Color statusColor(int s) {
  switch (s) {
    case 0: return AppColors.available;
    case 1: return AppColors.reserved;
    case 2: return AppColors.inUse;
    default: return AppColors.textTertiary;
  }
}

String statusText(int s) {
  switch (s) {
    case 0: return '사용가능';
    case 1: return '예약됨';
    case 2: return '경기중';
    default: return '-';
  }
}

// =========================================================
// 코트 위치 모델
// =========================================================
class CourtPosition {
  final int row;
  final int col;
  final bool vertical;

  CourtPosition({required this.row, required this.col, required this.vertical});

  factory CourtPosition.fromMap(Map<String, dynamic> map) {
    return CourtPosition(
      row: map['row'] as int? ?? 0,
      col: map['col'] as int? ?? 0,
      vertical: map['vertical'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toMap() => {'row': row, 'col': col, 'vertical': vertical};
}

List<CourtPosition> parseCourtPositions(Map<String, dynamic> data) {
  final courtCount = data['courtCount'] as int? ?? 0;
  final positionsRaw = data['courtPositions'] as List<dynamic>?;

  if (positionsRaw != null && positionsRaw.isNotEmpty) {
    return positionsRaw
        .map((p) => CourtPosition.fromMap(Map<String, dynamic>.from(p)))
        .toList();
  }

  final orientations = data['courtOrientations'] as List<dynamic>?;
  const cols = 3;
  return List.generate(courtCount, (i) {
    final isVert = orientations != null && i < orientations.length
        ? orientations[i] as bool
        : false;
    return CourtPosition(row: i ~/ cols, col: i % cols, vertical: isVert);
  });
}

// =========================================================
// 앱
// =========================================================
class CourtNowApp extends StatelessWidget {
  const CourtNowApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        scaffoldBackgroundColor: AppColors.bg,
        splashColor: Colors.grey.withOpacity(0.05),
        highlightColor: Colors.grey.withOpacity(0.05),
      ),
      home: const MainScreen(),
    );
  }
}

// =========================================================
// 메인 화면
// =========================================================
class MainScreen extends StatefulWidget {
  const MainScreen({super.key});
  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  int _selectedIndex = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: IndexedStack(
        index: _selectedIndex,
        children: const [GymListScreen(), CongestionScreen()],
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: AppColors.surface,
          border: Border(top: BorderSide(color: AppColors.border, width: 0.5)),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _NavItem(icon: Icons.home_rounded, label: '홈',
                  isSelected: _selectedIndex == 0,
                  onTap: () => setState(() => _selectedIndex = 0)),
                _NavItem(icon: Icons.analytics_outlined, label: '혼잡도',
                  isSelected: _selectedIndex == 1,
                  onTap: () => setState(() => _selectedIndex = 1)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isSelected;
  final VoidCallback onTap;
  const _NavItem({required this.icon, required this.label,
      required this.isSelected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 24,
                color: isSelected ? AppColors.textPrimary : AppColors.textTertiary),
            const SizedBox(height: 4),
            Text(label, style: TextStyle(fontSize: 11,
              fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
              color: isSelected ? AppColors.textPrimary : AppColors.textTertiary)),
          ],
        ),
      ),
    );
  }
}

// =========================================================
// 코트 셀 위젯
// =========================================================
class CourtCell extends StatelessWidget {
  final int status;
  final bool isVertical;
  final double cellSize;
  final int courtNumber;
  final VoidCallback? onTap;

  const CourtCell({
    super.key,
    required this.status,
    this.isVertical = false,
    this.cellSize = 60,
    this.courtNumber = 0,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = statusColor(status);
    final bgColor = color.withOpacity(0.15);
    final lineColor = color.withOpacity(0.5);

    final w = isVertical ? cellSize * 0.6 : cellSize;
    final h = isVertical ? cellSize : cellSize * 0.6;

    return GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: cellSize,
        height: cellSize,
        child: Center(
          child: Container(
            width: w,
            height: h,
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(3),
              border: Border.all(color: lineColor, width: 1.5),
            ),
            child: CustomPaint(
              painter: _CourtPainter(lineColor: lineColor, isVertical: isVertical),
              child: Center(
                child: Text('$courtNumber', style: TextStyle(
                  fontSize: w * 0.22,
                  fontWeight: FontWeight.w800,
                  color: color.withOpacity(0.6))),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CourtPainter extends CustomPainter {
  final Color lineColor;
  final bool isVertical;
  _CourtPainter({required this.lineColor, required this.isVertical});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = lineColor
      ..strokeWidth = 0.8
      ..style = PaintingStyle.stroke;
    final w = size.width;
    final h = size.height;

    if (isVertical) {
      canvas.drawLine(Offset(0, h / 2), Offset(w, h / 2), paint);
      canvas.drawLine(Offset(0, h * 0.25), Offset(w, h * 0.25), paint);
      canvas.drawLine(Offset(0, h * 0.75), Offset(w, h * 0.75), paint);
      canvas.drawLine(Offset(w / 2, 0), Offset(w / 2, h * 0.25), paint);
      canvas.drawLine(Offset(w / 2, h * 0.75), Offset(w / 2, h), paint);
    } else {
      canvas.drawLine(Offset(w / 2, 0), Offset(w / 2, h), paint);
      canvas.drawLine(Offset(w * 0.25, 0), Offset(w * 0.25, h), paint);
      canvas.drawLine(Offset(w * 0.75, 0), Offset(w * 0.75, h), paint);
      canvas.drawLine(Offset(0, h / 2), Offset(w * 0.25, h / 2), paint);
      canvas.drawLine(Offset(w * 0.75, h / 2), Offset(w, h / 2), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// =========================================================
// 코트 그리드 레이아웃
// =========================================================
class CourtLayoutGrid extends StatelessWidget {
  final List<CourtPosition> positions;
  final List<int> courtStatus;
  final double cellSize;
  final Function(int)? onCourtTap;

  const CourtLayoutGrid({
    super.key,
    required this.positions,
    required this.courtStatus,
    this.cellSize = 60,
    this.onCourtTap,
  });

  @override
  Widget build(BuildContext context) {
    if (positions.isEmpty) return const SizedBox.shrink();

    final maxRow = positions.map((p) => p.row).reduce((a, b) => a > b ? a : b);
    final maxCol = positions.map((p) => p.col).reduce((a, b) => a > b ? a : b);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(maxRow + 1, (row) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(maxCol + 1, (col) {
            final courtIndex = positions.indexWhere(
                (p) => p.row == row && p.col == col);

            if (courtIndex == -1) {
              return SizedBox(width: cellSize, height: cellSize);
            }

            final pos = positions[courtIndex];
            final status = courtIndex < courtStatus.length
                ? courtStatus[courtIndex] : 0;

            return CourtCell(
              status: status,
              isVertical: pos.vertical,
              cellSize: cellSize,
              courtNumber: courtIndex + 1,
              onTap: onCourtTap != null ? () => onCourtTap!(courtIndex) : null,
            );
          }),
        );
      }),
    );
  }
}

// =========================================================
// 체육관 목록 화면
// =========================================================
class GymListScreen extends StatelessWidget {
  const GymListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: const [
                  Text('CourtNow', style: TextStyle(
                    fontSize: 28, fontWeight: FontWeight.w800,
                    color: AppColors.textPrimary, letterSpacing: -0.5)),
                  SizedBox(height: 4),
                  Text('실시간 배드민턴 코트 현황',
                    style: TextStyle(fontSize: 14, color: AppColors.textSecondary)),
                ],
              ),
            ),
          ),
        ),
        StreamBuilder<QuerySnapshot>(
          stream: CourtDatabase.instance.collection('gyms').snapshots(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const SliverFillRemaining(
                child: Center(child: CircularProgressIndicator(
                  color: AppColors.textTertiary, strokeWidth: 2)));
            }
            final docs = snapshot.data?.docs ?? [];
            if (docs.isEmpty) {
              return const SliverFillRemaining(
                child: Center(child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.sports_tennis, size: 48, color: AppColors.textTertiary),
                    SizedBox(height: 12),
                    Text('등록된 체육관이 없습니다.',
                      style: TextStyle(color: AppColors.textSecondary, fontSize: 14)),
                  ],
                )));
            }

            return SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) => Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _GymCard(doc: docs[index]),
                  ),
                  childCount: docs.length,
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

// =========================================================
// 체육관 카드
// =========================================================
class _GymCard extends StatelessWidget {
  final QueryDocumentSnapshot doc;
  const _GymCard({required this.doc});

  @override
  Widget build(BuildContext context) {
    final data = doc.data() as Map<String, dynamic>;
    final gymName = data['name'] as String? ?? '체육관';
    final courtCount = data['courtCount'] as int? ?? 0;
    final courtStatus = List<int>.from(
      data['courtStatus'] ?? List.filled(courtCount, 0));
    final positions = parseCourtPositions(data);

    final inUseCount = courtStatus.where((s) => s == 2).length;
    final reservedCount = courtStatus.where((s) => s == 1).length;
    final availableCount = courtStatus.where((s) => s == 0).length;

    final busyRatio = courtCount > 0
        ? (inUseCount + reservedCount) / courtCount : 0.0;
    String levelText;
    Color levelColor;
    if (busyRatio > 0.7) {
      levelText = '혼잡';
      levelColor = AppColors.inUse;
    } else if (busyRatio > 0.3) {
      levelText = '보통';
      levelColor = AppColors.reserved;
    } else {
      levelText = '여유';
      levelColor = AppColors.available;
    }

    return GestureDetector(
      onTap: () => Navigator.push(context,
        MaterialPageRoute(builder: (_) => CourtDetailScreen(
          gymId: doc.id, gymName: gymName))),
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border, width: 0.5),
        ),
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              const Icon(Icons.location_on_outlined,
                  size: 18, color: AppColors.textSecondary),
              const SizedBox(width: 6),
              Expanded(child: Text(gymName, style: const TextStyle(
                fontSize: 17, fontWeight: FontWeight.w700,
                color: AppColors.textPrimary))),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: levelColor.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(20)),
                child: Text(levelText, style: TextStyle(
                  fontSize: 11, fontWeight: FontWeight.w700, color: levelColor)),
              ),
            ]),
            const SizedBox(height: 14),
            Row(children: [
              _MiniStat(icon: Icons.sports_tennis, count: inUseCount,
                  color: AppColors.inUse),
              const SizedBox(width: 14),
              _MiniStat(icon: Icons.schedule, count: reservedCount,
                  color: AppColors.reserved),
              const SizedBox(width: 14),
              _MiniStat(icon: Icons.check_circle_outline, count: availableCount,
                  color: AppColors.available),
              const SizedBox(width: 14),
              StreamBuilder<QuerySnapshot>(
                stream: CourtDatabase.instance
                    .collection('gyms').doc(doc.id)
                    .collection('queue')
                    .where('status', isEqualTo: 'waiting').snapshots(),
                builder: (context, qSnap) {
                  final qCount = qSnap.data?.docs.length ?? 0;
                  return _MiniStat(icon: Icons.people_outline,
                      count: qCount, color: AppColors.waiting);
                },
              ),
            ]),
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.bg,
                borderRadius: BorderRadius.circular(12)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Text('코트 ${courtCount}개',
                      style: const TextStyle(fontSize: 11,
                        color: AppColors.textSecondary, fontWeight: FontWeight.w500)),
                    const Spacer(),
                    const Icon(Icons.chevron_right_rounded,
                        size: 16, color: AppColors.textTertiary),
                  ]),
                  const SizedBox(height: 10),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: CourtLayoutGrid(
                      positions: positions,
                      courtStatus: courtStatus,
                      cellSize: 50,
                    ),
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

class _MiniStat extends StatelessWidget {
  final IconData icon;
  final int count;
  final Color color;
  const _MiniStat({required this.icon, required this.count, required this.color});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 12, color: color),
        const SizedBox(width: 3),
        Text('$count', style: const TextStyle(fontSize: 12,
          fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
      ],
    );
  }
}

// =========================================================
// 코트 상세 화면
// =========================================================
class CourtDetailScreen extends StatefulWidget {
  final String gymId;
  final String gymName;
  const CourtDetailScreen({super.key, required this.gymId, required this.gymName});

  @override
  State<CourtDetailScreen> createState() => _CourtDetailScreenState();
}

class _CourtDetailScreenState extends State<CourtDetailScreen> {
  _UdpListener? _udpListener;
  List<int>? _udpCourtStates;

  @override
  void initState() {
    super.initState();
    _startUdp();
  }

  Future<void> _startUdp() async {
    _udpListener = _UdpListener(onData: (data) {
      if (data['gym_id'] == widget.gymId) {
        final raw = data['court_states'] as List?;
        if (raw != null && mounted) {
          setState(() => _udpCourtStates = raw.cast<int>());
        }
      }
    });
    await _udpListener!.start();
  }

  @override
  void dispose() {
    _udpListener?.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            backgroundColor: AppColors.surface,
            elevation: 0,
            surfaceTintColor: Colors.transparent,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back_ios_new_rounded,
                  size: 18, color: AppColors.textPrimary),
              onPressed: () => Navigator.pop(context)),
            title: Text(widget.gymName, style: const TextStyle(
              fontSize: 17, fontWeight: FontWeight.w700,
              color: AppColors.textPrimary)),
            centerTitle: true,
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(0.5),
              child: Container(height: 0.5, color: AppColors.border)),
          ),

          StreamBuilder<DocumentSnapshot>(
            stream: CourtDatabase.instance
                .collection('gyms').doc(widget.gymId).snapshots(),
            builder: (context, gymSnap) {
              if (!gymSnap.hasData) {
                return const SliverFillRemaining(
                  child: Center(child: CircularProgressIndicator(
                    color: AppColors.textTertiary, strokeWidth: 2)));
              }

              final data = gymSnap.data!.data() as Map<String, dynamic>? ?? {};
              final courtCount = data['courtCount'] as int? ?? 0;
              final courtStatus = _udpCourtStates ??
                  List<int>.from(data['courtStatus'] ?? List.filled(courtCount, 0));
              final positions = parseCourtPositions(data);
              final inUseCount = courtStatus.where((s) => s == 2).length;
              final availableCount = courtStatus.where((s) => s == 0).length;

              return StreamBuilder<QuerySnapshot>(
                stream: CourtDatabase.instance
                    .collection('gyms').doc(widget.gymId)
                    .collection('queue')
                    .where('status', isEqualTo: 'waiting')
                    .snapshots(),
                builder: (context, queueSnap) {
                  final waitingDocs = queueSnap.data?.docs ?? [];
                  final queueCount = waitingDocs.length;

                  return SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 20, 16, 40),
                    sliver: SliverList(
                      delegate: SliverChildListDelegate([
                        // 요약
                        Container(
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: AppColors.border, width: 0.5)),
                          padding: const EdgeInsets.symmetric(vertical: 20),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              _CountItem(value: '$courtCount', label: '전체',
                                  color: AppColors.textPrimary),
                              Container(width: 0.5, height: 28, color: AppColors.border),
                              _CountItem(value: '$availableCount', label: '사용가능',
                                  color: AppColors.available),
                              Container(width: 0.5, height: 28, color: AppColors.border),
                              _CountItem(value: '$inUseCount', label: '경기중',
                                  color: AppColors.inUse),
                              Container(width: 0.5, height: 28, color: AppColors.border),
                              _CountItem(value: '$queueCount', label: '대기',
                                  color: AppColors.waiting),
                            ],
                          ),
                        ),
                        const SizedBox(height: 24),

                        // 코트 현황
                        const Text('코트 현황', style: TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary)),
                        const SizedBox(height: 12),
                        Container(
                          width: double.infinity,
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: AppColors.border, width: 0.5)),
                          padding: const EdgeInsets.all(16),
                          child: Column(children: [
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: CourtLayoutGrid(
                                positions: positions,
                                courtStatus: courtStatus,
                                cellSize: 70,
                              ),
                            ),
                            const SizedBox(height: 16),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                _Legend(color: AppColors.available, label: '사용가능'),
                                const SizedBox(width: 16),
                                _Legend(color: AppColors.reserved, label: '예약됨'),
                                const SizedBox(width: 16),
                                _Legend(color: AppColors.inUse, label: '경기중'),
                              ],
                            ),
                          ]),
                        ),
                        const SizedBox(height: 24),

                        // 코트 리스트
                        ...List.generate(courtCount, (i) {
                          final status = i < courtStatus.length ? courtStatus[i] : 0;
                          final color = statusColor(status);
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Container(
                              decoration: BoxDecoration(
                                color: AppColors.surface,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: AppColors.border, width: 0.5)),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 18, vertical: 14),
                              child: Row(children: [
                                Container(
                                  width: 36, height: 36,
                                  decoration: BoxDecoration(
                                    color: color.withOpacity(0.08),
                                    borderRadius: BorderRadius.circular(10)),
                                  alignment: Alignment.center,
                                  child: Text('${i + 1}', style: TextStyle(
                                    fontSize: 16, fontWeight: FontWeight.w800,
                                    color: color)),
                                ),
                                const SizedBox(width: 14),
                                Expanded(child: Text('${i + 1}번 코트',
                                  style: const TextStyle(fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textPrimary))),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 5),
                                  decoration: BoxDecoration(
                                    color: color.withOpacity(0.08),
                                    borderRadius: BorderRadius.circular(20)),
                                  child: Text(statusText(status), style: TextStyle(
                                    fontSize: 12, fontWeight: FontWeight.w600,
                                    color: color)),
                                ),
                              ]),
                            ),
                          );
                        }),
                        const SizedBox(height: 24),

                        // 대기
                        const Text('대기 현황', style: TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary)),
                        const SizedBox(height: 12),
                        Container(
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: AppColors.border, width: 0.5)),
                          padding: const EdgeInsets.all(18),
                          child: queueCount == 0
                              ? Row(children: [
                                  Container(
                                    width: 32, height: 32,
                                    decoration: BoxDecoration(
                                      color: AppColors.available.withOpacity(0.08),
                                      borderRadius: BorderRadius.circular(8)),
                                    child: const Icon(Icons.check_rounded,
                                        color: AppColors.available, size: 18),
                                  ),
                                  const SizedBox(width: 12),
                                  const Text('대기 없음 · 바로 이용 가능',
                                    style: TextStyle(fontSize: 14,
                                        color: AppColors.textSecondary)),
                                ])
                              : Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('현재 $queueCount팀 대기 중',
                                      style: const TextStyle(fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.textPrimary)),
                                    const SizedBox(height: 12),
                                    Container(height: 0.5, color: AppColors.divider),
                                    const SizedBox(height: 12),
                                    ...waitingDocs.take(5).map((doc) {
                                      final num = doc['number'] as int;
                                      final isFirst = doc == waitingDocs.first;
                                      return Padding(
                                        padding: const EdgeInsets.only(bottom: 8),
                                        child: Row(children: [
                                          Container(
                                            width: 28, height: 28,
                                            decoration: BoxDecoration(
                                              color: isFirst ? AppColors.textPrimary
                                                  : AppColors.divider,
                                              borderRadius: BorderRadius.circular(8)),
                                            alignment: Alignment.center,
                                            child: Text('$num', style: TextStyle(
                                              fontSize: 12, fontWeight: FontWeight.w700,
                                              color: isFirst ? Colors.white
                                                  : AppColors.textSecondary)),
                                          ),
                                          const SizedBox(width: 12),
                                          Text('$num번', style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: isFirst ? FontWeight.w600
                                                : FontWeight.normal,
                                            color: isFirst ? AppColors.textPrimary
                                                : AppColors.textSecondary)),
                                          if (isFirst) ...[
                                            const SizedBox(width: 8),
                                            Container(
                                              padding: const EdgeInsets.symmetric(
                                                  horizontal: 8, vertical: 2),
                                              decoration: BoxDecoration(
                                                color: AppColors.accent.withOpacity(0.08),
                                                borderRadius: BorderRadius.circular(6)),
                                              child: const Text('다음',
                                                style: TextStyle(fontSize: 11,
                                                  color: AppColors.accent,
                                                  fontWeight: FontWeight.w700)),
                                            ),
                                          ],
                                        ]),
                                      );
                                    }),
                                    if (queueCount > 5)
                                      Text('외 ${queueCount - 5}팀 더 대기 중',
                                        style: const TextStyle(fontSize: 12,
                                            color: AppColors.textTertiary)),
                                  ],
                                ),
                        ),
                      ]),
                    ),
                  );
                },
              );
            },
          ),
        ],
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  final Color color;
  final String label;
  const _Legend({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Container(width: 10, height: 10,
        decoration: BoxDecoration(
          color: color.withOpacity(0.2),
          borderRadius: BorderRadius.circular(2),
          border: Border.all(color: color, width: 1))),
      const SizedBox(width: 4),
      Text(label, style: const TextStyle(
        fontSize: 11, color: AppColors.textSecondary)),
    ]);
  }
}

class _CountItem extends StatelessWidget {
  final String value;
  final String label;
  final Color color;
  const _CountItem({required this.value, required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Text(value, style: TextStyle(
        fontSize: 22, fontWeight: FontWeight.w800, color: color)),
      const SizedBox(height: 2),
      Text(label, style: const TextStyle(
        fontSize: 11, color: AppColors.textSecondary)),
    ]);
  }
}

// =========================================================
// 혼잡도 화면
// =========================================================
// UDP 수신 리스너 (Port 9001 — tcp_udp_server.py 브로드캐스트)
// =========================================================
class _UdpListener {
  static const int _port = 9001;
  RawDatagramSocket? _socket;
  final void Function(Map<String, dynamic>) onData;

  _UdpListener({required this.onData});

  Future<void> start() async {
    try {
      _socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        _port,
        reuseAddress: true,
      );
      _socket!.broadcastEnabled = true;
      _socket!.listen((event) {
        if (event != RawSocketEvent.read) return;
        final dg = _socket!.receive();
        if (dg == null) return;
        try {
          final data = jsonDecode(utf8.decode(dg.data)) as Map<String, dynamic>;
          onData(data);
        } catch (_) {}
      });
      debugPrint('[UDP] 수신 대기 중 (Port $_port)');
    } catch (e) {
      debugPrint('[UDP] 소켓 오류: $e');
    }
  }

  void stop() {
    _socket?.close();
    _socket = null;
  }
}

// =========================================================
class CongestionScreen extends StatelessWidget {
  const CongestionScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 4),
              child: const Text('혼잡도', style: TextStyle(
                fontSize: 28, fontWeight: FontWeight.w800,
                color: AppColors.textPrimary, letterSpacing: -0.5)),
            ),
          ),
        ),
        StreamBuilder<QuerySnapshot>(
          stream: CourtDatabase.instance.collection('gyms').snapshots(),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const SliverFillRemaining(
                child: Center(child: CircularProgressIndicator(
                  color: AppColors.textTertiary, strokeWidth: 2)));
            }
            final docs = snapshot.data?.docs ?? [];
            if (docs.isEmpty) {
              return const SliverFillRemaining(
                child: Center(child: Text('등록된 체육관이 없습니다.',
                  style: TextStyle(color: AppColors.textSecondary))));
            }

            return SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final data = docs[index].data() as Map<String, dynamic>;
                    final gymName = data['name'] as String? ?? '체육관';
                    final courtCount = data['courtCount'] as int? ?? 0;
                    final courtStatus = List<int>.from(
                      data['courtStatus'] ?? List.filled(courtCount, 0));
                    final inUse = courtStatus.where((s) => s != 0).length;
                    final ratio = courtCount > 0 ? inUse / courtCount : 0.0;

                    String levelText;
                    Color levelColor;
                    if (ratio > 0.7) {
                      levelText = '혼잡';
                      levelColor = AppColors.inUse;
                    } else if (ratio > 0.3) {
                      levelText = '보통';
                      levelColor = AppColors.reserved;
                    } else {
                      levelText = '여유';
                      levelColor = AppColors.available;
                    }

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Container(
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: AppColors.border, width: 0.5)),
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(children: [
                              Expanded(child: Text(gymName, style: const TextStyle(
                                fontWeight: FontWeight.w700, fontSize: 16,
                                color: AppColors.textPrimary))),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: levelColor.withOpacity(0.08),
                                  borderRadius: BorderRadius.circular(20)),
                                child: Text(levelText, style: TextStyle(
                                  color: levelColor, fontSize: 12,
                                  fontWeight: FontWeight.w700)),
                              ),
                            ]),
                            const SizedBox(height: 6),
                            Text('$inUse / $courtCount 코트 사용 중',
                              style: const TextStyle(
                                color: AppColors.textSecondary, fontSize: 13)),
                            const SizedBox(height: 12),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(
                                value: ratio, minHeight: 6,
                                backgroundColor: AppColors.divider,
                                color: levelColor),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                  childCount: docs.length,
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}
