import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers/app_providers.dart';
import '../../shell/main_shell.dart';
import '../../theme/aura_theme.dart';
import '../fast_scroll_bar.dart';
import 'detail_top_bars.dart';
import 'multi_select_lock.dart';

/// Shared, modular scaffold for all AuraPlayer detail views (`AlbumDetailView`,
/// and future `ArtistDetailView`, `GenreDetailView`, `PlaylistDetailView`).
///
/// Guarantees consistent Desktop & Mobile behavior across every detail page:
/// - **Desktop:** Unscrolled top bar shows `←` + centered `Search`; scrolling
///   past `largeHeader` crossfades to `[←] [title] [desktopStickyActions]`
///   with `stickyTableHeader` pinned cleanly below inside a `ClipRect` body.
/// - **Mobile:** Dedicated 56px `SafeArea` top bar shows only `DetailBackButton`
///   unscrolled, transitions to a solid cover-tinted bar revealing `[←] [title]`
///   on scroll, and clips the scroll body cleanly underneath.
/// - **Multi-Select:** Automatically replaces the top bar with
///   `selectionActionBar` on both Desktop and Mobile while active.
class DetailPageScaffold extends ConsumerStatefulWidget {
  final String routeId;
  final String title;
  final Color ambientColor;
  final Color? flatHeaderColor;
  final Widget largeHeader;
  final Widget? stickyTableHeader;
  final double stickyTableHeaderHeight;
  final Widget? bodySliverOrList;
  final List<Widget>? bodySlivers;
  final bool bodyIsSliver;
  final List<Widget> desktopStickyActions;
  final bool isMultiSelectActive;
  final Widget selectionActionBar;
  final VoidCallback onBack;
  final bool enableHeroTransition;
  final double desktopTopInset;
  final double desktopCollapseOffset;
  final double mobileCollapseOffset;
  final Key? scrollViewKey;
  final Key? mobileStickyTitleOpacityKey;
  final Key? mobileStickyTitleKey;
  final bool enableFastScroll;
  final bool showFastScrollBubble;
  final int fastScrollItemCount;
  final String? Function(int index)? fastScrollLabelBuilder;
  final GlobalKey? fastScrollSectionKey;

  const DetailPageScaffold({
    super.key,
    required this.routeId,
    required this.title,
    required this.ambientColor,
    this.flatHeaderColor,
    required this.largeHeader,
    this.stickyTableHeader,
    this.stickyTableHeaderHeight = 36.0,
    this.bodySliverOrList,
    this.bodySlivers,
    this.bodyIsSliver = false,
    this.desktopStickyActions = const [],
    required this.isMultiSelectActive,
    required this.selectionActionBar,
    required this.onBack,
    this.enableHeroTransition = false,
    this.desktopTopInset = 64.0,
    this.desktopCollapseOffset = 210.0,
    this.mobileCollapseOffset = 260.0,
    this.scrollViewKey,
    this.mobileStickyTitleOpacityKey,
    this.mobileStickyTitleKey,
    this.enableFastScroll = false,
    this.showFastScrollBubble = true,
    this.fastScrollItemCount = 0,
    this.fastScrollLabelBuilder,
    this.fastScrollSectionKey,
  });

  @override
  ConsumerState<DetailPageScaffold> createState() => _DetailPageScaffoldState();
}

class _DetailPageScaffoldState extends ConsumerState<DetailPageScaffold> {
  final ScrollController _scrollController = ScrollController();
  DetailStickyHeaderNotifier? _stickyNotifier;
  bool _isScrolledPastHeader = false;
  bool _lastIsDesktop = true;

