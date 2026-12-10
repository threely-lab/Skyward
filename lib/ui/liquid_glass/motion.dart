part of 'liquid_glass.dart';

/// The springs SPRINGS in engine.ts keeps for droplets.
abstract final class GlassDropSprings {
  /// A droplet separating from the body: slow, one small overshoot.
  static const out = GlassSpringTune(5, 0.72);

  /// The droplet melting back in.
  static const back = GlassSpringTune(13, 0.7);
}

/// BUD in engine.ts: the bridge between a droplet and what it buds from is
/// this soft at most, × the glass's height at rest.
const double glassBudSoftness = 0.26;

/// PULL in engine.ts: glass a held pointer pulls after itself (Glass HQ's
/// liquid-glass 0.0.2, MIT).
abstract final class GlassPull {
  static const smallUntil = 72.0;
  static const smallReach = 4.0;
  static const smallReachPerPx = 0.15;
  static const reach = 3.0;
  static const reachPerPx = 0.04;
  static const reachMax = 10.0;
  static const resistance = 0.55;
  static const follow = 0.18;
  static const followPerPx = 5e-4;
  static const release = 0.5;
  static const releaseBounce = 0.42;
  static const stretch = 0.5;
  static const stretchPerSpeed = 7e-5;
  static const stretchPerDrift = 5e-5;
  static const smallStretchMax = 0.2;
  static const stretchMax = 0.12;
  static const driftIn = 12.0;
  static const driftOut = 10.0;
}

/// COHESION in engine.ts: buttons near each other melt into one body.
abstract final class GlassCohesion {
  static const reach = 1.2;
  static const reachMin = 2.0;
  static const reachMax = 6.0;

  /// cohesionSoftness: the bridge's softness between glass this tall and
  /// glass as tall or taller.
  static double softness(double height) => math.min(
    math.max(reach * height, reachMin),
    math.max(reachMin, reachMax),
  );
}

/// GOOEY in engine.ts, the part a popup's neck takes: it lets go of its
/// anchor once [detachAt] open, thins at [snapSpeed], [neckSoftness] px soft.
abstract final class GlassGooey {
  static const detachAt = 0.1;
  static const snapSpeed = 5.6;
  static const neckSoftness = 50.0;

  /// How much of the neck is left, 1 → 0, as the surface opens.
  static double neck(double open) =>
      1 - _smooth(detachAt, detachAt + 1 / snapSpeed, open.clamp(0.0, 1.0));
}

/// rubberBand in engine.ts.
double glassRubberBand(
  double offset,
  double limit, [
  double resistance = GlassPull.resistance,
]) {
  if (!(limit > 0)) {
    return 0;
  }
  return offset.sign *
      limit *
      (1 - 1 / ((offset.abs() * resistance) / limit + 1));
}

/// A droplet melted into a glass: centre from the glass's top left, radius
/// and bridge softness, in dp.
@immutable
class LiquidGlassDrop {
  const LiquidGlassDrop({
    required this.center,
    required this.radius,
    required this.softness,
  });

  final Offset center;
  final double radius;
  final double softness;

  @override
  bool operator ==(Object other) =>
      other is LiquidGlassDrop &&
      other.center == center &&
      other.radius == radius &&
      other.softness == softness;

  @override
  int get hashCode => Object.hash(center, radius, softness);
}

/// Who draws the bridge to a near glass (uNearShape.w in lens.frag).
enum LiquidGlassBridge {
  /// The near glass is part of this body: one canvas draws both.
  same,

  /// The near glass has a canvas of its own; this one draws a little past
  /// the line where the two are as near.
  under,

  /// The near glass has a canvas of its own and draws past the line; this
  /// one fades out over it.
  over,
}

/// Glass this one melts into (COHESION), in the same space as the pane's
/// rect.
@immutable
class LiquidGlassNear {
  const LiquidGlassNear({
    required this.rect,
    required this.radius,
    required this.softness,
    this.bridge = LiquidGlassBridge.same,
  });

  final Rect rect;
  final double radius;
  final double softness;
  final LiquidGlassBridge bridge;

  @override
  bool operator ==(Object other) =>
      other is LiquidGlassNear &&
      other.rect == rect &&
      other.radius == radius &&
      other.softness == softness &&
      other.bridge == bridge;

  @override
  int get hashCode => Object.hash(rect, radius, softness, bridge);
}

/// A cookie in place of the rounded box: [lobes] scallops [depth] dp deep.
@immutable
class LiquidGlassCookie {
  const LiquidGlassCookie({required this.lobes, required this.depth});

  final int lobes;
  final double depth;

  @override
  bool operator ==(Object other) =>
      other is LiquidGlassCookie &&
      other.lobes == lobes &&
      other.depth == depth;

  @override
  int get hashCode => Object.hash(lobes, depth);
}

