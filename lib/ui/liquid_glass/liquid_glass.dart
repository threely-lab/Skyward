/// Liquid Glass, ported from bilalgursen/liquid-glass@476bd84 (MIT); see
/// third_party/liquid-glass/NOTICE.
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:skyward/ui/shape.dart';
import 'package:skyward/ui/surface.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show DragStartBehavior, kPrimaryButton;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

part 'control.dart';
part 'glass_controls.dart';
part 'engine.dart';
part 'lens.dart';
part 'motion.dart';
part 'style.dart';

/// Whether the app's chrome is glass, and how much of it is drawn.
class LiquidGlassScope extends InheritedWidget {
  const LiquidGlassScope({
    super.key,
    required this.enabled,
    this.quality = LiquidGlassQuality.ultra,
    required super.child,
  });

  final bool enabled;
  final LiquidGlassQuality quality;

  static bool of(BuildContext context) => _of(context)?.enabled ?? false;

  static LiquidGlassQuality qualityOf(BuildContext context) =>
      _of(context)?.quality ?? LiquidGlassQuality.ultra;

  static LiquidGlassScope? _of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LiquidGlassScope>();

  @override
  bool updateShouldNotify(LiquidGlassScope oldWidget) =>
      enabled != oldWidget.enabled || quality != oldWidget.quality;
}

/// Supplies the quality used by liquid-glass panes below it.
class LiquidGlassHost extends StatefulWidget {
  const LiquidGlassHost({super.key, required this.child});

  final Widget child;

  /// The quality used when liquid-glass panes paint.
  static LiquidGlassQuality get quality => _PaintScope.hostQuality;

  @override
  State<LiquidGlassHost> createState() => _LiquidGlassHostState();
}

class _LiquidGlassHostState extends State<LiquidGlassHost> {
  @override
  Widget build(BuildContext context) {
    _PaintScope.hostQuality = LiquidGlassScope.qualityOf(context);
    return widget.child;
  }
}

/// A pane of glass behind [child], a pill unless [borderRadius] rounds it.
///
/// A held pointer lights it where it is and the light follows it (LIGHT, and
/// the rim leans towards it as the kit's cursor light does); let go, the light
/// eases back and fades. With [pull] the glass and what it holds follow the
/// pointer a little way, stretch, and swing back like gel (PULL). With
/// [merge] it melts into other merging glass that comes near (COHESION).
class LiquidGlass extends SingleChildRenderObjectWidget {
  const LiquidGlass({
    super.key,
    required this.style,
    this.borderRadius,
    this.shadows = const [],
    this.pressed = false,
    this.glow,
    this.pull = false,
    this.merge = false,
    this.touchLight = true,
    this.drops = const [],
    this.cookie,
    super.child,
  });

  final LiquidGlassStyle style;
  final BorderRadius? borderRadius;
  final List<BoxShadow> shadows;

  /// A button's press: it lets light in (GLOW) and lights the glass (LIGHT).
  final bool pressed;

  /// Lights the pane in place of the light [pressed] lets in.
  final LiquidGlassGlow? glow;

  /// A held pointer pulls the glass after itself (PULL): for buttons.
  final bool pull;

  /// The glass melts into other merging glass within reach (COHESION).
  final bool merge;

  /// The light of a press follows the pointer that holds the glass.
  final bool touchLight;

  /// Droplets melted into the glass, from its top left.
  final List<LiquidGlassDrop> drops;

  /// Draws the glass as a cookie, scalloped inside its circle.
  final LiquidGlassCookie? cookie;

  /// Builds the scenes of [capture] without panes, for a snapshot.
  static T withoutPanes<T>(T Function() capture) {
    _withoutPanes++;
    try {
      return capture();
    } finally {
      _withoutPanes--;
    }
  }

  /// Replaces a button's fill with glass (glass-button.tsx): it is pulled by
  /// a held pointer and melts into buttons it comes near, as GlassLayer's
  /// buttons do.
  static ButtonStyle buttonStyle(
    LiquidGlassStyle Function(Set<WidgetState> states) styleOf,
  ) {
    return ButtonStyle(
      backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
      backgroundBuilder: (context, states, child) => LiquidGlass(
        style: styleOf(states),
        pressed: states.contains(WidgetState.pressed),
        pull: true,
        merge: true,
        child: child,
      ),
    );
  }

