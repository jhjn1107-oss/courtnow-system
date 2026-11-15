import 'dart:async';
import 'dart:typed_data';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:web_socket_channel/status.dart' as status;
import 'package:image/image.dart' as img;
import 'camera_geometry.dart';

// =========================================================
// 진입점
// =========================================================
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  final cameras = await availableCameras();
  runApp(CameraApp(cameras: cameras));
}

class CameraApp extends StatelessWidget {
  final List<CameraDescription> cameras;
  const CameraApp({super.key, required this.cameras});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF007AFF)),
        scaffoldBackgroundColor: const Color(0xFF111111),
      ),
      home: StreamScreen(cameras: cameras),
    );
  }
}

// =========================================================
// 메인 스트리밍 화면
// =========================================================
class StreamScreen extends StatefulWidget {
  final List<CameraDescription> cameras;
  const StreamScreen({super.key, required this.cameras});

  @override
  State<StreamScreen> createState() => _StreamScreenState();
}

enum ConnState { disconnected, connecting, connected, error }

class _StreamScreenState extends State<StreamScreen> {
  CameraController? _camCtrl;
  WebSocketChannel? _channel;
  ConnState _connState = ConnState.disconnected;

  // USB forwarding is maintained by the CourtNow server.
  static const _wsUrl = 'ws://127.0.0.1:8765';

  bool _reconnectEnabled = false;
  Timer? _reconnectTimer;
  Timer? _watchdog;
  StreamSubscription? _subscription;
  int _generation = 0;
  DateTime _lastResponse = DateTime.now();
  List<Offset> _roi = const [Offset(.35, .30), Offset(.65, .30), Offset(.92, .90), Offset(.08, .90)];
  static const _emptyAnalysis = '전체 감지 인원: 0명 · 코트 내부 인원: 0명';
  String _analysis = _emptyAnalysis;
  bool _streaming = false;
  // The server analyzes one frame per second; keep the default stream light.
  int _fps = 2;
  int _framesSent = 0;
  String _errorMsg = '';
  bool _isSending = false;

  ResolutionPreset _resolution = ResolutionPreset.medium;

  // 마지막 프레임 전송 시간
  DateTime _lastFrameTime = DateTime.now();

  @override
  void initState() {
    super.initState();
    _initializeAndConnect();
    _watchdog = Timer.periodic(const Duration(seconds: 2), (_) {
      if (_connState == ConnState.connected &&
          DateTime.now().difference(_lastResponse).inSeconds >= 10) {
        _scheduleReconnect();
      }
    });
  }

  Future<void> _initializeAndConnect() async {
    await _initCamera();
    if (mounted && _camCtrl?.value.isInitialized == true) {
      await _connect();
    }
  }

  Future<void> _initCamera() async {
    if (widget.cameras.isEmpty) return;

    final cam = widget.cameras.firstWhere(
      (c) => c.lensDirection == CameraLensDirection.back,
      orElse: () => widget.cameras.first,
    );

    _camCtrl = CameraController(
      cam,
      _resolution,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.jpeg,
    );

    try {
      await _camCtrl!.initialize();
      await _camCtrl!.lockCaptureOrientation(DeviceOrientation.portraitUp);
    } on CameraException catch (error) {
      if (mounted) setState(() => _errorMsg = '카메라 초기화 실패: ${error.code} · 카메라 권한을 확인해 주세요.');
      return;
    }

    // 플래시 완전히 끄기
    try { await _camCtrl!.setFlashMode(FlashMode.off); }
    on CameraException catch (error) { debugPrint('플래시 미지원: ${error.code}'); }
    // 자동 플래시도 끄기
    try { await _camCtrl!.setExposureMode(ExposureMode.auto); }
    on CameraException catch (error) { debugPrint('자동 노출 미지원: ${error.code}'); }

    if (mounted) setState(() {});
  }

