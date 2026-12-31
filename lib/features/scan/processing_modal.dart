import 'package:flutter/material.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../core/config/app_settings.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/models/processing_progress.dart';
import '../../core/theme/eg_tema.dart';

/// Çok Aşamalı Cihaz İçi İşleme Modalı + Güvenli İptal / Kuyruk Yönetimi.
class ProcessingModal extends StatefulWidget {
  final Stream<ProcessingProgressEvent> progressStream;
  final bool keepScreenAwake;

  /// İşlem "İşlenmeyi bekleyen taramalar" kuyruğundan başlatıldıysa true olur.
  final bool isFromQueue;

  /// Yeni tarama sırasında ham paketi kuyruğa ertelemek için (kuyruktan geliyorsa null).
  final VoidCallback? onProcessLater;

  /// İşlemi iptal edip modaldan güvenle çıkmak için (her zaman etkindir).
  final VoidCallback onCancel;

  final AppStrings strings;

  const ProcessingModal({
    super.key,
    required this.progressStream,
    this.keepScreenAwake = true,
    this.isFromQueue = false,
    this.onProcessLater,
    required this.onCancel,
    this.strings = const AppStrings(AppLanguage.tr),
  });

  @override
  State<ProcessingModal> createState() => _ProcessingModalState();
}

class _ProcessingModalState extends State<ProcessingModal> {
  ProcessingProgressEvent _latest = const ProcessingProgressEvent(
    stage: ProcessingStage.aligningCameras,
    currentItem: 0,
    totalItems: 24,
    overallProgress: 0.0,
  );

  @override
  void initState() {
    super.initState();
    if (widget.keepScreenAwake) {
      WakelockPlus.enable().catchError((_) {});
    }
  }

  @override
  void dispose() {
    if (widget.keepScreenAwake) {
      WakelockPlus.disable().catchError((_) {});
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final eg = EgRenkler.of(context);
    final s = widget.strings;

    return StreamBuilder<ProcessingProgressEvent>(
      stream: widget.progressStream,
      initialData: _latest,
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          _latest = snapshot.data!;
        }

        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) {
              widget.onCancel();
            }
          },
          child: Dialog(
            backgroundColor: eg.raised,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(EgYaricap.buyuk),
              side: BorderSide(color: eg.border, width: 1),
            ),
            child: Padding(
              padding: const EdgeInsets.all(EgBosluk.x6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: EgBosluk.x3,
                            vertical: EgBosluk.x2,
                          ),
                          decoration: BoxDecoration(
                            color: eg.accent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(EgYaricap.kucuk),
                            border: Border.all(color: eg.accent),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.screen_lock_portrait_outlined,
                                color: eg.accentText,
                                size: 16,
                              ),
                              const SizedBox(width: EgBosluk.x2),
                              Flexible(
                                child: Text(
                                  s.processingOfflineBadge,
                                  style: TextStyle(
                                    color: eg.accentText,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: EgBosluk.x2),
                      IconButton(
                        tooltip: widget.isFromQueue
                            ? s.keepInQueueAndExitBtn
                            : s.cancel,
                        onPressed: widget.onCancel,
                        icon: Icon(Icons.close, color: eg.text2, size: 20),
                      ),
                    ],
                  ),
                  const SizedBox(height: EgBosluk.x4),
                  Text(
                    s.processingModalTitle,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: eg.text,
                    ),
                  ),
                  const SizedBox(height: EgBosluk.x3),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(EgYaricap.kucuk),
                    child: LinearProgressIndicator(
                      value: _latest.overallProgress,
                      minHeight: 8,
                      backgroundColor: eg.field,
                      valueColor: AlwaysStoppedAnimation<Color>(eg.accent),
                    ),
                  ),
                  const SizedBox(height: EgBosluk.x2),
                  Text(
                    s.processingPctDone(_latest.overallProgress),
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      color: eg.muted,
                      fontSize: 12,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: EgBosluk.x4),
                  ...ProcessingStage.values.map((st) => _buildStageRow(st, eg)),
                  const SizedBox(height: EgBosluk.x4),
                  if (!widget.isFromQueue && widget.onProcessLater != null) ...[
                    OutlinedButton.icon(
                      onPressed: widget.onProcessLater,
                      icon: const Icon(Icons.schedule_outlined, size: 18),
                      label: Text(s.processLaterSaveBtn),
                    ),
                    const SizedBox(height: EgBosluk.x2),
                    TextButton.icon(
                      onPressed: widget.onCancel,
                      icon: Icon(Icons.close, size: 18, color: eg.text2),
                      label: Text(
                        s.cancelAndExitBtn,
                        style: TextStyle(color: eg.text2),
                      ),
                    ),
                  ] else ...[
                    OutlinedButton.icon(
                      onPressed: widget.onCancel,
                      icon: const Icon(Icons.arrow_back, size: 18),
                      label: Text(s.keepInQueueAndExitBtn),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildStageRow(ProcessingStage stage, EgRenkler eg) {
    final currentIdx = _latest.stage.index;
    final idx = stage.index;
    final isDone = idx < currentIdx || _latest.overallProgress >= 1.0;
    final isActive = idx == currentIdx && !isDone;

    final label = isActive
        ? stage.labelTr(
            current: _latest.currentItem,
            total: _latest.totalItems,
          )
        : stage.labelTr();

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: EgBosluk.x1),
      child: Row(
        children: [
          if (isDone)
            Icon(Icons.check_circle_outline, color: eg.ok, size: 18)
          else if (isActive)
            SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                valueColor: AlwaysStoppedAnimation(eg.accent),
              ),
            )
          else
            Icon(
              Icons.radio_button_unchecked,
              color: eg.borderControl,
              size: 18,
            ),
          const SizedBox(width: EgBosluk.x2),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: isDone || isActive ? eg.text : eg.muted,
                fontWeight: isActive ? FontWeight.w600 : FontWeight.w400,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
