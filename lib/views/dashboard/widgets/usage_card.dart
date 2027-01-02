import 'dart:math' as math;

import 'package:skyward/common/common.dart';
import 'package:skyward/enum/enum.dart';
import 'package:skyward/models/models.dart';
import 'package:skyward/providers/providers.dart';
import 'package:skyward/ui/icons/icons.dart';
import 'package:skyward/ui/ui.dart';
import 'package:skyward/views/dashboard/style.dart';
import 'package:skyward/views/dashboard/widgets/card.dart';
import 'package:skyward/views/dashboard/widgets/ad_block_hits_sheet.dart';
import 'package:skyward/views/dashboard/widgets/app_usage_sheet.dart';
import 'package:skyward/views/traffic_statistics/traffic_statistics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

enum _UsageTab { traffic, app, blocked }

/// One card for traffic, per-app usage and ad-block hits, with a segmented
/// switch. The figure belongs to the selected tab and opens that tab's full
/// view. Ad-block hits live here rather than in a card of their own: adding a
/// fourth stats card would only recreate the duplicate-card problem.
class UsageCard extends ConsumerStatefulWidget {
  const UsageCard({super.key});

  @override
  ConsumerState<UsageCard> createState() => _UsageCardState();
}

class _UsageCardState extends ConsumerState<UsageCard> {
  _UsageTab _tab = _UsageTab.traffic;

  String _figureFor(_UsageTab tab) {
    switch (tab) {
      case _UsageTab.traffic:
        final stats = ref.watch(
          trafficStatisticsProvider(TrafficPeriod.day, TrafficRankKind.domain),
        );
        final total = stats.value;
        return total == null
            ? '—'
            : (total.totalUpload + total.totalDownload).traffic.show;
      case _UsageTab.app:
        final stats = ref.watch(appUsageProvider(AppUsagePeriod.today));
        final total = stats.value;
        return total == null
            ? '—'
            : (total.totalUpload + total.totalDownload).traffic.show;
      case _UsageTab.blocked:
        final blocked = ref.watch(adBlockHitListProvider).value;
        if (blocked == null) return '—';
        return '${blocked.fold<int>(0, (sum, hit) => sum + hit.hits)}';
    }
  }

  void _open() {
    switch (_tab) {
      case _UsageTab.traffic:
        BaseNavigator.push(context, const TrafficStatisticsView());
      case _UsageTab.app:
        showSheet(context: context, builder: (_) => const AppUsageSheet());
      case _UsageTab.blocked:
        showSheet(context: context, builder: (_) => const AdBlockHitsSheet());
    }
  }

  @override
  Widget build(BuildContext context) {
    final figure = _figureFor(_tab);
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    final label = switch (_tab) {
      _UsageTab.traffic => context.appLocalizations.trafficUsage,
      _UsageTab.app => context.appLocalizations.usageStats,
      _UsageTab.blocked => zh ? '广告拦截' : 'Ads blocked',
    };
    final caption = switch (_tab) {
      _UsageTab.traffic || _UsageTab.app => context.appLocalizations.today,
      _UsageTab.blocked => () {
        final blocked = ref.watch(adBlockHitListProvider).value;
        return blocked == null
            ? (zh ? '近 7 天' : 'Last 7 days')
            : (zh
                  ? '近 7 天 · ${blocked.length} 个域名'
                  : 'Last 7 days · ${blocked.length} domains');
      }(),
    };
    return DashboardCard(
      semanticLabel: label,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DashboardCardHeader(
            glyph: switch (_tab) {
              _UsageTab.traffic => AppGlyphs.connections,
              _UsageTab.app => AppGlyphs.dataUsage,
              _UsageTab.blocked => AppGlyphs.block,
            },
            title: label,
          ),
          const SizedBox(height: 10),
          // The card is a pure-white surface in light mode. Tell controls
          // inside it that they sit on a card so raised surfaces pick the
          // next, grey level -- otherwise the segmented control's capsule
          // track resolves to the same white as the card and disappears.
          SurfaceScope(
            level: SurfaceLevel.card,
            child: SegmentedControl<_UsageTab>(
              segments: [
                (_UsageTab.traffic, context.appLocalizations.trafficUsage),
                (_UsageTab.app, context.appLocalizations.usageStats),
                (_UsageTab.blocked, zh ? '广告拦截' : 'Ads blocked'),
              ],
              value: _tab,
              onChanged: (v) => setState(() => _tab = v),
            ),
          ),
          const SizedBox(height: 12),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _open,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Text(
                      figure,
                      style: DashboardText.figure(context, AppTextStyle.title1),
                    ),
                    const Spacer(),
                    GlyphIcon(
                      AppGlyphs.chevronForward,
                      size: 20,
                      color: context.colorScheme.onSurfaceVariant,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(caption, style: DashboardText.label(context)),
                const SizedBox(height: 14),
                _UsageChart(tab: _tab),
              ],
            ),
          ),
        ],
      ),
    );
  }
}


