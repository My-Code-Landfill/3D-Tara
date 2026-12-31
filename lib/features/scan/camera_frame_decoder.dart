import 'dart:ui';

import 'package:camera/camera.dart';

import '../../core/math/live_3d_reconstruction_engine.dart';

/// Canlı kamera karelerini sensör yönü ve `BoxFit.cover` kırpmasına göre
/// 1:1 hizalı dik `LiveRgbFrame` nesnesine çözen ortak yardımcı.
class CameraFrameDecoder {
  static LiveRgbFrame? decodeCameraImage({
    required CameraImage image,
    required int sensorOrientation,
    required Size? previewSize,
    required Size viewportSize,
    int targetWidth = 64,
    int targetHeight = 80,
  }) {
    if (image.planes.isEmpty || image.width < 32 || image.height < 32) {
      return null;
    }

    final uprightPortrait =
        sensorOrientation == 90 || sensorOrientation == 270;
    final camUprightW = previewSize != null
        ? (uprightPortrait ? previewSize.height : previewSize.width)
        : (uprightPortrait ? image.height.toDouble() : image.width.toDouble());
    final camUprightH = previewSize != null
        ? (uprightPortrait ? previewSize.width : previewSize.height)
        : (uprightPortrait ? image.width.toDouble() : image.height.toDouble());

    final crop = LiveRgbFrame.computeCoverCrop(
      camWidth: camUprightW,
      camHeight: camUprightH,
      viewWidth: viewportSize.width,
      viewHeight: viewportSize.height,
    );

    if (image.format.group == ImageFormatGroup.bgra8888 &&
        image.planes.length == 1) {
      final p0 = image.planes.first;
      return LiveRgbFrame.fromBgra8888(
        srcWidth: image.width,
        srcHeight: image.height,
        bytes: p0.bytes,
        bytesPerRow: p0.bytesPerRow,
        targetWidth: targetWidth,
        targetHeight: targetHeight,
        cropMinX: crop.minX,
        cropMaxX: crop.maxX,
        cropMinY: crop.minY,
        cropMaxY: crop.maxY,
      );
    }

    if (image.planes.length >= 3) {
      final yPlane = image.planes[0];
      final uPlane = image.planes[1];
      final vPlane = image.planes[2];
      return LiveRgbFrame.fromYuv420Planes(
        srcWidth: image.width,
        srcHeight: image.height,
        yBytes: yPlane.bytes,
        yRowStride: yPlane.bytesPerRow,
        uBytes: uPlane.bytes,
        vBytes: vPlane.bytes,
        uvRowStride: uPlane.bytesPerRow,
        uvPixelStride: uPlane.bytesPerPixel ?? 1,
        vRowStride: vPlane.bytesPerRow,
        vPixelStride: vPlane.bytesPerPixel ?? (uPlane.bytesPerPixel ?? 1),
        sensorOrientationDegrees: sensorOrientation,
        targetWidth: targetWidth,
        targetHeight: targetHeight,
        cropMinX: crop.minX,
        cropMaxX: crop.maxX,
        cropMinY: crop.minY,
        cropMaxY: crop.maxY,
      );
    }

    return null;
  }
}
