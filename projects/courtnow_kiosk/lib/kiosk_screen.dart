import 'package:flutter/material.dart';
import 'package:courtnow_shared/courtnow_api.dart';
import 'dart:convert';
import 'dart:io';

// =========================================================
// 컬러
// =========================================================
class KColors {
  static const Color bg            = Color(0xFFF5F5F5);
  static const Color surface       = Colors.white;
  static const Color textPrimary   = Color(0xFF1A1A1A);
  static const Color textSecondary = Color(0xFF888888);
  static const Color textTertiary  = Color(0xFFBBBBBB);
  static const Color border        = Color(0xFFEEEEEE);
  static const Color divider       = Color(0xFFF0F0F0);

  static const Color available = Color(0xFF34C759);
  static const Color reserved  = Color(0xFFFF9500);
  static const Color inUse     = Color(0xFFFF3B30);
  static const Color waiting   = Color(0xFF8E8E93);
  static const Color accent    = Color(0xFF007AFF);
  static const Color danger    = Color(0xFFFF3B30);
}

// 표시용: 예약됨(1)은 사용가능(0)처럼 보여줌
Color statusColor(int s) {
  switch (s) {
    case 0: return KColors.available;
    case 1: return KColors.reserved;
    case 2: return KColors.inUse;
    default: return KColors.textTertiary;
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

  CourtPosition copyWith({int? row, int? col, bool? vertical}) {
    return CourtPosition(
      row: row ?? this.row,
      col: col ?? this.col,
      vertical: vertical ?? this.vertical,
    );
  }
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
        ? orientations[i] as bool : false;
    return CourtPosition(row: i ~/ cols, col: i % cols, vertical: isVert);
  });
}

// =========================================================
// KioskApp
// =========================================================
class KioskApp extends StatelessWidget {
  const KioskApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(scaffoldBackgroundColor: KColors.bg),
      home: const GymSelectScreen(),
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
  final bool isSelected;
  final bool showLabel;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  const CourtCell({
    super.key,
    required this.status,
    this.isVertical = false,
    this.cellSize = 80,
    this.courtNumber = 0,
    this.isSelected = false,
    this.showLabel = false,
    this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final color = isSelected ? KColors.accent : statusColor(status);
    final bgColor = color.withOpacity(isSelected ? 0.15 : 0.12);
    final lineColor = color.withOpacity(isSelected ? 0.5 : 0.4);
    final borderColor = isSelected ? KColors.accent : color.withOpacity(0.6);

    final w = isVertical ? cellSize * 0.55 : cellSize * 0.9;
    final h = isVertical ? cellSize * 0.9 : cellSize * 0.55;

    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: SizedBox(
        width: cellSize,
        height: cellSize,
        child: Center(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            width: w,
            height: h,
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: borderColor, width: isSelected ? 2.5 : 1.5),
            ),
            child: CustomPaint(
              painter: _CourtPainter(lineColor: lineColor, isVertical: isVertical),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('$courtNumber', style: TextStyle(
                      fontSize: w * 0.2,
                      fontWeight: FontWeight.w800,
                      color: color.withOpacity(0.7))),
                    if (showLabel) ...[
                      const SizedBox(height: 1),
                      Text(statusText(status), style: TextStyle(
                        fontSize: 8, color: color, fontWeight: FontWeight.w600)),
                    ],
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
// 코트 레이아웃 그리드 (대기 수 포함)
// =========================================================
class CourtLayoutGrid extends StatelessWidget {
  final List<CourtPosition> positions;
  final List<int> courtStatus;
  final double cellSize;
  final bool showLabels;
  final int? selectedCourt;
  final Function(int)? onCourtTap;
  final Map<int, int>? queueCounts; // 코트별 대기 수

  const CourtLayoutGrid({
    super.key,
    required this.positions,
    required this.courtStatus,
    this.cellSize = 70,
    this.showLabels = false,
    this.selectedCourt,
    this.onCourtTap,
    this.queueCounts,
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
              return SizedBox(width: cellSize, height: cellSize + 24);
            }

            final pos = positions[courtIndex];
            final status = courtIndex < courtStatus.length
                ? courtStatus[courtIndex] : 0;
            final qCount = queueCounts?[courtIndex] ?? 0;

            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CourtCell(
                  status: status,
                  isVertical: pos.vertical,
                  cellSize: cellSize,
                  courtNumber: courtIndex + 1,
                  isSelected: selectedCourt == courtIndex,
                  showLabel: showLabels,
                  onTap: onCourtTap != null ? () => onCourtTap!(courtIndex) : null,
                ),
                if (showLabels)
                  SizedBox(
                    width: cellSize,
                    child: Text(
                      qCount > 0 ? '$qCount팀 대기중' : '',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 10,
                        color: KColors.reserved,
                        fontWeight: FontWeight.w600),
                    ),
                  ),
              ],
            );
          }),
        );
      }),
    );
  }
}

