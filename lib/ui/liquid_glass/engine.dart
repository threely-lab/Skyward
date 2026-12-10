part of 'liquid_glass.dart';

const _lensAsset = 'shaders/liquid_glass/lens.frag';
const _controlAsset = 'shaders/liquid_glass/control.frag';

/// DESIGN_HEIGHT in engine.ts: the shading is designed for a lens this tall.
const double glassDesignHeight = 120;

/// SHADER_DPR_REF in runtime.ts.
const double _shaderDprRef = 2.27;

/// A damped spring's speed and damping ratio, as `{ omega, zeta }` in engine.ts.
@immutable
class GlassSpringTune {
  const GlassSpringTune(this.omega, this.zeta);

  final double omega;
  final double zeta;
}

/// SPRINGS in engine.ts.
abstract final class GlassSprings {
  static const press = GlassSpringTune(16, 0.6);
  static const hoverX = GlassSpringTune(17, 0.42);
  static const hoverY = GlassSpringTune(12, 0.34);
  static const slide = GlassSpringTune(14, 0.75);
  static const drag = GlassSpringTune(40, 0.999);
}

class GlassSpring {
  GlassSpring([this.x = 0, this.v = 0]);

  double x;
  double v;

  /// stepSpring in engine.ts; true while it still moves.
  bool step(double target, GlassSpringTune tune, double dt) {
    final omega = tune.omega;
    final zeta = tune.zeta;
    final d = x - target;
    if (zeta > 0.9995) {
      final b = v + omega * d;
      final e = math.exp(-omega * dt);
      x = target + (d + b * dt) * e;
      v = (v - omega * b * dt) * e;
    } else {
      final wd = omega * math.sqrt(1 - zeta * zeta);
      final b = (v + zeta * omega * d) / wd;
      final e = math.exp(-zeta * omega * dt);
      final cos = math.cos(wd * dt);
      final sin = math.sin(wd * dt);
      final moved = (d * cos + b * sin) * e;
      x = target + moved;
      v = e * wd * (b * cos - d * sin) - zeta * omega * moved;
    }
    final scale = math.max(1.0, target.abs());
    final settled =
        (x - target).abs() < 5e-4 * scale && v.abs() < 0.005 * scale;
    if (settled) {
      x = target;
      v = 0;
    }
    return !settled;
  }

  void snap(double target) {
    x = target;
    v = 0;
  }
}

/// GLOW, GLOW_SMALL and GLOW_BRIEF in engine.ts.
@immutable
class GlassGlowTune {
  const GlassGlowTune({
    this.amount = 3.55,
    this.stack = 3,
    this.reach = 1.65,
    this.spread = 3,
    this.hold = 0.2,
    this.riseSpeed = 60,
    this.fadeSpeed = 5.5,
    this.spreadSpeed = 5,
  });

  static const wide = GlassGlowTune();
  static const small = GlassGlowTune(reach: 0.7, spread: 0.7, riseSpeed: 24);

  final double amount;
  final double stack;
  final double reach;
  final double spread;
  final double hold;
  final double riseSpeed;
  final double fadeSpeed;
  final double spreadSpeed;

  /// flashTune in engine.ts.
  static GlassGlowTune of(double smallness, {bool brief = false}) {
    final t = smallness.clamp(0.0, 1.0);
    double mix(double a, double b) => a + (b - a) * t;
    final base = GlassGlowTune(
      amount: mix(wide.amount, small.amount),
      stack: mix(wide.stack, small.stack),
      reach: mix(wide.reach, small.reach),
      spread: mix(wide.spread, small.spread),
      hold: mix(wide.hold, small.hold),
      riseSpeed: mix(wide.riseSpeed, small.riseSpeed),
      fadeSpeed: mix(wide.fadeSpeed, small.fadeSpeed),
      spreadSpeed: mix(wide.spreadSpeed, small.spreadSpeed),
    );
    if (!brief) {
      return base;
    }
    return GlassGlowTune(
      amount: base.amount,
      stack: base.stack,
      reach: base.reach,
      spread: base.spread,
      hold: 0.05,
      riseSpeed: 90,
      fadeSpeed: 11,
      spreadSpeed: 10,
    );
  }
}

