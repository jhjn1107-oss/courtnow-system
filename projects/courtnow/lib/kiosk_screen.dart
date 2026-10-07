import 'dart:async';
import 'package:flutter/material.dart';
import 'package:courtnow_shared/courtnow_api.dart';

class KioskScreen extends StatefulWidget {
  const KioskScreen({super.key});

  @override
  State<KioskScreen> createState() => _KioskScreenState();
}

class _KioskScreenState extends State<KioskScreen> {
  final _db = CourtDatabase.instance;

  bool _isAdmin = false;

  late Timer _timer;
  String _currentTime = '';

  static const Color _primary = Color(0xFF1A3A6B);
  static const Color _accent  = Color(0xFF02C39A);
  static const Color _bgColor = Color(0xFFF0F4F8);

  @override
  void initState() {
    super.initState();
    _updateTime();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _updateTime());
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  void _updateTime() {
    final now = DateTime.now();
    setState(() {
      _currentTime =
          '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    });
  }

  // ===== 관리자 PIN 다이얼로그 =====
  void _showPinDialog() {
    final pinCtrl = TextEditingController();
    bool hasError = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Row(children: [
            Icon(Icons.lock, color: _primary),
            SizedBox(width: 8),
            Text('관리자 로그인'),
          ]),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('PIN 4자리를 입력하세요'),
            const SizedBox(height: 12),
            TextField(
              controller: pinCtrl,
              keyboardType: TextInputType.number,
              obscureText: true,
              maxLength: 4,
              autofocus: true,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                labelText: 'PIN',
                counterText: '',
                errorText: hasError ? 'PIN이 올바르지 않습니다' : null,
              ),
            ),
          ]),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('취소', style: TextStyle(color: Colors.grey)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: _primary),
              onPressed: () async {
                if (await CourtApi.instance.authenticateAdmin(pinCtrl.text)) {
                  Navigator.pop(ctx);
                  setState(() => _isAdmin = true);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('✅ 관리자 모드 활성화'),
                      backgroundColor: _primary,
                    ),
                  );
                } else {
                  setDialog(() => hasError = true);
                }
              },
              child: const Text('확인', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );
  }

  // ===== 체육관 추가 =====
  void _showAddGymDialog() {
    final nameCtrl  = TextEditingController();
    final courtCtrl = TextEditingController();
    final formKey   = GlobalKey<FormState>();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('체육관 등록'),
        content: Form(
          key: formKey,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextFormField(
              controller: nameCtrl,
              decoration: const InputDecoration(
                labelText: '체육관 이름',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.sports_tennis),
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? '이름을 입력해주세요' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: courtCtrl,
              decoration: const InputDecoration(
                labelText: '코트 수',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.grid_view),
              ),
              keyboardType: TextInputType.number,
              validator: (v) {
                final n = int.tryParse(v ?? '');
                if (n == null || n < 1 || n > 20) return '1~20 사이 숫자 입력';
                return null;
              },
            ),
          ]),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('취소', style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: _primary),
            onPressed: () async {
              if (formKey.currentState!.validate()) {
                final name  = nameCtrl.text.trim();
                final count = int.parse(courtCtrl.text.trim());
                await _db.collection('gyms').add({
                  'name':        name,
                  'courtCount':  count,
                  'courtStatus': List.filled(count, 0),
                });
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('✅ "$name" 등록 완료'),
                      backgroundColor: _accent,
                    ),
                  );
                }
              }
            },
            child: const Text('등록', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  // ===== 체육관 수정 =====
  void _showEditGymDialog(String gymId, String currentName, int currentCount) {
    final nameCtrl  = TextEditingController(text: currentName);
    final courtCtrl = TextEditingController(text: '$currentCount');
    final formKey   = GlobalKey<FormState>();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('체육관 수정'),
        content: Form(
          key: formKey,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextFormField(
              controller: nameCtrl,
              decoration: const InputDecoration(
                labelText: '체육관 이름',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.sports_tennis),
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? '이름을 입력해주세요' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: courtCtrl,
              decoration: const InputDecoration(
                labelText: '코트 수',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.grid_view),
              ),
              keyboardType: TextInputType.number,
              validator: (v) {
                final n = int.tryParse(v ?? '');
                if (n == null || n < 1 || n > 20) return '1~20 사이 숫자 입력';
                return null;
              },
            ),
          ]),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('취소', style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: _primary),
            onPressed: () async {
              if (formKey.currentState!.validate()) {
                final name  = nameCtrl.text.trim();
                final count = int.parse(courtCtrl.text.trim());
                await _db.collection('gyms').doc(gymId).update({
                  'name':        name,
                  'courtCount':  count,
                  'courtStatus': List.filled(count, 0),
                });
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('✅ "$name" 수정 완료'),
                      backgroundColor: _accent,
                    ),
                  );
                }
              }
            },
            child: const Text('저장', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  // ===== 체육관 삭제 =====
  void _showDeleteGymDialog(String gymId, String gymName) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(children: [
          Icon(Icons.warning, color: Colors.red),
          SizedBox(width: 8),
          Text('체육관 삭제'),
        ]),
        content: Text('"$gymName"을(를) 삭제하시겠습니까?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('취소', style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () async {
              await _db.collection('gyms').doc(gymId).delete();
              if (ctx.mounted) Navigator.pop(ctx);
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('🗑️ "$gymName" 삭제 완료'),
                    backgroundColor: Colors.red,
                  ),
                );
              }
            },
            child: const Text('삭제', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  // ===== 대기 등록 =====
  Future<void> _registerWait(String gymId) async {
    final snap = await _db
        .collection('gyms')
        .doc(gymId)
        .collection('queue')
        .where('status', isEqualTo: 'waiting')
        .get();

    final number = snap.docs.length + 1;

    await _db.collection('gyms').doc(gymId).collection('queue').add({
      'number':    number,
      'status':    'waiting',
      'createdAt': FieldValue.serverTimestamp(),
    });

    if (!mounted) return;
    _showTicketDialog(number);
  }

  // ===== 번호표 팝업 =====
  void _showTicketDialog(int number) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: Padding(
          padding: const EdgeInsets.all(40),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('대기 번호표',
                  style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      color: _primary)),
              const SizedBox(height: 24),
              Container(
                width: 160, height: 160,
                decoration: const BoxDecoration(
                    color: _primary, shape: BoxShape.circle),
                alignment: Alignment.center,
                child: Text('$number',
                    style: const TextStyle(
                        fontSize: 72,
                        fontWeight: FontWeight.bold,
                        color: Colors.white)),
              ),
              const SizedBox(height: 24),
              const Text('현황판을 확인하세요',
                  style: TextStyle(fontSize: 18, color: Colors.grey)),
              const Text('호출 시 5분 내 입장하세요',
                  style: TextStyle(fontSize: 15, color: Colors.grey)),
              const SizedBox(height: 32),
              SizedBox(
                width: double.infinity,
                height: 60,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _accent,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                  ),
                  onPressed: () => Navigator.pop(context),
                  child: const Text('확인',
                      style: TextStyle(
                          fontSize: 22,
                          color: Colors.white,
                          fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Color _statusColor(int s) {
    switch (s) {
      case 0: return _accent;
      case 1: return Colors.orange;
      case 2: return const Color(0xFFE53935);
      default: return Colors.grey;
    }
  }

  String _statusText(int s) {
    switch (s) {
      case 0: return '사용가능';
      case 1: return '예약됨';
      case 2: return '경기중';
      default: return '-';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bgColor,
      body: SafeArea(
        child: Column(
          children: [

            // ===== 헤더 =====
            Container(
              width: double.infinity,
              color: _primary,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('CourtNow 키오스크',
                      style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          color: Colors.white)),
                  Row(
                    children: [
                      if (_isAdmin)
                        Container(
                          margin: const EdgeInsets.only(right: 10),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: _accent,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Text('관리자',
                              style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold)),
                        ),
                      Text(_currentTime,
                          style: const TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.bold,
                              color: Colors.white)),
                      const SizedBox(width: 8),
                      IconButton(
                        icon: Icon(
                          _isAdmin ? Icons.lock_open : Icons.lock_outline,
                          color: _isAdmin ? _accent : Colors.white60,
                        ),
                        onPressed: _isAdmin
                            ? () => setState(() => _isAdmin = false)
                            : _showPinDialog,
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // ===== 관리자 패널 =====
            if (_isAdmin)
              StreamBuilder<QuerySnapshot>(
                stream: _db.collection('gyms').snapshots(),
                builder: (context, snap) {
                  final docs = snap.data?.docs ?? [];
                  return Container(
                    width: double.infinity,
                    color: const Color(0xFFEEF2FF),
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('체육관 관리',
                                style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                    color: _primary)),
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: _primary,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 8),
                              ),
                              icon: const Icon(Icons.add,
                                  color: Colors.white, size: 18),
                              label: const Text('추가',
                                  style: TextStyle(
                                      color: Colors.white, fontSize: 14)),
                              onPressed: _showAddGymDialog,
                            ),
                          ],
                        ),
                        if (docs.isEmpty)
                          const Padding(
                            padding: EdgeInsets.only(top: 6),
                            child: Text('등록된 체육관이 없습니다',
                                style: TextStyle(color: Colors.grey)),
                          )
                        else
                          ...docs.map((doc) {
                            final data  = doc.data() as Map<String, dynamic>;
                            final name  = data['name'] as String? ?? '';
                            final count = data['courtCount'] as int? ?? 0;
                            return Card(
                              margin: const EdgeInsets.only(top: 6),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10)),
                              child: ListTile(
                                dense: true,
                                leading: const Icon(Icons.sports_tennis,
                                    color: _primary, size: 20),
                                title: Text(name,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14)),
                                subtitle: Text('코트 $count개',
                                    style: const TextStyle(fontSize: 12)),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      icon: const Icon(Icons.edit,
                                          color: Colors.blue, size: 20),
                                      onPressed: () =>
                                          _showEditGymDialog(doc.id, name, count),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.delete_outline,
                                          color: Colors.red, size: 20),
                                      onPressed: () =>
                                          _showDeleteGymDialog(doc.id, name),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          }),
                      ],
                    ),
                  );
                },
              ),

            // ===== 체육관 현황 + 대기 등록 =====
            Expanded(
              child: StreamBuilder<QuerySnapshot>(
                stream: _db.collection('gyms').snapshots(),
                builder: (context, snap) {
                  if (!snap.hasData) {
                    return const Center(
                        child: CircularProgressIndicator(color: _primary));
                  }

                  final docs = snap.data!.docs;

                  if (docs.isEmpty) {
                    return const Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.sports_tennis,
                              size: 64, color: Colors.grey),
                          SizedBox(height: 16),
                          Text('등록된 체육관이 없습니다',
                              style:
                                  TextStyle(color: Colors.grey, fontSize: 16)),
                          SizedBox(height: 8),
                          Text('관리자 모드(🔒)에서 체육관을 등록해주세요',
                              style:
                                  TextStyle(color: Colors.grey, fontSize: 13)),
                        ],
                      ),
                    );
                  }

                  return ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: docs.length,
                    itemBuilder: (context, i) {
                      final doc    = docs[i];
                      final data   = doc.data() as Map<String, dynamic>;
                      final name   = data['name'] as String? ?? '체육관';
                      final count  = data['courtCount'] as int? ?? 0;
                      final status = List<int>.from(
                        data['courtStatus'] ?? List.filled(count, 0),
                      );
                      final inUse     = status.where((s) => s == 2).length;
                      final available = status.where((s) => s == 0).length;

                      return Card(
                        margin: const EdgeInsets.only(bottom: 16),
                        elevation: 2,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16)),
                        child: Padding(
                          padding: const EdgeInsets.all(18),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // 이름
                              Row(children: [
                                const Icon(Icons.location_on,
                                    color: _primary, size: 20),
                                const SizedBox(width: 6),
                                Text(name,
                                    style: const TextStyle(
                                        fontSize: 20,
                                        fontWeight: FontWeight.bold,
                                        color: _primary)),
                              ]),
                              const SizedBox(height: 12),

                              // 코트 상태 바
                              Row(
                                children: List.generate(count, (j) {
                                  final s = j < status.length ? status[j] : 0;
                                  final c = _statusColor(s);
                                  return Expanded(
                                    child: Container(
                                      margin: EdgeInsets.only(
                                          right: j < count - 1 ? 6 : 0),
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 10),
                                      decoration: BoxDecoration(
                                        color: c.withOpacity(0.1),
                                        borderRadius:
                                            BorderRadius.circular(10),
                                        border: Border.all(
                                            color: c.withOpacity(0.4)),
                                      ),
                                      child: Column(children: [
                                        Text('${j + 1}번',
                                            style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.bold,
                                                color: c)),
                                        const SizedBox(height: 2),
                                        Text(_statusText(s),
                                            style: TextStyle(
                                                fontSize: 11, color: c)),
                                      ]),
                                    ),
                                  );
                                }),
                              ),
                              const SizedBox(height: 12),

                              // 요약 + 대기 버튼
                              Row(children: [
                                Expanded(
                                  child: StreamBuilder<QuerySnapshot>(
                                    stream: _db
                                        .collection('gyms')
                                        .doc(doc.id)
                                        .collection('queue')
                                        .where('status', isEqualTo: 'waiting')
                                        .snapshots(),
                                    builder: (context, qSnap) {
                                      final qCount =
                                          qSnap.data?.docs.length ?? 0;
                                      return Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '경기중 $inUse · 사용가능 $available',
                                            style: const TextStyle(
                                                fontSize: 13,
                                                color: Colors.grey),
                                          ),
                                          Text(
                                            qCount > 0
                                                ? '대기 $qCount팀'
                                                : '대기 없음',
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.bold,
                                              color: qCount > 0
                                                  ? Colors.orange
                                                  : _accent,
                                            ),
                                          ),
                                        ],
                                      );
                                    },
                                  ),
                                ),
                                ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: _primary,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 20, vertical: 12),
                                    shape: RoundedRectangleBorder(
                                        borderRadius:
                                            BorderRadius.circular(12)),
                                  ),
                                  icon: const Icon(Icons.add_circle_outline,
                                      color: Colors.white, size: 20),
                                  label: const Text('대기 등록',
                                      style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 16,
                                          fontWeight: FontWeight.bold)),
                                  onPressed: () => _registerWait(doc.id),
                                ),
                              ]),
                            ],
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),

            // ===== 하단 안내 =====
            Container(
              color: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: const Center(
                child: Text(
                  '코트가 비면 현황판에서 순서를 알려드립니다',
                  style: TextStyle(fontSize: 13, color: Colors.grey),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
