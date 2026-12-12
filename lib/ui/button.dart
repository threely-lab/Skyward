import 'package:skyward/ui/context.dart';
import 'package:skyward/ui/icons/icons.dart';
import 'package:skyward/ui/inherited.dart';
import 'package:skyward/ui/metrics.dart';
import 'package:skyward/ui/shape.dart';
import 'package:skyward/ui/surface.dart';
import 'package:material_ui/material_ui.dart';

import 'card.dart';
import 'goo.dart';
import 'navigation_dock.dart';

class MoreActionButton extends StatelessWidget {
  final VoidCallback? onPressed;
  final String label;
  final Widget? trailing;

  const MoreActionButton({
    super.key,
    this.onPressed,
    required this.label,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: CommonCard(
        radius: AppCorner.xl,
        onPressed: onPressed,
        child: ListTile(
          minTileHeight: listRowMinHeight,
          minVerticalPadding: listRowVerticalPadding,
          titleTextStyle: context.listTitleStyle,
          contentPadding: const EdgeInsets.symmetric(horizontal: 16),
          title: Text(label),
          trailing:
              trailing ?? const GlyphIcon(AppGlyphs.chevronForward, size: 18),
        ),
      ),
    );
  }
}

enum TonalButtonSize {
  bar(button: 44, icon: 24),
  docked(button: BottomInsetScope.dockedSearchHeight, icon: 24),
  section(button: 36, icon: 20),
  compact(button: 32, icon: 20);

  const TonalButtonSize({required this.button, required this.icon});

  final double button;
  final double icon;
}

/// Buttons sharing one filled pill, which answers a press on any of them as a
/// single button does.
class TonalButtonGroup extends StatelessWidget {
  const TonalButtonGroup({
    super.key,
    this.size = TonalButtonSize.bar,
    required this.children,
  });

  final TonalButtonSize size;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final buttons = TonalButtonTheme(
      grouped: true,
      marksHover: children.length > 1,
      size: size,
      child: Row(mainAxisSize: MainAxisSize.min, children: children),
    );
    if (GooSurface.of(context)) {
      return ElasticPress(child: GooPane(child: buttons));
    }
    return ElasticPress(
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: context.raisedSurfaceLevel.colorOf(colorScheme),
          shape: AppShape.full,
        ),
        child: buttons,
      ),
    );
  }
}

/// A labelled button on the fill of a [TonalButtonGroup], for an action that
/// is not the one a screen is for.
class TonalButton extends StatelessWidget {
  const TonalButton({
    super.key,
    this.size = TonalButtonSize.section,
    this.glyph,
    required this.label,
    required this.onPressed,
  });

  final TonalButtonSize size;
  final Glyph? glyph;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final glyph = this.glyph;
    final label = Text(this.label);
    return ElasticPress(
      enabled: onPressed != null,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: context.raisedSurfaceLevel.colorOf(context.colorScheme),
          shape: AppShape.full,
        ),
        child: TonalButtonTheme(
          grouped: true,
          size: size,
          child: glyph == null
              ? FilledButton(onPressed: onPressed, child: label)
              : FilledButton.icon(
                  onPressed: onPressed,
                  icon: GlyphIcon(glyph, fill: 1),
                  label: label,
                ),
        ),
      ),
    );
  }
}

/// Fills every button below and, as iOS does, leaves a press to the swell of
/// [ElasticPress]; inside a [TonalButtonGroup] the group is filled. Under a
/// [GooSurface], an icon button stands on one pane of the shared fill.
class TonalButtonTheme extends StatelessWidget {
  const TonalButtonTheme({
    super.key,
    this.grouped = false,
    this.marksHover = false,
    this.size = TonalButtonSize.bar,
    required this.child,
  });

  final bool grouped;

  /// Marks the button under a pointer, as the dock marks its destination.
  final bool marksHover;
  final TonalButtonSize size;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final goo = !grouped && GooSurface.of(context);
    final fill = grouped || goo
        ? Colors.transparent
        : context.raisedSurfaceLevel.colorOf(colorScheme);
    final foreground = colorScheme.onSurface;
    final disabledForeground = foreground.withValues(alpha: 0.38);
    ButtonStyle feedback(ButtonStyle? pane, {required bool standsOff}) {
      final behind = pane?.backgroundBuilder;
      return ButtonStyle(
        splashFactory: NoSplash.splashFactory,
        overlayColor: WidgetStateProperty<Color?>.fromMap({
          WidgetState.pressed: Colors.transparent,
          WidgetState.hovered: marksHover
              ? foreground.withValues(alpha: 0.08)
              : Colors.transparent,
          WidgetState.any: Colors.transparent,
        }),
        backgroundColor: pane?.backgroundColor,
        backgroundBuilder: (context, states, child) => ElasticHover(
          child: behind == null ? child! : behind(context, states, child),
        ),
      ).merge(focusRingStyle(colorScheme, standsOff: standsOff));
    }

    final iconPane = goo ? GooSurface.buttonStyle : null;
    // A lone filled button is primary and would hide a ring on its edge; an
    // icon button's raised fill does not, so its ring stays inside, as it did
    // before the icon buttons lost their glass.
    final filledFeedback = feedback(null, standsOff: !grouped);
    final themed = IconButtonTheme(
      data: IconButtonThemeData(
        style: feedback(iconPane, standsOff: false).merge(
          IconButton.styleFrom(
            backgroundColor: fill,
            foregroundColor: foreground,
            disabledBackgroundColor: fill,
            disabledForegroundColor: disabledForeground,
            fixedSize: Size.square(size.button),
            minimumSize: Size.square(size.button),
            padding: EdgeInsets.zero,
            iconSize: size.icon,
            visualDensity: VisualDensity.standard,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ),
      ),
      child: FilledButtonTheme(
        data: FilledButtonThemeData(
          style: filledFeedback.merge(
            FilledButton.styleFrom(
              backgroundColor: grouped ? fill : null,
              foregroundColor: grouped ? foreground : null,
              disabledBackgroundColor: grouped ? fill : null,
              disabledForegroundColor: grouped ? disabledForeground : null,
              minimumSize: Size.square(size.button),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              shape: AppShape.full,
              visualDensity: VisualDensity.standard,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
        ),
        child: IconTheme.merge(
          data: const IconThemeData(fill: 1),
          child: child,
        ),
      ),
    );
    return themed;
  }
}
