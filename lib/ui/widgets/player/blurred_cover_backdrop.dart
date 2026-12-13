part of '../player_bars.dart';

/// Public wrapper around the debounced blurred album-art backdrop so
/// `MobilePlayerMorphOverlay` can reuse it directly during container expansion.
class AuraBlurredCoverBackdrop extends StatelessWidget {
  final String? artworkPath;
  final Color bgColor;

  const AuraBlurredCoverBackdrop({
    super.key,
    required this.artworkPath,
    required this.bgColor,
  });

  @override
  Widget build(BuildContext context) {
    return _BlurredCoverBackdrop(artworkPath: artworkPath, bgColor: bgColor);
  }
}

class _BlurredCoverBackdrop extends StatefulWidget {
  final String? artworkPath;
  final Color bgColor;

  const _BlurredCoverBackdrop({
    required this.artworkPath,
    required this.bgColor,
  });

  @override
  State<_BlurredCoverBackdrop> createState() => _BlurredCoverBackdropState();
}

class _BlurredCoverBackdropState extends State<_BlurredCoverBackdrop> {
  static final Map<String, String> _pathSignatureCache = {};

  String _activeKey = 'no_artwork';
  String? _activePath;
  int _bgRequestId = 0;
  Timer? _debounceTimer;

  @override
  void initState() {
    super.initState();
    _scheduleResolve(widget.artworkPath, immediate: true);
  }

  @override
  void didUpdateWidget(covariant _BlurredCoverBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.artworkPath != widget.artworkPath) {
      _scheduleResolve(widget.artworkPath, immediate: false);
    }
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    super.dispose();
  }

  void _scheduleResolve(String? path, {required bool immediate}) {
    _debounceTimer?.cancel();
    final reqId = ++_bgRequestId;
    if (immediate) {
      unawaited(_resolveArtworkSignature(path, reqId));
    } else {
      _debounceTimer = Timer(
        const Duration(milliseconds: 130),
        () => unawaited(_resolveArtworkSignature(path, reqId)),
      );
    }
  }

  static String _fnv1aSignature(Uint8List bytes) {
    var hash = 0x811c9dc5;
    for (var i = 0; i < bytes.length; i++) {
      hash ^= bytes[i];
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return 'art_${bytes.length}_${hash.toRadixString(16)}';
  }

  Future<void> _resolveArtworkSignature(String? rawPath, int reqId) async {
    final path = (rawPath != null && rawPath.isNotEmpty) ? rawPath : null;
    String nextKey = 'no_artwork';
    String? validPath;

    if (path != null) {
      final cached = _pathSignatureCache[path];
      if (cached != null) {
        nextKey = cached;
        validPath = cached == 'no_artwork' ? null : path;
      } else {
        try {
          final file = File(path);
          if (await file.exists()) {
            final bytes = await file.readAsBytes();
            if (bytes.isNotEmpty) {
              nextKey = _fnv1aSignature(bytes);
              validPath = path;
            }
          }
        } catch (_) {}
        _pathSignatureCache[path] = nextKey;
      }
    }

    if (!mounted || reqId != _bgRequestId) return;
    if (nextKey == _activeKey) return;

    setState(() {
      _activeKey = nextKey;
      _activePath = validPath;
    });
  }

  @override
  Widget build(BuildContext context) {
    final bg = widget.bgColor;
    final Widget artChild = (_activeKey == 'no_artwork' || _activePath == null)
        ? ColoredBox(key: const ValueKey('no_artwork'), color: bg)
        : Image.file(
            File(_activePath!),
            key: ValueKey(_activeKey),
            fit: BoxFit.cover,
            gaplessPlayback: true,
            width: double.infinity,
            height: double.infinity,
            errorBuilder: (_, _, _) => ColoredBox(color: bg),
          );

    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: 45, sigmaY: 45),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 600),
              switchInCurve: Curves.easeInOut,
              switchOutCurve: Curves.easeInOut,
              child: artChild,
            ),
          ),
          ColoredBox(color: bg.withValues(alpha: 0.72)),
        ],
      ),
    );
  }
}


