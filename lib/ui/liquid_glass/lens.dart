part of 'liquid_glass.dart';

const _lensFloats = 158;

/// One frame of one glass shape: GlassLayer's lens() and the uniforms the
/// engine sets from it, for shaders/liquid_glass/lens.frag.
@immutable
class GlassLensFrame {
  factory GlassLensFrame({
    required Size size,
    required BorderRadius? corners,
    required LiquidGlassStyle style,
    double press = 0,
    LiquidGlassGlow? glow,
    (Offset, double, double)? shine,
    double devicePixelRatio = 1,
    double scale = 1,
    Offset global = Offset.zero,
    Size viewport = Size.zero,
    LiquidGlassQuality quality = LiquidGlassQuality.ultra,
    double opacity = 1,
    List<LiquidGlassNear> nears = const [],
    List<LiquidGlassDrop> drops = const [],
    LiquidGlassCookie? cookie,
    double lightAim = -math.pi / 2,
    double lightMix = 0,
    Float32List? into,
  }) {
    final o = style;
    final w = size.width;
    final h = size.height;
    final pc = press.clamp(0.0, 1.0);
    final unit = math.max(h, 1) / glassDesignHeight;
    final cast = o.shadow > 0;
    final softly = 34 * math.max(0.05, o.shadowSoftness) * 1.5;
    final below =
        (22 * math.max(0, o.shadowOffset) * 1.6 + softly) / glassDesignHeight;
    final beside = cast && o.shadowSoftness > 1
        ? (h * softly / glassDesignHeight).ceil() + 8
        : 0;
    final padX = math.max(8, beside).toDouble();
    final above = math.max(10, (beside / 3).ceil()).toDouble();
    final padBottom = cast
        ? ((h * math.max(0.8, below + 0.08)).round() + 4 + (beside > 0 ? 8 : 0))
              .toDouble()
        : above;
    // The glass with what melts into it: the canvas holds all of it.
    var body = Rect.fromLTWH(0, 0, w, h);
    for (var i = 0; i < nears.length && i < 4; i++) {
      body = body.expandToInclude(nears[i].rect);
    }
    for (var i = 0; i < drops.length && i < 4; i++) {
      final drop = drops[i];
      body = body.expandToInclude(
        Rect.fromCircle(center: drop.center, radius: drop.radius),
      );
    }
    final canvas = Rect.fromLTRB(
      body.left - padX,
      body.top - above,
      body.right + padX,
      body.bottom + padBottom,
    );

    final short = math.min(w, h);
    final radiusOf = corners == null
        ? null
        : [
            corners.topLeft.x,
            corners.topRight.x,
            corners.bottomRight.x,
            corners.bottomLeft.x,
          ];
    final pill =
        radiusOf == null || radiusOf.every((r) => r >= short / 2 - 0.5);
    final radius = pill ? 999.0 : radiusOf.first;
    final strength = math.max(o.light.clamp(0.0, 3.0), 1e-4);
    var bevel = _lerp(glassDesignHeight * 0.42, 62, pc);
    final band = pill ? 0.0 : bevel * 0.35 * math.max(0.05, o.bendDepth);
    if (!pill) {
      bevel = math.min(bevel, radius / unit * 1.2);
    }
    bevel *= math.max(0.05, o.bevel);
    final shadow = 0.12 * _lerp(0.55, 1, pc) * math.max(0, o.shadow) / strength;
    final shadowSoftness =
        34 * _lerp(0.6, 1, pc) * math.max(0.05, o.shadowSoftness);
    final shadowOffset = 22 * _lerp(0.5, 1, pc) * math.max(0, o.shadowOffset);
    final clear = o.clear;
    final standard = quality == LiquidGlassQuality.standard;
    final textured = clear ? 1.0 : 0.0;
    final hx = w / 2;
    final hy = h / 2;
    // Device pixels per local unit: the view's ratio times any scale the
    // pane is painted under. [global] and [viewport] are in logical pixels.
    final dpr = devicePixelRatio * scale;
    final color = o.glassColor;
    final frost = clear ? o.tint.clamp(0.0, 1.0) : 0.0;
    final mirror = clear && !standard ? math.max(0.0, o.mirror) : 0.0;
    final reached = clear
        ? (h * GlassMirror.reach).clamp(
            GlassMirror.reachMin,
            GlassMirror.reachMax,
          )
        : 0.0;
    final deep =
        math.max(0.01, GlassMirror.depth) *
        math.max(
          1,
          math.min(math.min(hx, hy), reached == 0 ? double.infinity : reached),
        ) /
        unit;
    final border = o.borderAlpha > 0;
    final outlined = o.outlineAlpha > 0 ? math.max(0.0, o.outlineWidth) : 0.0;
    final radial = clear && o.bend == LiquidGlassBend.radial
        ? 0.065 * math.max(0, o.refraction)
        : 0.0;

    double clip(double corner) =>
        math.max(0, math.min(corner, math.min(hx, hy) - 0.5) / unit);
    final four = pill
        ? List.filled(4, clip(radius))
        : [for (final r in radiusOf) clip(r)];
    double field(double corner) => math.min(
      math.max(corner, band),
      math.max(0, (math.min(hx, hy) - 0.5) / unit),
    );

    final v = into ?? Float32List(_lensFloats);
    void put(int at, List<double> values) {
      for (var i = 0; i < values.length; i++) {
        v[at + i] = values[i];
      }
    }

    put(2, [
      global.dx * devicePixelRatio + canvas.left * dpr,
      global.dy * devicePixelRatio + canvas.top * dpr,
    ]);
    put(4, [canvas.width * dpr, canvas.height * dpr]);
    put(6, [(hx - canvas.left) / unit, (hy - canvas.top) / unit]);
    put(8, [math.max(hx / unit, 0.5), math.max(hy / unit, 0.5)]);
    put(10, [math.cos(lightAim), math.sin(lightAim)]);
    put(12, [unit * dpr, 1 / (unit * dpr), 1 / unit, math.max(bevel, 2), band]);
    put(17, four);
    put(21, [for (final c in four) field(c)]);
    put(25, [
      0.55 * strength * o.rim,
      0.08 * strength * o.caustic,
      0.1 * strength * o.inner,
      0.3 * strength * o.reflection,
      0.02 * strength * o.reflection,
      math.max(0.05, o.rimWidth),
      0.02 * o.fresnel,
      shadow * strength,
      shadowSoftness,
      shadowOffset,
      o.shadowFlush ? 1 : 0,
      lightMix.clamp(0.0, 1.0),
      0.2,
    ]);
    put(38, _rgb(o.surface));
    put(41, _rgb(color));
    put(44, _rgb(border ? o.borderColor : color));
    put(47, [
      border ? (math.max(0, o.borderWidth) + outlined) / unit : 0,
      border ? o.borderAlpha.clamp(0.0, 1.0) : 1,
    ]);
    put(49, [
      ..._rgb(o.outlineColor),
      outlined > 0 ? o.outlineAlpha.clamp(0.0, 1.0) : 0,
    ]);
    put(53, [outlined / unit]);
    put(54, [
      textured,
      clear ? _lerp(44, 37, pc) * math.max(0, o.refraction) : 0,
      clear ? math.max(0, o.magnify) : 0,
      clear && !standard ? math.max(0, o.dispersion) : 0,
      clear ? math.max(0, o.clearBlur) : 0,
      clear ? math.max(0, o.clearBlurEdge) : 0,
      math.log(math.max(unit * dpr / _shaderDprRef, 1e-3)) / math.ln2,
      frost,
      clear ? math.max(0, o.blur) / unit : 0,
      o.frostMix.clamp(0.0, 1.0),
      math.max(0.05, o.frostEdge),
      math.max(0, o.saturation),
      math.max(0.05, o.bendCurve),
      0.35 * math.max(0.05, o.bendDepth),
      radial * viewport.width / unit,
      radial * viewport.height / unit,
    ]);
    put(70, [0, 0, 1, 0, 0]);
    put(75, [0, 0, 1, 0]);
    if (glow != null && glow.strength > 0) {
      final center = glow.center - Offset(hx, hy);
      put(75, [
        center.dx / unit,
        center.dy / unit,
        glow.reach / unit,
        glow.strength * GlassGlowTune.wide.amount,
      ]);
    }
    if (shine != null) {
      final (at, span, amount) = shine;
      put(81, [at.dx / unit, at.dy / unit, span / unit, amount]);
    } else {
      put(81, [0, 0, 1, 0]);
    }
    const shares = GlassMirror.near + GlassMirror.mid + GlassMirror.far;
    put(85, [
      GlassMirror.line * mirror,
      GlassMirror.band * mirror,
      deep,
      GlassMirror.dim,
      GlassMirror.near / shares,
      GlassMirror.mid / shares,
      GlassMirror.far / shares,
      GlassMirror.gain,
      GlassMirror.bounce,
      GlassMirror.tint * textured,
      GlassMirror.fall,
      GlassMirror.soft * reached / unit,
      GlassMirror.under,
      math.max(GlassMirror.under + 1e-3, GlassMirror.underFull),
      reached / unit,
    ]);
    final preBlur = clear && o.blur > 0 ? o.blur : 0.0;
    put(100, [preBlur > 0 ? 1 : 0, opacity.clamp(0.0, 1.0)]);
    // COHESION: up to four neighbours, from the lens centre in design units.
    final nearCount = math.min(nears.length, 4);
    v[102] = nearCount.toDouble();
    for (var i = 0; i < 4; i++) {
      final at = 103 + i * 8;
      if (i >= nearCount) {
        v.fillRange(at, at + 8, 0);
        continue;
      }
      final near = nears[i];
      final r = near.rect;
      final halfShort = math.max(0.0, math.min(r.width, r.height) / 2 - 0.5);
      final corner = math.min(near.radius, halfShort) / unit;
      v
        ..[at] = (r.center.dx - hx) / unit
        ..[at + 1] = (r.center.dy - hy) / unit
        ..[at + 2] = math.max(r.width / 2 / unit, 0.5)
        ..[at + 3] = math.max(r.height / 2 / unit, 0.5)
        ..[at + 4] = corner
        ..[at + 5] = math.min(math.max(corner, band), halfShort / unit)
        ..[at + 6] = math.max(near.softness, 1e-3) / unit
        ..[at + 7] = near.bridge.index.toDouble();
    }
    final dropCount = math.min(drops.length, 4);
    v[135] = dropCount.toDouble();
    for (var i = 0; i < 4; i++) {
      final at = 136 + i * 4;
      if (i >= dropCount) {
        v.fillRange(at, at + 4, 0);
        continue;
      }
      final drop = drops[i];
      v
        ..[at] = (drop.center.dx - hx) / unit
        ..[at + 1] = (drop.center.dy - hy) / unit
        ..[at + 2] = math.max(drop.radius, 0) / unit
        ..[at + 3] = math.max(drop.softness, 1e-3) / unit;
    }
    final scallop = cookie == null
        ? 0.0
        : math.max(0.0, math.min(cookie.depth, short / 2 - 1)) / unit;
    v
      ..[152] = cookie == null ? 0 : cookie.lobes.toDouble()
      ..[153] = scallop
      ..[154] = 0
      ..[155] = 0
      ..[156] = viewport.width * devicePixelRatio
      ..[157] = viewport.height * devicePixelRatio;
    return GlassLensFrame._(canvas, v, preBlur);
  }

