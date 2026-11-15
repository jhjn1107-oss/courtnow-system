import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:courtnow_camera/camera_geometry.dart';

void main() {
  for (final orientation in [0, 90, 180, 270]) {
    test('landscape sensor $orientation produces portrait frame', () {
      for (final size in [(640,480), (1280,720)]) {
        final output = portraitImage(img.Image(width:size.$1,height:size.$2),orientation);
        expect(output.width,size.$2);
        expect(output.height,size.$1);
      }
    });
  }
  test('portrait frame is not rotated again', () {
    final image=img.Image(width:480,height:640);
    final output=portraitImage(image,90);
    expect((output.width,output.height),(480,640));
  });
}
