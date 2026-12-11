part of 'liquid_glass.dart';

/// controls/Switch.tsx: the knob rests as frosted glass and swells into a
/// clear lens over the track while held or travelling.
class GlassSwitch extends StatefulWidget {
  const GlassSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    required this.color,
    this.height = 31,
    this.semanticLabel,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final Color color;
  final double height;
  final String? semanticLabel;

  static const _track = Size(137, 60);
  static const _knob = Size(81, 51);
  static const _pad = (60 - 51) / 2;
  static const _margin = (x: 60.0, top: 50.0, bottom: 130.0);
  static const _lensScale = 1.55;
  static const _refraction = 26.0;
  static const _knobBounce = 0.3;
  static const _flickSpeed = 0.11;

  static double get _travel => _track.width - _knob.width - _pad * 2;

  @override
  State<GlassSwitch> createState() => _GlassSwitchState();
}

class _SwitchPainter extends GlassControlPainter {
  _SwitchPainter(bool on, this.height, this.color)
    : pos = GlassSpring(on ? 1 : 0),
      trail = GlassTrail(on ? 1 : 0);

  final GlassSpring pos;
  final press = GlassSpring();
  final lit = GlassSpring();

  /// PULL: how far the held thumb is pulled past the track's end (design
  /// units), and its stretch along the pull and across it.
  final pull = GlassSpring();
  final stretchX = GlassSpring(1);
  final stretchY = GlassSpring(1);

  /// The droplet the thumb leaves behind as it travels (ultra glass only).
  final GlassTrail trail;

  /// The kit's cursor light, leaning to the finger while held.
  double mix = 0;
  double aim = -math.pi / 2;
  double height;
  Color color;
  bool on = false;
  bool pressed = false;
  double? dragPos;

  /// How far the finger has dragged past the end of the track (design
  /// units), and where it is from the thumb's middle.
  double overshoot = 0;
  Offset? finger;

  @override
  double get unit => height / GlassSwitch._track.height;

  @override
  Size get canvas => Size(
    GlassSwitch._track.width + GlassSwitch._margin.x * 2,
    GlassSwitch._track.height +
        GlassSwitch._margin.top +
        GlassSwitch._margin.bottom,
  );

  @override
  Offset get origin => Offset(GlassSwitch._margin.x, GlassSwitch._margin.top);

  @override
  bool step(double dt, {required bool still}) {
    final target = dragPos ?? (on ? 1.0 : 0.0);
    if (still) {
      pos.snap(target);
      press.snap(pressed ? 1 : 0);
      lit.snap(pressed ? 1 : 0);
      pull.snap(0);
      stretchX.snap(1);
      stretchY.snap(1);
      trail.snap(target);
      mix = pressed ? 1 : 0;
      return false;
    }
    final travelling = dragPos == null && (pos.x - target).abs() > 0.08;
    final a = dragPos != null
        ? pos.step(target, const GlassSpringTune(40, 1), dt)
        : pos.step(
            target,
            const GlassSpringTune(15, 1 - GlassSwitch._knobBounce),
            dt,
          );
    final b = press.step(pressed || travelling ? 1 : 0, GlassSprings.press, dt);
    final c = lit.step(
      pressed ? GlassLight.press : 0,
      pressed ? GlassLight.riseTune : GlassLight.fadeTune,
      dt,
    );
    // PULL, for a small glass: past the end the thumb follows the finger
    // through a rubber band, stretches along the pull and with its speed,
    // thins across, and swings back like gel when let go.
    const knob = GlassSwitch._knob;
    final held = pressed && dragPos != null;
    final limit =
        (GlassPull.smallReach + GlassPull.smallReachPerPx * knob.width * unit) /
        unit;
    final d = pull.step(
      held ? glassRubberBand(overshoot * unit, limit * unit) / unit : 0,
      held
          ? GlassSpringTune(
              2 *
                  math.pi /
                  (GlassPull.follow +
                      GlassPull.followPerPx * knob.width * unit),
              1,
            )
          : const GlassSpringTune(
              2 * math.pi / GlassPull.release,
              1 - GlassPull.releaseBounce,
            ),
      dt,
    );
    final speed = pos.v * GlassSwitch._travel * unit;
    final k = math.min(
      GlassPull.smallStretchMax,
      GlassPull.stretch * pull.x.abs() / knob.width +
          GlassPull.stretchPerSpeed * speed.abs(),
    );
    final stretching = pressed || travelling || k > 1e-3;
    // Let go, width and height spring back out of phase: it wobbles like a
    // drop (SPRINGS.hoverX and hoverY).
    final e = stretchX.step(
      1 + k,
      stretching ? GlassSprings.drag : GlassSprings.hoverX,
      dt,
    );
    final f = stretchY.step(
      1 / math.sqrt(1 + k),
      stretching ? GlassSprings.drag : GlassSprings.hoverY,
      dt,
    );
    final g = trail.step(
      pos.x,
      dt,
      still: LiquidGlassHost.quality != LiquidGlassQuality.ultra,
    );
    final lean = pressed ? 1.0 : 0.0;
    mix += (lean - mix) * math.min(1, dt * 6);
    if ((mix - lean).abs() < 0.002) {
      mix = lean;
    }
    final at = finger;
    if (at != null && at.distance > 0.5) {
      aim =
          (math.atan2(at.dy, at.dx) * (360 / math.pi)).roundToDouble() *
          math.pi /
          360;
    }
    return a || b || c || d || e || f || g || mix != lean;
  }