  @override
  RenderLiquidGlass createRenderObject(BuildContext context) =>
      RenderLiquidGlass(
        style: style,
        borderRadius: borderRadius,
        shadows: shadows,
        pressed: pressed,
        glow: glow,
        still: MediaQuery.disableAnimationsOf(context),
        pull: pull,
        merge: merge,
        mergeGroup: merge ? ModalRoute.of(context) : null,
        touchLight: touchLight,
        drops: drops,
        cookie: cookie,
        scrollPosition: Scrollable.maybeOf(context)?.position,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderLiquidGlass renderObject,
  ) {
    renderObject
      ..style = style
      ..borderRadius = borderRadius
      ..shadows = shadows
      ..glow = glow
      ..still = MediaQuery.disableAnimationsOf(context)
      ..pull = pull
      ..merge = merge
      ..mergeGroup = merge ? ModalRoute.of(context) : null
      ..touchLight = touchLight
      ..drops = drops
      ..cookie = cookie
      ..scrollPosition = Scrollable.maybeOf(context)?.position
      ..pressed = pressed;
  }
}

class RenderLiquidGlass extends RenderProxyBox {
  RenderLiquidGlass({
    required LiquidGlassStyle style,
    required BorderRadius? borderRadius,
    required List<BoxShadow> shadows,
    required bool pressed,
    required LiquidGlassGlow? glow,
    required this.still,
    bool pull = false,
    bool merge = false,
    this.mergeGroup,
    this.touchLight = true,
    List<LiquidGlassDrop> drops = const [],
    LiquidGlassCookie? cookie,
    ScrollPosition? scrollPosition,
  }) : _style = style,
       _borderRadius = borderRadius,
       _shadows = shadows,
       _glow = glow,
       _pressed = pressed,
       _pull = pull,
       _merge = merge,
       _drops = drops,
       _cookie = cookie,
       _scrollPosition = scrollPosition;

  late final _pane = LiquidGlassPane(this);
  final _press = GlassPressState();
  final _touch = GlassTouchLight();
  final _pulled = GlassPullState();
  final _childTransform = LayerHandle<TransformLayer>();
  final _matrix = Matrix4.identity();
  int? _pointer;
  bool still;
  bool touchLight;
  ScrollPosition? _scrollPosition;
  set scrollPosition(ScrollPosition? value) {
    if (identical(value, _scrollPosition)) {
      return;
    }
    if (attached) {
      _scrollPosition?.removeListener(_handleScroll);
    }
    _scrollPosition = value;
    if (attached) {
      value?.addListener(_handleScroll);
    }
  }

  void _handleScroll() => markNeedsPaint();

  /// What this glass melts within: its route.
  Object? mergeGroup;

  LiquidGlassStyle _style;
  set style(LiquidGlassStyle value) {
    if (value != _style) {
      _style = value;
      markNeedsPaint();
    }
  }

  BorderRadius? _borderRadius;
  set borderRadius(BorderRadius? value) {
    if (value != _borderRadius) {
      _borderRadius = value;
      markNeedsPaint();
    }
  }

  List<BoxShadow> _shadows;
  set shadows(List<BoxShadow> value) {
    if (!listEquals(value, _shadows)) {
      _shadows = value;
      markNeedsPaint();
    }
  }

  LiquidGlassGlow? _glow;
  set glow(LiquidGlassGlow? value) {
    if (value != _glow) {
      _glow = value;
      markNeedsPaint();
    }
  }

  bool _pull;
  set pull(bool value) {
    if (value != _pull) {
      _pull = value;
      if (!value) {
        _pulled.up();
      }
      _drive();
    }
  }

  bool _merge;
  set merge(bool value) {
    if (value != _merge) {
      _merge = value;
      markNeedsPaint();
    }
  }

  List<LiquidGlassDrop> _drops;
  set drops(List<LiquidGlassDrop> value) {
    if (!listEquals(value, _drops)) {
      _drops = value;
      markNeedsPaint();
    }
  }