  const GlassLensFrame._(this.canvas, this.uniforms, this.preBlur);

  /// The rect the shader draws, the glass and its shadow, from the glass's
  /// top left.
  final Rect canvas;
  final Float32List uniforms;

  /// The frost, blurred into the backdrop ahead of the shader.
  final double preBlur;
}

List<double> _rgb(Color c) => [c.r, c.g, c.b];

int _withoutPanes = 0;

/// What a pane needs from the app and the view it paints into.
class _PaintScope {
  _PaintScope._(this.devicePixelRatio, this.viewport);

  factory _PaintScope.of(RenderObject owner) {
    final root = owner.owner?.rootNode;
    if (root is RenderView) {
      return _PaintScope._(root.configuration.devicePixelRatio, root.size);
    }
    return _PaintScope._(1, Size.zero);
  }

  static LiquidGlassQuality hostQuality = LiquidGlassQuality.ultra;

  /// How much larger than its own units [owner] is painted on screen, from
  /// the transforms above it (a Transform.scale, a zoom).
  static double scaleOf(RenderBox owner) {
    if (!owner.attached) {
      return 1;
    }
    final scale =
        (owner.localToGlobal(const Offset(1, 0)) -
                owner.localToGlobal(Offset.zero))
            .distance;
    return scale.isFinite && scale > 0 ? scale : 1;
  }

