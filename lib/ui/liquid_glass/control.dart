part of 'liquid_glass.dart';

const _controlFloats = 55;

/// GlassOptics in controls/glass/physics.ts, in design units.
@immutable
class GlassControlOptics {
  const GlassControlOptics({
    this.refraction = 37,
    this.restRefraction = 6,
    this.bevelWidth = 62,
    this.cornerRadius = 126,
    this.magnification = 0,
    this.dispersion = 0.12,
    this.blurCenter = 0.35,
    this.blurEdge = 2.2,
    this.frostBlur = 4,
    this.rimIntensity = 0.55,
    this.topReflection = 0.3,
    this.innerShading = 0.1,
    this.causticStrength = 0.08,
    this.shadowOpacity = 0.12,
    this.shadowSoftness = 34,
    this.shadowOffset = 22,
  });

  /// sliderOptics: the hero slider's defaults.
  static const slider = GlassControlOptics();

  final double refraction;
  final double restRefraction;
  final double bevelWidth;
  final double cornerRadius;
  final double magnification;
  final double dispersion;
  final double blurCenter;
  final double blurEdge;
  final double frostBlur;
  final double rimIntensity;
  final double topReflection;
  final double innerShading;
  final double causticStrength;
  final double shadowOpacity;
  final double shadowSoftness;
  final double shadowOffset;

  /// scaleOptics in controls/glass/draw.ts.
  GlassControlOptics scaled(
    double k, {
    double? refraction,
    double? restRefraction,
    double? cornerRadius,
  }) => GlassControlOptics(
    refraction: refraction ?? this.refraction * k,
    restRefraction: restRefraction ?? this.restRefraction * k,
    bevelWidth: bevelWidth * k,
    cornerRadius: cornerRadius ?? this.cornerRadius,
    magnification: magnification,
    dispersion: dispersion,
    blurCenter: blurCenter,
    blurEdge: blurEdge,
    frostBlur: frostBlur,
    rimIntensity: rimIntensity,
    topReflection: topReflection,
    innerShading: innerShading,
    causticStrength: causticStrength,
    shadowOpacity: shadowOpacity,
    shadowSoftness: shadowSoftness * k,
    shadowOffset: shadowOffset * k,
  );
}

/// LensState in controls/glass/physics.ts, in design units.
@immutable
class GlassControlLens {
  const GlassControlLens({
    required this.center,
    required this.hx,
    required this.hy,
    required this.radius,
    required this.bevel,
    required this.refract,
    required this.mag,
    required this.disp,
    required this.blurCenter,
    required this.blurEdge,
    required this.frost,
    required this.rim,
    required this.caustic,
    required this.inner,
    required this.topRefl,
    required this.shadowOpacity,
    required this.shadowSoftness,
    required this.shadowOffset,
    this.stretch = const Offset(1, 1),
    this.shiftX = 0,
    this.frostCenter = Colors.white,
    this.frostEdge = const Color(0xFFE9EBEF),
    this.drop,
  });

  /// pressedLens: a small resting pill grows into the big pressed lens.
  factory GlassControlLens.pressed(
    double press,
    Size rest,
    Size lens,
    double frostAtRest,
    GlassControlOptics o, {
    Offset center = Offset.zero,
  }) {
    final p = press.clamp(-0.12, 1.15);
    final pc = press.clamp(0.0, 1.0);
    final hx = _lerp(rest.width / 2, lens.width / 2, p);
    final hy = _lerp(rest.height / 2, lens.height / 2, p);
    final frost = frostAtRest * (1 - pc);
    final clear = 1 - frost;
    return GlassControlLens(
      center: center,
      hx: hx,
      hy: hy,
      radius: math.min(
        _lerp(rest.height / 2, o.cornerRadius, pc),
        math.min(hx, hy) - 1,
      ),
      bevel: math.max(_lerp(rest.height * 0.42, o.bevelWidth, pc), 2),
      refract:
          _lerp(o.restRefraction, o.refraction, pc) * _lerp(0.06, 1, clear),
      mag: o.magnification * pc,
      disp: o.dispersion * clear,
      blurCenter: _lerp(o.blurCenter, o.frostBlur, frost),
      blurEdge: _lerp(o.blurEdge, o.frostBlur, frost),
      frost: frost,
      rim: o.rimIntensity * _lerp(0.04, 1, clear),
      caustic: o.causticStrength * clear,
      inner: o.innerShading * clear,
      topRefl: o.topReflection * clear,
      shadowOpacity: o.shadowOpacity * _lerp(0.55, 1, pc) * clear,
      shadowSoftness: o.shadowSoftness * _lerp(0.6, 1, pc),
      shadowOffset: o.shadowOffset * _lerp(0.5, 1, pc),
    );
  }

