import 'package:skyward/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

/// Shared type roles for the page, so sizes and ink stay consistent.
abstract final class SpeedType {
  static TextStyle gaugeValue(BuildContext context) =>
      AppTextStyle.custom(
        context,
        size: 44,
        leading: 48,
        weight: FontWeight.w600,
      ).copyWith(
        color: context.colorScheme.onSurface,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  static TextStyle headline(BuildContext context) => AppTextStyle.subheadline
      .of(context, emphasized: true)
      .copyWith(color: context.colorScheme.onSurface);

  static TextStyle label(BuildContext context) => AppTextStyle.caption1
      .of(context)
      .copyWith(color: context.colorScheme.onSurfaceVariant);

  static TextStyle small(BuildContext context) => AppTextStyle.caption2
      .of(context)
      .copyWith(color: context.colorScheme.onSurfaceVariant);
}