  @override
  double get lightAim => mix > 0 ? aim : -math.pi / 2;

  @override
  double get lightMix => mix;

  @override
  void paintBack(Canvas canvas, GlassControlTokens tokens) {
    _paintTrack(
      canvas,
      Rect.fromLTWH(
        GlassSwitch._margin.x,
        GlassSwitch._margin.top,
        GlassSwitch._track.width,
        GlassSwitch._track.height,
      ),
      tokens.track,
      color,
      GlassSwitch._margin.x + GlassSwitch._track.width,
      pos.x.clamp(0.0, 1.0),
    );
  }

  @override
  GlassControlLens lens() {
    const knob = GlassSwitch._knob;
    final o = GlassControlOptics.slider.scaled(
      knob.height * GlassSwitch._lensScale / glassDesignHeight,
      refraction: GlassSwitch._refraction,
      cornerRadius: 999,
    );
    final lens = GlassControlLens.pressed(
      press.x,
      knob,
      knob * GlassSwitch._lensScale,
      1,
      o,
      center: Offset(
        GlassSwitch._margin.x +
            GlassSwitch._pad +
            knob.width / 2 +
            pos.x * GlassSwitch._travel +
            pull.x,
        GlassSwitch._margin.top + GlassSwitch._track.height / 2,
      ),
    );
    final behind = (trail.at - pos.x) * GlassSwitch._travel;
    final distance = behind.abs();
    return lens.copyWith(
      stretch: Offset(stretchX.x, stretchY.x),
      drop: distance < 4
          ? null
          : LiquidGlassDrop(
              center: Offset(behind - pull.x, 0),
              radius:
                  knob.height /
                  2 *
                  _lerp(
                    0.6,
                    0.3,
                    (distance / GlassSwitch._travel).clamp(0.0, 1.0),
                  ),
              softness: glassBudSoftness * knob.height,
            ),
    );
  }

  @override
  double get light => lit.x;
}

/// drawTrack in controls/glass/draw.ts.
void _paintTrack(
  Canvas canvas,
  Rect track,
  Color trackColor,
  Color accent,
  double fillEnd,
  double fillOpacity,
) {
  final round = BorderRadius.circular(track.height / 2);
  canvas.drawRSuperellipse(
    round.toRSuperellipse(track),
    Paint()..color = trackColor,
  );
  if (fillEnd <= track.left || fillOpacity <= 0) {
    return;
  }
  final end = math.max(track.left + track.height, fillEnd);
  canvas.drawRSuperellipse(
    round.toRSuperellipse(
      Rect.fromLTRB(track.left, track.top, end, track.bottom),
    ),
    Paint()..color = accent.withValues(alpha: accent.a * fillOpacity * 0.32),
  );
}