  final Offset center;
  final double hx;
  final double hy;
  final double radius;
  final double bevel;
  final double refract;
  final double mag;
  final double disp;
  final double blurCenter;
  final double blurEdge;
  final double frost;
  final double rim;
  final double caustic;
  final double inner;
  final double topRefl;
  final double shadowOpacity;
  final double shadowSoftness;
  final double shadowOffset;
  final Offset stretch;
  final double shiftX;
  final Color frostCenter;
  final Color frostEdge;

  /// A droplet melted into the lens: centre from the lens centre, radius and
  /// bridge softness, in design units.
  final LiquidGlassDrop? drop;

  GlassControlLens copyWith({
    Offset? center,
    double? radius,
    Offset? stretch,
    double? shiftX,
    LiquidGlassDrop? drop,
  }) => GlassControlLens(
    center: center ?? this.center,
    hx: hx,
    hy: hy,
    radius: radius ?? this.radius,
    bevel: bevel,
    refract: refract,
    mag: mag,
    disp: disp,
    blurCenter: blurCenter,
    blurEdge: blurEdge,
    frost: frost,
    rim: rim,
    caustic: caustic,
    inner: inner,
    topRefl: topRefl,
    shadowOpacity: shadowOpacity,
    shadowSoftness: shadowSoftness,
    shadowOffset: shadowOffset,
    stretch: stretch ?? this.stretch,
    shiftX: shiftX ?? this.shiftX,
    frostCenter: frostCenter,
    frostEdge: frostEdge,
    drop: drop ?? this.drop,
  );

  /// The uniforms runtime.ts writes for a view, for
  /// shaders/liquid_glass/control.frag. [canvas] is in design units.
  Float32List uniforms({
    required Size canvas,
    required double unit,
    required double devicePixelRatio,
    double scale = 1,
    required Offset global,
    Size viewport = Size.zero,
    required Color surface,
    required bool dark,
    double light = 0,
    Offset lightAt = Offset.zero,
    double lightAim = -math.pi / 2,
    double lightMix = 0,
    Float32List? into,
  }) {
    // Device pixels per local unit: the view's ratio times any scale the
    // control is painted under. [global] and [viewport] are logical pixels.
    final dpr = devicePixelRatio * scale;
    final span =
        (GlassLight.size * 2 * math.max(hx, hy) * unit).clamp(
          GlassLight.sizeMin,
          GlassLight.sizeMax,
        ) /
        unit;
    final strength = dark ? GlassLight.strengthDark : GlassLight.strength;
    final v = into ?? Float32List(_controlFloats);
    var i = 0;
    void w(double x) => v[i++] = x;
    void rgb(Color c) {
      w(c.r);
      w(c.g);
      w(c.b);
    }

    w(0);
    w(0);
    w(global.dx * devicePixelRatio);
    w(global.dy * devicePixelRatio);
    w(canvas.width * unit * dpr);
    w(canvas.height * unit * dpr);
    w(unit * dpr);
    w(center.dx);
    w(center.dy);
    w(stretch.dx);
    w(stretch.dy);
    w(math.max(hx, 0.5));
    w(math.max(hy, 0.5));
    w(math.max(0, math.min(radius, math.min(hx, hy) - 0.5)));
    w(math.max(bevel, 1));
    w(refract);
    w(shiftX);
    w(0);
    w(mag);
    w(disp);
    w(blurCenter);
    w(blurEdge);
    w(math.log(math.max(unit * dpr / _shaderDprRef, 1e-3)) / math.ln2);
    rgb(surface);
    w(topRefl);
    rgb(frostCenter);
    rgb(frostEdge);
    w(frost);
    w(inner);
    w(math.cos(lightAim));
    w(math.sin(lightAim));
    w(lightMix);
    w(1 / (unit * dpr));
    w(rim);
    w(caustic);
    if (light > 0) {
      w(lightAt.dx / unit);
      w(lightAt.dy / unit);
      w(span);
      w(light.clamp(0.0, 1.0) * strength);
    } else {
      w(0);
      w(0);
      w(1);
      w(0);
    }
    w(1);
    w(shadowSoftness);
    w(shadowOffset);
    w(shadowOpacity);
    final d = drop;
    if (d == null || d.radius <= 0) {
      w(0);
      w(0);
      w(0);
      w(0);
    } else {
      w(d.center.dx);
      w(d.center.dy);
      w(d.radius);
      w(math.max(d.softness, 1e-3));
    }
    w(viewport.width * devicePixelRatio);
    w(viewport.height * devicePixelRatio);
    return v;
  }
}

