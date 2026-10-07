import 'dart:async';
import 'package:flutter/material.dart';
import 'package:courtnow_shared/courtnow_api.dart';

class MonitorScreen extends StatefulWidget {
  final String gymId;
  const MonitorScreen({super.key, required this.gymId});

  @override
  State<MonitorScreen> createState() => _MonitorScreenState();
}

class _MonitorScreenState extends State<MonitorScreen>
    with SingleTickerProviderStateMixin {
  final CourtDatabase _db = CourtDatabase.instance;

  late Timer _timer;
  String _currentTime = '';
  String _currentDate = '';

  // 호출된 대기 번호 (애니메이션용)
  int? _calledNumber;
  bool _showCallAlert = false;
  late AnimationController _animController;
  late Animation<double> _fadeAnim;

  static const Color _primary = Color(0xFF1A3A6B);
  static const Color _accent  = Color(0xFF02C39A);
  static const Color _bgColor = Color(0xFF0D1B2A);

  @override
  void initState() {
    super.initState();
    _updateTime();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _updateTime());

    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    _fadeAnim = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(parent: _animController, curve: Curves.easeInOut),
    );

    // 호출된 대기자 감시
    _listenCalledQueue();
  }

  @override
  void dispose() {
    _timer.cancel();
    _animController.dispose();
    super.dispose();
  }

  void _updateTime() {
    final now = DateTime.now();
    final weekdays = ['월', '화', '수', '목', '금', '토', '일'];
    setState(() {
      _currentTime =
          '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
      _currentDate =
          '${now.month}월 ${now.day}일 (${weekdays[now.weekday - 1]})';
    });
  }

  // called 상태 대기자 감시 → 호출 알림 표시
  void _listenCalledQueue() {
    _db
        .collection('gyms')
        .doc(widget.gymId)
        .collection('queue')
        .where('status', isEqualTo: 'called')
        .snapshots()
        .listen((snap) {
      if (snap.docs.isNotEmpty) {
        final num = snap.docs.first['number'] as int;
        setState(() {
          _calledNumber = num;
          _showCallAlert = true;
        });
        _animController.forward(from: 0);

        // 10초 후 알림 숨김
        Future.delayed(const Duration(seconds: 10), () {
          if (mounted) {
            setState(() => _showCallAlert = false);
          }
        });
      }
    });
  }

  Color _statusColor(int status) {
    switch (status) {
      case 0: return _accent;
      case 1: return const Color(0xFFFF9800);
      case 2: return const Color(0xFFE53935);
      default: return Colors.grey;
    }
  }

  String _statusText(int status) {
    switch (status) {
      case 0: return '사용가능';
      case 1: return '예약됨';
      case 2: return '경기중';
      default: return '-';
    }
  }

  IconData _statusIcon(int status) {
    switch (status) {
      case 0: return Icons.check_circle;
      case 1: return Icons.schedule;
      case 2: return Icons.sports_tennis;
      default: return Icons.help_outline;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bgColor,
      body: StreamBuilder<DocumentSnapshot>(
        stream: _db.collection('gyms').doc(widget.gymId).snapshots(),
        builder: (context, gymSnap) {
          if (!gymSnap.hasData) {
            return const Center(
              child: CircularProgressIndicator(color: Colors.white),
            );
          }

          final gymData    = gymSnap.data!.data() as Map<String, dynamic>? ?? {};
          final gymName    = gymData['name'] as String? ?? '배드민턴 체육관';
          final courtCount = gymData['courtCount'] as int? ?? 0;
          final courtStatus = List<int>.from(
            gymData['courtStatus'] ?? List.filled(courtCount, 0),
          );

          return StreamBuilder<QuerySnapshot>(
            stream: _db
                .collection('gyms')
                .doc(widget.gymId)
                .collection('queue')
                .where('status', isEqualTo: 'waiting')
                .orderBy('number')
                .snapshots(),
            builder: (context, queueSnap) {
              final waitingDocs = queueSnap.data?.docs ?? [];
              final queueCount  = waitingDocs.length;
              final nextNumbers = waitingDocs
                  .take(3)
                  .map((d) => d['number'] as int)
                  .toList();

              return Stack(
                children: [
                  Column(
                    children: [
                      // ===== 상단 헤더 =====
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 32, vertical: 20),
                        decoration: BoxDecoration(
                          color: _primary,
                          boxShadow: [
                            BoxShadow(
                                color: Colors.black38,
                                blurRadius: 12,
                                offset: const Offset(0, 4))
                          ],
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            // 체육관 이름
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(gymName,
                                    style: const TextStyle(
                                        fontSize: 28,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.white)),
                                const Text('코트 현황판',
                                    style: TextStyle(
                                        fontSize: 16, color: Colors.white60)),
                              ],
                            ),
                            // 날짜/시간
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(_currentTime,
                                    style: const TextStyle(
                                        fontSize: 36,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.white)),
                                Text(_currentDate,
                                    style: const TextStyle(
                                        fontSize: 15, color: Colors.white60)),
                              ],
                            ),
                          ],
                        ),
                      ),

                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [

                              // ===== 왼쪽: 코트 현황 =====
                              Expanded(
                                flex: 3,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text('코트 현황',
                                        style: TextStyle(
                                            fontSize: 20,
                                            fontWeight: FontWeight.bold,
                                            color: Colors.white70)),
                                    const SizedBox(height: 12),
                                    Expanded(
                                      child: courtCount == 0
                                          ? const Center(
                                              child: Text('코트 정보 없음',
                                                  style: TextStyle(
                                                      color: Colors.white38)))
                                          : ListView.separated(
                                              itemCount: courtCount,
                                              separatorBuilder: (_, __) =>
                                                  const SizedBox(height: 14),
                                              itemBuilder: (context, i) {
                                                final status = i < courtStatus.length
                                                    ? courtStatus[i]
                                                    : 0;
                                                final color = _statusColor(status);

                                                return Container(
                                                  decoration: BoxDecoration(
                                                    color: const Color(0xFF1C2E42),
                                                    borderRadius:
                                                        BorderRadius.circular(18),
                                                    border: Border.all(
                                                        color: color
                                                            .withOpacity(0.4),
                                                        width: 1.5),
                                                  ),
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                          horizontal: 20,
                                                          vertical: 20),
                                                  child: Row(
                                                    children: [
                                                      // 번호
                                                      Container(
                                                        width: 60,
                                                        height: 60,
                                                        decoration:
                                                            BoxDecoration(
                                                          color: color
                                                              .withOpacity(0.15),
                                                          borderRadius:
                                                              BorderRadius
                                                                  .circular(14),
                                                        ),
                                                        alignment:
                                                            Alignment.center,
                                                        child: Text(
                                                          '${i + 1}',
                                                          style: TextStyle(
                                                              fontSize: 28,
                                                              fontWeight:
                                                                  FontWeight.bold,
                                                              color: color),
                                                        ),
                                                      ),
                                                      const SizedBox(width: 18),
                                                      // 코트 이름
                                                      Expanded(
                                                        child: Text(
                                                          '${i + 1}번 코트',
                                                          style: const TextStyle(
                                                              fontSize: 22,
                                                              fontWeight:
                                                                  FontWeight.bold,
                                                              color: Colors.white),
                                                        ),
                                                      ),
                                                      // 상태
                                                      Row(
                                                        children: [
                                                          Icon(_statusIcon(status),
                                                              color: color,
                                                              size: 22),
                                                          const SizedBox(width: 8),
                                                          Text(
                                                            _statusText(status),
                                                            style: TextStyle(
                                                                fontSize: 20,
                                                                fontWeight:
                                                                    FontWeight.bold,
                                                                color: color),
                                                          ),
                                                        ],
                                                      ),
                                                    ],
                                                  ),
                                                );
                                              },
                                            ),
                                    ),
                                  ],
                                ),
                              ),

                              const SizedBox(width: 20),

                              // ===== 오른쪽: 대기 현황 =====
                              Expanded(
                                flex: 2,
                                child: Column(
                                  children: [
                                    // 대기 인원 수
                                    Container(
                                      width: double.infinity,
                                      padding: const EdgeInsets.all(20),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF1C2E42),
                                        borderRadius: BorderRadius.circular(18),
                                        border: Border.all(
                                            color: Colors.white12, width: 1),
                                      ),
                                      child: Column(
                                        children: [
                                          const Text('현재 대기',
                                              style: TextStyle(
                                                  fontSize: 16,
                                                  color: Colors.white60)),
                                          const SizedBox(height: 8),
                                          Text(
                                            '$queueCount팀',
                                            style: TextStyle(
                                                fontSize: 48,
                                                fontWeight: FontWeight.bold,
                                                color: queueCount > 0
                                                    ? Colors.orange
                                                    : _accent),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 14),

                                    // 다음 대기 번호들
                                    Container(
                                      width: double.infinity,
                                      padding: const EdgeInsets.all(20),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF1C2E42),
                                        borderRadius: BorderRadius.circular(18),
                                        border: Border.all(
                                            color: Colors.white12, width: 1),
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          const Text('대기 순번',
                                              style: TextStyle(
                                                  fontSize: 16,
                                                  color: Colors.white60)),
                                          const SizedBox(height: 12),
                                          if (nextNumbers.isEmpty)
                                            const Center(
                                              child: Text('대기 없음',
                                                  style: TextStyle(
                                                      fontSize: 18,
                                                      color: Colors.white38)),
                                            )
                                          else
                                            ...nextNumbers
                                                .asMap()
                                                .entries
                                                .map((e) => Padding(
                                                      padding:
                                                          const EdgeInsets.only(
                                                              bottom: 10),
                                                      child: Row(
                                                        children: [
                                                          Container(
                                                            width: 32,
                                                            height: 32,
                                                            decoration:
                                                                BoxDecoration(
                                                              color: e.key == 0
                                                                  ? _accent
                                                                  : Colors.white12,
                                                              shape: BoxShape
                                                                  .circle,
                                                            ),
                                                            alignment:
                                                                Alignment.center,
                                                            child: Text(
                                                              '${e.key + 1}',
                                                              style: TextStyle(
                                                                  fontSize: 14,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .bold,
                                                                  color: e.key ==
                                                                          0
                                                                      ? Colors
                                                                          .white
                                                                      : Colors
                                                                          .white54),
                                                            ),
                                                          ),
                                                          const SizedBox(
                                                              width: 12),
                                                          Text(
                                                            '${e.value}번',
                                                            style: TextStyle(
                                                              fontSize: 22,
                                                              fontWeight:
                                                                  e.key == 0
                                                                      ? FontWeight
                                                                          .bold
                                                                      : FontWeight
                                                                          .normal,
                                                              color: e.key == 0
                                                                  ? Colors.white
                                                                  : Colors
                                                                      .white54,
                                                            ),
                                                          ),
                                                          if (e.key == 0)
                                                            Container(
                                                              margin: const EdgeInsets
                                                                  .only(left: 8),
                                                              padding:
                                                                  const EdgeInsets
                                                                      .symmetric(
                                                                      horizontal:
                                                                          8,
                                                                      vertical:
                                                                          2),
                                                              decoration:
                                                                  BoxDecoration(
                                                                color: _accent
                                                                    .withOpacity(
                                                                        0.2),
                                                                borderRadius:
                                                                    BorderRadius
                                                                        .circular(
                                                                            8),
                                                              ),
                                                              child: const Text(
                                                                  'NEXT',
                                                                  style: TextStyle(
                                                                      fontSize:
                                                                          11,
                                                                      color:
                                                                          _accent,
                                                                      fontWeight:
                                                                          FontWeight
                                                                              .bold)),
                                                            ),
                                                        ],
                                                      ),
                                                    )),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                      // ===== 하단 안내 =====
                      Container(
                        width: double.infinity,
                        color: const Color(0xFF0A1520),
                        padding: const EdgeInsets.symmetric(
                            vertical: 12, horizontal: 24),
                        child: const Text(
                          '호출 후 5분 내 입장하지 않으면 다음 순서로 넘어갑니다',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 14, color: Colors.white38),
                        ),
                      ),
                    ],
                  ),

                  // ===== 순서 호출 오버레이 =====
                  if (_showCallAlert && _calledNumber != null)
                    FadeTransition(
                      opacity: _fadeAnim,
                      child: Container(
                        color: Colors.black87,
                        alignment: Alignment.center,
                        child: Container(
                          width: 320,
                          padding: const EdgeInsets.all(40),
                          decoration: BoxDecoration(
                            color: _primary,
                            borderRadius: BorderRadius.circular(28),
                            border: Border.all(color: _accent, width: 3),
                            boxShadow: [
                              BoxShadow(
                                  color: _accent.withOpacity(0.3),
                                  blurRadius: 30,
                                  spreadRadius: 5)
                            ],
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.campaign,
                                  color: _accent, size: 56),
                              const SizedBox(height: 16),
                              const Text('입장하세요!',
                                  style: TextStyle(
                                      fontSize: 24,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white)),
                              const SizedBox(height: 20),
                              Container(
                                width: 140,
                                height: 140,
                                decoration: BoxDecoration(
                                    color: _accent, shape: BoxShape.circle),
                                alignment: Alignment.center,
                                child: Text(
                                  '$_calledNumber',
                                  style: const TextStyle(
                                      fontSize: 72,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white),
                                ),
                              ),
                              const SizedBox(height: 20),
                              const Text('번 대기자',
                                  style: TextStyle(
                                      fontSize: 22, color: Colors.white70)),
                              const SizedBox(height: 8),
                              const Text('5분 내 입장해주세요',
                                  style: TextStyle(
                                      fontSize: 16, color: Colors.white38)),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}