/// The light that follows a held pointer over a glass (LIGHT's point, and the
/// rim leaning to it as the kit's cursor light does), and eases back to the
/// glass's middle when let go.
class GlassTouchLight {
  final x = GlassSpring();
  final y = GlassSpring();
  double mix = 0;
  Offset _target = Offset.zero;
  Offset _rest = Offset.zero;
  bool _held = false;
  bool _placed = false;

  Offset get point => Offset(x.x, y.x);

  /// uLightDir as an angle: from the glass's middle to the light, in
  /// half-degree steps, as aimOf in engine.ts turns it.
  double get aim {
    final d = point - _rest;
    if (mix <= 0 || d.distance <= 0.5) {
      return -math.pi / 2;
    }
    return (math.atan2(d.dy, d.dx) * (360 / math.pi)).roundToDouble() *
        math.pi /
        360;
  }

  void down(Offset at, Size size) {
    _rest = size.center(Offset.zero);
    _target = at;
    _held = true;
    if (!_placed || mix <= 0.01) {
      x.snap(at.dx);
      y.snap(at.dy);
      _placed = true;
    }
  }

  void move(Offset at) {
    if (_held) {
      _target = at;
    }
  }

  void up() => _held = false;

  bool step(double dt, {required bool still}) {
    final target = _held ? _target : _rest;
    final lit = _held ? 1.0 : 0.0;
    if (still) {
      x.snap(target.dx);
      y.snap(target.dy);
      mix = lit;
      return false;
    }
    final a = x.step(
      target.dx,
      _held ? GlassSprings.drag : GlassSprings.hoverX,
      dt,
    );
    final b = y.step(
      target.dy,
      _held ? GlassSprings.drag : GlassSprings.hoverY,
      dt,
    );
    // pointer.mix in engine.ts: eased in and out at six per second.
    mix += (lit - mix) * math.min(1, dt * 6);
    if ((mix - lit).abs() < 0.002) {
      mix = lit;
    }
    return a || b || mix != lit;
  }
}

/// stepPull in engine.ts: where a held pointer has pulled a glass, and how it
/// stretches along the pull and thins across it.
class GlassPullState {
  final x = GlassSpring();
  final y = GlassSpring();
  double driftX = 0;
  double driftY = 0;
  double sx = 1;
  double sy = 1;

  Offset? _start;
  Offset _now = Offset.zero;
  Offset _restAtStart = Offset.zero;
  Offset? _last;
  double _heldSize = 0;

  bool get held => _start != null;

  Offset get offset => Offset(x.x, y.x);

  bool get moved =>
      x.x.abs() > 0.01 ||
      y.x.abs() > 0.01 ||
      (sx - 1).abs() > 1e-4 ||
      (sy - 1).abs() > 1e-4;

  /// [at] and [rest] (the glass's middle) are global.
  void down(Offset at, Offset rest, Size size) {
    _start = at;
    _now = at;
    _restAtStart = rest;
    _last = rest;
    _heldSize = size.longestSide;
  }

  void move(Offset at) => _now = at;

  void up() => _start = null;

  /// [rest] is the glass's middle on the screen now, and [size] its size.
  bool step(double dt, Offset rest, Size size, {required bool still}) {
    if (still) {
      x.snap(0);
      y.snap(0);
      driftX = driftY = 0;
      sx = sy = 1;
      _start = null;
      return false;
    }
    final w = math.max(size.width, 1.0);
    final h = math.max(size.height, 1.0);
    final longest = math.max(w, h);
    final small = longest <= GlassPull.smallUntil;
    var tx = 0.0;
    var ty = 0.0;
    final start = _start;
    if (start != null) {
      final dx = small
          ? _now.dx - start.dx - (rest.dx - _restAtStart.dx)
          : _now.dx - _now.dx.clamp(rest.dx - w / 2, rest.dx + w / 2);
      final dy = small
          ? _now.dy - start.dy - (rest.dy - _restAtStart.dy)
          : _now.dy - _now.dy.clamp(rest.dy - h / 2, rest.dy + h / 2);
      final limit = small
          ? GlassPull.smallReach + GlassPull.smallReachPerPx * longest
          : math.min(
              GlassPull.reachMax,
              GlassPull.reach + GlassPull.reachPerPx * longest,
            );
      tx = glassRubberBand(dx, limit);
      ty = glassRubberBand(dy, limit);
      final last = _last;
      if (dt > 0 && last != null) {
        final k = math.min(1.0, dt * GlassPull.driftIn);
        driftX += ((rest.dx - last.dx) / dt - driftX) * k;
        driftY += ((rest.dy - last.dy) / dt - driftY) * k;
      }
      _last = rest;
    } else {
      final fade = math.exp(-dt * GlassPull.driftOut);
      driftX = driftX.abs() < 1 ? 0 : driftX * fade;
      driftY = driftY.abs() < 1 ? 0 : driftY * fade;
    }
    final tune = start != null
        ? GlassSpringTune(
            2 *
                math.pi /
                (GlassPull.follow + GlassPull.followPerPx * _heldSize),
            1,
          )
        : const GlassSpringTune(
            2 * math.pi / GlassPull.release,
            1 - GlassPull.releaseBounce,
          );
    final mx = x.step(tx, tune, dt);
    final my = y.step(ty, tune, dt);
    final most = small ? GlassPull.smallStretchMax : GlassPull.stretchMax;
    double along(GlassSpring pull, double length, double drift) => math.min(
      most,
      GlassPull.stretch * pull.x.abs() / length +
          GlassPull.stretchPerSpeed * pull.v.abs() +
          GlassPull.stretchPerDrift * drift.abs(),
    );
    final kx = along(x, w, driftX);
    final ky = along(y, h, driftY);
    sx = (1 + kx) / math.sqrt(1 + ky);
    sy = (1 + ky) / math.sqrt(1 + kx);
    // A held pointer that rests keeps nothing moving: the frame loop goes
    // idle and a move wakes it again.
    return mx || my || driftX != 0 || driftY != 0;
  }
}