/// glassTokens in controls/glass/tokens.ts.
@immutable
class GlassControlTokens {
  const GlassControlTokens._({
    required this.surface,
    required this.track,
    required this.accent,
    required this.well,
  });

  static const light = GlassControlTokens._(
    surface: Color(0xFFDEDFE2),
    track: Color(0x10000000),
    accent: Color(0xFF3291FF),
    well: Color(0x0E000000),
  );

  static const dark = GlassControlTokens._(
    surface: Color(0xFF17181C),
    track: Color(0x18FFFFFF),
    accent: Color(0xFF3291FF),
    well: Color(0x0FFFFFFF),
  );

  static GlassControlTokens of(ColorScheme colorScheme) =>
      colorScheme.brightness == Brightness.dark ? dark : light;

  final Color surface;
  final Color track;
  final Color accent;
  final Color well;
}

/// What a canvas glass control draws: its layer under the lens, and the lens.
abstract class GlassControlPainter extends ChangeNotifier {
  /// The canvas in design units, and where the control sits on it.
  Size get canvas;
  Offset get origin;

  /// dp per design unit.
  double get unit;

  /// Advances the springs; true while anything still moves.
  bool step(double dt, {required bool still});

  void paintBack(Canvas canvas, GlassControlTokens tokens);

  GlassControlLens lens();

  double get light => 0;
  Offset get lightAt => Offset.zero;

  /// Where the rim's light comes from (uLightDir, as an angle) and how much
  /// it leans that way (uLightMix), as the kit's cursor light.
  double get lightAim => -math.pi / 2;
  double get lightMix => 0;

  void wake() => notifyListeners();
}

/// Draws a [GlassControlPainter] under a refracting lens.
class GlassControlView extends LeafRenderObjectWidget {
  const GlassControlView({
    super.key,
    required this.painter,
    required this.size,
  });

  final GlassControlPainter painter;
  final Size size;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderGlassControl(
    painter,
    size,
    Theme.of(context).colorScheme,
    MediaQuery.disableAnimationsOf(context),
    Scrollable.maybeOf(context)?.position,
  );

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderGlassControl)
      ..painter = painter
      ..preferred = size
      ..colorScheme = Theme.of(context).colorScheme
      ..still = MediaQuery.disableAnimationsOf(context)
      ..scrollPosition = Scrollable.maybeOf(context)?.position;
  }
}

class _RenderGlassControl extends RenderBox {
  _RenderGlassControl(
    this._painter,
    this._preferred,
    this._colorScheme,
    this.still,
    this._scrollPosition,
  );

  GlassControlPainter _painter;
  set painter(GlassControlPainter value) {
    if (identical(value, _painter)) {
      return;
    }
    if (attached) {
      _painter.removeListener(_wake);
      value.addListener(_wake);
    }
    _painter = value;
    markNeedsPaint();
  }

  Size _preferred;
  set preferred(Size value) {
    if (value != _preferred) {
      _preferred = value;
      markNeedsLayout();
    }
  }

  ColorScheme _colorScheme;
  set colorScheme(ColorScheme value) {
    if (value != _colorScheme) {
      _colorScheme = value;
      markNeedsPaint();
    }
  }

  bool still;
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

  final _filter = LayerHandle<_GlassBackdropLayer>();
  final _clip = LayerHandle<ClipRectLayer>();
  GlassShaderSlot? _shader;

  void _wake() {
    markNeedsPaint();
    GlassClock.instance.drive(_step);
  }

  void _handleScroll() => markNeedsPaint();

  bool _step(double dt) {
    if (!attached) {
      return false;
    }
    final moving = _painter.step(dt, still: still);
    markNeedsPaint();
    return moving && !still;
  }

  void _ready() {
    if (attached) {
      markNeedsPaint();
    }
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _painter.addListener(_wake);
    _scrollPosition?.addListener(_handleScroll);
  }

  @override
  void detach() {
    _painter.removeListener(_wake);
    _scrollPosition?.removeListener(_handleScroll);
    GlassClock.instance.stop(_step);
    super.detach();
  }

