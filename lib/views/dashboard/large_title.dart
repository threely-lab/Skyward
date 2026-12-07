import 'package:skyward/common/common.dart';
import 'package:skyward/enum/enum.dart';
import 'package:skyward/providers/providers.dart';
import 'package:skyward/ui/ui.dart';
import 'package:skyward/views/dashboard/style.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

class DashboardStatusLine extends ConsumerWidget {
  const DashboardStatusLine({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appLocalizations = context.appLocalizations;
    final colorScheme = context.colorScheme;
    final colors = DashboardColors.of(context);
    final status = ref.watch(coreStatusProvider);
    final runTime = ref.watch(runTimeProvider);
    final suspended = runTime != null && ref.watch(suspendProvider);
    final connected =
        status == CoreStatus.connected && runTime != null && !suspended;

    final (String label, Color tone) = switch ((status, runTime, suspended)) {
      (_, null, _) => (
        appLocalizations.notRunning,
        colorScheme.onSurfaceVariant,
      ),
      (CoreStatus.connected, _, true) => (
        appLocalizations.suspended,
        colors.warn,
      ),
      (CoreStatus.connected, _, false) => (
        appLocalizations.connected,
        colors.ok,
      ),
      (CoreStatus.connecting, _, _) => (
        appLocalizations.connecting,
        colors.warn,
      ),
      (CoreStatus.disconnected, _, _) => (
        appLocalizations.disconnected,
        colorScheme.onSurfaceVariant,
      ),
    };

    return Padding(
      padding: const EdgeInsetsDirectional.only(top: 10),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: tone, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyle.subheadline
                  .of(context)
                  .copyWith(color: colorScheme.onSurfaceVariant),
            ),
          ),
          if (connected) ...[
            const SizedBox(width: 8),
            Text(
              '·',
              style: AppTextStyle.subheadline
                  .of(context)
                  .copyWith(color: colorScheme.onSurfaceVariant),
            ),
            const SizedBox(width: 8),
            Text(
              getTimeText(runTime),
              style: DashboardText.value(
                context,
                AppTextStyle.subheadline,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