// =========================================================
// 1단계: 체육관 선택
// =========================================================
class GymSelectScreen extends StatelessWidget {
  const GymSelectScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KColors.bg,
      body: SafeArea(
        child: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
              decoration: const BoxDecoration(
                color: KColors.surface,
                border: Border(bottom: BorderSide(color: KColors.border, width: 0.5))),
              child: Row(
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('CourtNow', style: TextStyle(
                          fontSize: 32, fontWeight: FontWeight.w800,
                          color: KColors.textPrimary, letterSpacing: -0.5)),
                        SizedBox(height: 4),
                        Text('체육관을 선택해주세요',
                          style: TextStyle(fontSize: 16, color: KColors.textSecondary)),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.settings_outlined,
                        color: KColors.textSecondary, size: 24),
                    onPressed: () async {
                      if (await showPinDialog(context) && context.mounted) {
                        Navigator.push(context,
                          MaterialPageRoute(builder: (_) => const AdminScreen()));
                      }
                    },
                  ),
                ],
              ),
            ),
            Expanded(
              child: StreamBuilder<QuerySnapshot>(
                stream: CourtDatabase.instance.collection('gyms').snapshots(),
                builder: (context, snapshot) {
                  if (!snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator(
                      color: KColors.textTertiary, strokeWidth: 2));
                  }
                  final docs = snapshot.data!.docs;

                  if (docs.isEmpty) {
                    return const Center(child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.sports_tennis, size: 48, color: KColors.textTertiary),
                        SizedBox(height: 12),
                        Text('등록된 체육관이 없습니다.\n관리자 설정에서 추가하세요.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: KColors.textSecondary, fontSize: 14)),
                      ],
                    ));
                  }

                  return ListView.builder(
                    padding: const EdgeInsets.all(24),
                    itemCount: docs.length,
                    itemBuilder: (context, index) {
                      final doc = docs[index];
                      final data = doc.data() as Map<String, dynamic>;
                      final gymName = data['name'] as String? ?? '체육관';
                      final courtCount = data['courtCount'] as int? ?? 0;
                      final courtStatus = List<int>.from(
                        data['courtStatus'] ?? List.filled(courtCount, 0));
                      final positions = parseCourtPositions(data);
                      final availableCount = courtStatus.where((s) => s == 0).length;

                      return Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: GestureDetector(
                          onTap: () => Navigator.push(context,
                            MaterialPageRoute(builder: (_) =>
                              CourtSelectScreen(gymId: doc.id, gymName: gymName))),
                          child: Container(
                            decoration: BoxDecoration(
                              color: KColors.surface,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: KColors.border, width: 0.5)),
                            padding: const EdgeInsets.all(24),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(gymName, style: const TextStyle(
                                        fontSize: 22, fontWeight: FontWeight.w700,
                                        color: KColors.textPrimary)),
                                      const SizedBox(height: 8),
                                      Text('코트 ${courtCount}개 · $availableCount개 사용가능',
                                        style: const TextStyle(fontSize: 14,
                                          color: KColors.textSecondary)),
                                      const SizedBox(height: 16),
                                      Center(
                                        child: CourtLayoutGrid(
                                          positions: positions,
                                          courtStatus: courtStatus,
                                          cellSize: 44,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 16),
                                Container(
                                  width: 48, height: 48,
                                  decoration: BoxDecoration(
                                    color: KColors.bg,
                                    borderRadius: BorderRadius.circular(12)),
                                  child: const Icon(Icons.arrow_forward_rounded,
                                      color: KColors.textSecondary),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// =========================================================
// PIN 다이얼로그
// =========================================================
Future<bool> showPinDialog(BuildContext context) async {
  final pinController = TextEditingController();
  bool? result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) {
      bool isError = false;
      return StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Row(
            children: [
              Icon(Icons.lock_outline, color: KColors.accent, size: 22),
              SizedBox(width: 8),
              Text('관리자 확인', style: TextStyle(
                fontWeight: FontWeight.w700, fontSize: 20)),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('체육관 선택 화면으로 돌아가려면\n관리자 비밀번호를 입력하세요.',
                style: TextStyle(fontSize: 14, color: KColors.textSecondary)),
              const SizedBox(height: 16),
              TextField(
                controller: pinController,
                keyboardType: TextInputType.number,
                obscureText: true,
                maxLength: 4,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: '비밀번호 (4자리)',
                  counterText: '',
                  errorText: isError ? '비밀번호가 틀렸습니다' : null,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10)),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14, vertical: 12),
                ),
                onChanged: (_) {
                  if (isError) setDialogState(() => isError = false);
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('취소',
                style: TextStyle(color: KColors.textSecondary)),
            ),
            ElevatedButton(
              onPressed: () async {
                final valid = await CourtApi.instance
                    .authenticateAdmin(pinController.text.trim());
                if (!ctx.mounted) return;
                if (valid) {
                  Navigator.pop(ctx, true);
                } else {
                  pinController.clear();
                  setDialogState(() => isError = true);
                }
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: KColors.accent,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10))),
              child: const Text('확인',
                style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      );
    },
  );
  return result ?? false;
}

// =========================================================
// 2단계: 코트 선택 + 예약
// =========================================================
class CourtSelectScreen extends StatefulWidget {
  final String gymId;
  final String gymName;
  const CourtSelectScreen({super.key, required this.gymId, required this.gymName});

  @override
  State<CourtSelectScreen> createState() => _CourtSelectScreenState();
}

class _CourtSelectScreenState extends State<CourtSelectScreen> {
  int? _selectedCourt;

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

  Future<void> _tryGoBack() async {
    final granted = await showPinDialog(context);
    if (granted && mounted) Navigator.pop(context);
  }

  // 코트별 대기 수 계산
  Map<int, int> _buildQueueCounts(List<QueryDocumentSnapshot> queueDocs) {
    final counts = <int, int>{};
    for (final doc in queueDocs) {
      final data = doc.data() as Map<String, dynamic>;
      if (data['status'] == 'waiting') {
        final courtIndex = data['courtIndex'] as int? ?? -1;
        if (courtIndex >= 0) {
          counts[courtIndex] = (counts[courtIndex] ?? 0) + 1;
        }
      }
    }
    return counts;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (!didPop) _tryGoBack();
      },
      child: Scaffold(
        backgroundColor: KColors.bg,
        body: SafeArea(
          child: Column(
            children: [
              // 헤더
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
                decoration: const BoxDecoration(
                  color: KColors.surface,
                  border: Border(bottom: BorderSide(color: KColors.border, width: 0.5))),
                child: Row(
                  children: [
                    IconButton(
                      icon: const Icon(Icons.arrow_back_ios_new_rounded,
                          size: 20, color: KColors.textPrimary),
                      onPressed: _tryGoBack,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(widget.gymName, style: const TextStyle(
                            fontSize: 22, fontWeight: FontWeight.w700,
                            color: KColors.textPrimary)),
                          const SizedBox(height: 2),
                          const Text('코트를 탭하여 예약하세요',
                            style: TextStyle(fontSize: 14, color: KColors.textSecondary)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              Expanded(
                // 두 개의 스트림을 동시에 구독
                child: StreamBuilder<DocumentSnapshot>(
                  stream: CourtDatabase.instance
                      .collection('gyms').doc(widget.gymId).snapshots(),
                  builder: (context, gymSnap) {
                    if (!gymSnap.hasData) {
                      return const Center(child: CircularProgressIndicator(
                        color: KColors.textTertiary, strokeWidth: 2));
                    }

                    final data = gymSnap.data!.data() as Map<String, dynamic>? ?? {};
                    final courtCount = data['courtCount'] as int? ?? 0;
                    final courtStatus = _udpCourtStates ??
                        List<int>.from(
                          data['courtStatus'] ?? List.filled(courtCount, 0));
                    final positions = parseCourtPositions(data);

                    return StreamBuilder<QuerySnapshot>(
                      stream: CourtDatabase.instance
                          .collection('gyms').doc(widget.gymId)
                          .collection('queue')
                          .where('status', isEqualTo: 'waiting')
                          .snapshots(),
                      builder: (context, queueSnap) {
                        final queueCounts = queueSnap.hasData
                            ? _buildQueueCounts(queueSnap.data!.docs)
                            : <int, int>{};

                        return SingleChildScrollView(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            children: [
                              // 범례 (사용가능 / 경기중 / 선택됨만)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 20, vertical: 14),
                                decoration: BoxDecoration(
                                  color: KColors.surface,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: KColors.border, width: 0.5)),
                                child: const Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                                  children: [
                                    _KLegend(color: KColors.available, label: '사용가능'),
                                    _KLegend(color: KColors.reserved, label: '예약됨'),
                                    _KLegend(color: KColors.inUse, label: '경기중'),
                                    _KLegend(color: KColors.accent, label: '선택됨'),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 24),

                              // 코트 그리드
                              Center(
                                child: CourtLayoutGrid(
                                  positions: positions,
                                  courtStatus: courtStatus,
                                  cellSize: 100,
                                  showLabels: true,
                                  selectedCourt: _selectedCourt,
                                  queueCounts: queueCounts,
                                  onCourtTap: (i) {
                                    // 경기중(2)만 탭 불가
                                    if (i < courtStatus.length && courtStatus[i] != 2) {
                                      setState(() {
                                        _selectedCourt = _selectedCourt == i ? null : i;
                                      });
                                    }
                                  },
                                ),
                              ),
                              const SizedBox(height: 32),

                              // 선택된 코트 예약 버튼
                              if (_selectedCourt != null) ...[
                                SizedBox(
                                  width: double.infinity, height: 56,
                                  child: ElevatedButton(
                                    onPressed: () => _showTicketInputDialog(
                                      title: courtStatus[_selectedCourt!] == 0
                                          ? '예약' : '대기 등록',
                                      subtitle: '${_selectedCourt! + 1}번 코트',
                                      buttonLabel: courtStatus[_selectedCourt!] == 0
                                          ? '예약하기' : '대기 등록',
                                      buttonColor: courtStatus[_selectedCourt!] == 0
                                          ? KColors.accent : KColors.reserved,
                                      onConfirm: (ticket) =>
                                        _registerQueue(_selectedCourt!, ticket),
                                    ),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: courtStatus[_selectedCourt!] == 0
                                          ? KColors.accent : KColors.reserved,
                                      foregroundColor: Colors.white,
                                      elevation: 0,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(14))),
                                    child: Text(
                                      courtStatus[_selectedCourt!] == 0
                                        ? '${_selectedCourt! + 1}번 코트 예약하기'
                                        : '${_selectedCourt! + 1}번 코트 대기 등록',
                                      style: const TextStyle(
                                        fontSize: 18, fontWeight: FontWeight.w700)),
                                  ),
                                ),
                                const SizedBox(height: 12),
                              ],

                              // 가장 빠른 코트 예약
                              if (courtStatus.any((s) => s == 0))
                                SizedBox(
                                  width: double.infinity, height: 56,
                                  child: OutlinedButton.icon(
                                    onPressed: () {
                                      final fastest = courtStatus.indexWhere((s) => s == 0);
                                      if (fastest == -1) return;
                                      _showTicketInputDialog(
                                        title: '빠른 예약',
                                        subtitle: '${fastest + 1}번 코트 (가장 빠른 코트)',
                                        buttonLabel: '예약하기',
                                        buttonColor: KColors.available,
                                        onConfirm: (ticket) =>
                                          _registerQueue(fastest, ticket),
                                      );
                                    },
                                    icon: const Icon(Icons.bolt_rounded, size: 20),
                                    label: const Text('가장 빠른 코트 예약',
                                      style: TextStyle(
                                        fontSize: 18, fontWeight: FontWeight.w700)),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: KColors.available,
                                      side: const BorderSide(
                                        color: KColors.available, width: 1.5),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(14))),
                                  ),
                                ),

                              // 모든 코트 경기중일 때 대기 등록
                              if (courtStatus.every((s) => s == 2))
                                SizedBox(
                                  width: double.infinity, height: 56,
                                  child: OutlinedButton(
                                    onPressed: () => _showTicketInputDialog(
                                      title: '대기 등록',
                                      subtitle: '모든 코트 경기 중',
                                      buttonLabel: '대기 등록',
                                      buttonColor: KColors.waiting,
                                      onConfirm: (ticket) =>
                                        _registerQueue(-1, ticket),
                                    ),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: KColors.textPrimary,
                                      side: const BorderSide(color: KColors.border),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(14))),
                                    child: const Text('대기 등록하기',
                                      style: TextStyle(
                                        fontSize: 18, fontWeight: FontWeight.w700)),
                                  ),
                                ),
                            ],
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showTicketInputDialog({
    required String title,
    required String subtitle,
    required String buttonLabel,
    required Color buttonColor,
    required void Function(String ticket) onConfirm,
  }) {
    final ticketController = TextEditingController();
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        bool isEmpty = true;
        return StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: Text(title,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 20)),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: buttonColor.withOpacity(0.08),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: buttonColor.withOpacity(0.3))),
                  child: Row(
                    children: [
                      Icon(Icons.sports_tennis, size: 16, color: buttonColor),
                      const SizedBox(width: 8),
                      Text(subtitle, style: TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w600,
                        color: buttonColor)),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                const Text('티켓 번호를 입력해주세요',
                  style: TextStyle(fontSize: 14, color: KColors.textSecondary)),
                const SizedBox(height: 8),
                TextField(
                  controller: ticketController,
                  keyboardType: TextInputType.number,
                  autofocus: true,
                  decoration: InputDecoration(
                    hintText: '예: 42',
                    prefixIcon: const Icon(Icons.confirmation_number_outlined,
                      color: KColors.textSecondary),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10)),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14, vertical: 12),
                  ),
                  onChanged: (v) =>
                    setDialogState(() => isEmpty = v.trim().isEmpty),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('취소',
                  style: TextStyle(color: KColors.textSecondary))),
              ElevatedButton(
                onPressed: isEmpty ? null : () async {
                  final ticket = ticketController.text.trim();

                  // 중복 티켓번호 확인
                  final existing = await CourtDatabase.instance
                      .collection('gyms').doc(widget.gymId)
                      .collection('queue').get();
                  final ticketAlreadyActive = existing.docs.any((doc) =>
                      doc['ticketNumber']?.toString() == ticket &&
                      ['waiting', 'called', 'playing'].contains(doc['status']));

                  if (ticketAlreadyActive) {
                    setDialogState(() => isEmpty = false);
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                      content: Text(
                        '티켓 $ticket번은 이미 대기 중입니다.',
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                      backgroundColor: KColors.danger,
                      behavior: SnackBarBehavior.floating,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                    ));
                    return;
                  }

                  Navigator.pop(ctx);
                  onConfirm(ticket);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: buttonColor,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: KColors.border,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10))),
                child: Text(buttonLabel,
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        );
      },
    );
  }

  // 예약 = queue에 등록 + courtStatus 1로 변경
  void _registerQueue(int courtIndex, String ticketNumber) async {
    final gymRef = CourtDatabase.instance
        .collection('gyms').doc(widget.gymId);
    final queueRef = gymRef.collection('queue');

    // 대기 번호 계산
    final existing = await queueRef.get();
    int nextNumber = 1;
    if (existing.docs.isNotEmpty) {
      final numbers = existing.docs
          .map((d) => (d.data() as Map<String, dynamic>)['number'] as int? ?? 0)
          .toList();
      nextNumber = (numbers.reduce((a, b) => a > b ? a : b)) + 1;
    }

    // queue에 추가
    await queueRef.add({
      'number': nextNumber,
      'courtIndex': courtIndex,
      'ticketNumber': ticketNumber,
      'status': 'waiting',
      'timestamp': FieldValue.serverTimestamp(),
    });

    // 특정 코트 예약이면 courtStatus도 1로 변경
    if (courtIndex >= 0) {
      final snap = await gymRef.get();
      final data = snap.data() as Map<String, dynamic>? ?? {};
      final courtStatus = List<int>.from(data['courtStatus'] ?? []);
      final courtTickets = Map<String, dynamic>.from(
        data['courtTickets'] as Map? ?? {});

      if (courtIndex < courtStatus.length && courtStatus[courtIndex] == 0) {
        courtStatus[courtIndex] = 1;
        courtTickets['$courtIndex'] = ticketNumber;
        await gymRef.update({
          'courtStatus': courtStatus,
          'courtTickets': courtTickets,
        });
      }
    }

    setState(() => _selectedCourt = null);

    if (mounted) {
      final courtLabel = courtIndex >= 0
          ? '${courtIndex + 1}번 코트'
          : '아무 코트';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
          '$courtLabel 대기 $nextNumber번 등록 완료 (티켓 $ticketNumber번)',
          style: const TextStyle(fontWeight: FontWeight.w600)),
        backgroundColor: KColors.accent,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ));
    }
  }
}