/// The chart under the figure, one shape per tab: hourly bars for traffic,
/// ranked share bars for apps and blocked domains. Only the common view —
/// the full lists stay behind the tap.
class _UsageChart extends ConsumerWidget {
  const _UsageChart({required this.tab});

  final _UsageTab tab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    switch (tab) {
      case _UsageTab.traffic:
        final stats = ref
            .watch(
              trafficStatisticsProvider(
                TrafficPeriod.day,
                TrafficRankKind.domain,
              ),
            )
            .value;
        final trend = stats?.trend ?? const [];
        if (trend.isEmpty) return const _EmptyChart();
        final peak = trend.fold<int>(
          1,
          (m, point) => math.max(m, point.download + point.upload),
        );
        return SizedBox(
          height: 72,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            spacing: 3,
            children: [
              for (final point in trend)
                Expanded(
                  child: _TrendBar(
                    download: point.download / peak,
                    upload: point.upload / peak,
                  ),
                ),
            ],
          ),
        );
      case _UsageTab.app:
        final usage = ref.watch(appUsageProvider(AppUsagePeriod.today)).value;
        final apps = (usage?.apps ?? const []).take(4).toList();
        if (apps.isEmpty) return const _EmptyChart();
        return _RankBars(
          rows: [
            for (final app in apps)
              (
                app.label,
                app.percent,
                (app.upload + app.download).traffic.show,
              ),
          ],
        );
      case _UsageTab.blocked:
        final blocked = ref.watch(adBlockHitListProvider).value ?? const [];
        if (blocked.isEmpty) return const _EmptyChart();
        final peak = blocked.fold<int>(1, (m, hit) => math.max(m, hit.hits));
        return _RankBars(
          rows: [
            for (final hit in blocked.take(4))
              (hit.domain, hit.hits / peak, '${hit.hits}'),
          ],
        );
    }
  }
}

class _TrendBar extends StatelessWidget {
  const _TrendBar({required this.download, required this.upload});

  final double download;
  final double upload;

  @override
  Widget build(BuildContext context) {
    final total = (download + upload).clamp(0.04, 1.0);
    final downShare = download + upload == 0
        ? 0.5
        : download / (download + upload);
    return FractionallySizedBox(
      heightFactor: total,
      alignment: Alignment.bottomCenter,
      child: Column(
        children: [
          Expanded(
            flex: ((1 - downShare) * 100).round().clamp(1, 99),
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: DashboardColors.miuiOrange.withValues(alpha: 0.85),
                shape: AppShape.vertical(top: 4),
              ),
              child: const SizedBox.expand(),
            ),
          ),
          Expanded(
            flex: (downShare * 100).round().clamp(1, 99),
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: DashboardColors.miuiBlue,
                shape: AppShape.vertical(bottom: 4),
              ),
              child: const SizedBox.expand(),
            ),
          ),
        ],
      ),
    );
  }
}

class _RankBars extends StatelessWidget {
  const _RankBars({required this.rows});

  final List<(String, double, String)> rows;

  @override
  Widget build(BuildContext context) {
    final palette = DashboardColors.chartPalette;
    return Column(
      spacing: 10,
      children: [
        for (var i = 0; i < rows.length; i++)
          Row(
            spacing: 10,
            children: [
              SizedBox(
                width: 92,
                child: Text(
                  rows[i].$1,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DashboardText.label(
                    context,
                    color: context.colorScheme.onSurface,
                  ),
                ),
              ),
              Expanded(
                child: ClipPath(
                  clipper: ShapeBorderClipper(shape: AppShape.full),
                  child: LinearProgressIndicator(
                    value: rows[i].$2.clamp(0.03, 1.0),
                    minHeight: 8,
                    backgroundColor: DashboardColors.of(context).tone,
                    color: palette[i % palette.length],
                  ),
                ),
              ),
              SizedBox(
                width: 64,
                child: Text(
                  rows[i].$3,
                  maxLines: 1,
                  textAlign: TextAlign.end,
                  style: DashboardText.label(context),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

class _EmptyChart extends StatelessWidget {
  const _EmptyChart();

  @override
  Widget build(BuildContext context) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    return SizedBox(
      height: 56,
      child: Center(
        child: Text(
          zh ? '暂无数据' : 'No data yet',
          style: DashboardText.label(context),
        ),
      ),
    );
  }
}