  final double devicePixelRatio;
  final Size viewport;

  LiquidGlassQuality get quality => hostQuality;
}

class _Slot {
  final clip = LayerHandle<ClipRectLayer>();
  final backdrop = LayerHandle<_GlassBackdropLayer>();
  GlassShaderSlot? shader;

  void dispose() {
    clip.layer = null;
    backdrop.layer = null;
    shader?.dispose();
    shader = null;
  }
}

/// Where a shader keeps the uniforms that follow the scale it is painted
/// under: those in device pixels per unit, those in units per device pixel,
/// and the mip shift (log2 of device pixels per unit).
class _ScaledUniforms {
  const _ScaledUniforms({
    required this.perUnit,
    required this.perPixel,
    required this.lod,
  });

  final List<int> perUnit;
  final List<int> perPixel;
  final int lod;

  static const lens = _ScaledUniforms(
    perUnit: [4, 5, 12],
    perPixel: [13],
    lod: 31,
  );
  static const control = _ScaledUniforms(
    perUnit: [4, 5, 6],
    perPixel: [38],
    lod: 22,
  );
}

class _GlassBackdropLayer extends ContainerLayer {
  _GlassBackdropLayer(
    this.renderObject,
    this.shader,
    this.program,
    this.scaled,
  );

  final RenderBox renderObject;
  final GlassShaderSlot shader;
  final ui.FragmentProgram program;
  final _ScaledUniforms scaled;
  Offset origin = Offset.zero;
  double devicePixelRatio = 1;
  double preBlur = 0;