class _KLegend extends StatelessWidget {
  final Color color;
  final String label;
  const _KLegend({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Container(width: 14, height: 14,
        decoration: BoxDecoration(
          color: color.withOpacity(0.15),
          borderRadius: BorderRadius.circular(3),
          border: Border.all(color: color, width: 1.5))),
      const SizedBox(width: 6),
      Text(label, style: const TextStyle(
        fontSize: 13, color: KColors.textSecondary)),
    ]);
  }
}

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
// 관리자 화면
// =========================================================
class AdminScreen extends StatelessWidget {
  const AdminScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KColors.bg,
      body: SafeArea(
        child: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
              decoration: const BoxDecoration(
                color: KColors.surface,
                border: Border(bottom: BorderSide(color: KColors.border, width: 0.5))),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back_ios_new_rounded,
                        size: 20, color: KColors.textPrimary),
                    onPressed: () => Navigator.pop(context)),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text('관리자 설정', style: TextStyle(
                      fontSize: 22, fontWeight: FontWeight.w700,
                      color: KColors.textPrimary)),
                  ),
                  ElevatedButton.icon(
                    onPressed: () => _showAddGymDialog(context),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('체육관 추가'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: KColors.accent,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 10),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: StreamBuilder<QuerySnapshot>(
                stream: CourtDatabase.instance.collection('gyms').snapshots(),
                builder: (context, snapshot) {
                  if (!snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator(
                      color: KColors.textTertiary, strokeWidth: 2));
                  }
                  final docs = snapshot.data!.docs;

                  if (docs.isEmpty) {
                    return const Center(child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.add_business, size: 48,
                          color: KColors.textTertiary),
                        SizedBox(height: 12),
                        Text('체육관을 추가해주세요',
                          style: TextStyle(
                            color: KColors.textSecondary, fontSize: 14)),
                      ],
                    ));
                  }

                  return ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: docs.length,
                    itemBuilder: (context, index) => Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: _AdminGymEditor(doc: docs[index]),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  static void _showAddGymDialog(BuildContext context) {
    final nameController = TextEditingController();
    final countController = TextEditingController(text: '6');

    showDialog(context: context, builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: const Text('체육관 추가', style: TextStyle(
        fontWeight: FontWeight.w700, fontSize: 20)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: nameController,
            decoration: InputDecoration(
              labelText: '체육관 이름',
              hintText: '예: 수원권선체육관',
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10)),
              contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14, vertical: 12),
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: countController,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: '코트 수',
              hintText: '예: 6',
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10)),
              contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14, vertical: 12),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('취소',
            style: TextStyle(color: KColors.textSecondary)),
        ),
        ElevatedButton(
          onPressed: () {
            final name = nameController.text.trim();
            final count = int.tryParse(countController.text.trim()) ?? 6;
            if (name.isNotEmpty && count > 0) {
              _addGym(name, count);
              Navigator.pop(ctx);
            }
          },
          style: ElevatedButton.styleFrom(
            backgroundColor: KColors.accent,
            foregroundColor: Colors.white, elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10))),
          child: const Text('추가',
            style: TextStyle(fontWeight: FontWeight.w700)),
        ),
      ],
    ));
  }

  static void _addGym(String name, int courtCount) {
    const cols = 3;
    final positions = List.generate(courtCount, (i) => {
      'row': i ~/ cols,
      'col': i % cols,
      'vertical': false,
    });

    CourtDatabase.instance.collection('gyms').add({
      'name': name,
      'courtCount': courtCount,
      'courtStatus': List.filled(courtCount, 0),
      'courtOrientations': List.filled(courtCount, false),
      'courtPositions': positions,
      'courtColor': 'green',
    });
  }
}