  @override
  void dispose() {
    GlassPrograms.forget(_ready);
    _filter.layer = null;
    _clip.layer = null;
    _shader?.dispose();
    super.dispose();
  }

  @override
  bool get isRepaintBoundary => true;

  @override
  Rect get paintBounds {
    // The retained layer paints the lens outside the control's hit target.
    final unit = _painter.unit;
    return Rect.fromLTWH(
      -_painter.origin.dx * unit,
      -_painter.origin.dy * unit,
      _painter.canvas.width * unit,
      _painter.canvas.height * unit,
    );
  }

  @override
  void performLayout() {
    size = constraints.constrain(_preferred);
  }

  @override
  bool hitTestSelf(Offset position) => true;

  @override
  void paint(PaintingContext context, Offset offset) {
    final unit = _painter.unit;
    final tokens = GlassControlTokens.of(_colorScheme);
    final canvasRect = Rect.fromLTWH(
      offset.dx - _painter.origin.dx * unit,
      offset.dy - _painter.origin.dy * unit,
      _painter.canvas.width * unit,
      _painter.canvas.height * unit,
    );
    final lens = _painter.lens();
    GlassPrograms.request(_ready);
    final program = GlassPrograms.control;
    void paintBack(Canvas canvas) {
      canvas
        ..save()
        ..translate(canvasRect.left, canvasRect.top)
        ..scale(unit);
      _painter.paintBack(canvas, tokens);
      canvas.restore();
    }

    if (program == null || !GlassPrograms.usable || _withoutPanes > 0) {
      _filter.layer = null;
      paintBack(context.canvas);
      _paintPlainLens(context.canvas, canvasRect.topLeft, unit, lens);
      return;
    }
    final scope = _PaintScope.of(this);
    final global = localToGlobal(canvasRect.topLeft - offset);
    final scale = _PaintScope.scaleOf(this);
    lens.uniforms(
      canvas: _painter.canvas,
      unit: unit,
      devicePixelRatio: scope.devicePixelRatio,
      scale: scale,
      global: global,
      viewport: scope.viewport,
      surface: _colorScheme.surface,
      dark: _colorScheme.brightness == Brightness.dark,
      light: _painter.light,
      lightAt: _painter.lightAt,
      lightAim: _painter.lightAim,
      lightMix: _painter.lightMix,
      into: (_shader ??= GlassShaderSlot(_controlFloats)).scratch,
    );
    final shader = _shader!;
    paintBack(context.canvas);
    final clip = _clip.layer ??= ClipRectLayer();
    clip.clipRect = canvasRect;
    final filter = _filter.layer ??= _GlassBackdropLayer(
      this,
      shader,
      program,
      _ScaledUniforms.control,
    );
    filter
      ..origin = canvasRect.topLeft - offset
      ..devicePixelRatio = scope.devicePixelRatio
      ..scale = scale;
    context.pushLayer(
      clip,
      (context, _) => context.addLayer(filter),
      Offset.zero,
    );
  }

  static void _paintPlainLens(
    Canvas canvas,
    Offset at,
    double unit,
    GlassControlLens lens,
  ) {
    final rect = Rect.fromCenter(
      center: at + lens.center * unit,
      width: lens.hx * 2 * unit * lens.stretch.dx,
      height: lens.hy * 2 * unit * lens.stretch.dy,
    );
    final shape = BorderRadius.circular(
      math.min(lens.radius * unit, rect.shortestSide / 2),
    ).toRSuperellipse(rect);
    final drop = lens.drop;
    if (drop != null && drop.radius > 0) {
      canvas.drawCircle(
        at + (lens.center + drop.center) * unit,
        drop.radius * unit,
        Paint()..color = lens.frostCenter.withValues(alpha: 0.5),
      );
    }
    canvas
      ..drawRSuperellipse(
        shape.shift(Offset(0, lens.shadowOffset * unit * 0.25)),
        Paint()
          ..color = Colors.black.withValues(alpha: lens.shadowOpacity)
          ..maskFilter = MaskFilter.blur(
            BlurStyle.normal,
            lens.shadowSoftness * unit * 0.25,
          ),
      )
      ..drawRSuperellipse(
        shape,
        Paint()
          ..color = Color.lerp(
            Colors.white.withValues(alpha: 0.35),
            lens.frostCenter,
            lens.frost,
          )!,
      );
  }
}
