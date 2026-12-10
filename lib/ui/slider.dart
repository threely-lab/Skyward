import 'package:skyward/ui/liquid_glass/liquid_glass.dart';
import 'package:skyward/ui/theme.dart';
import 'package:material_ui/material_ui.dart';

/// The app's slider: the kit's glass slider on Liquid Glass, Material's
/// otherwise.
class CommonSlider extends StatelessWidget {
  const CommonSlider({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.onChangeEnd,
    this.divisions,
    this.label,
    this.semanticLabel,
  });

  final double value;
  final double min;
  final double max;
  final int? divisions;
  final String? label;
  final String? semanticLabel;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;

  @override
  Widget build(BuildContext context) {
    if (LiquidGlassScope.of(context)) {
      return GlassSlider(
        value: value,
        min: min,
        max: max,
        divisions: divisions,
        color: Theme.of(context).colorScheme.primary,
        semanticLabel: semanticLabel,
        onChanged: onChanged,
        onChangeEnd: onChangeEnd,
      );
    }
    return SliderTheme(
      data: SliderDefaultsM3(context),
      child: Semantics(
        label: semanticLabel,
        child: Slider(
          padding: EdgeInsets.zero,
          min: min,
          max: max,
          divisions: divisions,
          value: value,
          label: label,
          onChanged: onChanged,
          onChangeEnd: onChangeEnd,
        ),
      ),
    );
  }
}
