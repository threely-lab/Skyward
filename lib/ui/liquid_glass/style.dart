part of 'liquid_glass.dart';

/// How much of the kit's glass the panes draw (.agents/architecture.md).
enum LiquidGlassQuality { standard, ultra }

enum LiquidGlassBend { edge, radial }

/// GlassLayer's props and GlassOptics in glass-layer.tsx, with the kit's
/// defaults. Lengths are dp, as the kit's are CSS px.
@immutable
class LiquidGlassStyle {
  const LiquidGlassStyle({
    required this.surface,
    required this.dark,
    this.tinted,
    this.tint = 0.6,
    this.blur = 0,
    this.tintColor,
    this.borderColor = Colors.black,
    this.borderAlpha = 0,
    this.borderWidth = 1,
    this.outlineColor = Colors.black,
    this.outlineAlpha = 0,
    this.outlineWidth = 1,
    this.frostMix = 1,
    this.frostEdge = 1,
    this.saturation = 1,
    this.clearBlur = 0.35,
    this.clearBlurEdge = 2.2,
    this.refraction = 1,
    this.bend = LiquidGlassBend.edge,
    this.bendDepth = 1,
    this.bendCurve = 1.6,
    this.dispersion = 0.12,
    this.magnify = 0,
    this.light = 1,
    this.rim = 1,
    this.rimWidth = 1,
    this.bevel = 1,
    this.fresnel = 1,
    this.inner = 1,
    this.reflection = 1,
    this.caustic = 1,
    this.mirror = 1,
    this.shadow = 1,
    this.shadowSoftness = 1,
    this.shadowOffset = 1,
    this.shadowFlush = false,
  });

  /// glass-button.tsx: clear glass with GlassLayer's own values.
  factory LiquidGlassStyle.regular(ColorScheme colorScheme) => LiquidGlassStyle(
    surface: colorScheme.surface,
    dark: _isDark(colorScheme),
    tint: 0,
  );

  /// `material="tinted"`: glass painted in [color], with light and shadow.
  factory LiquidGlassStyle.tinted(ColorScheme colorScheme, Color color) =>
      LiquidGlassStyle(
        surface: colorScheme.surface,
        dark: _isDark(colorScheme),
        tinted: color,
      );

  /// SURFACE_CARD in glass-popup.tsx, which glass-dialog.tsx and
  /// glass-toast.tsx share: the glass of a surface over the page.
  factory LiquidGlassStyle.menu(ColorScheme colorScheme) {
    final dark = _isDark(colorScheme);
    return LiquidGlassStyle(
      surface: colorScheme.surface,
      dark: dark,
      tintColor: dark ? Colors.black : null,
      blur: 10.25,
      frostMix: 0.89,
      frostEdge: 1.15,
      saturation: 1.5,
      bendCurve: 12,
      bendDepth: 0.7,
      borderColor: dark ? Colors.white : Colors.black,
      borderAlpha: dark ? 0.79 : 0.08,
      borderWidth: 0.3,
    );
  }

  /// glass-dialog.tsx's PANE.
  factory LiquidGlassStyle.alert(ColorScheme colorScheme) =>
      LiquidGlassStyle.menu(colorScheme);

  /// The dock needs a clearer face than a menu: it stays over moving content.
  factory LiquidGlassStyle.pill(ColorScheme colorScheme) {
    final dark = _isDark(colorScheme);
    return LiquidGlassStyle.menu(colorScheme).copyWith(
      tint: dark ? 0.38 : 0.28,
      blur: dark ? 3 : 1.5,
      bend: LiquidGlassBend.radial,
      refraction: 1,
    );
  }

  factory LiquidGlassStyle.input(ColorScheme colorScheme) => LiquidGlassStyle(
    surface: colorScheme.surface,
    dark: _isDark(colorScheme),
    tint: 0.74,
    blur: 3.5,
    saturation: 2,
    inner: 0.25,
    reflection: 0.25,
    caustic: 0.25,
    rim: 0.75,
    mirror: 0.25,
    outlineWidth: 0.85,
    shadow: 1.74,
    shadowSoftness: 4.17,
    shadowOffset: 1.82,
    shadowFlush: true,
  );

  /// Dashboard cards: lightly frosted, with bent edges and no light of their own.
  factory LiquidGlassStyle.card(ColorScheme colorScheme) {
    final dark = _isDark(colorScheme);
    return LiquidGlassStyle(
      surface: colorScheme.surface,
      dark: dark,
      tint: dark ? 0.4 : 0.3,
      blur: 1.5,
      tintColor: dark ? const Color(0xFF282828) : null,
      bend: LiquidGlassBend.radial,
      borderColor: dark ? Colors.white : Colors.black,
      borderAlpha: dark ? 0.45 : 0,
      borderWidth: 0.95,
      outlineAlpha: dark ? 0.17 : 0,
      outlineWidth: 0.1,
      saturation: 1.65,
      bendDepth: 0.7,
      bendCurve: 12,
      dispersion: 0,
      light: 0,
      shadow: 0,
    );
  }