/// LIGHT in engine.ts.
abstract final class GlassLight {
  static const strength = 0.3;
  static const strengthDark = 0.16;
  static const press = 1.0;
  static const size = 0.9;
  static const sizeMin = 36.0;
  static const sizeMax = 180.0;
  static const rise = 0.24;
  static const riseBounce = 0.2;
  static const fade = 0.42;

  static final riseTune = GlassSpringTune(
    2 * math.pi / rise,
    (1 - riseBounce).clamp(0.05, 1.0),
  );
  static const fadeTune = GlassSpringTune(2 * math.pi / fade, 1);
}

/// MIRROR in engine.ts.
abstract final class GlassMirror {
  static const line = 1.0;
  static const band = 0.7;
  static const depth = 0.58;
  static const fall = 1.0;
  static const soft = 1.0;
  static const gain = 1.8;
  static const dim = 0.65;
  static const under = 0.08;
  static const underFull = 0.24;
  static const reach = 0.55;
  static const reachMin = 24.0;
  static const reachMax = 96.0;
  static const near = 0.25;
  static const mid = 0.35;
  static const far = 0.4;
  static const bounce = 0.6;
  static const tint = 1.0;
}

double _lerp(double a, double b, double t) => a + (b - a) * t;

double _smooth(double a, double b, double v) {
  final t = ((v - a) / (b - a)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

double _luminance(Color c) => 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b;

/// The press light of a glass (LIGHT) and the flash a button lets in (GLOW).
class GlassPressState {
  final light = GlassSpring();
  final glow = GlassSpring();
  final spread = GlassSpring();
  bool _held = false;
  double _hold = 0;
  double _level = 0;
  double _smallness = 0;
  double _height = 0;
  Offset point = Offset.zero;

  bool get held => _held;

  bool get isLit => light.x > 0 || glow.x > 0.004 || _held || _hold > 0;

  void press(Offset at, Size size, {required bool button}) {
    _held = true;
    point = at;
    if (!button) {
      return;
    }
    if (glow.x < 0.08) {
      spread.snap(0);
    }
    _height = size.height;
    _smallness = 1 - _smooth(2, 2.4, size.width / math.max(size.height, 1));
    final tune = GlassGlowTune.of(_smallness);
    _level = math.min(math.max(glow.x, 0) + 1, tune.stack);
    _hold = tune.hold;
  }

  void release() => _held = false;

  /// stepLight and stepFlash in engine.ts.
  bool step(double dt, {required bool still}) {
    if (still) {
      final changed = light.x != (_held ? 1 : 0) || glow.x != 0;
      light.snap(_held ? GlassLight.press : 0);
      glow.snap(0);
      spread.snap(0);
      _hold = 0;
      return changed;
    }
    final lightMoving = light.step(
      _held ? GlassLight.press : 0,
      _held ? GlassLight.riseTune : GlassLight.fadeTune,
      dt,
    );
    final lit = _held || _hold > 0;
    final holding = _hold > 0;
    _hold = math.max(0, _hold - dt);
    final tune = GlassGlowTune.of(_smallness);
    final a = glow.step(
      lit ? _level : 0,
      GlassSpringTune(lit ? tune.riseSpeed : tune.fadeSpeed, 1),
      dt,
    );
    final b = spread.step(
      lit || glow.x > 0.004 ? 1 : 0,
      GlassSpringTune(tune.spreadSpeed, 1),
      dt,
    );
    return lightMoving || holding || a || (b && glow.x > 0.004);
  }

  /// flashOf in engine.ts, relative to the lens centre in dp.
  LiquidGlassGlow? flash(Size size) {
    if (glow.x <= 0.004) {
      return null;
    }
    final tune = GlassGlowTune.of(_smallness);
    final far = spread.x.clamp(0.0, 1.0);
    return LiquidGlassGlow(
      center: point - size.center(Offset.zero),
      reach: _height * (tune.reach + tune.spread * far),
      strength: math.max(0, glow.x) * tune.amount / GlassGlowTune.wide.amount,
    );
  }

  /// shineOf in engine.ts: centre, radius and how white, or null while out.
  (Offset, double, double)? shine(Size size, Color surface, {Offset? at}) {
    final amount = light.x.clamp(0.0, 1.0);
    if (amount <= 0) {
      return null;
    }
    final span = (GlassLight.size * 2 * size.longestSide).clamp(
      GlassLight.sizeMin,
      GlassLight.sizeMax,
    );
    final strength = _lerp(
      GlassLight.strengthDark,
      GlassLight.strength,
      _smooth(0.25, 0.6, _luminance(surface)),
    ).clamp(0.0, 1.0);
    return ((at ?? point) - size.center(Offset.zero), span, amount * strength);
  }
}

/// One frame loop for every glass: it runs while a spring moves and stops at
/// rest, as the kit's engine does.
class GlassClock {
  GlassClock._();

  static final instance = GlassClock._();

  final _motions = <bool Function(double dt)>{};
  Duration? _last;
  bool _scheduled = false;

  void drive(bool Function(double dt) step) {
    _motions.add(step);
    _schedule();
  }

  void stop(bool Function(double dt) step) => _motions.remove(step);

  void _schedule() {
    if (_scheduled || _motions.isEmpty) {
      return;
    }
    _scheduled = true;
    SchedulerBinding.instance.scheduleFrameCallback(_tick);
  }

  void _tick(Duration now) {
    _scheduled = false;
    final last = _last;
    _last = now;
    final dt = last == null
        ? 1 / 60
        : ((now - last).inMicroseconds / 1e6).clamp(0.0, 1 / 20);
    for (final step in _motions.toList()) {
      if (!step(dt)) {
        _motions.remove(step);
      }
    }
    if (_motions.isEmpty) {
      _last = null;
    } else {
      _schedule();
    }
  }
}

/// Loads each program once for the whole app.
abstract final class GlassPrograms {
  static ui.FragmentProgram? lens;
  static ui.FragmentProgram? control;
  static Future<void>? _loading;
  static bool _failed = false;
  static final _waiting = <VoidCallback>{};

  static bool get ready => lens != null && control != null;

  static bool get usable => !_failed && ui.ImageFilter.isShaderFilterSupported;

  static void request(VoidCallback onLoaded) {
    if (ready || !usable) {
      return;
    }
    _waiting.add(onLoaded);
    _loading ??= _load();
  }

  static void forget(VoidCallback onLoaded) => _waiting.remove(onLoaded);

  static Future<void> _load() async {
    try {
      final loaded = await Future.wait([
        ui.FragmentProgram.fromAsset(_lensAsset),
        ui.FragmentProgram.fromAsset(_controlAsset),
      ]);
      lens = loaded[0];
      control = loaded[1];
    } on Object catch (error, stack) {
      _failed = true;
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'liquid glass',
          context: ErrorDescription('while loading the glass shaders'),
        ),
      );
    }
    final waiting = _waiting.toList();
    _waiting.clear();
    for (final callback in waiting) {
      callback();
    }
  }
}

