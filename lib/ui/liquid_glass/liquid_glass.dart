/// Liquid Glass, ported from bilalgursen/liquid-glass@476bd84 (MIT); see
/// third_party/liquid-glass/NOTICE.
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

part 'control.dart';
part 'glass_controls.dart';
part 'engine.dart';
part 'lens.dart';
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

/// Shares one picture of the page between every pane under it, so the glass
/// reads the backdrop once a frame however many panes there are.
class LiquidGlassHost extends StatefulWidget {
  const LiquidGlassHost({
    super.key,
    required this.enabled,
    required this.child,
  });

  final bool enabled;
  final Widget child;

  @override
  State<LiquidGlassHost> createState() => _LiquidGlassHostState();
}

class _LiquidGlassHostState extends State<LiquidGlassHost> {
  final _key = BackdropKey();

  @override
  Widget build(BuildContext context) {
    _PaintScope.hostQuality = LiquidGlassScope.qualityOf(context);
    _PaintScope.hostKey = widget.enabled ? _key : null;
    return widget.child;
  }

  @override
  void dispose() {
    if (_PaintScope.hostKey == _key) {
      _PaintScope.hostKey = null;
    }
    super.dispose();
  }
}

/// Fades glass with what it holds.
class LiquidGlassFade extends StatelessWidget {
  const LiquidGlassFade({super.key, required this.opacity, this.child});

  final Animation<double> opacity;
  final Widget? child;

  static void push(
    PaintingContext context,
    Offset offset,
    int alpha,
    PaintingContextCallback painter,
  ) => context.pushOpacity(offset, alpha, painter);

  @override
  Widget build(BuildContext context) =>
      FadeTransition(opacity: opacity, child: child);
}

/// A pane of glass behind [child], a pill unless [borderRadius] rounds it.
class LiquidGlass extends SingleChildRenderObjectWidget {
  const LiquidGlass({
    super.key,
    required this.style,
    this.borderRadius,
    this.shadows = const [],
    this.pressed = false,
    this.glow,
    super.child,
  });

  final LiquidGlassStyle style;
  final BorderRadius? borderRadius;
  final List<BoxShadow> shadows;

  /// A button's press: it lets light in (GLOW) and lights the glass (LIGHT).
  final bool pressed;

  /// Lights the pane in place of the light [pressed] lets in.
  final LiquidGlassGlow? glow;

  /// Builds the scenes of [capture] without panes, for a snapshot.
  static T withoutPanes<T>(T Function() capture) {
    _withoutPanes++;
    try {
      return capture();
    } finally {
      _withoutPanes--;
    }
  }

  /// Replaces a button's fill with glass (glass-button.tsx).
  static ButtonStyle buttonStyle(
    LiquidGlassStyle Function(Set<WidgetState> states) styleOf,
  ) {
    return ButtonStyle(
      backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
      backgroundBuilder: (context, states, child) => LiquidGlass(
        style: styleOf(states),
        pressed: states.contains(WidgetState.pressed),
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
  }) : _style = style,
       _borderRadius = borderRadius,
       _shadows = shadows,
       _glow = glow,
       _pressed = pressed;

  late final _pane = LiquidGlassPane(this);
  final _press = GlassPressState();
  bool still;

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

  bool _pressed;
  set pressed(bool value) {
    if (value == _pressed) {
      return;
    }
    _pressed = value;
    if (value) {
      _press.press(size.center(Offset.zero), size, button: true);
    } else {
      _press.release();
    }
    GlassClock.instance.drive(_step);
  }

  bool _step(double dt) {
    if (!attached) {
      return false;
    }
    final moving = _press.step(dt, still: still);
    markNeedsPaint();
    return moving && !still;
  }

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  void detach() {
    GlassClock.instance.stop(_step);
    _pane.clear();
    super.detach();
  }

  @override
  void dispose() {
    _pane.dispose();
    super.dispose();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!size.isEmpty) {
      final radius =
          _borderRadius ?? BorderRadius.circular(size.shortestSide / 2);
      _pane.paint(
        context,
        offset & size,
        origin: offset,
        shape: LiquidGlassCorners(radius),
        style: _style,
        shadows: _shadows,
        glow: _glow ?? _press.flash(size) ?? LiquidGlassGlow.none,
        shine: _press.shine(size, _style.surface),
      );
    }
    super.paint(context, offset);
  }
}