  LiquidGlassCookie? _cookie;
  set cookie(LiquidGlassCookie? value) {
    if (value != _cookie) {
      _cookie = value;
      markNeedsPaint();
    }
  }

  bool _pressed;
  set pressed(bool value) {
    if (value == _pressed) {
      return;
    }
    _pressed = value;
    if (value && hasSize) {
      final at = _pointer != null ? _touch.point : size.center(Offset.zero);
      _press.press(at, size, button: true);
    } else if (_pointer == null) {
      _press.release();
    }
    _drive();
  }

  void _drive() => GlassClock.instance.drive(_step);

  @override
  bool hitTestSelf(Offset position) => false;

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) {
    if (!hasSize) {
      return;
    }
    if (event is PointerDownEvent) {
      if (_pointer != null || event.buttons & kPrimaryButton == 0) {
        return;
      }
      _pointer = event.pointer;
      if (touchLight) {
        _touch.down(event.localPosition, size);
        _press.press(event.localPosition, size, button: false);
      }
      if (_pull && !still) {
        _pulled.down(
          event.position,
          localToGlobal(size.center(Offset.zero)),
          size,
        );
      }
      _drive();
    } else if (event.pointer != _pointer) {
      return;
    } else if (event is PointerMoveEvent) {
      _touch.move(event.localPosition);
      _pulled.move(event.position);
      _drive();
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      _pointer = null;
      _touch.up();
      _pulled.up();
      if (!_pressed) {
        _press.release();
      }
      _drive();
    }
  }

  bool _step(double dt) {
    if (!attached) {
      return false;
    }
    final pressing = _press.step(dt, still: still);
    final lighting = _touch.step(dt, still: still);
    var pulling = false;
    if (_pull || _pulled.moved) {
      pulling = _pulled.step(
        dt,
        hasSize ? localToGlobal(size.center(Offset.zero)) : Offset.zero,
        hasSize ? size : Size.zero,
        still: still,
      );
    }
    markNeedsPaint();
    return (pressing || lighting || pulling) && !still;
  }

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _scrollPosition?.addListener(_handleScroll);
  }

  @override
  void detach() {
    GlassClock.instance.stop(_step);
    _scrollPosition?.removeListener(_handleScroll);
    _pointer = null;
    _touch.up();
    _pulled.up();
    _pane.clear();
    super.detach();
  }

  @override
  void dispose() {
    _childTransform.layer = null;
    _pane.dispose();
    super.dispose();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (size.isEmpty) {
      super.paint(context, offset);
      return;
    }
    final pulled = !still && _pulled.moved;
    var rect = offset & size;
    if (pulled) {
      rect = Rect.fromCenter(
        center: rect.center + _pulled.offset,
        width: size.width * _pulled.sx,
        height: size.height * _pulled.sy,
      );
    }
    final radius =
        _borderRadius ?? BorderRadius.circular(rect.shortestSide / 2);
    final shine = touchLight
        ? _press.shine(rect.size, _style.surface, at: _touch.point)
        : _press.shine(rect.size, _style.surface);
    _pane.paint(
      context,
      rect,
      origin: offset,
      shape: LiquidGlassCorners(radius),
      style: _style,
      shadows: _shadows,
      glow: _glow ?? _press.flash(rect.size) ?? LiquidGlassGlow.none,
      shine: shine,
      drops: _drops,
      cookie: _cookie,
      lightAim: touchLight ? _touch.aim : -math.pi / 2,
      lightMix: touchLight ? _touch.mix : 0,
      merge: _merge,
      mergeGroup: mergeGroup,
    );
    if (!pulled) {
      _childTransform.layer = null;
      super.paint(context, offset);
      return;
    }
    final c = size.center(Offset.zero);
    _matrix
      ..setIdentity()
      ..translateByDouble(
        c.dx + _pulled.offset.dx,
        c.dy + _pulled.offset.dy,
        0,
        1,
      )
      ..scaleByDouble(_pulled.sx, _pulled.sy, 1, 1)
      ..translateByDouble(-c.dx, -c.dy, 0, 1);
    _childTransform.layer = context.pushTransform(
      needsCompositing,
      offset,
      _matrix,
      super.paint,
      oldLayer: _childTransform.layer,
    );
  }
}