class _GlassSwitchState extends State<GlassSwitch> {
  late final _painter = _SwitchPainter(
    widget.value,
    widget.height,
    widget.color,
  )..on = widget.value;
  double _dragged = 0;
  double _startPos = 0;
  bool _focused = false;

  @override
  void didUpdateWidget(GlassSwitch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_enabled) {
      _painter
        ..pressed = false
        ..dragPos = null
        ..overshoot = 0
        ..finger = null;
    }
    _painter
      ..height = widget.height
      ..color = widget.color
      ..on = widget.value
      ..wake();
  }

  @override
  void dispose() {
    _painter.dispose();
    super.dispose();
  }

  bool get _enabled => widget.onChanged != null;

  void _hold(bool down) {
    _painter
      ..pressed = down
      ..wake();
  }

  void _flip(bool next) {
    _painter
      ..dragPos = null
      ..overshoot = 0
      ..finger = null
      ..pressed = false
      ..on = next
      ..wake();
    if (next != widget.value) {
      widget.onChanged?.call(next);
    }
  }

  /// Where [local] (in this widget) is from the thumb's middle, in design
  /// units, for the light that leans to the finger.
  void _aimAt(Offset local) {
    final unit = _painter.unit;
    final x =
        (GlassSwitch._pad +
            GlassSwitch._knob.width / 2 +
            _painter.pos.x * GlassSwitch._travel) *
        unit;
    _painter.finger = (local - Offset(x, kMinInteractiveDimension / 2)) / unit;
  }

  void _dragStart(DragStartDetails details) {
    _aimAt(details.localPosition);
    _dragged = 0;
    _startPos = widget.value ? 1 : 0;
    _hold(true);
  }

  void _drag(DragUpdateDetails details) {
    _aimAt(details.localPosition);
    _dragged += details.primaryDelta ?? 0;
    if (_painter.dragPos == null && _dragged.abs() < 3) {
      return;
    }
    final raw = _startPos + _dragged / (GlassSwitch._travel * _painter.unit);
    final clamped = raw.clamp(0.0, 1.0);
    _painter
      ..dragPos = clamped
      ..overshoot = (raw - clamped) * GlassSwitch._travel
      ..wake();
  }

  void _dragEnd(DragEndDetails details) {
    final speed = (details.primaryVelocity ?? 0) / 1000;
    final dragPos = _painter.dragPos;
    _flip(
      dragPos == null
          ? !widget.value
          : speed.abs() >= GlassSwitch._flickSpeed
          ? speed > 0
          : dragPos > 0.5,
    );
  }

  @override
  Widget build(BuildContext context) {
    final size =
        Size(GlassSwitch._track.width, GlassSwitch._track.height) *
        _painter.unit;
    return Semantics(
      label: widget.semanticLabel,
      toggled: widget.value,
      enabled: _enabled,
      onTap: _enabled ? () => _flip(!widget.value) : null,
      child: FocusableActionDetector(
        enabled: _enabled,
        mouseCursor: _enabled ? SystemMouseCursors.click : MouseCursor.defer,
        onShowFocusHighlight: (value) => setState(() => _focused = value),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) => _flip(!widget.value),
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTapDown: _enabled
              ? (details) {
                  _aimAt(details.localPosition);
                  _hold(true);
                }
              : null,
          onTapCancel: _enabled ? () => _hold(false) : null,
          onTap: _enabled ? () => _flip(!widget.value) : null,
          onHorizontalDragStart: _enabled ? _dragStart : null,
          onHorizontalDragUpdate: _enabled ? _drag : null,
          onHorizontalDragEnd: _enabled ? _dragEnd : null,
          onHorizontalDragCancel: _enabled
              ? () {
                  _painter.dragPos = null;
                  _hold(false);
                }
              : null,
          child: SizedBox(
            width: size.width,
            height: kMinInteractiveDimension,
            child: Center(
              child: Opacity(
                opacity: _enabled ? 1 : 0.4,
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: ShapeDecoration(
                    shape: AppShape.full.copyWith(
                      side: _focused
                          ? focusRingSide(
                              Theme.of(context).colorScheme,
                              standsOff: true,
                            )
                          : BorderSide.none,
                    ),
                  ),
                  child: GlassControlView(painter: _painter, size: size),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// controls/Checkbox.tsx: a glass cap over the box that swells while held.
class GlassCheckbox extends StatefulWidget {
  const GlassCheckbox({
    super.key,
    required this.value,
    required this.onChanged,
    required this.color,
    this.circle = false,
    this.box = 22,
  });

  final bool value;
  final ValueChanged<bool?>? onChanged;
  final Color color;
  final bool circle;
  final double box;

  @override
  State<GlassCheckbox> createState() => _GlassCheckboxState();
}

class _CheckboxPainter extends GlassControlPainter {
  _CheckboxPainter(bool on, this.box, this.radius, this.color)
    : fill = GlassSpring(on ? 1 : 0),
      on = on;

  static const _box = 100.0;
  static const _margin = (x: 40.0, top: 40.0, bottom: 120.0);
  static const _cap = 1.2;
  static const _restBend = 0.55;
  static const _swell = 1.18;

  final GlassSpring fill;
  final press = GlassSpring();
  double box;
  double radius;
  Color color;
  bool on;
  bool pressed = false;

  @override
  double get unit => box / _box;

  @override
  Size get canvas =>
      Size(_box + _margin.x * 2, _box + _margin.top + _margin.bottom);

  @override
  Offset get origin => Offset(_margin.x, _margin.top);

  @override
  bool step(double dt, {required bool still}) {
    if (still) {
      fill.snap(on ? 1 : 0);
      press.snap(pressed ? 1 : 0);
      return false;
    }
    final a = fill.step(on ? 1 : 0, const GlassSpringTune(18, 1), dt);
    final b = press.step(pressed ? 1 : 0, GlassSprings.press, dt);
    return a || b;
  }

  @override
  void paintBack(Canvas canvas, GlassControlTokens tokens) {
    final rect = Rect.fromLTWH(_margin.x, _margin.top, _box, _box);
    final shape = BorderRadius.circular(radius).toRSuperellipse(rect);
    canvas.drawRSuperellipse(shape, Paint()..color = tokens.well);
    final p = fill.x.clamp(0.0, 1.0);
    if (p <= 0) {
      return;
    }
    canvas.drawRSuperellipse(
      shape,
      Paint()..color = color.withValues(alpha: color.a * p),
    );
    if (p <= 0.02) {
      return;
    }
    final c = rect.center;
    final points = [
      c + const Offset(-0.27, 0.02) * _box,
      c + const Offset(-0.08, 0.2) * _box,
      c + const Offset(0.29, -0.2) * _box,
    ];
    final path = Path()
      ..moveTo(points[0].dx, points[0].dy)
      ..lineTo(points[1].dx, points[1].dy)
      ..lineTo(points[2].dx, points[2].dy);
    final metric = path.computeMetrics().fold<Path>(Path(), (drawn, metric) {
      return drawn
        ..addPath(metric.extractPath(0, metric.length * p), Offset.zero);
    });
    canvas.drawPath(
      metric,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = _box * 0.13
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = Colors.white.withValues(alpha: p),
    );
  }

  @override
  GlassControlLens lens() {
    final scaled = GlassControlOptics.slider.scaled(
      _box * _cap * _swell / glassDesignHeight,
    );
    final o = scaled.scaled(
      1,
      refraction: scaled.refraction,
      restRefraction: scaled.refraction * _restBend,
      cornerRadius: radius * _cap * _swell,
    );
    final lens = GlassControlLens.pressed(
      press.x,
      const Size.square(_box * _cap),
      const Size.square(_box * _cap * _swell),
      0,
      o,
      center: Offset(_margin.x + _box / 2, _margin.top + _box / 2),
    );
    return lens.copyWith(radius: radius * (lens.hy / (_box / 2)));
  }
}

class _GlassCheckboxState extends State<GlassCheckbox> {
  late final _painter = _CheckboxPainter(
    widget.value,
    widget.box,
    widget.circle ? 50 : 30,
    widget.color,
  );
  bool _focused = false;

  bool get _enabled => widget.onChanged != null;

  @override
  void didUpdateWidget(GlassCheckbox oldWidget) {
    super.didUpdateWidget(oldWidget);
    _painter
      ..box = widget.box
      ..radius = widget.circle ? 50 : 30
      ..color = widget.color
      ..on = widget.value
      ..pressed = _enabled && _painter.pressed
      ..wake();
  }

  @override
  void dispose() {
    _painter.dispose();
    super.dispose();
  }

  void _press(bool down) {
    if (!_enabled) {
      return;
    }
    _painter
      ..pressed = down
      ..wake();
  }

  void _flip() {
    _press(false);
    widget.onChanged?.call(!widget.value);
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      checked: widget.value,
      enabled: _enabled,
      onTap: _enabled ? _flip : null,
      child: FocusableActionDetector(
        enabled: _enabled,
        mouseCursor: _enabled ? SystemMouseCursors.click : MouseCursor.defer,
        onShowFocusHighlight: (value) => setState(() => _focused = value),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) => _flip(),
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTapDown: _enabled ? (_) => _press(true) : null,
          onTapCancel: _enabled ? () => _press(false) : null,
          onTap: _enabled ? _flip : null,
          child: SizedBox.square(
            dimension: kMinInteractiveDimension,
            child: Center(
              child: Opacity(
                opacity: _enabled ? 1 : 0.4,
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: ShapeDecoration(
                    shape:
                        AppShape.all(
                          widget.box * (widget.circle ? 0.5 : 0.3),
                        ).copyWith(
                          side: _focused
                              ? focusRingSide(
                                  Theme.of(context).colorScheme,
                                  standsOff: true,
                                )
                              : BorderSide.none,
                        ),
                  ),
                  child: GlassControlView(
                    painter: _painter,
                    size: Size.square(widget.box),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// controls/RangeSlider.tsx: a track and a glass thumb that grows into a
/// lens under the finger and stretches with its speed.
class GlassSlider extends StatefulWidget {
  const GlassSlider({
    super.key,
    required this.value,
    required this.onChanged,
    required this.color,
    this.min = 0,
    this.max = 1,
    this.divisions,
    this.onChangeEnd,
    this.semanticLabel,
    this.trackHeight = 12,
  });

  final double value;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;
  final String? semanticLabel;
  final Color color;
  final double min;
  final double max;
  final int? divisions;
  final double trackHeight;

  @override
  State<GlassSlider> createState() => _GlassSliderState();
}

class _SliderPainter extends GlassControlPainter {
  _SliderPainter(double fraction, this.trackHeight, this.color)
    : value = GlassSpring(fraction),
      fraction = fraction;

  static const _track = 32.0;
  static const _lensSize = Size(245, 120);
  static const _rest = Size(132, 68);
  static const _pressLead = 22.0;
  static const _margin = (x: 80.0, top: 80.0, bottom: 220.0);
  static const _motionStretch = 3.0;
  static const _motionSmoothing = 30.0;

  final GlassSpring value;
  final press = GlassSpring();
  double trackHeight;
  Color color;
  double fraction;
  double width = 1;
  double stretch = 0;
  bool pressed = false;

  @override
  double get unit => trackHeight / _track;

  double get length => math.max(width / unit, 1);

  @override
  Size get canvas => Size(length + _margin.x * 2, _margin.top + _margin.bottom);

  @override
  Offset get origin =>
      Offset(_margin.x, _margin.top - _rest.height / 2 - 4 / unit);

  @override
  bool step(double dt, {required bool still}) {
    if (still) {
      value.snap(fraction);
      press.snap(pressed ? 1 : 0);
      stretch = 0;
      return false;
    }
    final moving = value.step(
      fraction,
      const GlassSpringTune(_motionSmoothing, 1),
      dt,
    );
    final speed = value.v * length;
    stretch = (speed * 3e-5 * _motionStretch).clamp(-0.04, 0.04);
    final pressing = press.step(pressed ? 1 : 0, GlassSprings.press, dt);
    return moving || pressing || stretch.abs() > 1e-4;
  }

  (GlassControlLens, double) _glass() {
    final lens = GlassControlLens.pressed(
      press.x,
      _rest,
      _lensSize,
      1,
      GlassControlOptics.slider,
    );
    final pc = press.x.clamp(0.0, 1.0);
    final inset = lens.hx * (1 - 0.44 * pc);
    final x = math.min(
      length - inset,
      math.max(inset, value.x * length - _pressLead * pc),
    );
    return (lens, x);
  }

  @override
  void paintBack(Canvas canvas, GlassControlTokens tokens) {
    _paintTrack(
      canvas,
      Rect.fromLTWH(_margin.x, _margin.top - _track / 2, length, _track),
      tokens.track,
      color,
      _margin.x + value.x * length,
      1,
    );
  }

  @override
  GlassControlLens lens() {
    final (lens, x) = _glass();
    return lens.copyWith(
      center: Offset(_margin.x + x, _margin.top),
      stretch: Offset(1 + stretch.abs(), 1 - stretch.abs() * 0.45),
      shiftX: stretch * -60,
    );
  }

  bool nearThumb(double dx) {
    final (lens, x) = _glass();
    return (dx / unit - x).abs() <= lens.hx + 8;
  }
}

class _GlassSliderState extends State<GlassSlider> {
  late final _painter = _SliderPainter(
    _fraction,
    widget.trackHeight,
    widget.color,
  );
  double? _startX;
  double _startFraction = 0;
  double? _last;
  bool _focused = false;

  bool get _enabled => widget.onChanged != null && widget.max > widget.min;

  double get _step =>
      (widget.divisions ?? 0) > 0 ? 1 / widget.divisions! : 0.05;

  double get _fraction => widget.max > widget.min
      ? ((widget.value - widget.min) / (widget.max - widget.min)).clamp(
          0.0,
          1.0,
        )
      : 0;

  @override
  void didUpdateWidget(GlassSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_enabled) {
      _startX = null;
      _last = null;
      _painter.pressed = false;
    }
    _painter
      ..trackHeight = widget.trackHeight
      ..color = widget.color
      ..fraction = _fraction
      ..wake();
  }

  @override
  void dispose() {
    _painter.dispose();
    super.dispose();
  }

  double _valueAt(double fraction) {
    final raw =
        widget.min + fraction.clamp(0.0, 1.0) * (widget.max - widget.min);
    final divisions = widget.divisions;
    if (divisions == null || divisions <= 0) {
      return raw;
    }
    final step = (widget.max - widget.min) / divisions;
    return (widget.min + ((raw - widget.min) / step).round() * step).clamp(
      widget.min,
      widget.max,
    );
  }

  void _set(double fraction) {
    if (!_enabled) {
      return;
    }
    final next = _valueAt(fraction);
    if (next != (_last ?? widget.value)) {
      _last = next;
      widget.onChanged!(next);
    }
  }

  void _down(double x) {
    _painter.pressed = true;
    _startX = x;
    _startFraction = _painter.nearThumb(x) ? _fraction : x / _painter.width;
    _last = null;
    _painter.wake();
  }

  void _move(double x) {
    final start = _startX;
    if (start == null) {
      return;
    }
    _set(_startFraction + (x - start) / _painter.width);
  }

  void _up() {
    if (_startX == null) {
      return;
    }
    final last = _last;
    _cancel();
    if (_enabled) {
      widget.onChangeEnd?.call(last ?? widget.value);
    }
  }

  void _cancel() {
    _startX = null;
    _last = null;
    _painter
      ..pressed = false
      ..wake();
  }

  void _adjust(double fraction) {
    if (!_enabled) {
      return;
    }
    final next = _valueAt(fraction);
    if (next != widget.value) {
      widget.onChanged!(next);
      widget.onChangeEnd?.call(next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final height = _SliderPainter._rest.height * _painter.unit + 8;
    return Semantics(
      label: widget.semanticLabel,
      slider: true,
      value: widget.value.toStringAsFixed(2),
      increasedValue: _enabled
          ? _valueAt(_fraction + _step).toStringAsFixed(2)
          : null,
      decreasedValue: _enabled
          ? _valueAt(_fraction - _step).toStringAsFixed(2)
          : null,
      enabled: _enabled,
      onIncrease: _enabled ? () => _adjust(_fraction + _step) : null,
      onDecrease: _enabled ? () => _adjust(_fraction - _step) : null,
      child: CallbackShortcuts(
        bindings: _enabled
            ? {
                const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
                    _adjust(
                      _fraction +
                          (Directionality.of(context) == TextDirection.rtl
                              ? _step
                              : -_step),
                    ),
                const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
                    _adjust(
                      _fraction +
                          (Directionality.of(context) == TextDirection.rtl
                              ? -_step
                              : _step),
                    ),
                if (MediaQuery.navigationModeOf(context) !=
                    NavigationMode.directional) ...{
                  const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                      _adjust(_fraction + _step),
                  const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                      _adjust(_fraction - _step),
                },
                const SingleActivator(LogicalKeyboardKey.home): () =>
                    _adjust(0),
                const SingleActivator(LogicalKeyboardKey.end): () => _adjust(1),
                const SingleActivator(LogicalKeyboardKey.pageUp): () =>
                    _adjust(_fraction + math.max(_step, 0.1)),
                const SingleActivator(LogicalKeyboardKey.pageDown): () =>
                    _adjust(_fraction - math.max(_step, 0.1)),
              }
            : const {},
        child: FocusableActionDetector(
          enabled: _enabled,
          mouseCursor: _enabled ? SystemMouseCursors.grab : MouseCursor.defer,
          onShowFocusHighlight: (value) => setState(() => _focused = value),
          child: LayoutBuilder(
            builder: (context, constraints) {
              _painter.width = constraints.maxWidth.isFinite
                  ? constraints.maxWidth
                  : 200;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                dragStartBehavior: DragStartBehavior.down,
                onTapDown: _enabled ? (d) => _down(d.localPosition.dx) : null,
                onTapUp: _enabled
                    ? (_) {
                        _set(_startFraction);
                        _up();
                      }
                    : null,
                onTapCancel: _enabled ? _cancel : null,
                onHorizontalDragStart: _enabled
                    ? (d) {
                        _down(d.localPosition.dx);
                        _set(_startFraction);
                      }
                    : null,
                onHorizontalDragUpdate: _enabled
                    ? (d) => _move(d.localPosition.dx)
                    : null,
                onHorizontalDragEnd: _enabled ? (_) => _up() : null,
                onHorizontalDragCancel: _enabled ? _cancel : null,
                child: Listener(
                  // Flutter reports cancellation of an accepted drag as onEnd.
                  onPointerCancel: _enabled ? (_) => _cancel() : null,
                  child: DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: ShapeDecoration(
                      shape: AppShape.full.copyWith(
                        side: _focused
                            ? focusRingSide(
                                Theme.of(context).colorScheme,
                                standsOff: true,
                              )
                            : BorderSide.none,
                      ),
                    ),
                    child: GlassControlView(
                      painter: _painter,
                      size: Size(_painter.width, height),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
