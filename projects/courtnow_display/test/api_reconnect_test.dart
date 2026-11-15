import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:courtnow_shared/courtnow_api.dart';

void main() {
  const endpoint=String.fromEnvironment('COURTNOW_API_URL');
  test('GET polling marks API failure unknown and recovers on the next healthy response', () async {
    HttpOverrides.global=null;
    final server=await HttpServer.bind(InternetAddress.loopbackIPv4,18000);
    var requests=0;
    final payload={'id':'gym','data':{'demoMode':true,'courtCount':6,
      'courtStatus':[2,0,0,0,0,0], 'courtObservation':{'0':{
        'status':'active','personCount':4,'totalPersonCount':5,'occupancy':'playing'}}}};
    server.listen((request) async {
      requests++;
      request.response.headers.contentType=ContentType.json;
      if(requests==2) { request.response.statusCode=503; request.response.write('{}'); }
      else { request.response.write(jsonEncode(payload)); }
      await request.response.close();
    });
    try {
      final snapshots=await CourtDatabase.instance.collection('gyms').doc('gym')
          .snapshots().take(3).toList().timeout(const Duration(seconds:8));
      final first=snapshots[0].data()!;
      final failed=snapshots[1].data()!;
      final recovered=snapshots[2].data()!;
      expect((first['courtObservation'] as Map)['0']['personCount'],4);
      expect(failed['apiConnected'],false);
      expect((failed['courtObservation'] as Map)['0']['status'],'unknown');
      expect((failed['courtObservation'] as Map)['0']['personCount'],isNull);
      expect((recovered['courtObservation'] as Map)['0']['personCount'],4);
      expect(requests,3);
    } finally { await server.close(force:true); }
  },skip:endpoint!='http://127.0.0.1:18000');
}
