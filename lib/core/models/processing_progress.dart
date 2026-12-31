/// Çok aşamalı cihaz içi işleme adımları.
enum ProcessingStage {
  aligningCameras,
  generatingDepthMaps,
  buildingSurfaceAndToe,
  computingVolumeAndConfidence;

  String labelTr({int? current, int? total}) {
    final counter =
        (current != null && total != null && total > 0) ? ' ($current / $total)' : '';
    return switch (this) {
      ProcessingStage.aligningCameras => 'Kameralar hizalanıyor$counter',
      ProcessingStage.generatingDepthMaps =>
        'Derinlik haritaları oluşturuluyor$counter',
      ProcessingStage.buildingSurfaceAndToe =>
        '3D yüzey ve etek çizgisi oluşturuluyor',
      ProcessingStage.computingVolumeAndConfidence =>
        'Hacim ve güvenilirlik hesaplanıyor',
    };
  }
}

/// İşleme ilerleme olayı.
class ProcessingProgressEvent {
  final ProcessingStage stage;
  final int currentItem;
  final int totalItems;
  final double overallProgress; // 0.0 .. 1.0

  const ProcessingProgressEvent({
    required this.stage,
    required this.currentItem,
    required this.totalItems,
    required this.overallProgress,
  });
}