  factory LiquidGlassStyle.lens(ColorScheme colorScheme) => LiquidGlassStyle(
    surface: colorScheme.surface,
    dark: _isDark(colorScheme),
    tint: 0,
    shadow: 0,
  );

  final Color surface;
  final bool dark;

  final Color? tinted;

  /// How much of the tint covers clear glass; [blur] frosts it, in dp.
  final double tint;

  final double blur;
  final Color? tintColor;
  final Color borderColor;
  final double borderAlpha;
  final double borderWidth;
  final Color outlineColor;
  final double outlineAlpha;
  final double outlineWidth;
  final double frostMix;
  final double frostEdge;
  final double saturation;
  final double clearBlur;
  final double clearBlurEdge;
  final double refraction;
  final LiquidGlassBend bend;
  final double bendDepth;
  final double bendCurve;
  final double dispersion;
  final double magnify;
  final double light;
  final double rim;
  final double rimWidth;
  final double bevel;
  final double fresnel;
  final double inner;
  final double reflection;
  final double caustic;
  final double mirror;
  final double shadow;
  final double shadowSoftness;
  final double shadowOffset;
  final bool shadowFlush;

  bool get clear => tinted == null;

  Color get glassColor =>
      tinted ??
      tintColor ??
      (_luminance(surface) > 0.5 ? Colors.white : Colors.black);

  LiquidGlassStyle copyWith({
    double? tint,
    double? blur,
    double? refraction,
    double? light,
    double? shadow,
    double? mirror,
    double? dispersion,
    LiquidGlassBend? bend,
  }) => LiquidGlassStyle(
    surface: surface,
    dark: dark,
    tinted: tinted,
    tint: tint ?? this.tint,
    blur: blur ?? this.blur,
    tintColor: tintColor,
    borderColor: borderColor,
    borderAlpha: borderAlpha,
    borderWidth: borderWidth,
    outlineColor: outlineColor,
    outlineAlpha: outlineAlpha,
    outlineWidth: outlineWidth,
    frostMix: frostMix,
    frostEdge: frostEdge,
    saturation: saturation,
    clearBlur: clearBlur,
    clearBlurEdge: clearBlurEdge,
    refraction: refraction ?? this.refraction,
    bend: bend ?? this.bend,
    bendDepth: bendDepth,
    bendCurve: bendCurve,
    dispersion: dispersion ?? this.dispersion,
    magnify: magnify,
    light: light ?? this.light,
    rim: rim,
    rimWidth: rimWidth,
    bevel: bevel,
    fresnel: fresnel,
    inner: inner,
    reflection: reflection,
    caustic: caustic,
    mirror: mirror ?? this.mirror,
    shadow: shadow ?? this.shadow,
    shadowSoftness: shadowSoftness,
    shadowOffset: shadowOffset,
    shadowFlush: shadowFlush,
  );

  LiquidGlassStyle scale(double t) {
    final amount = t.clamp(0.0, 1.0);
    return copyWith(
      tint: tint * amount,
      blur: blur * amount,
      refraction: refraction * amount,
      light: light * amount,
      shadow: shadow * amount,
    );
  }