  /// The scale the uniforms in [shader] were last written for.
  double scale = 1;

  @override
  bool get alwaysNeedsAddToScene => true;

  @override
  void addToScene(ui.SceneBuilder builder) {
    // A retained repaint boundary can move or be scaled without painting its
    // glass again: follow it here, where every frame passes.
    final v = shader.scratch;
    final global = renderObject.localToGlobal(origin) * devicePixelRatio;
    v
      ..[2] = global.dx
      ..[3] = global.dy;
    final now = _PaintScope.scaleOf(renderObject);
    if (now != scale) {
      final ratio = now / scale;
      for (final index in scaled.perUnit) {
        v[index] *= ratio;
      }
      for (final index in scaled.perPixel) {
        v[index] /= ratio;
      }
      v[scaled.lod] += math.log(ratio) / math.ln2;
      scale = now;
    }
    engineLayer = builder.pushBackdropFilter(
      shader.filter(program, shader.scratch, preBlur: preBlur)!,
      oldLayer: engineLayer as ui.BackdropFilterEngineLayer?,
    );
    addChildrenToScene(builder);
    builder.pop();
  }
}

/// A pane for a render object that shapes the glass itself.
class LiquidGlassPane {
  LiquidGlassPane(this.owner);

  final RenderBox owner;
  final _slots = <_Slot>[];

  /// Where the last pane was painted, in global coordinates.
  @visibleForTesting
  static Rect? debugLastGlobalRect;

  void _ready() {
    if (owner.attached) {
      owner.markNeedsPaint();
    }
  }

  /// Paints [shape] at [rect], which lies [origin] from the owner's paint
  /// offset. [nears] (in the same space as [rect]) and [drops] (from
  /// [rect]'s top left) melt into the glass; [merge] lets it melt into other
  /// merging panes close by (COHESION), on ultra only.
  void paint(
    PaintingContext context,
    Rect rect, {
    required Offset origin,
    required LiquidGlassShape shape,
    required LiquidGlassStyle style,
    List<BoxShadow> shadows = const [],
    LiquidGlassGlow glow = LiquidGlassGlow.none,
    LiquidGlassRim? rim,
    double press = 0,
    (Offset, double, double)? shine,
    List<LiquidGlassNear> nears = const [],
    List<LiquidGlassDrop> drops = const [],
    LiquidGlassCookie? cookie,
    double lightAim = -math.pi / 2,
    double lightMix = 0,
    bool merge = false,
    Object? mergeGroup,
  }) {
    final glass = rim == null ? style : style._withOutline(rim.side);
    final ultra = _PaintScope.hostQuality == LiquidGlassQuality.ultra;
    _boxes.clear();
    switch (shape) {
      case LiquidGlassCorners(:final radius):
        _boxes.add((rect, radius, nears, drops));
      case LiquidGlassPills(:final pills, :final blends):
        // One canvas for up to five pills that flow together: the first is
        // the body and the others melt into it, so a row costs one read of
        // the backdrop and the bridges between pills are drawn whole.
        for (var start = 0; start < pills.length; start += 5) {
          final end = math.min(start + 5, pills.length);
          final first = pills[start].shift(rect.topLeft);
          _boxes.add((
            first,
            BorderRadius.circular(first.shortestSide / 2),
            [
              for (var index = start + 1; index < end; index++)
                LiquidGlassNear(
                  rect: pills[index].shift(rect.topLeft),
                  radius: pills[index].shortestSide / 2,
                  softness: index - 1 < blends.length
                      ? math.max(blends[index - 1], 1e-3)
                      : 1e-3,
                ),
            ],
            const <LiquidGlassDrop>[],
          ));
        }
    }
    while (_slots.length > _boxes.length) {
      _slots.removeLast().dispose();
    }
    while (_slots.length < _boxes.length) {
      _slots.add(_Slot());
    }
    for (var index = 0; index < _boxes.length; index++) {
      final (box, corners, boxNears, boxDrops) = _boxes[index];
      var melted = boxNears;
      if (merge && ultra && _boxes.length == 1 && owner.attached) {
        final global = owner.localToGlobal(box.topLeft - origin);
        final neighbours = GlassMerge.drawn(
          this,
          global & box.size,
          corners.topLeft.x,
          global - box.topLeft,
          group: mergeGroup,
        );
        if (neighbours.isNotEmpty) {
          melted = [...boxNears, ...neighbours];
        }
      } else if (index == 0) {
        GlassMerge.forget(this);
      }
      _paintBox(
        context,
        _slots[index],
        box,
        origin,
        corners,
        glass,
        shadows,
        LiquidGlassGlow(
          center: glow.center - (box.topLeft - rect.topLeft),
          reach: glow.reach,
          strength: glow.strength,
        ),
        press,
        shine == null
            ? null
            : (shine.$1 - (box.center - rect.center), shine.$2, shine.$3),
        [
          for (final near in melted)
            LiquidGlassNear(
              rect: near.rect.shift(-box.topLeft),
              radius: near.radius,
              softness: near.softness,
              bridge: near.bridge,
            ),
        ],
        boxDrops,
        cookie,
        lightAim,
        lightMix,
      );
    }
  }