// =========================================================
// 관리자 체육관 편집기
// =========================================================
class _AdminGymEditor extends StatefulWidget {
  final QueryDocumentSnapshot doc;
  const _AdminGymEditor({required this.doc});

  @override
  State<_AdminGymEditor> createState() => _AdminGymEditorState();
}

class _AdminGymEditorState extends State<_AdminGymEditor> {
  late List<CourtPosition> _positions;
  late int _courtCount;
  late String _gymName;
  late String _courtColor;
  final int _gridRows = 12;
  final int _gridCols = 12;

  static const _colorOptions = [
    {'key': 'green',  'label': '초록',     'color': Color(0xFF34C759)},
    {'key': 'blue',   'label': '파랑',     'color': Color(0xFF007AFF)},
    {'key': 'wood',   'label': '나무 바닥', 'color': Color(0xFFB8860B)},
    {'key': 'red',    'label': '빨강',     'color': Color(0xFFFF3B30)},
    {'key': 'yellow', 'label': '노랑',     'color': Color(0xFFFFCC00)},
  ];

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void didUpdateWidget(covariant _AdminGymEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    _loadData();
  }

  void _loadData() {
    final data = widget.doc.data() as Map<String, dynamic>;
    _gymName = data['name'] as String? ?? '체육관';
    _courtCount = data['courtCount'] as int? ?? 0;
    _courtColor = data['courtColor'] as String? ?? 'green';
    _positions = parseCourtPositions(data);
  }