  void _scheduleReconnect() {
    if (!mounted || !_reconnectEnabled) return;
    if (_reconnectTimer?.isActive ?? false) return;
    _generation++;
    setState(() {
      _connState = ConnState.connecting;
      _streaming = false;
      _analysis = _emptyAnalysis;
    });
    _stopImageStream();

    // 3초 후 자동 재연결
    _reconnectTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && _reconnectEnabled) {
        _connect();
      }
    });
  }

  // ── WebSocket 연결 ──────────────────────────────────────
  Future<void> _connect() async {
    _reconnectEnabled = true;
    _reconnectTimer?.cancel();
    final generation = ++_generation;
    await _subscription?.cancel();
    try {
      await _channel?.sink.close().timeout(const Duration(seconds: 2));
    } catch (_) { /* A failed socket must not prevent the next attempt. */ }
    await _stopImageStream();
    if (!mounted || generation != _generation) return;

    setState(() {
      _connState = ConnState.connecting;
      _errorMsg = '';
    });

    try {
      final uri = Uri.parse(_wsUrl);
      _channel = WebSocketChannel.connect(uri);

      await _channel!.ready.timeout(const Duration(seconds: 5));
      if (!mounted || generation != _generation) return;
      _lastResponse = DateTime.now();

      _subscription = _channel!.stream.listen(
        (msg) {
          if (!mounted || generation != _generation) return;
          _lastResponse = DateTime.now();
          try {
            final data = jsonDecode(msg as String) as Map;
            final points = data['roi_points'] as List?;
            if (mounted) setState(() {
              if (points != null && points.length == 4) {
                _roi = points.map((p) => Offset((p[0] as num).toDouble(), (p[1] as num).toDouble())).toList();
              }
              int displayCount(dynamic value) =>
                  value is num && value.isFinite && value >= 0 ? value.toInt() : 0;
              final total = displayCount(data['total_person_count']);
              final inside = displayCount(data['person_count']);
              _analysis = '전체 감지 인원: $total명 · 코트 내부 인원: $inside명';
            });
          } catch (e) { debugPrint('분석 응답 오류: $e'); }
        },
        onError: (e) {
          debugPrint('연결 오류: $e');
          if (generation == _generation) _scheduleReconnect();
        },
        onDone: () {
          debugPrint('연결 종료 - 재연결 시도');
          if (generation == _generation) _scheduleReconnect();
        },
      );

      setState(() {
        _connState = ConnState.connected;
        _streaming = true;
        _framesSent = 0;
      });

      _startImageStream();
    } catch (e) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _connState = ConnState.error;
        _errorMsg = 'USB 연결을 기다리고 있습니다. PC에서 코트나우를 실행해 주세요.';
      });
      _scheduleReconnect();
    }
  }

  void _disconnect() {
    _reconnectEnabled = false;
    _generation++;
    _reconnectTimer?.cancel();
    _subscription?.cancel();
    _analysis = _emptyAnalysis;
    _stopImageStream();
    _channel?.sink.close(status.goingAway);
    _channel = null;
    setState(() {
      _connState = ConnState.disconnected;
      _streaming = false;
      _framesSent = 0;
    });
  }

  // ── imageStream 방식 (플래시 없음) ──────────────────────
  void _startImageStream() {
    if (_camCtrl == null || !_camCtrl!.value.isInitialized) return;
    if (_camCtrl!.value.isStreamingImages) return;

    _camCtrl!.startImageStream((CameraImage image) async {
      if (!_streaming || _channel == null || _isSending) return;

      // FPS 제한
      final now = DateTime.now();
      final interval = Duration(milliseconds: (1000 / _fps).round());
      if (now.difference(_lastFrameTime) < interval) return;
      _lastFrameTime = now;

      _isSending = true;
      try {
        // CameraImage → JPEG 변환
        final encodeWatch = Stopwatch()..start();
        final bytes = await _convertToJpeg(image);
        encodeWatch.stop();
        if (bytes != null && _channel != null) {
          final enqueueWatch = Stopwatch()..start();
          _channel!.sink.add(bytes);
          enqueueWatch.stop();
          if ((_framesSent + 1) % 10 == 0) {
            debugPrint('[시간] frame=${_framesSent + 1} '
                'jpeg=${encodeWatch.elapsedMilliseconds}ms '
                'enqueue=${enqueueWatch.elapsedMilliseconds}ms '
                'bytes=${bytes.length}');
          }
          if (mounted) setState(() => _framesSent++);
        }
      } catch (e) {
        debugPrint('프레임 오류: $e');
      } finally {
        _isSending = false;
      }
    });
  }

  Future<void> _stopImageStream() async {
    _streaming = false;
    try {
      if (_camCtrl != null && _camCtrl!.value.isStreamingImages) {
        await _camCtrl!.stopImageStream();
      }
    } catch (e) {
      debugPrint('스트림 종료 오류: $e');
    }
    _streaming = false;
  }

  // JPEG는 그대로 전달하고 YUV420/BGRA8888은 JPEG로 변환합니다.
  Future<Uint8List?> _convertToJpeg(CameraImage image) async {
    try {
      if (image.format.group == ImageFormatGroup.jpeg) {
        final decoded = img.decodeImage(image.planes.first.bytes);
        if (decoded == null) return null;
        final portrait = portraitImage(decoded, _camCtrl!.description.sensorOrientation);
        return Uint8List.fromList(img.encodeJpg(portrait, quality: 75));
      }

      final output = img.Image(width: image.width, height: image.height);

      if (image.format.group == ImageFormatGroup.bgra8888) {
        final plane = image.planes.first;
        for (var y = 0; y < image.height; y++) {
          for (var x = 0; x < image.width; x++) {
            final index = y * plane.bytesPerRow + x * 4;
            output.setPixelRgba(
              x, y,
              plane.bytes[index + 2],
              plane.bytes[index + 1],
              plane.bytes[index],
              plane.bytes[index + 3],
            );
          }
        }
      } else {
        final yPlane = image.planes[0];
        final uPlane = image.planes[1];
        final vPlane = image.planes[2];
        final uvPixelStride = uPlane.bytesPerPixel ?? 1;

        for (var y = 0; y < image.height; y++) {
          for (var x = 0; x < image.width; x++) {
            final yIndex = y * yPlane.bytesPerRow + x;
            final uvIndex =
                (y ~/ 2) * uPlane.bytesPerRow + (x ~/ 2) * uvPixelStride;
            final yp = yPlane.bytes[yIndex].toDouble();
            final up = uPlane.bytes[uvIndex].toDouble() - 128;
            final vIndex = (y ~/ 2) * vPlane.bytesPerRow + (x ~/ 2) * (vPlane.bytesPerPixel ?? 1);
            final vp = vPlane.bytes[vIndex].toDouble() - 128;
            final r = (yp + 1.402 * vp).round().clamp(0, 255);
            final g = (yp - 0.344136 * up - 0.714136 * vp)
                .round().clamp(0, 255);
            final b = (yp + 1.772 * up).round().clamp(0, 255);
            output.setPixelRgb(x, y, r, g, b);
          }
        }
      }

      final portrait = portraitImage(output, _camCtrl!.description.sensorOrientation);
      return Uint8List.fromList(img.encodeJpg(portrait, quality: 75));
    } catch (e) {
      debugPrint('JPEG 변환 오류: $e');
      return null;
    }
  }

  // ── 해상도 변경 ─────────────────────────────────────────
  Future<void> _changeResolution(ResolutionPreset preset) async {
    final wasStreaming = _streaming;
    await _stopImageStream();
    await _camCtrl?.dispose();
    setState(() => _resolution = preset);
    await _initCamera();
    if (wasStreaming) { _streaming = true; _startImageStream(); }
  }

  @override
  void dispose() {
    _reconnectEnabled = false;
    _generation++;
    _reconnectTimer?.cancel();
    _watchdog?.cancel();
    _subscription?.cancel();
    _stopImageStream();
    _channel?.sink.close();
    _camCtrl?.dispose();
    super.dispose();
  }

  // ── UI ──────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF111111),
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(),
            Expanded(child: _buildCameraPreview()),
            _buildControlPanel(),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      color: const Color(0xFF1C1C1E),
      child: Row(
        children: [
          const Text('CourtNow', style: TextStyle(
            fontSize: 20, fontWeight: FontWeight.w800,
            color: Colors.white, letterSpacing: -0.3)),
          const SizedBox(width: 8),
          const Text('카메라', style: TextStyle(
            fontSize: 14, color: Color(0xFF8E8E93))),
          const Spacer(),
          _ConnBadge(state: _connState),
          const SizedBox(width: 10),
          if (_connState == ConnState.connected)
            Text('$_framesSent f', style: const TextStyle(
              fontSize: 12, color: Color(0xFF8E8E93))),
        ],
      ),
    );
  }

  Widget _buildCameraPreview() {
    if (_camCtrl == null || !_camCtrl!.value.isInitialized) {
      if (_errorMsg.isNotEmpty || widget.cameras.isEmpty) {
        return Center(child: Text(_errorMsg.isNotEmpty ? _errorMsg : '사용 가능한 카메라가 없습니다.',
          style: const TextStyle(color: Colors.white), textAlign: TextAlign.center));
      }
      return const Center(child: CircularProgressIndicator(
        color: Color(0xFF007AFF)));
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        FittedBox(
          fit: BoxFit.contain,
          child: SizedBox(
            width: _camCtrl!.value.previewSize!.height,
            height: _camCtrl!.value.previewSize!.width,
            child: Stack(fit: StackFit.expand, children: [
              CameraPreview(_camCtrl!),
              IgnorePointer(child: CustomPaint(painter: _RoiPainter(_roi))),
            ]),
          ),
        ),
        Positioned(left: 12, right: 12, bottom: 12,
          child: Container(color: Colors.black54, padding: const EdgeInsets.all(8),
            child: Text('사다리꼴에 맞춰 카메라 위치와 각도를 조절해 주세요.\n$_analysis',
              textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)))),
        if (_streaming)
          Positioned(
            top: 16, right: 16,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: Colors.red.withOpacity(0.85),
                borderRadius: BorderRadius.circular(8)),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(width: 8, height: 8,
                    decoration: const BoxDecoration(
                      color: Colors.white, shape: BoxShape.circle)),
                  const SizedBox(width: 6),
                  Text('LIVE · ${_fps}fps', style: const TextStyle(
                    color: Colors.white, fontSize: 12,
                    fontWeight: FontWeight.w700)),
                ],
              ),
            ),
          ),
        if (_errorMsg.isNotEmpty)
          Positioned(
            bottom: 16, left: 16, right: 16,
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.red.withOpacity(0.85),
                borderRadius: BorderRadius.circular(10)),
              child: Text(_errorMsg, style: const TextStyle(
                color: Colors.white, fontSize: 13),
                textAlign: TextAlign.center),
            ),
          ),
      ],
    );
  }

  Widget _buildControlPanel() {
    return Container(
      color: const Color(0xFF1C1C1E),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _connState == ConnState.connected
                    ? 'USB 자동 연결됨'
                    : 'USB 연결 시 자동으로 연결됩니다',
                  style: const TextStyle(color: Colors.white, fontSize: 15),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                height: 48,
                child: _connState == ConnState.connected
                  ? ElevatedButton(
                      onPressed: _disconnect,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFFF3B30),
                        foregroundColor: Colors.white, elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12))),
                      child: const Text('연결 해제',
                        style: TextStyle(fontWeight: FontWeight.w700)))
                  : ElevatedButton(
                      onPressed: _connState == ConnState.connecting
                        ? null : _connect,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF007AFF),
                        foregroundColor: Colors.white, elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12))),
                      child: _connState == ConnState.connecting
                        ? const SizedBox(width: 20, height: 20,
                            child: CircularProgressIndicator(
                              color: Colors.white, strokeWidth: 2))
                        : const Text('연결',
                            style: TextStyle(fontWeight: FontWeight.w700))),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              const Text('FPS', style: TextStyle(
                color: Color(0xFF8E8E93), fontSize: 13)),
              const SizedBox(width: 8),
              Expanded(
                child: Slider(
                  value: _fps.toDouble(),
                  min: 1, max: 20, divisions: 19,
                  activeColor: const Color(0xFF007AFF),
                  inactiveColor: const Color(0xFF3A3A3C),
                  label: '$_fps fps',
                  onChanged: (v) => setState(() => _fps = v.round()),
                ),
              ),
              Text('$_fps', style: const TextStyle(
                color: Colors.white, fontSize: 13,
                fontWeight: FontWeight.w600)),
              const SizedBox(width: 16),
              DropdownButton<ResolutionPreset>(
                value: _resolution,
                dropdownColor: const Color(0xFF2C2C2E),
                style: const TextStyle(color: Colors.white, fontSize: 13),
                underline: const SizedBox(),
                items: const [
                  DropdownMenuItem(
                    value: ResolutionPreset.low,
                    child: Text('저화질 (빠름)')),
                  DropdownMenuItem(
                    value: ResolutionPreset.medium,
                    child: Text('중화질')),
                  DropdownMenuItem(
                    value: ResolutionPreset.high,
                    child: Text('고화질')),
                ],
                onChanged: (v) { if (v != null) _changeResolution(v); },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// =========================================================
// 연결 상태 뱃지
// =========================================================
class _ConnBadge extends StatelessWidget {
  final ConnState state;
  const _ConnBadge({required this.state});

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (state) {
      ConnState.disconnected => ('미연결', const Color(0xFF8E8E93)),
      ConnState.connecting   => ('연결 중', const Color(0xFFFF9500)),
      ConnState.connected    => ('연결됨', const Color(0xFF34C759)),
      ConnState.error        => ('오류',   const Color(0xFFFF3B30)),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withOpacity(0.15),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withOpacity(0.5))),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 6, height: 6,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 5),
          Text(label, style: TextStyle(
            color: color, fontSize: 12, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

class _RoiPainter extends CustomPainter {
  final List<Offset> points;
  _RoiPainter(this.points);
  @override
  void paint(Canvas canvas, Size size) {
    if (points.length != 4) return;
    final scaled = points.map((p) => Offset(p.dx * size.width, p.dy * size.height)).toList();
    final path = Path()..addPolygon(scaled, true);
    canvas.drawPath(path, Paint()..color = Colors.green.withOpacity(.12));
    canvas.drawPath(path, Paint()..color = Colors.greenAccent..style = PaintingStyle.stroke..strokeWidth = 3);
  }
  @override
  bool shouldRepaint(covariant _RoiPainter oldDelegate) => oldDelegate.points != points;
}
