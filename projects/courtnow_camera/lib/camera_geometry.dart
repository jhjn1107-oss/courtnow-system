import 'package:image/image.dart' as img;

/// Android tablets can have a landscape natural orientation (sensor 0/180).
/// Keep image dimensions aligned with the locked portrait preview.
img.Image portraitImage(img.Image image, int sensorOrientation) {
  final upright = img.bakeOrientation(image);
  if (upright.width <= upright.height) return upright;
  final angle = sensorOrientation == 270 ? 270 : 90;
  return img.copyRotate(upright, angle: angle);
}