  @override
  void initState() {
    super.initState();
    _stickyNotifier = ref.read(detailStickyHeaderProvider.notifier);
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    final routeId = widget.routeId;
    final notifier = _stickyNotifier;
    if (notifier != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        notifier.clearFor(routeId);
      });
    }
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final threshold = _lastIsDesktop
        ? widget.desktopCollapseOffset
        : widget.mobileCollapseOffset;
    final collapsed = _scrollController.offset >= threshold;
    if (collapsed != _isScrolledPastHeader) {
      setState(() => _isScrolledPastHeader = collapsed);
    }
  }

  void _publishDesktopStickyState() {
    final next = DetailStickyHeaderState(
      routeId: widget.routeId,
      title: widget.title,
      isCollapsed: _isScrolledPastHeader,
      tintColor: widget.ambientColor,
      desktopStickyActions: widget.desktopStickyActions,
      onBack: widget.onBack,
      isMultiSelectActive: widget.isMultiSelectActive,
      selectionActionBar: widget.selectionActionBar,
    );
    final current = ref.read(detailStickyHeaderProvider);
    if (current != null &&
        current.routeId == next.routeId &&
        current.title == next.title &&
        current.isCollapsed == next.isCollapsed &&
        current.tintColor == next.tintColor &&
        current.isMultiSelectActive == next.isMultiSelectActive &&
        current.desktopStickyActions.length ==
            next.desktopStickyActions.length) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _stickyNotifier?.update(next);
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.auraColors;
    final isDesktop = MediaQuery.sizeOf(context).width >= kResponsiveBreakpoint;
    final isCurrentRoute = ModalRoute.of(context)?.isCurrent ?? true;
    _lastIsDesktop = isDesktop;

    if (isDesktop && isCurrentRoute) {
      _publishDesktopStickyState();
    }

    final customScrollView = CustomScrollView(
      key: widget.scrollViewKey,
      controller: _scrollController,
      slivers: [
        SliverToBoxAdapter(
          child: MultiSelectInteractionLock(
            key: const Key('detail_header_multiselect_lock'),
            locked: widget.isMultiSelectActive,
            child: HeroMode(
              enabled: widget.enableHeroTransition,
              child: widget.largeHeader,
            ),
          ),
        ),
        if (isDesktop && widget.stickyTableHeader != null)
          SliverPersistentHeader(
            pinned: true,
            delegate: PinnedDetailTableHeaderDelegate(
              height: widget.stickyTableHeaderHeight,
              child: MultiSelectInteractionLock(
                locked: widget.isMultiSelectActive,
                child: widget.stickyTableHeader!,
              ),
            ),
          ),
        if (widget.bodySlivers != null)
          ...widget.bodySlivers!
        else if (widget.bodySliverOrList != null) ...[
          if (widget.bodyIsSliver)
            widget.bodySliverOrList!
          else
            SliverToBoxAdapter(child: widget.bodySliverOrList!),
        ],
      ],
    );

    final scrollView = ClipRect(
      child: widget.enableFastScroll
          ? AuraFastScrollBar(
              controller: _scrollController,
              itemCount: widget.fastScrollItemCount,
              showBubble: widget.showFastScrollBubble,
              labelBuilder: widget.fastScrollLabelBuilder,
              trackSectionKey: widget.fastScrollSectionKey,
              child: customScrollView,
            )
          : customScrollView,
    );

    if (isDesktop) {
      return ColoredBox(
        color: palette.bg,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.desktopTopInset > 0)
              DetailDesktopTopBand(
                height: widget.desktopTopInset,
                ambientColor: widget.ambientColor,
                flatHeaderColor: widget.flatHeaderColor,
                isCollapsed: _isScrolledPastHeader,
              ),
            Expanded(child: scrollView),
          ],
        ),
      );
    }

    return ColoredBox(
      color: palette.bg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.isMultiSelectActive)
            widget.selectionActionBar
          else
            DetailMobileStickyTopBar(
              title: widget.title,
              ambientColor: widget.ambientColor,
              flatHeaderColor: widget.flatHeaderColor,
              isCollapsed: _isScrolledPastHeader,
              onBack: widget.onBack,
              titleOpacityKey: widget.mobileStickyTitleOpacityKey,
              titleKey: widget.mobileStickyTitleKey,
            ),
          Expanded(child: scrollView),
        ],
      ),
    );
  }
}