  static LiquidGlassStyle lerp(
    LiquidGlassStyle a,
    LiquidGlassStyle b,
    double t,
  ) {
    if (t <= 0) {
      return a;
    }
    if (t >= 1) {
      return b;
    }
    double mix(double x, double y) => _lerp(x, y, t);
    return LiquidGlassStyle(
      surface: Color.lerp(a.surface, b.surface, t)!,
      dark: b.dark,
      tinted: a.tinted == null || b.tinted == null
          ? (t < 0.5 ? a.tinted : b.tinted)
          : Color.lerp(a.tinted, b.tinted, t),
      tint: mix(a.tint, b.tint),
      blur: mix(a.blur, b.blur),
      tintColor: t < 0.5 ? a.tintColor : b.tintColor,
      borderColor: Color.lerp(a.borderColor, b.borderColor, t)!,
      borderAlpha: mix(a.borderAlpha, b.borderAlpha),
      borderWidth: mix(a.borderWidth, b.borderWidth),
      outlineColor: Color.lerp(a.outlineColor, b.outlineColor, t)!,
      outlineAlpha: mix(a.outlineAlpha, b.outlineAlpha),
      outlineWidth: mix(a.outlineWidth, b.outlineWidth),
      frostMix: mix(a.frostMix, b.frostMix),
      frostEdge: mix(a.frostEdge, b.frostEdge),
      saturation: mix(a.saturation, b.saturation),
      clearBlur: mix(a.clearBlur, b.clearBlur),
      clearBlurEdge: mix(a.clearBlurEdge, b.clearBlurEdge),
      refraction: mix(a.refraction, b.refraction),
      bend: t < 0.5 ? a.bend : b.bend,
      bendDepth: mix(a.bendDepth, b.bendDepth),
      bendCurve: mix(a.bendCurve, b.bendCurve),
      dispersion: mix(a.dispersion, b.dispersion),
      magnify: mix(a.magnify, b.magnify),
      light: mix(a.light, b.light),
      rim: mix(a.rim, b.rim),
      rimWidth: mix(a.rimWidth, b.rimWidth),
      bevel: mix(a.bevel, b.bevel),
      fresnel: mix(a.fresnel, b.fresnel),
      inner: mix(a.inner, b.inner),
      reflection: mix(a.reflection, b.reflection),
      caustic: mix(a.caustic, b.caustic),
      mirror: mix(a.mirror, b.mirror),
      shadow: mix(a.shadow, b.shadow),
      shadowSoftness: mix(a.shadowSoftness, b.shadowSoftness),
      shadowOffset: mix(a.shadowOffset, b.shadowOffset),
      shadowFlush: t < 0.5 ? a.shadowFlush : b.shadowFlush,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LiquidGlassStyle &&
      other.surface == surface &&
      other.dark == dark &&
      other.tinted == tinted &&
      other.tint == tint &&
      other.blur == blur &&
      other.tintColor == tintColor &&
      other.borderAlpha == borderAlpha &&
      other.outlineAlpha == outlineAlpha &&
      other.refraction == refraction &&
      other.light == light &&
      other.shadow == shadow &&
      other.bend == bend &&
      other.mirror == mirror &&
      other.dispersion == dispersion;

  @override
  int get hashCode => Object.hash(
    surface,
    dark,
    tinted,
    tint,
    blur,
    tintColor,
    borderAlpha,
    outlineAlpha,
    refraction,
    light,
    shadow,
    bend,
    mirror,
    dispersion,
  );
}

bool _isDark(ColorScheme colorScheme) =>
    colorScheme.brightness == Brightness.dark;

/// The dark line on the very edge of a menu's or an alert's glass: the kit's
/// outline, which these surfaces draw at this opacity.
@immutable
class LiquidGlassRim {
  const LiquidGlassRim({required this.side});

  factory LiquidGlassRim.alert(ColorScheme colorScheme) =>
      LiquidGlassRim(side: _isDark(colorScheme) ? 0.17 : 0.08);

  factory LiquidGlassRim.menu(ColorScheme colorScheme) =>
      LiquidGlassRim(side: _isDark(colorScheme) ? 0.17 : 0.06);

  final double side;

  LiquidGlassRim scale(double t) =>
      LiquidGlassRim(side: side * t.clamp(0.0, 1.0));

  @override
  bool operator ==(Object other) =>
      other is LiquidGlassRim && other.side == side;

  @override
  int get hashCode => side.hashCode;
}

/// Light let into a pane at one point (GLOW): [strength] of a press at
/// [center], reaching [reach], in the pane's coordinates.
@immutable
class LiquidGlassGlow {
  const LiquidGlassGlow({
    required this.center,
    required this.reach,
    required this.strength,
  });

  static const none = LiquidGlassGlow(
    center: Offset.zero,
    reach: 1,
    strength: 0,
  );

  final Offset center;
  final double reach;
  final double strength;

  @override
  bool operator ==(Object other) =>
      other is LiquidGlassGlow &&
      other.center == center &&
      other.reach == reach &&
      other.strength == strength;

  @override
  int get hashCode => Object.hash(center, reach, strength);
}

sealed class LiquidGlassShape {
  const LiquidGlassShape();
}

/// A rounded box, each corner with its own radius (GlassLens.corners).
final class LiquidGlassCorners extends LiquidGlassShape {
  const LiquidGlassCorners(this.radius);

  LiquidGlassCorners.circular(double radius)
    : radius = BorderRadius.circular(radius);

  final BorderRadius radius;
}

/// Pills laid out from the pane's top left. Each pill melts into the one
/// before it with the kit's smooth union, [blends] dp soft (one fewer than the
/// pills; 0 or left out keeps two apart), so a row flows together as one
/// body of glass where two come close.
final class LiquidGlassPills extends LiquidGlassShape {
  const LiquidGlassPills(this.pills, {this.blends = const []});

  final List<Rect> pills;
  final List<double> blends;
}

/// An iOS 27 menu's or alert's, measured over white below, above and beside
/// it: one wide shadow, glass or not.
List<BoxShadow> menuShadows(ColorScheme colorScheme, [double depth = 1]) {
  final strength = colorScheme.brightness == Brightness.dark ? 1.5 : 1.0;
  return [
    BoxShadow(
      color: colorScheme.shadow.withValues(alpha: 0.118 * strength * depth),
      blurRadius: 29,
      offset: const Offset(0, 8),
    ),
  ];
}

Color glassFillOf(ColorScheme colorScheme) =>
    (colorScheme.brightness == Brightness.dark ? Colors.white : Colors.black)
        .withValues(alpha: 0.13);