  void _savePositions() {
    CourtDatabase.instance
        .collection('gyms').doc(widget.doc.id)
        .update({
      'courtPositions': _positions.map((p) => p.toMap()).toList(),
      'courtOrientations': _positions.map((p) => p.vertical).toList(),
    });
  }

  int _courtAt(int row, int col) {
    return _positions.indexWhere((p) => p.row == row && p.col == col);
  }

  void _onCellTap(int row, int col) {
    setState(() {
      final existing = _courtAt(row, col);
      if (existing != -1) {
        _positions[existing] = _positions[existing].copyWith(
          vertical: !_positions[existing].vertical);
      } else if (_positions.length < _courtCount) {
        _positions.add(CourtPosition(row: row, col: col, vertical: false));
      }
    });
    _savePositions();
  }

  void _onCellLongPress(int row, int col) {
    final existing = _courtAt(row, col);
    if (existing != -1) {
      setState(() => _positions.removeAt(existing));
      _savePositions();
    }
  }

  void _showChangeCourtCountDialog() {
    final controller = TextEditingController(text: '$_courtCount');
    showDialog(context: context, builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: const Text('코트 수 변경',
        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 20)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('현재: $_courtCount개',
            style: const TextStyle(color: KColors.textSecondary)),
          const SizedBox(height: 14),
          TextField(
            controller: controller,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: '새 코트 수',
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10)),
              contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14, vertical: 12),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx),
          child: const Text('취소',
            style: TextStyle(color: KColors.textSecondary))),
        ElevatedButton(
          onPressed: () {
            final newCount =
              int.tryParse(controller.text.trim()) ?? _courtCount;
            if (newCount > 0 && newCount != _courtCount) {
              _updateCourtCount(newCount);
            }
            Navigator.pop(ctx);
          },
          style: ElevatedButton.styleFrom(
            backgroundColor: KColors.accent,
            foregroundColor: Colors.white, elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10))),
          child: const Text('변경',
            style: TextStyle(fontWeight: FontWeight.w700)),
        ),
      ],
    ));
  }

  void _updateCourtCount(int newCount) {
    const cols = 3;
    List<int> newStatus;
    List<CourtPosition> newPositions;

    if (newCount > _courtCount) {
      newStatus = List<int>.from(
        (widget.doc.data() as Map<String, dynamic>)['courtStatus'] ?? []);
      while (newStatus.length < newCount) newStatus.add(0);
      newPositions = List<CourtPosition>.from(_positions);
      for (int i = _positions.length; i < newCount; i++) {
        bool placed = false;
        for (int r = 0; r < 10 && !placed; r++) {
          for (int c = 0; c < cols && !placed; c++) {
            if (newPositions.indexWhere((p) => p.row==r && p.col==c) == -1) {
              newPositions.add(CourtPosition(row: r, col: c, vertical: false));
              placed = true;
            }
          }
        }
      }
    } else {
      newStatus = List<int>.from(
        (widget.doc.data() as Map<String, dynamic>)['courtStatus'] ?? []);
      newStatus = newStatus.take(newCount).toList();
      while (newStatus.length < newCount) newStatus.add(0);
      newPositions = _positions.take(newCount).toList();
    }

    CourtDatabase.instance.collection('gyms').doc(widget.doc.id).update({
      'courtCount': newCount,
      'courtStatus': newStatus,
      'courtPositions': newPositions.map((p) => p.toMap()).toList(),
      'courtOrientations': newPositions.map((p) => p.vertical).toList(),
    });

    setState(() {
      _courtCount = newCount;
      _positions = newPositions;
    });
  }

  void _showQueueManageDialog() {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 헤더
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: KColors.border))),
                child: Row(
                  children: [
                    const Icon(Icons.people_outline, color: KColors.accent),
                    const SizedBox(width: 10),
                    Text('$_gymName 대기 명단',
                      style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.w700,
                        color: KColors.textPrimary)),
                    const Spacer(),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close, color: KColors.textSecondary)),
                  ],
                ),
              ),

              // 대기 명단 리스트
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 400),
                child: StreamBuilder<QuerySnapshot>(
                  stream: CourtDatabase.instance
                      .collection('gyms').doc(widget.doc.id)
                      .collection('queue')
                      .where('status', isEqualTo: 'waiting')
                      .snapshots(),
                  builder: (context, snap) {
                    if (!snap.hasData) {
                      return const Center(
                        child: Padding(
                          padding: EdgeInsets.all(32),
                          child: CircularProgressIndicator(
                            color: KColors.accent, strokeWidth: 2)));
                    }

                    final docs = snap.data!.docs;

                    if (docs.isEmpty) {
                      return const Padding(
                        padding: EdgeInsets.all(32),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.check_circle_outline,
                              size: 40, color: KColors.available),
                            SizedBox(height: 12),
                            Text('현재 대기 중인 팀이 없습니다.',
                              style: TextStyle(
                                color: KColors.textSecondary, fontSize: 14)),
                          ],
                        ),
                      );
                    }

                    return ListView.separated(
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      itemCount: docs.length,
                      separatorBuilder: (_, __) => const Divider(
                        height: 1, color: KColors.divider),
                      itemBuilder: (context, i) {
                        final data = docs[i].data() as Map<String, dynamic>;
                        final qNum = data['number'] as int? ?? 0;
                        final ticket = data['ticketNumber']?.toString() ?? '-';
                        final courtIdx = data['courtIndex'] as int? ?? -1;
                        final courtLabel = courtIdx >= 0
                            ? '${courtIdx + 1}번 코트'
                            : '아무 코트';

                        return Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 10),
                          child: Row(
                            children: [
                              // 대기 번호
                              Container(
                                width: 36, height: 36,
                                decoration: BoxDecoration(
                                  color: KColors.accent.withOpacity(0.1),
                                  borderRadius: BorderRadius.circular(8)),
                                child: Center(
                                  child: Text('$qNum',
                                    style: const TextStyle(
                                      fontSize: 14, fontWeight: FontWeight.w800,
                                      color: KColors.accent))),
                              ),
                              const SizedBox(width: 12),

                              // 정보
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('티켓 $ticket번',
                                      style: const TextStyle(
                                        fontSize: 15, fontWeight: FontWeight.w600,
                                        color: KColors.textPrimary)),
                                    const SizedBox(height: 2),
                                    Text(courtLabel,
                                      style: const TextStyle(
                                        fontSize: 12, color: KColors.textSecondary)),
                                  ],
                                ),
                              ),

                              // 취소 버튼
                              TextButton.icon(
                                onPressed: () => _cancelQueueItem(docs[i], ticket),
                                icon: const Icon(Icons.close,
                                  size: 14, color: KColors.danger),
                                label: const Text('취소',
                                  style: TextStyle(
                                    color: KColors.danger, fontSize: 13)),
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 6)),
                              ),
                            ],
                          ),
                        );
                      },
                    );
                  },
                ),
              ),

              // 하단 버튼
              Padding(
                padding: const EdgeInsets.all(16),
                child: SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: () => _clearAllQueue(ctx),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: KColors.danger,
                      side: const BorderSide(color: KColors.danger),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                      padding: const EdgeInsets.symmetric(vertical: 12)),
                    child: const Text('전체 대기 취소',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _cancelQueueItem(QueryDocumentSnapshot doc, String ticket) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('대기 취소',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
        content: Text('티켓 $ticket번 대기를 취소하시겠습니까?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('아니요',
              style: TextStyle(color: KColors.textSecondary))),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: KColors.danger,
              foregroundColor: Colors.white, elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10))),
            child: const Text('취소',
              style: TextStyle(fontWeight: FontWeight.w700))),
        ],
      ),
    );
    if (confirm == true) {
      // queue 상태 취소
      final data = doc.data() as Map<String, dynamic>;
      final courtIndex = data['courtIndex'] as int? ?? -1;
      await doc.reference.update({'status': 'cancelled'});

      // courtStatus도 0으로 변경
      if (courtIndex >= 0) {
        final gymRef = CourtDatabase.instance
            .collection('gyms').doc(widget.doc.id);
        final snap = await gymRef.get();
        final gymData = snap.data() as Map<String, dynamic>? ?? {};
        final courtStatus = List<int>.from(gymData['courtStatus'] ?? []);
        final courtTickets = Map<String, dynamic>.from(
          gymData['courtTickets'] as Map? ?? {});

        if (courtIndex < courtStatus.length) {
          courtStatus[courtIndex] = 0;
          courtTickets.remove('$courtIndex');
          await gymRef.update({
            'courtStatus': courtStatus,
            'courtTickets': courtTickets,
          });
        }
      }
    }
  }

  Future<void> _clearAllQueue(BuildContext dialogCtx) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('전체 대기 취소',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18,
            color: KColors.danger)),
        content: const Text('모든 대기 명단을 취소하시겠습니까?\n이 작업은 되돌릴 수 없습니다.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('아니요',
              style: TextStyle(color: KColors.textSecondary))),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: KColors.danger,
              foregroundColor: Colors.white, elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10))),
            child: const Text('전체 취소',
              style: TextStyle(fontWeight: FontWeight.w700))),
        ],
      ),
    );

    if (confirm == true) {
      final gymRef = CourtDatabase.instance
          .collection('gyms').doc(widget.doc.id);
      final queueRef = gymRef.collection('queue');
      final snap = await queueRef
          .where('status', isEqualTo: 'waiting').get();

      // 모든 대기 취소
      for (final doc in snap.docs) {
        await doc.reference.update({'status': 'cancelled'});
      }

      // courtStatus 전체 0으로 초기화
      final gymSnap = await gymRef.get();
      final gymData = gymSnap.data() as Map<String, dynamic>? ?? {};
      final courtStatus = List<int>.from(gymData['courtStatus'] ?? []);
      final resetStatus = courtStatus.map((s) => s == 1 ? 0 : s).toList();
      await gymRef.update({
        'courtStatus': resetStatus,
        'courtTickets': {},
      });
    }
  }

  void _showDeleteGymDialog() {
    showDialog(context: context, builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: const Text('체육관 삭제', style: TextStyle(
        fontWeight: FontWeight.w700, fontSize: 20, color: KColors.danger)),
      content: Text('\'$_gymName\'을(를) 삭제하시겠습니까?\n이 작업은 되돌릴 수 없습니다.',
        style: const TextStyle(fontSize: 15)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx),
          child: const Text('취소',
            style: TextStyle(color: KColors.textSecondary))),
        ElevatedButton(
          onPressed: () {
            CourtDatabase.instance
                .collection('gyms').doc(widget.doc.id).delete();
            Navigator.pop(ctx);
          },
          style: ElevatedButton.styleFrom(
            backgroundColor: KColors.danger,
            foregroundColor: Colors.white, elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10))),
          child: const Text('삭제',
            style: TextStyle(fontWeight: FontWeight.w700)),
        ),
      ],
    ));
  }

  void _showRenameDialog() {
    final controller = TextEditingController(text: _gymName);
    showDialog(context: context, builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: const Text('이름 변경',
        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 20)),
      content: TextField(
        controller: controller,
        decoration: InputDecoration(
          labelText: '체육관 이름',
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14, vertical: 12),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx),
          child: const Text('취소',
            style: TextStyle(color: KColors.textSecondary))),
        ElevatedButton(
          onPressed: () {
            final name = controller.text.trim();
            if (name.isNotEmpty) {
              CourtDatabase.instance.collection('gyms')
                  .doc(widget.doc.id).update({'name': name});
            }
            Navigator.pop(ctx);
          },
          style: ElevatedButton.styleFrom(
            backgroundColor: KColors.accent,
            foregroundColor: Colors.white, elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10))),
          child: const Text('저장',
            style: TextStyle(fontWeight: FontWeight.w700)),
        ),
      ],
    ));
  }

  @override
  Widget build(BuildContext context) {
    final placedCount = _positions.length;

    return Container(
      decoration: BoxDecoration(
        color: KColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: KColors.border, width: 0.5)),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: _showRenameDialog,
                  child: Row(
                    children: [
                      Text(_gymName, style: const TextStyle(
                        fontSize: 20, fontWeight: FontWeight.w700,
                        color: KColors.textPrimary)),
                      const SizedBox(width: 6),
                      const Icon(Icons.edit_outlined, size: 16,
                          color: KColors.textTertiary),
                    ],
                  ),
                ),
              ),
              OutlinedButton.icon(
                onPressed: _showChangeCourtCountDialog,
                icon: const Icon(Icons.grid_view_rounded, size: 14),
                label: Text('코트 $_courtCount개'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: KColors.textSecondary,
                  side: const BorderSide(color: KColors.border),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8)),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10, vertical: 6),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: _showQueueManageDialog,
                icon: const Icon(Icons.people_outline, size: 14),
                label: const Text('대기 명단'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: KColors.accent,
                  side: const BorderSide(color: KColors.accent),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8)),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10, vertical: 6),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                onPressed: _showDeleteGymDialog,
                icon: const Icon(Icons.delete_outline, size: 20,
                    color: KColors.danger),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text('배치됨 $placedCount / $_courtCount개',
            style: const TextStyle(fontSize: 13, color: KColors.textSecondary)),
          const SizedBox(height: 10),

          // 코트 색상 선택
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('코트 색상',
                style: TextStyle(fontSize: 13, color: KColors.textSecondary)),
              ..._colorOptions.map((opt) {
                final key = opt['key'] as String;
                final label = opt['label'] as String;
                final color = opt['color'] as Color;
                final isSelected = _courtColor == key;
                return GestureDetector(
                  onTap: () {
                    setState(() => _courtColor = key);
                    CourtDatabase.instance
                        .collection('gyms').doc(widget.doc.id)
                        .update({'courtColor': key});
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: isSelected
                        ? color.withOpacity(0.15) : KColors.bg,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: isSelected ? color : KColors.border,
                        width: isSelected ? 2 : 1)),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(width: 10, height: 10,
                          decoration: BoxDecoration(
                            color: color, shape: BoxShape.circle)),
                        const SizedBox(width: 5),
                        Text(label, style: TextStyle(
                          fontSize: 12,
                          fontWeight: isSelected
                            ? FontWeight.w700 : FontWeight.w400,
                          color: isSelected
                            ? color : KColors.textSecondary)),
                      ],
                    ),
                  ),
                );
              }),
            ],
          ),
          const SizedBox(height: 10),

          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: KColors.accent.withOpacity(0.05),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: KColors.accent.withOpacity(0.2))),
            child: const Text(
              '빈 칸 탭 → 배치  ·  코트 탭 → 방향 전환  ·  길게 누르기 → 제거',
              style: TextStyle(fontSize: 11, color: KColors.textSecondary)),
          ),
          const SizedBox(height: 14),

          Center(
            child: Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: KColors.bg,
                borderRadius: BorderRadius.circular(12)),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: List.generate(_gridRows, (row) {
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    children: List.generate(_gridCols, (col) {
                      final courtIndex = _courtAt(row, col);
                      const cellSize = 60.0;

                      if (courtIndex != -1) {
                        final pos = _positions[courtIndex];
                        return CourtCell(
                          status: 0,
                          isVertical: pos.vertical,
                          cellSize: cellSize,
                          courtNumber: courtIndex + 1,
                          onTap: () => _onCellTap(row, col),
                          onLongPress: () => _onCellLongPress(row, col),
                        );
                      } else {
                        final canPlace = placedCount < _courtCount;
                        return GestureDetector(
                          onTap: canPlace ? () => _onCellTap(row, col) : null,
                          child: Container(
                            width: cellSize, height: cellSize,
                            margin: const EdgeInsets.all(1),
                            decoration: BoxDecoration(
                              color: canPlace ? KColors.divider : KColors.bg,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: canPlace
                                  ? KColors.border : Colors.transparent,
                                width: 0.5)),
                            child: canPlace
                                ? const Center(child: Icon(Icons.add,
                                    size: 14, color: KColors.textTertiary))
                                : null,
                          ),
                        );
                      }
                    }),
                  );
                }),
              ),
            ),
          ),
          const SizedBox(height: 14),

          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () {
                setState(() {
                  const cols = 3;
                  _positions = List.generate(_courtCount, (i) =>
                    CourtPosition(
                      row: i ~/ cols, col: i % cols, vertical: false));
                });
                _savePositions();
              },
              icon: const Icon(Icons.restart_alt_rounded, size: 16),
              label: const Text('기본 배치로 초기화'),
              style: OutlinedButton.styleFrom(
                foregroundColor: KColors.textSecondary,
                side: const BorderSide(color: KColors.border),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10)),
                padding: const EdgeInsets.symmetric(vertical: 10)),
            ),
          ),
        ],
      ),
    );
  }
}