/// A droplet that trails a moving glass: it stays behind as the glass sets
/// off, thins into a bridge, lets go, and melts back in once the glass has
/// landed (SPRINGS.dropletOut and dropletIn).
class GlassTrail {
  GlassTrail([double at = 0]) : spring = GlassSpring(at);

  final GlassSpring spring;

  double get at => spring.x;

  /// [target] is where the glass is now, in the same units as [at].
  bool step(double target, double dt, {required bool still}) {
    if (still) {
      spring.snap(target);
      return false;
    }
    final behind = (spring.x - target).abs();
    // Far behind, it holds on and is slow to follow; near, it is drawn in.
    return spring.step(
      target,
      behind > 0.35 ? GlassDropSprings.out : GlassDropSprings.back,
      dt,
    );
  }

  void snap(double target) => spring.snap(target);
}

/// Buttons whose glass melts into a neighbour's (COHESION): where each was
/// last drawn on the screen.
abstract final class GlassMerge {
  static final _drawn = <LiquidGlassPane, (Rect, double, Object?)>{};
  static final _near = <LiquidGlassPane, Set<LiquidGlassPane>>{};
  static final _wake = <LiquidGlassPane>{};
  static bool _waking = false;

  /// Where [pane] was drawn ([rect] global, corner [radius]); the panes near
  /// enough to melt into it, as nears in [pane]'s own space ([origin] is the
  /// global top left of that space). Only panes of the same [group] (their
  /// route) melt, so a button never melts into one on a page beneath.
  /// Neighbours whose bridge changes are repainted on the next frame.
  static List<LiquidGlassNear> drawn(
    LiquidGlassPane pane,
    Rect rect,
    double radius,
    Offset origin, {
    Object? group,
  }) {
    final before = _drawn[pane];
    _drawn[pane] = (rect, radius, group);
    final nears = <LiquidGlassNear>[];
    final now = <LiquidGlassPane>{};
    for (final MapEntry(key: other, value: (theirs, theirRadius, theirGroup))
        in _drawn.entries) {
      if (identical(other, pane) ||
          nears.length >= 4 ||
          !identical(theirGroup, group)) {
        continue;
      }
      final reach = GlassCohesion.softness(
        math.min(rect.height, theirs.height),
      );
      final gapX = math.max(
        0.0,
        math.max(theirs.left - rect.right, rect.left - theirs.right),
      );
      final gapY = math.max(
        0.0,
        math.max(theirs.top - rect.bottom, rect.top - theirs.bottom),
      );
      final gap = math.sqrt(gapX * gapX + gapY * gapY);
      if (gap >= reach) {
        continue;
      }
      // It begins to melt within reach and is joined once half as near.
      final soft = reach * _smooth(reach, reach / 2, gap).clamp(0.05, 1.0);
      now.add(other);
      nears.add(
        LiquidGlassNear(
          rect: theirs.shift(-origin),
          radius: theirRadius,
          softness: soft,
          bridge: identityHashCode(other) < identityHashCode(pane)
              ? LiquidGlassBridge.over
              : LiquidGlassBridge.under,
        ),
      );
    }
    final was = _near[pane] ?? const {};
    if (before?.$1 != rect) {
      _wake.addAll(now);
    }
    _wake.addAll(was.difference(now));
    _near[pane] = now;
    _scheduleWake();
    return nears;
  }

  static void forget(LiquidGlassPane pane) {
    if (_drawn.remove(pane) == null) {
      return;
    }
    _wake.addAll(_near.remove(pane) ?? const {});
    _scheduleWake();
  }

  static void _scheduleWake() {
    if (_waking || _wake.isEmpty) {
      return;
    }
    _waking = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _waking = false;
      final wake = _wake.toList();
      _wake.clear();
      for (final pane in wake) {
        pane._ready();
      }
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  @visibleForTesting
  static int get debugCount => _drawn.length;
}
