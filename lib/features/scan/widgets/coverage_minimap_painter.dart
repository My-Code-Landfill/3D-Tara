import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../../../core/models/scan_telemetry.dart';
import '../../../core/theme/eg_tema.dart';

/// Canlı Tarama Ekranı sağ üst 2D Üstten Mini Harita (Coverage Minimap).
class CoverageMinimapWidget extends StatelessWidget {
  final LiveScanTelemetry telemetry;
  final double size;

  const CoverageMinimapWidget({
    super.key,
    required this.telemetry,
    this.size = 132,
  });

  @override
  Widget build(BuildContext context) {
    const eg = EgRenkler.dark;
    final phaseColor = switch (telemetry.walkPhase) {
      GuidanceWalkPhase.ready => eg.ok,
      GuidanceWalkPhase.almostDone => eg.warn,
      GuidanceWalkPhase.keepWalking => eg.accentText,
      GuidanceWalkPhase.startWalking => eg.text2,
    };

    return Container(
      width: size,
      padding: const EdgeInsets.all(EgBosluk.x2),
      decoration: BoxDecoration(
        color: eg.bg.withValues(alpha: 0.84),
        borderRadius: BorderRadius.circular(EgYaricap.orta),
        border: Border.all(
          color: phaseColor.withValues(alpha: 0.75),
          width: 1,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: size - 16,
            height: size - 16,
            child: CustomPaint(
              painter: CoverageMinimapPainter(telemetry: telemetry),
            ),
          ),
          const SizedBox(height: EgBosluk.x1 + 2),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(
              horizontal: EgBosluk.x1 + 2,
              vertical: EgBosluk.x1,
            ),
            decoration: BoxDecoration(
              color: phaseColor.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(EgYaricap.kucuk),
              border: Border.all(color: phaseColor, width: 1),
            ),
            child: Text(
              telemetry.walkPhase.labelTr,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: phaseColor,
                fontSize: 10,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class CoverageMinimapPainter extends CustomPainter {
  final LiveScanTelemetry telemetry;

  CoverageMinimapPainter({required this.telemetry});

  @override
  void paint(Canvas canvas, Size size) {
    const eg = EgRenkler.dark;
    final center = Offset(size.width / 2, size.height / 2);
    final outerRadius = size.shortestSide * 0.44;
    final pileRadius = size.shortestSide * 0.23;

    final bgRingPaint = Paint()
      ..color = eg.text.withValues(alpha: 0.16)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawCircle(center, outerRadius, bgRingPaint);
    canvas.drawCircle(center, pileRadius, bgRingPaint);

    final pileFill = Paint()
      ..color = eg.raised
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, pileRadius, pileFill);

    final sectors = telemetry.sectorCoverage;
    final count = sectors.isEmpty ? 24 : sectors.length;
    final sweep = (2.0 * math.pi) / count;
    final arcRect = Rect.fromCircle(
      center: center,
      radius: (pileRadius + outerRadius) * 0.52,
    );

    for (var i = 0; i < count; i++) {
      final state =
          sectors.isEmpty ? SectorCoverageState.poor : sectors[i];
      final color = switch (state) {
        SectorCoverageState.good => eg.ok,
        SectorCoverageState.missingToeGround => eg.accent,
        SectorCoverageState.poor => eg.danger,
      };
      final arcPaint = Paint()
        ..color = color.withValues(alpha: 0.88)
        ..style = PaintingStyle.stroke
        ..strokeWidth = outerRadius - pileRadius - 4
        ..strokeCap = StrokeCap.butt;

      final startAngle = -(i + 1) * sweep;
      canvas.drawArc(arcRect, startAngle, sweep - 0.04, false, arcPaint);
    }

    final worldScale =
        outerRadius / math.max(1.8, telemetry.estimatedPileRadiusMeters + 1.8);
    Offset toMap(double wx, double wy) {
      final dx = (wx - telemetry.pileCenter2D.x) * worldScale;
      final dy = -(wy - telemetry.pileCenter2D.y) * worldScale;
      return Offset(
        (center.dx + dx).clamp(8.0, size.width - 8.0),
        (center.dy + dy).clamp(8.0, size.height - 8.0),
      );
    }

    if (telemetry.startFlagPosition2D != null) {
      final f = toMap(
        telemetry.startFlagPosition2D!.x,
        telemetry.startFlagPosition2D!.y,
      );
      final polePaint = Paint()
        ..color = eg.warn
        ..strokeWidth = 2.0;
      canvas.drawLine(f, Offset(f.dx, f.dy - 11), polePaint);
      final flagPath = Path()
        ..moveTo(f.dx, f.dy - 11)
        ..lineTo(f.dx + 8, f.dy - 8)
        ..lineTo(f.dx, f.dy - 5)
        ..close();
      canvas.drawPath(flagPath, Paint()..color = eg.warn);
    }

    final userOffset = toMap(
      telemetry.userPosition2D.x,
      telemetry.userPosition2D.y,
    );
    canvas.save();
    canvas.translate(userOffset.dx, userOffset.dy);
    canvas.rotate(-telemetry.userHeadingRadians);

    final fovPath = Path()
      ..moveTo(0, 0)
      ..lineTo(14, -7)
      ..lineTo(14, 7)
      ..close();
    canvas.drawPath(fovPath, Paint()..color = eg.text.withValues(alpha: 0.25));

    final arrowPath = Path()
      ..moveTo(8, 0)
      ..lineTo(-5, -5)
      ..lineTo(-2.5, 0)
      ..lineTo(-5, 5)
      ..close();
    canvas.drawPath(arrowPath, Paint()..color = eg.text);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CoverageMinimapPainter oldDelegate) =>
      oldDelegate.telemetry != telemetry;
}
