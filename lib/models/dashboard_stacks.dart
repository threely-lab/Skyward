import 'package:skyward/enum/enum.dart';

/// Gives every card its own place until the reader chooses to stack them.
List<List<DashboardWidget>> dashboardStacksOf(List<DashboardWidget> cards) => [
  for (final card in cards) [card],
];
