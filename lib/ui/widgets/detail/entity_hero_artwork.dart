import 'package:material_ui/material_ui.dart';

/// Entity category used to construct canonical, collision-free `Hero` tags
/// across `ArtistsView`, `GenresView`, `PlaylistsView`, and detail pages.
enum EntityHeroType {
  artist,
  genre,
  playlist,
  album,
}

/// Canonical normalized `Hero` tag for any library entity artwork/avatar.
String entityHeroTag(EntityHeroType entityType, String id) =>
    'entity-hero-${entityType.name}-${id.trim().toLowerCase()}';

/// Universal, reusable `Hero` artwork/avatar component shared across Artists
/// (`BoxShape.circle`), Genres, and Playlists (`BoxShape.rectangle` +
/// `borderRadius`).
///
/// Guarantees smooth, glitch-free `Hero` flight for BOTH real photos/collages
/// and app-generated gradient/initials/icon artworks via:
/// - Canonical normalized tags (`entity-hero-<type>-<id>`)
/// - `MaterialRectCenterArcTween` rect interpolation
/// - Transparent `Material` `flightShuttleBuilder` rendering the destination
///   artwork cleanly at any intermediate size.
class EntityHeroArtwork extends StatelessWidget {
  final EntityHeroType entityType;
  final String entityId;
  final double size;
  final BoxShape shape;
  final double borderRadius;
  final bool enableHero;
  final List<BoxShadow>? boxShadow;
  final Widget child;

  const EntityHeroArtwork({
    super.key,
    required this.entityType,
    required this.entityId,
    required this.size,
    this.shape = BoxShape.circle,
    this.borderRadius = 12.0,
    this.enableHero = true,
    this.boxShadow,
    required this.child,
  });

  Widget _buildFrame() {
    final clipped = shape == BoxShape.circle
        ? ClipOval(child: child)
        : ClipRRect(
            borderRadius: BorderRadius.circular(borderRadius),
            child: child,
          );

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: shape,
        borderRadius:
            shape == BoxShape.circle ? null : BorderRadius.circular(borderRadius),
        boxShadow: boxShadow,
      ),
      child: clipped,
    );
  }

  @override
  Widget build(BuildContext context) {
    final frame = _buildFrame();
    if (!enableHero) return frame;

    return Hero(
      tag: entityHeroTag(entityType, entityId),
      createRectTween: (begin, end) =>
          MaterialRectCenterArcTween(begin: begin, end: end),
      flightShuttleBuilder: (
        flightContext,
        animation,
        flightDirection,
        fromHeroContext,
        toHeroContext,
      ) {
        final targetHero = toHeroContext.widget as Hero;
        return Material(
          type: MaterialType.transparency,
          child: targetHero.child,
        );
      },
      child: frame,
    );
  }
}

/// Proportional generated fallback (initials or icon) that scales smoothly
/// inside `EntityHeroArtwork` during `Hero` flights with zero font-size jump
/// or overflow.
class EntityGeneratedFallback extends StatelessWidget {
  final Color backgroundColor;
  final Gradient? gradient;
  final Widget child;

  const EntityGeneratedFallback({
    super.key,
    required this.backgroundColor,
    this.gradient,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = constraints.biggest.shortestSide.isFinite &&
                constraints.biggest.shortestSide > 0
            ? constraints.biggest.shortestSide
            : 48.0;
        return Container(
          decoration: BoxDecoration(
            color: gradient == null ? backgroundColor : null,
            gradient: gradient,
          ),
          padding: EdgeInsets.all(side * 0.24),
          alignment: Alignment.center,
          child: FittedBox(
            fit: BoxFit.contain,
            child: child,
          ),
        );
      },
    );
  }
}
