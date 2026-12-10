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
    : pos = GlassSpring(on ? 1 : 0);

  final GlassSpring pos;
  final press = GlassSpring();
  final lit = GlassSpring();
  double height;
  Color color;
  bool on = false;
  bool pressed = false;
  double? dragPos;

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
    return a || b || c;
  }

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
    return GlassControlLens.pressed(
      press.x,
      knob,
      knob * GlassSwitch._lensScale,
      1,
      o,
      center: Offset(
        GlassSwitch._margin.x +
            GlassSwitch._pad +
            knob.width / 2 +
            pos.x * GlassSwitch._travel,
        GlassSwitch._margin.top + GlassSwitch._track.height / 2,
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
    Paint()..color = accent.withValues(alpha: accent.a * fillOpacity),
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

  @override
  void didUpdateWidget(GlassSwitch oldWidget) {
    super.didUpdateWidget(oldWidget);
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
      ..pressed = false
      ..on = next
      ..wake();
    if (next != widget.value) {
      widget.onChanged?.call(next);
    }
  }

  void _dragStart(DragStartDetails details) {
    _dragged = 0;
    _startPos = widget.value ? 1 : 0;
    _hold(true);
  }

  void _drag(DragUpdateDetails details) {
    _dragged += details.primaryDelta ?? 0;
    if (_painter.dragPos == null && _dragged.abs() < 3) {
      return;
    }
    _painter
      ..dragPos = (_startPos + _dragged / (GlassSwitch._travel * _painter.unit))
          .clamp(0.0, 1.0)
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
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) => _flip(!widget.value),
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTapDown: _enabled ? (_) => _hold(true) : null,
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
                child: GlassControlView(painter: _painter, size: size),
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

  @override
  void didUpdateWidget(GlassCheckbox oldWidget) {
    super.didUpdateWidget(oldWidget);
    _painter
      ..box = widget.box
      ..radius = widget.circle ? 50 : 30
      ..color = widget.color
      ..on = widget.value
      ..wake();
  }

  @override
  void dispose() {
    _painter.dispose();
    super.dispose();
  }

  void _press(bool down) {
    if (widget.onChanged == null) {
      return;
    }
    _painter
      ..pressed = down
      ..wake();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onChanged != null;
    return Semantics(
      checked: widget.value,
      enabled: enabled,
      child: GestureDetector(
        onTapDown: (_) => _press(true),
        onTapUp: (_) => _press(false),
        onTapCancel: () => _press(false),
        onTap: enabled ? () => widget.onChanged!(!widget.value) : null,
        child: SizedBox.square(
          dimension: kMinInteractiveDimension,
          child: Center(
            child: Opacity(
              opacity: enabled ? 1 : 0.4,
              child: GlassControlView(
                painter: _painter,
                size: Size.square(widget.box),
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
    this.trackHeight = 12,
  });

  final double value;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;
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

  double get _fraction => widget.max > widget.min
      ? ((widget.value - widget.min) / (widget.max - widget.min)).clamp(
          0.0,
          1.0,
        )
      : 0;

  @override
  void didUpdateWidget(GlassSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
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
    final next = _valueAt(fraction);
    _last = next;
    if (next != widget.value) {
      widget.onChanged?.call(next);
    }
  }

  void _down(double x) {
    _painter.pressed = true;
    var start = _fraction;
    if (!_painter.nearThumb(x)) {
      start = x / _painter.width;
      _set(start);
    }
    _startX = x;
    _startFraction = start;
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
    _startX = null;
    _painter
      ..pressed = false
      ..wake();
    widget.onChangeEnd?.call(_last ?? widget.value);
    _last = null;
  }

  @override
  Widget build(BuildContext context) {
    final height = _SliderPainter._rest.height * _painter.unit + 8;
    return Semantics(
      slider: true,
      value: widget.value.toStringAsFixed(2),
      enabled: widget.onChanged != null,
      child: LayoutBuilder(
        builder: (context, constraints) {
          _painter.width = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : 200;
          final enabled = widget.onChanged != null;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: enabled ? (d) => _down(d.localPosition.dx) : null,
            onTapUp: enabled ? (_) => _up() : null,
            onHorizontalDragStart: enabled
                ? (d) {
                    if (_startX == null) {
                      _down(d.localPosition.dx);
                    }
                  }
                : null,
            onHorizontalDragUpdate: enabled
                ? (d) => _move(d.localPosition.dx)
                : null,
            onHorizontalDragEnd: enabled ? (_) => _up() : null,
            onHorizontalDragCancel: enabled ? _up : null,
            child: GlassControlView(
              painter: _painter,
              size: Size(_painter.width, height),
            ),
          );
        },
      ),
    );
  }
}
