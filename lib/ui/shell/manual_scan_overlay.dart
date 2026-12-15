part of 'main_shell.dart';

/// Non-dismissible modal waiting overlay shown exclusively during user-initiated
/// manual scans / full rescans (`isScanning && isManualScan`), preventing clicks
/// on stale library items while keeping silent startup/resume delta scans
/// completely non-blocking.
class _ManualScanBlockingOverlay extends ConsumerWidget {
  const _ManualScanBlockingOverlay();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scanState = ref.watch(
      libraryProvider.select(
        (s) => (
          active: s.isScanning && s.isManualScan,
          current: s.scanCurrent,
          total: s.scanTotal,
          file: s.scanCurrentFile,
        ),
      ),
    );
    if (!scanState.active) return const SizedBox.shrink();

    final palette = context.auraColors;
    final progress = scanState.total > 0
        ? (scanState.current / scanState.total).clamp(0.0, 1.0)
        : null;

    return PopScope(
      canPop: false,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ModalBarrier(
            dismissible: false,
            color: Colors.black.withValues(alpha: 0.58),
          ),
          Center(
            child: Material(
              key: const Key('manual_scan_blocking_overlay'),
              color: palette.surface,
              elevation: 12,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: palette.border),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360, minWidth: 280),
                child: Padding(
                  padding: const EdgeInsets.all(22),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.4,
                              color: palette.accent,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Scanning Music Library…',
                              style: TextStyle(
                                color: palette.textPrimary,
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (scanState.total > 0)
                            Text(
                              '${scanState.current} / ${scanState.total}',
                              style: TextStyle(
                                color: palette.textSecondary,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(
                          value: progress,
                          minHeight: 6,
                          backgroundColor: palette.border.withValues(alpha: 0.4),
                          valueColor: AlwaysStoppedAnimation<Color>(
                            palette.accent,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        scanState.file.isNotEmpty
                            ? scanState.file
                            : 'Preparing folders…',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
