import 'package:skyward/ui/icons/app_glyphs.dart';
import 'package:skyward/ui/icons/glyph.dart';
import 'package:skyward/ui/icons/glyph_icon.dart';
import 'package:material_ui/material_ui.dart';

enum MenuTone {
  dashboard,
  proxies,
  config,
  search,
  mine,
  requests,
  connections,
  dns,
  resources,
  logs,
  settings,
  node,
  style,
  sort,
  layout,
  size,
  iconStyle,
  hideTimeout,
  group,
}

extension MenuToneStyle on MenuTone {
  Glyph get glyph => switch (this) {
    MenuTone.dashboard => AppGlyphs.dashboard,
    MenuTone.proxies => AppGlyphs.proxies,
    MenuTone.config => AppGlyphs.sliders,
    MenuTone.search => AppGlyphs.search,
    MenuTone.mine => AppGlyphs.account,
    MenuTone.requests => AppGlyphs.requests,
    MenuTone.connections => AppGlyphs.connections,
    MenuTone.dns => AppGlyphs.dns,
    MenuTone.resources => AppGlyphs.resources,
    MenuTone.logs => AppGlyphs.logs,
    MenuTone.settings => AppGlyphs.settings,
    MenuTone.node => AppGlyphs.proxies,
    MenuTone.style => AppGlyphs.palette,
    MenuTone.sort => AppGlyphs.sort,
    MenuTone.layout => AppGlyphs.dashboard,
    MenuTone.size => AppGlyphs.textSize,
    MenuTone.iconStyle => AppGlyphs.iconTile,
    MenuTone.hideTimeout => AppGlyphs.eyeOff,
    MenuTone.group => AppGlyphs.layers,
  };
}

class MaterialMenuIcon extends StatelessWidget {
  const MaterialMenuIcon(this.tone, {super.key, this.size = 24});

  final MenuTone tone;
  final double size;

  @override
  Widget build(BuildContext context) {
    return GlyphIcon(
      tone.glyph,
      size: size,
      fill: 0,
      color: Theme.of(context).colorScheme.onSurface,
    );
  }
}

/// The leading slot a row gives its mark, with a large ink-coloured symbol.
class MaterialMenuWell extends StatelessWidget {
  const MaterialMenuWell(
    this.tone, {
    super.key,
    this.side = 40,
    this.size = 28,
  });

  final MenuTone tone;
  final double side;
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: side,
      child: Center(child: MaterialMenuIcon(tone, size: size)),
    );
  }
}
