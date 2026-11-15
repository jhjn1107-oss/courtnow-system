import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:courtnow_camera/main.dart';

void main() {
  const enabled=bool.fromEnvironment('COURTNOW_SOCKET_TEST');
  testWidgets('initial failed connection retries; manual disconnect cancels retries', (tester) async {
    HttpOverrides.global=null;
    HttpServer? server;
    final clients=<WebSocket>[];
    var accepted=0;
    await tester.pumpWidget(const CameraApp(cameras:[]));
    await tester.enterText(find.byType(TextField),'ws://127.0.0.1:18001');
    await tester.tap(find.text('연결'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds:500)));
    await tester.pump(const Duration(seconds:5));
    await tester.pump();
    try {
      await tester.runAsync(() async {
        server=await HttpServer.bind(InternetAddress.loopbackIPv4,18001);
        server!.listen((request) async {
          final client=await WebSocketTransformer.upgrade(request);
          clients.add(client); accepted++;
          client.listen((_){});
        });
      });
      for(var i=0; i<14 && find.text('연결됨').evaluate().isEmpty; i++) {
        await tester.pump(const Duration(seconds:1));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds:250)));
        await tester.pump();
      }
      expect(accepted,greaterThanOrEqualTo(1));
      expect(find.text('연결됨'),findsOneWidget);
      final beforeDisconnect=accepted;
      await tester.tap(find.text('연결 해제'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds:100)));
      await tester.pump(const Duration(seconds:5));
      expect(find.text('미연결'),findsOneWidget);
      expect(accepted,beforeDisconnect);
    } finally {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(() async {
        for(final client in clients) { await client.close(); }
        await server?.close(force:true);
      });
    }
  },skip:!enabled);
}