  final _boxes =
      <(Rect, BorderRadius, List<LiquidGlassNear>, List<LiquidGlassDrop>)>[];

  void _paintBox(
    PaintingContext context,
    _Slot slot,
    Rect rect,
    Offset origin,
    BorderRadius corners,
    LiquidGlassStyle style,
    List<BoxShadow> shadows,
    LiquidGlassGlow glow,
    double press,
    (Offset, double, double)? shine,
    List<LiquidGlassNear> nears,
    List<LiquidGlassDrop> drops,
    LiquidGlassCookie? cookie,
    double lightAim,
    double lightMix,
  ) {
    if (rect.isEmpty) {
      return;
    }
    final scope = _PaintScope.of(owner);
    if (owner.attached) {
      debugLastGlobalRect =
          owner.localToGlobal(rect.topLeft - origin) & rect.size;
    }
    GlassPrograms.request(_ready);
    final program = GlassPrograms.lens;
    final live =
        program != null &&
        GlassPrograms.usable &&
        _withoutPanes == 0 &&
        owner.attached;
    final limit = Radius.circular(rect.shortestSide / 2);
    final clamped = BorderRadius.only(
      topLeft: corners.topLeft.clamp(maximum: limit),
      topRight: corners.topRight.clamp(maximum: limit),
      bottomLeft: corners.bottomLeft.clamp(maximum: limit),
      bottomRight: corners.bottomRight.clamp(maximum: limit),
    );
    if (!live) {
      slot.dispose();
      _paintFallback(context, rect, clamped, style, nears, drops);
      _paintShadows(context.canvas, rect, clamped, shadows);
      return;
    }
    final global = owner.localToGlobal(rect.topLeft - origin);
    final scale = _PaintScope.scaleOf(owner);
    final shader = slot.shader ??= GlassShaderSlot(_lensFloats);
    final frame = GlassLensFrame(
      size: rect.size,
      corners: clamped,
      style: style,
      press: press,
      glow: glow.strength > 0 ? glow : null,
      shine: shine,
      devicePixelRatio: scope.devicePixelRatio,
      scale: scale,
      global: global,
      viewport: scope.viewport,
      quality: scope.quality,
      nears: nears,
      drops: drops,
      cookie: cookie,
      lightAim: lightAim,
      lightMix: lightMix,
      into: shader.scratch,
    );
    final clip = slot.clip.layer ??= ClipRectLayer();
    clip.clipRect = frame.canvas.shift(rect.topLeft);
    final backdrop = slot.backdrop.layer ??= _GlassBackdropLayer(
      owner,
      shader,
      program,
      _ScaledUniforms.lens,
    );
    backdrop
      ..origin = rect.topLeft - origin + frame.canvas.topLeft
      ..devicePixelRatio = scope.devicePixelRatio
      ..scale = scale
      ..preBlur = frame.preBlur;
    context.pushLayer(
      clip,
      (context, offset) => context.addLayer(backdrop),
      Offset.zero,
    );
    _paintShadows(context.canvas, rect, clamped, shadows);
  }

