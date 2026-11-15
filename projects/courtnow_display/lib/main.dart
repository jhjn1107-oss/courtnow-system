import 'package:flutter/material.dart';
import 'package:courtnow_shared/courtnow_api.dart';
import 'public_board.dart';
export 'public_board.dart';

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
      theme: ThemeData(
        fontFamily: 'packages/courtnow_shared/CourtNowKorean',
        scaffoldBackgroundColor: DColors.bg,
      ),
      home: const DisplayScreen(),
    );
  }
}

// =========================================================
// 색상
// =========================================================
class DColors {
  static const bg = Color(0xFF1E293B);
  static const surface = Color(0xFF334155);
  static const border = Color(0xFF475569);
  static const available = Color(0xFF15803D);
  static const reserved = Color(0xFFC2410C);
  static const inUse = Color(0xFFB91C1C);
  static const accent = Color(0xFF448AFF);
  static const textPrimary = Color(0xFFF8FAFC);
  static const textDim = Color(0xFFCBD5E1);
}

String statusText(int s) {
  switch (s) {
    case 0:
      return '사용 가능';
    case 1:
      return '입장 대기';
    case 2:
      return '사용 중';
    default:
      return '연결 대기';
  }
}

Color statusColor(int s) {
  switch (s) {
    case 0:
      return DColors.available;
    case 1:
      return DColors.inUse;
    case 2:
      return DColors.inUse;
    default:
      return DColors.reserved;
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
  DocumentSnapshot? _lastReceivedSnapshot;
  DateTime? _lastReceivedAt;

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
            .collection('gyms')
            .doc(gymId)
            .snapshots(),
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(
              child: CircularProgressIndicator(color: DColors.accent),
            );
          }

          final data = snapshot.data!.data() ?? {};
          if (!identical(_lastReceivedSnapshot, snapshot.data) &&
              data['apiConnected'] != false) {
            _lastReceivedSnapshot = snapshot.data;
            _lastReceivedAt = DateTime.now();
          }
          if (CourtDemo.enabled(data)) {
            return StreamBuilder<QuerySnapshot>(
              stream: CourtDatabase.instance
                  .collection('gyms')
                  .doc(gymId)
                  .collection('queue')
                  .snapshots(),
              builder: (context, queue) => DemoCourtStatusPanel(
                gym: data,
                lastUpdatedAt: _lastReceivedAt,
                queueKnown: queue.hasData,
                queueItems:
                    queue.data?.docs.map((doc) => doc.data()).toList() ?? [],
              ),
            );
          }
          final gymName = data['name'] as String? ?? '체육관';
          final courtCount = data['courtCount'] as int? ?? 0;
          final courtStatus = List<int>.from(
            data['courtStatus'] ?? List.filled(courtCount, 0),
          );
          final courtTickets = Map<String, dynamic>.from(
            data['courtTickets'] as Map? ?? {},
          );
          final courtObservation = Map<String, dynamic>.from(
            data['courtObservation'] as Map? ?? {},
          );

          var availableCount = 0;
          var reservedCount = 0;
          var inUseCount = 0;
          var unknownCount = 0;
          var otherCount = 0;
          for (var i = 0; i < courtCount; i++) {
            if (i >= courtStatus.length) {
              otherCount++;
            } else {
              final status = courtStatus[i];
              if (status == 0) {
                availableCount++;
              } else if (status == 1) {
                reservedCount++;
              } else if (status == 2) {
                inUseCount++;
              } else {
                otherCount++;
              }
            }
          }
          assert(
            availableCount +
                    reservedCount +
                    inUseCount +
                    unknownCount +
                    otherCount ==
                courtCount,
          );

          return StreamBuilder<QuerySnapshot>(
            stream: CourtDatabase.instance
                .collection('gyms')
                .doc(gymId)
                .collection('queue')
                .snapshots(),
            builder: (context, queueSnap) {
              // 코트별 대기 티켓번호 목록
              final queueTickets = <int, List<String>>{};
              final calledByCourt = <int, Map<String, dynamic>>{};
              if (queueSnap.hasData) {
                for (final doc in queueSnap.data!.docs) {
                  final d = doc.data();
                  final courtIdx = d['courtIndex'] as int? ?? -1;
                  final ticket = d['ticketNumber']?.toString() ?? '';
                  if (d['status'] == 'waiting' &&
                      courtIdx >= 0 &&
                      ticket.isNotEmpty) {
                    queueTickets.putIfAbsent(courtIdx, () => []).add(ticket);
                  } else if (d['status'] == 'called' && courtIdx >= 0) {
                    calledByCourt[courtIdx] = d;
                  }
                }
              }

              return Column(
                children: [
                  // 헤더
                  _buildHeader(
                    gymName,
                    availableCount,
                    reservedCount,
                    inUseCount,
                    unknownCount,
                    otherCount,
                    connected: data['apiConnected'] != false,
                    lastUpdatedAt: _lastReceivedAt,
                  ),

                  // 호출 배너

                  // 코트 그리드
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.all(
                        (MediaQuery.sizeOf(context).shortestSide * .035).clamp(
                          32.0,
                          112.0,
                        ),
                      ),
                      child: _buildCourtGrid(
                        courtStatus,
                        courtTickets,
                        courtObservation,
                        courtCount,
                        queueTickets,
                        calledByCourt,
                        queueKnown: queueSnap.hasData,
                      ),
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
  Widget _buildHeader(
    String name,
    int avail,
    int reserved,
    int inUse,
    int unknown,
    int other, {
    required bool connected,
    DateTime? lastUpdatedAt,
  }) =>
      CourtConnectionBanner(connected: connected, lastUpdatedAt: lastUpdatedAt);

  Widget _buildCourtGrid(
    List<int> courtStatus,
    Map<String, dynamic> courtTickets,
    Map<String, dynamic> courtObservation,
    int courtCount,
    Map<int, List<String>> queueTickets,
    Map<int, Map<String, dynamic>> calledByCourt, {
    bool queueKnown = true,
  }) => ResponsiveCourtGrid(
    itemCount: courtCount,
    itemBuilder: (context, i) {
      final status = i < courtStatus.length ? courtStatus[i] : -1;
      final observation = courtObservation['$i'] as Map?;
      return _CourtCard(
        courtNumber: i + 1,
        status: status,
        isUnknown: observation?['status'] == 'unknown',
        ticketNumber: courtTickets['$i']?.toString() ?? '',
        isCallActive: calledByCourt.containsKey(i),
        waitingTickets: queueTickets[i] ?? [],
        queueKnown: queueKnown,
      );
    },
  );

  Widget _buildLegend() => const SizedBox(height: 12);
}

// Existing one-court view contract retained; only its presentation is changed.
class DemoCourtStatusPanel extends StatelessWidget {
  final Map<String, dynamic> gym;
  final List<Map<String, dynamic>> queueItems;
  final DateTime? lastUpdatedAt;
  final bool queueKnown;
  const DemoCourtStatusPanel({
    super.key,
    required this.gym,
    this.queueItems = const [],
    this.lastUpdatedAt,
    this.queueKnown = true,
  });

  @override
  Widget build(BuildContext context) {
    final statuses = List<int>.from(gym['courtStatus'] ?? []);
    final observation = Map<String, dynamic>.from(
      (gym['courtObservation'] as Map?)?['0'] as Map? ?? {},
    );
    final unknown = observation['status'] != 'active';
    final status = statuses.isEmpty ? -1 : statuses.first;
    final queue = queueItems
        .where((item) => CourtDemo.includesQueue(gym, item))
        .toList();
    final waiting = queue.where((item) => item['status'] == 'waiting').toList();
    final called = queue.where((item) => item['status'] == 'called').toList();
    final tickets = called
        .map((item) => item['ticketNumber']?.toString() ?? '')
        .where((ticket) => ticket.isNotEmpty)
        .join(', ');

    return SafeArea(
      child: LayoutBuilder(
        builder: (context, bounds) {
          final padding = (bounds.biggest.shortestSide * .035).clamp(
            32.0,
            112.0,
          );
          return Column(
            children: [
              CourtConnectionBanner(
                connected: gym['apiConnected'] != false,
                lastUpdatedAt: lastUpdatedAt,
              ),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    padding,
                    padding,
                    padding,
                    padding,
                  ),
                  child: ResponsiveCourtGrid(
                    itemCount: 1,
                    itemBuilder: (context, index) => _CourtCard(
                      key: const ValueKey('demo-court-1'),
                      courtNumber: 1,
                      status: status,
                      isUnknown: unknown,
                      ticketNumber: tickets,
                      isCallActive: called.isNotEmpty,
                      waitingTickets: waiting
                          .map((item) => item['ticketNumber']?.toString() ?? '')
                          .where((ticket) => ticket.isNotEmpty)
                          .toList(),
                      waitingCount: waiting.length,
                      queueKnown: queueKnown,
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _CourtCard extends StatelessWidget {
  final int courtNumber;
  final int status;
  final bool isUnknown;
  final String ticketNumber;
  final bool isCallActive;
  final List<String> waitingTickets;
  final int? waitingCount;
  final bool queueKnown;

  const _CourtCard({
    super.key,
    required this.courtNumber,
    required this.status,
    required this.isUnknown,
    required this.ticketNumber,
    required this.isCallActive,
    required this.waitingTickets,
    this.waitingCount,
    this.queueKnown = true,
  });

  @override
  Widget build(BuildContext context) => PublicCourtTile(
    number: courtNumber,
    visual: CourtVisual.forCourt(status, isUnknown),
    waitingCount: queueKnown ? (waitingCount ?? waitingTickets.length) : null,
    waitingTickets: waitingTickets,
    calledTicket: isCallActive ? ticketNumber : null,
  );
}