/// Uniforms written to a shader only when they change, and the filter that
/// reads them rebuilt only then.
class GlassShaderSlot {
  GlassShaderSlot(this.length) : _values = Float32List(length);

  final int length;
  final Float32List _values;

  /// Where a frame's uniforms are worked out, kept so no frame allocates
  /// them.
  late final Float32List scratch = Float32List(length);
  ui.FragmentShader? _shader;
  ui.ImageFilter? _filter;
  double _preBlur = -1;

  ui.ImageFilter? filter(
    ui.FragmentProgram program,
    Float32List next, {
    double preBlur = 0,
  }) {
    final initialize = _filter == null;
    final shader = _shader ??= program.fragmentShader();
    var changed = initialize || preBlur != _preBlur;
    for (var index = 2; index < length; index++) {
      if (initialize || _values[index] != next[index]) {
        _values[index] = next[index];
        shader.setFloat(index, next[index]);
        changed = true;
      }
    }
    if (changed) {
      _preBlur = preBlur;
      final own = ui.ImageFilter.shader(shader);
      _filter = preBlur > 0
          ? ui.ImageFilter.compose(
              outer: own,
              inner: ui.ImageFilter.blur(sigmaX: preBlur, sigmaY: preBlur),
            )
          : own;
    }
    return _filter;
  }

  void dispose() {
    _shader?.dispose();
    _shader = null;
    _filter = null;
  }
}
