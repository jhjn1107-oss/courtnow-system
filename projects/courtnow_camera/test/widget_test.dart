import 'package:courtnow_camera/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('camera root widget can be constructed', () {
    expect(const CameraApp(cameras: []), isNotNull);
  });
}
