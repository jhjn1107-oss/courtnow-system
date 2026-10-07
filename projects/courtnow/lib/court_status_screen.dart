import 'package:flutter/material.dart';
import 'package:courtnow_shared/courtnow_api.dart';

class CourtStatusScreen extends StatelessWidget {
  const CourtStatusScreen({super.key});

  static const Color _primary = Color(0xFF1A3A6B);
  static const Color _accent  = Color(0xFF02C39A);
  static const Color _bgColor = Color(0xFFF0F4F8);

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
      case 0: return Icons.check_circle_outline;
      case 1: return Icons.schedule;
      case 2: return Icons.sports_tennis;
      default: return Icons.help_outline;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bgColor,
      appBar: AppBar(
        backgroundColor: _primary,
        elevation: 0,
        title: const Text(
          'CourtNow',
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
            fontSize: 22,
          ),
        ),
        centerTitle: false,
        actions: [
          // 새로고침 버튼
          IconButton(
            icon: const Icon(Icons.refresh, color: Colors.white),
            onPressed: () {},
          ),
        ],
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: CourtDatabase.instance.collection('gyms').snapshots(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
              child: CircularProgressIndicator(color: _primary),
            );
          }
          if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
            return const Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.sports_tennis, size: 64, color: Colors.grey),
                  SizedBox(height: 16),
                  Text('등록된 체육관이 없습니다', style: TextStyle(color: Colors.grey, fontSize: 16)),
                ],
              ),
            );
          }

          final gyms = snapshot.data!.docs;

          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: gyms.length,
            itemBuilder: (context, index) {
              final gym     = gyms[index];
              final gymData = gym.data() as Map<String, dynamic>;
              final gymName = gymData['name'] as String? ?? '체육관';
              final courtCount  = gymData['courtCount'] as int? ?? 0;
              final courtStatus = List<int>.from(
                gymData['courtStatus'] ?? List.filled(courtCount, 0),
              );

              final usingCount     = courtStatus.where((s) => s == 2).length;
              final availableCount = courtStatus.where((s) => s == 0).length;

              return Card(
                margin: const EdgeInsets.only(bottom: 16),
                elevation: 2,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => GymDetailScreen(
                          gymId:   gym.id,
                          gymName: gymName,
                        ),
                      ),
                    );
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // 체육관 이름
                        Row(
                          children: [
                            const Icon(Icons.location_on, color: _primary, size: 20),
                            const SizedBox(width: 6),
                            Text(
                              gymName,
                              style: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.bold,
                                color: _primary,
                              ),
                            ),
                            const Spacer(),
                            const Icon(Icons.chevron_right, color: Colors.grey),
                          ],
                        ),
                        const SizedBox(height: 14),

                        // 요약 칩
                        Row(
                          children: [
                            _SummaryChip(
                              label: '경기중',
                              count: usingCount,
                              color: const Color(0xFFE53935),
                            ),
                            const SizedBox(width: 8),
                            _SummaryChip(
                              label: '사용가능',
                              count: availableCount,
                              color: _accent,
                            ),
                            const SizedBox(width: 8),
                            // 대기 팀 수
                            StreamBuilder<QuerySnapshot>(
                              stream: CourtDatabase.instance
                                  .collection('gyms')
                                  .doc(gym.id)
                                  .collection('queue')
                                  .where('status', isEqualTo: 'waiting')
                                  .snapshots(),
                              builder: (context, qSnap) {
                                final qCount = qSnap.data?.docs.length ?? 0;
                                return _SummaryChip(
                                  label: '대기',
                                  count: qCount,
                                  color: const Color(0xFFFF9800),
                                );
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),

                        // 코트 미니 현황바
                        Row(
                          children: List.generate(courtCount, (i) {
                            final status = i < courtStatus.length ? courtStatus[i] : 0;
                            return Expanded(
                              child: Container(
                                margin: EdgeInsets.only(right: i < courtCount - 1 ? 4 : 0),
                                height: 8,
                                decoration: BoxDecoration(
                                  color: _statusColor(status),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                              ),
                            );
                          }),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '코트 $courtCount개',
                          style: const TextStyle(fontSize: 12, color: Colors.grey),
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
    );
  }
}

// =============================================
// 체육관 상세 화면
// =============================================
class GymDetailScreen extends StatelessWidget {
  final String gymId;
  final String gymName;
  const GymDetailScreen({super.key, required this.gymId, required this.gymName});

  static const Color _primary = Color(0xFF1A3A6B);
  static const Color _accent  = Color(0xFF02C39A);
  static const Color _bgColor = Color(0xFFF0F4F8);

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
      case 0: return Icons.check_circle_outline;
      case 1: return Icons.schedule;
      case 2: return Icons.sports_tennis;
      default: return Icons.help_outline;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bgColor,
      appBar: AppBar(
        backgroundColor: _primary,
        elevation: 0,
        title: Text(gymName,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: StreamBuilder<DocumentSnapshot>(
        stream: CourtDatabase.instance
            .collection('gyms')
            .doc(gymId)
            .snapshots(),
        builder: (context, gymSnap) {
          if (!gymSnap.hasData) {
            return const Center(child: CircularProgressIndicator(color: _primary));
          }

          final gymData    = gymSnap.data!.data() as Map<String, dynamic>? ?? {};
          final courtCount = gymData['courtCount'] as int? ?? 0;
          final courtStatus = List<int>.from(
            gymData['courtStatus'] ?? List.filled(courtCount, 0),
          );

          return StreamBuilder<QuerySnapshot>(
            stream: CourtDatabase.instance
                .collection('gyms')
                .doc(gymId)
                .collection('queue')
                .where('status', isEqualTo: 'waiting')
                .snapshots(),
            builder: (context, queueSnap) {
              final waitingDocs = queueSnap.data?.docs ?? [];
              final queueCount  = waitingDocs.length;

              return ListView(
                padding: const EdgeInsets.all(16),
                children: [

                  // ===== 혼잡도 요약 카드 =====
                  Card(
                    elevation: 2,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('혼잡도 요약',
                              style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                  color: _primary)),
                          const SizedBox(height: 16),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceAround,
                            children: [
                              _StatBox(
                                label: '전체 코트',
                                value: '$courtCount',
                                color: _primary,
                              ),
                              _StatBox(
                                label: '경기중',
                                value: '${courtStatus.where((s) => s == 2).length}',
                                color: const Color(0xFFE53935),
                              ),
                              _StatBox(
                                label: '사용가능',
                                value: '${courtStatus.where((s) => s == 0).length}',
                                color: _accent,
                              ),
                              _StatBox(
                                label: '대기 팀',
                                value: '$queueCount',
                                color: const Color(0xFFFF9800),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // ===== 코트별 상세 현황 =====
                  const Text('코트 현황',
                      style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: _primary)),
                  const SizedBox(height: 10),

                  ...List.generate(courtCount, (i) {
                    final status = i < courtStatus.length ? courtStatus[i] : 0;
                    final color  = _statusColor(status);

                    return Card(
                      margin: const EdgeInsets.only(bottom: 10),
                      elevation: 1,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 20, vertical: 16),
                        child: Row(
                          children: [
                            // 코트 번호
                            Container(
                              width: 50,
                              height: 50,
                              decoration: BoxDecoration(
                                color: color.withOpacity(0.12),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                '${i + 1}',
                                style: TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.bold,
                                    color: color),
                              ),
                            ),
                            const SizedBox(width: 16),
                            // 코트 이름
                            Expanded(
                              child: Text(
                                '${i + 1}번 코트',
                                style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w600,
                                    color: _primary),
                              ),
                            ),
                            // 상태 뱃지
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 6),
                              decoration: BoxDecoration(
                                color: color.withOpacity(0.1),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: color, width: 1.2),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(_statusIcon(status), color: color, size: 16),
                                  const SizedBox(width: 6),
                                  Text(
                                    _statusText(status),
                                    style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.bold,
                                        color: color),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),

                  const SizedBox(height: 16),

                  // ===== 대기 현황 =====
                  const Text('대기 현황',
                      style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: _primary)),
                  const SizedBox(height: 10),

                  Card(
                    elevation: 1,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: queueCount == 0
                          ? const Row(
                              children: [
                                Icon(Icons.check_circle, color: _accent, size: 24),
                                SizedBox(width: 12),
                                Text('대기 없음 · 바로 이용 가능',
                                    style: TextStyle(
                                        fontSize: 16, color: Colors.green)),
                              ],
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const Icon(Icons.people,
                                        color: Color(0xFFFF9800), size: 24),
                                    const SizedBox(width: 12),
                                    Text(
                                      '현재 $queueCount팀 대기 중',
                                      style: const TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFFFF9800)),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                const Divider(),
                                const SizedBox(height: 8),
                                ...waitingDocs.take(5).map((doc) {
                                  final num = doc['number'] as int;
                                  final isFirst = doc == waitingDocs.first;
                                  return Padding(
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: Row(
                                      children: [
                                        Container(
                                          width: 32,
                                          height: 32,
                                          decoration: BoxDecoration(
                                            color: isFirst
                                                ? _primary
                                                : Colors.grey[200],
                                            shape: BoxShape.circle,
                                          ),
                                          alignment: Alignment.center,
                                          child: Text(
                                            '$num',
                                            style: TextStyle(
                                                fontSize: 14,
                                                fontWeight: FontWeight.bold,
                                                color: isFirst
                                                    ? Colors.white
                                                    : Colors.grey[600]),
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Text(
                                          '$num번',
                                          style: TextStyle(
                                              fontSize: 16,
                                              fontWeight: isFirst
                                                  ? FontWeight.bold
                                                  : FontWeight.normal,
                                              color: isFirst
                                                  ? _primary
                                                  : Colors.grey[600]),
                                        ),
                                        if (isFirst) ...[
                                          const SizedBox(width: 8),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 8, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: _accent.withOpacity(0.1),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                            child: const Text('다음',
                                                style: TextStyle(
                                                    fontSize: 12,
                                                    color: _accent,
                                                    fontWeight:
                                                        FontWeight.bold)),
                                          )
                                        ],
                                      ],
                                    ),
                                  );
                                }),
                                if (queueCount > 5)
                                  Text(
                                    '외 ${queueCount - 5}팀 더 대기 중',
                                    style: const TextStyle(
                                        fontSize: 13, color: Colors.grey),
                                  ),
                              ],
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

// =============================================
// 공통 위젯
// =============================================
class _SummaryChip extends StatelessWidget {
  final String label;
  final int count;
  final Color color;
  const _SummaryChip({required this.label, required this.count, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(0.4)),
      ),
      child: Text(
        '$label $count',
        style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: color),
      ),
    );
  }
}

class _StatBox extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  const _StatBox({required this.label, required this.value, required this.color});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(value,
            style: TextStyle(
                fontSize: 32, fontWeight: FontWeight.bold, color: color)),
        const SizedBox(height: 4),
        Text(label,
            style: const TextStyle(fontSize: 13, color: Colors.grey)),
      ],
    );
  }
}