  static void _paintShadows(
    Canvas canvas,
    Rect rect,
    BorderRadius corners,
    List<BoxShadow> shadows,
  ) {
    if (shadows.isEmpty) {
      return;
    }
    final reach = shadows.fold(
      1.0,
      (reach, shadow) => math.max(
        reach,
        shadow.blurSigma * 3 +
            shadow.offset.distance +
            shadow.spreadRadius.abs(),
      ),
    );
    canvas
      ..save()
      ..clipPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(rect.inflate(reach))
          ..addRSuperellipse(corners.toRSuperellipse(rect)),
      );
    for (final shadow in shadows) {
      canvas.drawRSuperellipse(
        corners
            .toRSuperellipse(rect.shift(shadow.offset))
            .inflate(shadow.spreadRadius),
        shadow.toPaint(),
      );
    }
    canvas.restore();
  }

  /// The kit's CSS look where its shader cannot draw: a tint over a frost.
  static void _paintFallback(
    PaintingContext context,
    Rect rect,
    BorderRadius corners,
    LiquidGlassStyle style, [
    List<LiquidGlassNear> nears = const [],
    List<LiquidGlassDrop> drops = const [],
  ]) {
    // What melts into the glass, drawn as plain fills beside it: without the
    // shader there is no smooth union, only the shapes themselves.
    if (_withoutPanes == 0) {
      final extra = Paint()
        ..color = style.glassColor.withValues(
          alpha: style.clear ? style.tint : 1.0,
        );
      for (final near in nears) {
        if (near.bridge != LiquidGlassBridge.same) {
          continue;
        }
        context.canvas.drawRSuperellipse(
          BorderRadius.circular(
            near.radius,
          ).toRSuperellipse(near.rect.shift(rect.topLeft)),
          extra,
        );
      }
      for (final drop in drops) {
        context.canvas.drawCircle(
          rect.topLeft + drop.center,
          drop.radius,
          extra,
        );
      }
    }
    final shape = corners.toRSuperellipse(rect);
    if (style.clear && style.blur > 0 && _withoutPanes == 0) {
      context.pushClipRSuperellipse(
        true,
        Offset.zero,
        rect,
        shape,
        (context, offset) => context.addLayer(
          BackdropFilterLayer(
            filter: ui.ImageFilter.blur(sigmaX: style.blur, sigmaY: style.blur),
          ),
        ),
      );
    }
    final cover = style.clear ? style.tint : 1.0;
    context.canvas.drawRSuperellipse(
      shape,
      Paint()..color = style.glassColor.withValues(alpha: cover),
    );
    if (style.borderAlpha > 0) {
      context.canvas.drawRSuperellipse(
        shape.deflate(style.borderWidth / 2),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = style.borderWidth
          ..color = style.borderColor.withValues(alpha: style.borderAlpha),
      );
    }
  }

  void clear() {
    GlassMerge.forget(this);
    for (final slot in _slots) {
      slot.dispose();
    }
    _slots.clear();
  }

  void dispose() {
    GlassPrograms.forget(_ready);
    clear();
  }
}

extension on LiquidGlassStyle {
  LiquidGlassStyle _withOutline(double alpha) => LiquidGlassStyle(
    surface: surface,
    dark: dark,
    tinted: tinted,
    tint: tint,
    blur: blur,
    tintColor: tintColor,
    borderColor: borderColor,
    borderAlpha: borderAlpha,
    borderWidth: borderWidth,
    outlineAlpha: alpha,
    outlineWidth: math.max(outlineWidth, 0.67),
    frostMix: frostMix,
    frostEdge: frostEdge,
    saturation: saturation,
    clearBlur: clearBlur,
    clearBlurEdge: clearBlurEdge,
    refraction: refraction,
    bend: bend,
    bendDepth: bendDepth,
    bendCurve: bendCurve,
    dispersion: dispersion,
    magnify: magnify,
    light: light,
    rim: rim,
    rimWidth: rimWidth,
    bevel: bevel,
    fresnel: fresnel,
    inner: inner,
    reflection: reflection,
    caustic: caustic,
    mirror: mirror,
    shadow: shadow,
    shadowSoftness: shadowSoftness,
    shadowOffset: shadowOffset,
    shadowFlush: shadowFlush,
  );
}
