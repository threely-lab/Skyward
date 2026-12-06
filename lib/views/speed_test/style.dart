import 'package:skyward/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

/// The speed test's quiet, warm palette. Kept in one place so the gauge,
/// result tiles, scenario cards and button cannot drift apart.
abstract final class SpeedColors {
  static const page = Color(0xFFF4F2EC);
  static const card = Color(0xFFFFFFFF);
  static const accent = Color(0xFFB38F00);
  static const onAccent = Color(0xFF1F1B10);
  static const ink = Color(0xFF1F1B10);
  static const muted = Color(0xFF6B6450);
  static const track = Color(0xFFE8E3D7);
  static const line = Color(0xFFDED9CC);
}

/// Shared type roles for the page, so sizes and ink stay consistent.
abstract final class SpeedType {
  static TextStyle barTitle(BuildContext context) => AppTextStyle.custom(
    context,
    size: 22,
    leading: 28,
    weight: FontWeight.w700,
  ).copyWith(color: SpeedColors.ink);

  static TextStyle gaugeValue(BuildContext context) => AppTextStyle.custom(
    context,
    size: 40,
    leading: 44,
    weight: FontWeight.w300,
  ).copyWith(color: SpeedColors.ink);

  static TextStyle headline(BuildContext context) => AppTextStyle.subheadline
      .of(context, emphasized: true)
      .copyWith(color: SpeedColors.ink);

  static TextStyle value(BuildContext context) => AppTextStyle.subheadline
      .of(context, emphasized: true)
      .copyWith(color: SpeedColors.ink);

  static TextStyle label(BuildContext context) =>
      AppTextStyle.caption1.of(context).copyWith(color: SpeedColors.muted);

  static TextStyle small(BuildContext context) =>
      AppTextStyle.caption2.of(context).copyWith(color: SpeedColors.muted);

  static TextStyle tick(BuildContext context) =>
      AppTextStyle.caption2.of(context).copyWith(color: SpeedColors.muted);
}
