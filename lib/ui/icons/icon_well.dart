import 'package:skyward/ui/icons/glyph.dart';
import 'package:skyward/ui/icons/glyph_icon.dart';
import 'package:skyward/ui/shape.dart';
import 'package:material_ui/material_ui.dart';

/// MIUI-style full-colour accents, matching the dashboard card badges:
/// one saturated hue per row on a rounded tile with a white glyph, so the
/// Mine page and every settings page lead with the same coloured marks
/// as the home cards instead of plain black-and-white line icons.
const _iconPalette = [
  Color(0xFF0A84FF),
  Color(0xFF00B578),
  Color(0xFFFF6700),
  Color(0xFF7D5CFF),
  Color(0xFF00B8A9),
  Color(0xFFFF4D7E),
];

/// A row's leading mark: a white line symbol on a full-colour rounded
/// tile. The hue is stable per glyph shape so a row keeps its colour
/// across rebuilds; [color] pins a specific hue where a page wants one.
class IconWell extends StatelessWidget {
  const IconWell(
    this.glyph, {
    super.key,
    this.side = 40,
    this.glyphSize = 24,
    this.shape = AppShape.md,
    this.color,
  });

  final Glyph glyph;
  final double side;
  final double glyphSize;
  final Color? color;

  /// A 40 dp well takes [AppShape.md], as the about page's links set it.
  final ShapeBorder shape;

  Color get _tileColor =>
      color ??
      _iconPalette[Object.hashAll(
            glyph.shapes.map((shape) => shape.runtimeType),
          ).abs() %
          _iconPalette.length];

  @override
  Widget build(BuildContext context) {
    final tile = side * 0.8;
    return Container(
      width: side,
      height: side,
      alignment: Alignment.center,
      child: Container(
        width: tile,
        height: tile,
        alignment: Alignment.center,
        decoration: ShapeDecoration(color: _tileColor, shape: shape),
        child: GlyphIcon(
          glyph,
          size: glyphSize * 0.8,
          color: const Color(0xFFFFFFFF),
        ),
      ),
    );
  }
}
