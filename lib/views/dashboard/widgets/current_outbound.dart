import 'dart:async';
import 'dart:ui' show clampDouble, lerpDouble;

import 'package:skyward/common/common.dart';
import 'package:skyward/common/service_probe.dart';
import 'package:skyward/enum/enum.dart';
import 'package:skyward/features/features.dart';
import 'package:skyward/features/ip_quality/labels.dart';
import 'package:skyward/models/models.dart';
import 'package:skyward/providers/ip_quality.dart';
import 'package:skyward/providers/outbound_ip.dart';
import 'package:skyward/providers/providers.dart';
import 'package:skyward/providers/routed_probe.dart';
import 'package:skyward/ui/icons/icons.dart';
import 'package:skyward/views/dashboard/layout.dart';
import 'package:skyward/views/dashboard/probe_start_hold.dart';
import 'package:skyward/views/dashboard/style.dart';
import 'package:skyward/widgets/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_new_shapes/material_new_shapes.dart' hide Cubic;
import 'package:material_ui/material_ui.dart';

import 'card.dart';
import 'exit_flag_globe.dart';
import 'traffic.dart';

const _builtinOutbounds = {'DIRECT', 'REJECT', 'REJECT-DROP', 'PASS'};

bool isBuiltinOutbound(String name) => _builtinOutbounds.contains(name);

const ipMask = '*****';

/// A desktop status card this wide has room for its details beside the address
/// rather than under it. Below it the address still holds the width on its own.
const _detailsAsideMinWidth = 620.0;

/// The details keep a width of their own: a long organization name would
/// otherwise take the address's room instead of wrapping in its own column.
const _detailsAsideMaxWidth = 168.0;

/// The address the proxied traffic leaves by, next to the start button.
class CurrentOutboundCard extends ConsumerStatefulWidget {
  const CurrentOutboundCard({super.key});

  @override
  ConsumerState<CurrentOutboundCard> createState() =>
      _CurrentOutboundCardState();
}

class _CurrentOutboundCardState extends ConsumerState<CurrentOutboundCard>
    with ProbeStartHold<CurrentOutboundCard> {
  late final OutboundIpProbe _probe;

  /// The last address shown, kept across a recheck so a long background's
  /// revalidation dims the row instead of blanking it.
  IpInfo? _lastIp;

  @override
  void initState() {
    super.initState();
    _probe = ref.read(outboundIpProbeProvider.notifier)..watch(routedOutbound);
  }

  @override
  void dispose() {
    _probe.unwatch(routedOutbound);
    super.dispose();
  }

  void _refresh(String? ip) {
    _probe.refresh(const [routedOutbound]);
    if (ip != null && ref.read(ipQualityProvider(ip)).hasError) {
      ref.invalidate(ipQualityProvider(ip));
    }
  }

  @override
  Widget build(BuildContext context) {
    final density = DashboardDensityScope.of(context);
    final hasProfile = ref.watch(
      profilesProvider.select((state) => state.isNotEmpty),
    );
    final isStart = ref.watch(isStartProvider);
    final suspended = isStart && ref.watch(suspendProvider);
    final entry = ref.watch(
      outboundIpProbeProvider.select((state) => state.entryOf(routedOutbound)),
    );
    final ipInfo = entry.value;
    if (ipInfo != null) {
      _lastIp = ipInfo;
    }
    // A recheck (the route moved under a long background, say) drops the
    // answer while it asks again; hold the last address on screen, dimmed,
    // and swap it only once the new answer lands.
    final rechecking = entry.phase == ProbePhase.probing && ipInfo == null;
    final shown = ipInfo ?? (rechecking ? _lastIp : null);
    final stale = rechecking && shown != null;
    final phase = shownPhase(entry);
    final failed = phase == ProbePhase.failed && shown == null;
    final qualityState = shown == null
        ? null
        : ref.watch(ipQualityProvider(shown.ip));
    final quality = qualityState?.value;
    final qualityLoading =
        qualityState != null && quality == null && qualityState.isLoading;
    final loading = shown == null ? !failed : qualityLoading;
    final metrics = _OutboundMetrics.of(density);
    final appLocalizations = context.appLocalizations;
    final (chipLabel, chipTone) = suspended
        ? (appLocalizations.suspended, DashboardChipTone.warn)
        : isStart
        ? (appLocalizations.running, DashboardChipTone.ok)
        : (appLocalizations.notRunning, DashboardChipTone.idle);
    final header = DashboardCardHeader(
      glyph: AppGlyphs.status,
      title: appLocalizations.status,
      leading: [DashboardChip(label: chipLabel, tone: chipTone, dot: isStart)],
    );
    // The profiles card answers which profile is active, so the status
    // card does not repeat its name here.
    final exitRow = _ExitRow(
      info: shown,
      stale: stale,
      failed: failed,
      loading: loading,
      checking: phase == ProbePhase.probing || qualityLoading,
      onRefresh: () => _refresh(shown?.ip),
      quality: quality,
      active: isStart,
      metrics: metrics,
      large: !density.isDesktop,
    );
    final cells = _Cells(
      quality: quality,
      info: shown,
      loading: loading,
      gap: metrics.cellGap,
    );
    final startToggle = SizedBox.square(
      dimension: metrics.buttonSlot,
      // The slot is wider than the button, so the button is centred inside it.
      // Handing the button the slot's tight width instead drew the circle
      // across it, which is an ellipse: the painter scales the unit circle by
      // each axis on its own.
      child: Center(
        child: _StartToggle(
          size: metrics.buttonSize,
          enabled: hasProfile,
          running: isStart,
          suspended: suspended,
        ),
      ),
    );
    // The phone has one status card, so the rates sit in its header, level
    // with the status, and the waveforms fill the card behind them. A
    // desktop card is a fixed tile that keeps the speed cards beside it,
    // so it does not repeat the backdrop here.
    final content = density.isDesktop
        ? LayoutBuilder(
            builder: (context, constraints) {
              // A status card two columns wide leaves a band of nothing
              // between the address and the start button. The details move
              // into it and stand as a column of their own, so a wide card is
              // read across rather than stacked in one corner; a narrow one
              // keeps them under the address, which is the only room it has.
              final beside = constraints.maxWidth >= _detailsAsideMinWidth;
              return Row(
                spacing: metrics.gap,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        header,
                        SizedBox(height: metrics.ipTop),
                        exitRow,
                        if (!beside) ...[const Spacer(), cells],
                      ],
                    ),
                  ),
                  if (beside)
                    ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: _detailsAsideMaxWidth,
                      ),
                      child: _Cells(
                        quality: quality,
                        info: shown,
                        loading: loading,
                        gap: metrics.cellGap,
                        vertical: true,
                      ),
                    ),
                  startToggle,
                ],
              );
            },
          )
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                spacing: 12,
                children: [
                  Expanded(child: header),
                  const _HeaderRates(),
                ],
              ),
              SizedBox(height: metrics.ipTop),
              Row(
                spacing: metrics.gap,
                children: [
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [exitRow, const SizedBox(height: 16), cells],
                    ),
                  ),
                  startToggle,
                ],
              ),
            ],
          );
    // Clash-style status card: no decorative shape behind the button. The
    // card is flat white, the address and the rates lead, and the
    // upload/download waveforms fill the card behind everything, as they
    // did before they were removed: faint, so the numbers stay readable,
    // and the desktop keeps its own speed cards instead of this backdrop.
    return DashboardCard(
      padding: EdgeInsets.zero,
      semanticLabel: appLocalizations.status,
      child: Stack(
        children: [
          if (!density.isDesktop)
            Positioned.fill(
              child: ClipPath(
                clipper: ShapeBorderClipper(
                  shape: AppShape.all(dashboardCardRadius(density)),
                  textDirection: Directionality.of(context),
                ),
                child: const _SpeedWaveform(),
              ),
            ),
          Padding(padding: metrics.padding, child: content),
        ],
      ),
    );
  }
}

/// The two charts, faint, behind everything the card shows. Watching the
/// traffic here keeps that repaint out of the card itself. Both directions
/// share the same SpeedChart the desktop speed cards use, so the newest
/// sample lands at the right edge and the wave travels left as time passes.
/// The two directions do not share a color here: upload used to be the
/// download color diluted to 45% over the card, so under the backdrop's
/// opacity both lines collapsed into the same pale orange and could not
/// be told apart. Download keeps the theme primary, upload takes the
/// theme tertiary, a different hue family, and the backdrop opacity is
/// raised from 0.16 to 0.32 so the hues survive on a white card without
/// overpowering the numbers above them.
class _SpeedWaveform extends ConsumerWidget {
  const _SpeedWaveform();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final traffics = ref.watch(trafficsProvider);
    return IgnorePointer(
      child: RepaintBoundary(
        child: Opacity(
          opacity: 0.32,
          child: Stack(
            children: [
              for (final direction in TrafficDirection.values)
                Positioned.fill(
                  child: SpeedChart(
                    direction: direction,
                    traffics: traffics,
                    color: direction == TrafficDirection.upload
                        ? context.colorScheme.tertiary
                        : null,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The two rates at the header's end, level with the status: the phone has no
/// room for a row of their own, and each keeps what it has carried. Clash
/// reads traffic as large figures, so these rates are one size up from the
/// old caption figures, with totals still in small gray.
class _HeaderRates extends ConsumerWidget {
  const _HeaderRates();

  static const _maxWidth = 150.0;

  /// Fixed box: the per-second numbers change the content's natural width,
  /// and a FittedBox under a max-width-only constraint rescales on every
  /// tick, moving the card's height and making the page jump. The box stays
  /// put now; long numbers still shrink inside it, they just never move it.
  /// Taller than the two lines' natural height so the usual case renders
  /// unscaled, centred on the right.
  static const _height = 38.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final traffics = ref.watch(trafficsProvider);
    final total = ref.watch(totalTrafficProvider);
    final latest = traffics.list.safeLast(const Traffic());
    final outline = context.colorScheme.outlineVariant;
    return SizedBox(
      width: _maxWidth,
      height: _height,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerEnd,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            _HeaderRate(
              direction: TrafficDirection.upload,
              latest: latest,
              total: total,
            ),
            Container(width: 0.5, height: 26, color: outline),
            _HeaderRate(
              direction: TrafficDirection.download,
              latest: latest,
              total: total,
            ),
          ],
        ),
      ),
    );
  }
}

class _HeaderRate extends StatelessWidget {
  const _HeaderRate({
    required this.direction,
    required this.latest,
    required this.total,
  });

  final TrafficDirection direction;
  final Traffic latest;
  final Traffic total;

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 1,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 3,
          children: [
            GlyphIcon(
              direction.glyph,
              size: 14,
              color: direction.glyphColorOf(context),
            ),
            Text(
              '${dashboardTraffic(direction.of(latest))}/s',
              maxLines: 1,
              style: DashboardText.figure(
                context,
                AppTextStyle.subheadline,
                color: context.colorScheme.onSurface,
              ),
            ),
          ],
        ),
        Text(
          appLocalizations.trafficTotal(dashboardTraffic(direction.of(total))),
          maxLines: 1,
          style: AppTextStyle.caption2
              .of(context)
              .toTabular
              .copyWith(color: context.colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _OutboundMetrics {
  const _OutboundMetrics({
    required this.padding,
    required this.gap,
    required this.ipTop,
    required this.cellGap,
    required this.badgeSize,
    required this.ip,
    required this.buttonSize,
    required this.buttonSlot,
  });

  factory _OutboundMetrics.of(DashboardDensity density) => switch (density) {
    DashboardDensity.standard => _OutboundMetrics(
      padding: dashboardCardPadding(density),
      gap: 16,
      ipTop: 10,
      cellGap: 28,
      badgeSize: 48,
      ip: AppTextStyle.largeTitle,
      buttonSize: 88,
      buttonSlot: 104,
    ),
    DashboardDensity.compact => _OutboundMetrics(
      padding: dashboardCardPadding(density),
      gap: 16,
      ipTop: 8,
      cellGap: 22,
      badgeSize: 40,
      ip: AppTextStyle.title1,
      buttonSize: 72,
      buttonSlot: 84,
    ),
    DashboardDensity.mobile => const _OutboundMetrics(
      padding: EdgeInsetsDirectional.fromSTEB(20, 18, 16, 18),
      gap: 10,
      ipTop: 12,
      cellGap: 24,
      badgeSize: 48,
      ip: AppTextStyle.title2,
      buttonSize: 64,
      buttonSlot: 64,
    ),
  };

  final EdgeInsetsGeometry padding;
  final double gap;
  final double ipTop;
  final double cellGap;
  final double badgeSize;
  final AppTextStyle ip;
  final double buttonSize;
  final double buttonSlot;
}

class _ExitRow extends StatelessWidget {
  const _ExitRow({
    required this.info,
    required this.stale,
    required this.failed,
    required this.loading,
    required this.checking,
    required this.onRefresh,
    required this.quality,
    required this.active,
    required this.metrics,
    required this.large,
  });

  final IpInfo? info;

  /// Showing the last address while a recheck runs, dimmed so it reads as
  /// provisional rather than as the current exit.
  final bool stale;
  final bool failed;
  final bool loading;
  final bool checking;
  final VoidCallback onRefresh;
  final IpQuality? quality;
  final bool active;
  final _OutboundMetrics metrics;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final color = active ? colorScheme.onSurface : colorScheme.onSurfaceVariant;
    final style = DashboardText.figure(
      context,
      metrics.ip,
      color: stale ? color.withValues(alpha: 0.45) : color,
    ).copyWith(letterSpacing: 0);
    final info = this.info;
    final appLocalizations = context.appLocalizations;
    final Widget ip = info != null
        ? Tooltip(
            message: appLocalizations.details(appLocalizations.outboundIp),
            child: FocusRing(
              shape: AppShape.xs,
              standsOff: true,
              child: InkWell(
                onTap: () =>
                    showIpQualitySheet(context, ip: info.ip, info: info),
                customBorder: AppShape.xs,
                hoverColor: Colors.transparent,
                splashColor: Colors.transparent,
                highlightColor: Colors.transparent,
                child: _IpText(ip: info.ip, style: style),
              ),
            ),
          )
        : failed
        ? Text(
            appLocalizations.serviceFailed,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style.copyWith(color: colorScheme.error),
          )
        : SkeletonText(width: 140, style: style);
    final code = info?.countryCode.trim().toLowerCase() ?? '';
    final validCode = RegExp(r'^[a-z]{2}$').hasMatch(code);
    final flag = info != null
        ? (validCode ? _CountryFlag(code) : const _UnknownFlag())
        : failed
        ? const _UnknownFlag()
        : const _AwaitedFlag();
    return Row(
      spacing: 12,
      children: [
        _CountryBadge(
          flag: flag,
          size: metrics.badgeSize,
          active: active,
          checking: checking,
          onRefresh: onRefresh,
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                height:
                    metrics.ip.leading * DashboardDensityScope.scaleOf(context),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: ip,
                ),
              ),
              const SizedBox(height: 4),
              if (failed)
                SizedBox(
                  height: _chipHeight(large),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      appLocalizations.tapIconToRetry,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: DashboardText.label(context),
                    ),
                  ),
                )
              else
                _IpChips(quality: quality, loading: loading, large: large),
            ],
          ),
        ),
      ],
    );
  }
}

class _IpText extends ConsumerWidget {
  const _IpText({required this.ip, required this.style});

  final String ip;
  final TextStyle style;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hideIp = ref.watch(
      appSettingProvider.select((state) => state.hideIp),
    );
    final text = hideIp ? ipMask : ip;
    if (!text.contains(':')) {
      return DashboardFitText(text, style: style);
    }
    // IPv6: start a notch smaller and let it shrink further, so the full
    // address fits on the line instead of being cut short. The size is off
    // the type scale, so it goes through AppTextStyle.custom.
    final base = style.fontSize;
    if (base == null) {
      return DashboardFitText(text, style: style, minScale: 0.45);
    }
    final size = base * 0.78;
    return DashboardFitText(
      text,
      style:
          AppTextStyle.custom(
            context,
            size: size,
            leading: style.height != null ? style.height! * size : size * 1.2,
            weight: style.fontWeight ?? FontWeight.w400,
          ).copyWith(
            color: style.color,
            fontFamily: style.fontFamily,
            fontStyle: style.fontStyle,
            letterSpacing: style.letterSpacing,
          ),
      minScale: 0.45,
    );
  }
}

double _chipHeight(bool large) => large ? 28 : 24;

const _chipSkeletonWidths = [48.0, 72.0];

class _IpChips extends StatelessWidget {
  const _IpChips({
    required this.quality,
    required this.loading,
    required this.large,
  });

  final IpQuality? quality;
  final bool loading;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final quality = this.quality;
    final height = _chipHeight(large);
    // Chips that do not fit wrap onto a clipped second line; the details
    // sheet still lists them all.
    return SizedBox(
      height: height,
      child: ClipRect(
        child: Wrap(
          spacing: 6,
          runSpacing: height,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: switch (quality) {
            final quality? => [
              Text(
                quality.type.label(context),
                maxLines: 1,
                style: DashboardText.label(context),
              ),
              DashboardChip(
                label:
                    '${context.appLocalizations.ipQualityShort} ${quality.level.label(context)}',
                tone: switch (quality.level) {
                  IpQualityLevel.good => DashboardChipTone.ok,
                  IpQualityLevel.normal ||
                  IpQualityLevel.unknown => DashboardChipTone.idle,
                  IpQualityLevel.risky => DashboardChipTone.warn,
                },
                large: large,
              ),
            ],
            null when loading => [
              for (final width in _chipSkeletonWidths)
                SkeletonPill(width: width, height: height),
            ],
            null => [
              Text(
                context.appLocalizations.ipTypeUnknown,
                maxLines: 1,
                style: DashboardText.label(context),
              ),
            ],
          },
        ),
      ),
    );
  }
}

const _fadePeriod = Duration(milliseconds: 1500);

sealed class _ExitFlag {
  const _ExitFlag();
}

class _AwaitedFlag extends _ExitFlag {
  const _AwaitedFlag();
}

class _CountryFlag extends _ExitFlag {
  _CountryFlag(String code) : code = code.toLowerCase();

  final String code;
}

class _UnknownFlag extends _ExitFlag {
  const _UnknownFlag();
}

sealed class _FlagChange {
  const _FlagChange(this.to);

  final String to;
}

class _FlagDrawing extends _FlagChange {
  const _FlagDrawing(super.to);
}

class _FlagPreparing extends _FlagChange {
  const _FlagPreparing(super.to, this.globe);

  final Future<FlagGlobe?> globe;
}

class _FlagTurning extends _FlagChange {
  const _FlagTurning(super.to, this.globe);

  final FlagGlobe globe;
}

/// The exit's country flag, which checks the exit again when tapped. It fades
/// while the exit is being checked, and a change of country turns the old
/// flag over like a small globe to reveal the new one.
class _CountryBadge extends StatefulWidget {
  const _CountryBadge({
    required this.flag,
    required this.size,
    required this.active,
    required this.checking,
    required this.onRefresh,
  });

  final _ExitFlag flag;
  final double size;
  final bool active;
  final bool checking;
  final VoidCallback onRefresh;

  @override
  State<_CountryBadge> createState() => _CountryBadgeState();
}

class _CountryBadgeState extends State<_CountryBadge>
    with TickerProviderStateMixin {
  // Above zero, or the incoming flag is not painted and so not rasterized.
  static const _primed = AlwaysStoppedAnimation(1 / 255);
  static const _fadeFloor = 0.4;

  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: _fadePeriod,
    value: 1,
  );

  late final AnimationController _swap =
      AnimationController(vsync: this, duration: GlobeMotion.duration)
        ..addStatusListener((status) {
          if (status.isCompleted) {
            setState(_land);
          }
        });

  String? _shown;
  _FlagChange? _change;
  var _drawn = false;

  @override
  void initState() {
    super.initState();
    if (widget.flag case _CountryFlag(:final code)) {
      _shown = code;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _pulse();
    if (context.disableAnimations && _change is _FlagTurning) {
      _land();
    }
  }

  @override
  void didUpdateWidget(_CountryBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.checking != widget.checking) {
      _pulse();
    }
    // A turn under way runs out first, or its half turned flag would jump.
    switch (widget.flag) {
      case _AwaitedFlag():
        if (_change is! _FlagTurning) {
          _change = null;
        }
      case _UnknownFlag():
        _swap.reset();
        _dropChange();
        _shown = null;
        _drawn = false;
      case _CountryFlag(:final code):
        if (_change is! _FlagTurning) {
          _take(code);
        }
    }
  }

  @override
  void dispose() {
    _dropChange();
    _swap.dispose();
    _fade.dispose();
    super.dispose();
  }

  void _pulse() {
    if (context.disableAnimations) {
      _fade.value = 1;
    } else if (widget.checking) {
      _fade.repeat(reverse: true, min: _fadeFloor, max: 1);
    } else {
      _fade.animateTo(1, duration: _fadePeriod * (1 - _fade.value));
    }
  }

  void _take(String code) {
    if (code == _shown) {
      _change = null;
    } else if (_shown == null || !_drawn) {
      _shown = code;
      _change = null;
      _drawn = false;
    } else if (code != _change?.to) {
      _change = _FlagDrawing(code);
    }
  }

  void _dropChange() {
    if (_change case _FlagTurning(:final globe)) {
      globe.dispose();
    }
    _change = null;
  }

  void _land() {
    _shown = _change?.to;
    _dropChange();
    _swap.reset();
    if (widget.flag case _CountryFlag(:final code)) {
      _take(code);
    }
  }

  void _onReady(String code) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      if (code == _shown) {
        _drawn = true;
      } else if (_change case _FlagDrawing(:final to) when to == code) {
        if (context.disableAnimations) {
          setState(_land);
        } else {
          unawaited(_turnTo(code));
        }
      }
    });
  }

  Future<void> _turnTo(String code) async {
    final preparing = _FlagPreparing(
      code,
      FlagGlobe.load(
        bundle: DefaultAssetBundle.of(context),
        from: _shown!,
        to: code,
        pixels: (widget.size * MediaQuery.devicePixelRatioOf(context) * 2)
            .ceil(),
      ),
    );
    _change = preparing;
    final globe = await preparing.globe;
    if (!mounted || !identical(_change, preparing)) {
      globe?.dispose();
      return;
    }
    if (globe == null || context.disableAnimations) {
      globe?.dispose();
      setState(_land);
      return;
    }
    final turning = _FlagTurning(code, globe);
    setState(() => _change = turning);
    // One still frame first: it compiles the pipeline and uploads the flags.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (identical(_change, turning)) {
        _swap.forward(from: 0);
      }
    });
  }

  Widget _buildFlag(String code, Widget fallback) {
    final incoming = code == _change?.to;
    final opacity = _change is _FlagTurning
        ? kAlwaysDismissedAnimation
        : incoming
        ? _primed
        : kAlwaysCompleteAnimation;
    return ExcludeSemantics(
      key: ValueKey(code),
      excluding: incoming,
      child: FadeTransition(
        opacity: opacity,
        alwaysIncludeSemantics: !incoming,
        child: _CircleFlag(
          code: code,
          size: widget.size,
          fallback: fallback,
          placeholder: !incoming,
          onReady: () => _onReady(code),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final foreground = widget.active
        ? colorScheme.onSurface
        : colorScheme.onSurfaceVariant;
    final enabled = !widget.checking;
    final size = widget.size;
    final flag = widget.flag;
    final skeleton = flag is _AwaitedFlag && (_shown == null || !_drawn);
    final tooltip = context.appLocalizations.retry;
    final unknown = _UnknownCountry(size: size, color: foreground);
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: tooltip,
        child: FocusRing(
          shape: AppShape.full,
          standsOff: true,
          child: InkResponse(
            onTap: enabled ? widget.onRefresh : null,
            overlayColor: const WidgetStatePropertyAll(Colors.transparent),
            splashFactory: NoSplash.splashFactory,
            child: ElasticPress(
              enabled: enabled,
              child: FadeTransition(
                key: const ValueKey('countryBadgeFade'),
                opacity: _fade,
                child: SizedBox.square(
                  dimension: size,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      if (flag is _UnknownFlag)
                        _MarkShadow(child: unknown)
                      else if (skeleton)
                        SkeletonPill(width: size, height: size)
                      else
                        SizedBox.square(
                          dimension: size,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              if (_change?.to case final code?)
                                _buildFlag(code, unknown),
                              if (_shown case final code?)
                                _buildFlag(code, unknown),
                              if (_change case _FlagTurning(:final globe))
                                Positioned.fill(
                                  key: const ValueKey(FlagGlobe),
                                  child: RepaintBoundary(
                                    child: CustomPaint(
                                      painter: FlagGlobePainter(
                                        globe: globe,
                                        progress: _swap,
                                        shadows: DashboardShadows.mark(context),
                                        devicePixelRatio:
                                            MediaQuery.devicePixelRatioOf(
                                              context,
                                            ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CircleFlag extends StatelessWidget {
  const _CircleFlag({
    required this.code,
    required this.size,
    required this.fallback,
    required this.placeholder,
    required this.onReady,
  });

  final String code;
  final double size;
  final Widget fallback;
  final bool placeholder;
  final VoidCallback onReady;

  @override
  Widget build(BuildContext context) {
    return SvgPicture(
      SvgAssetLoader('assets/images/flags/$code.svg'),
      width: size,
      height: size,
      fit: BoxFit.cover,
      semanticsLabel: code.toUpperCase(),
      placeholderBuilder: (_) => placeholder
          ? SkeletonPill(width: size, height: size)
          : SizedBox.square(dimension: size),
      imageBuilder: (_, flag) {
        onReady();
        return _MarkShadow(child: ClipOval(child: flag));
      },
      errorBuilder: (_, _, _) {
        onReady();
        return _MarkShadow(child: fallback);
      },
    );
  }
}

class _MarkShadow extends StatelessWidget {
  const _MarkShadow({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: AppShape.circle,
        shadows: DashboardShadows.mark(context),
      ),
      child: child,
    );
  }
}

class _UnknownCountry extends StatelessWidget {
  const _UnknownCountry({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: DashboardColors.of(context).tone2,
        shape: AppShape.circle,
      ),
      child: SizedBox.square(
        dimension: size,
        child: Center(
          child: GlyphIcon(AppGlyphs.proxies, size: size * 0.42, color: color),
        ),
      ),
    );
  }
}

class _Cells extends StatelessWidget {
  const _Cells({
    required this.quality,
    required this.info,
    required this.loading,
    required this.gap,
    this.vertical = false,
  });

  final IpQuality? quality;
  final IpInfo? info;
  final bool loading;
  final double gap;

  /// A column instead of a row, for the room a wide card has beside the
  /// address. The organisation sits centred against the start button rather
  /// than stretched down the card.
  final bool vertical;

  @override
  Widget build(BuildContext context) {
    final appLocalizations = context.appLocalizations;
    final organization =
        switch (quality?.organization) {
          final name? when name.trim().isNotEmpty => name,
          _ => info?.organization,
        } ??
        switch (quality?.asn ?? info?.asn) {
          final asn? => 'AS$asn',
          _ => null,
        };
    // The run time is shown once, in the large-title status line at the top
    // of the page. Repeating it here put the same clock on screen twice, so
    // the card keeps only the organisation (and its gap to the start button).
    final ipOrganization = _Cell(
      label: appLocalizations.ipOrganization,
      value: organization != null
          ? _CellText(organization)
          : loading
          ? SkeletonText(width: 96, style: _cellStyle(context))
          : const _Placeholder(),
    );
    if (vertical) {
      return Flex(
        direction: Axis.vertical,
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: gap,
        children: [ipOrganization],
      );
    }
    return Row(
      spacing: gap,
      children: [Flexible(child: ipOrganization)],
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell({required this.label, required this.value});

  final String label;
  final Widget value;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: DashboardText.label(context),
        ),
        const SizedBox(height: 2),
        value,
      ],
    );
  }
}

/// A cell's value sits under its label rather than beside it, at the value
/// weight: the address above it is the card's figure, and two figures of one
/// weight leave neither reading first.
TextStyle _cellStyle(BuildContext context) =>
    DashboardText.value(context, AppTextStyle.subheadline);

class _CellText extends StatelessWidget {
  const _CellText(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: _cellStyle(context),
    );
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder();

  @override
  Widget build(BuildContext context) {
    return Text('—', maxLines: 1, style: _cellStyle(context));
  }
}

const _stateDuration = Duration(milliseconds: 150);

final _startMorph = Morph(MaterialShapes.circle, MaterialShapes.cookie9Sided);

Path _morphPath(double progress) => _startMorph.toPath(
  progress: progress,
  rotationPivotX: 0.5,
  rotationPivotY: 0.5,
);

const _bloomSpan = Duration(milliseconds: 500);
const _discDelay = Duration(milliseconds: 40);
const _closeDuration = Duration(milliseconds: 420);
const _bloomCurve = Cubic(0.3, 1.25, 0.5, 1);

final _bloomDuration = _bloomSpan + _discDelay;

// How far through its own opening a layer that waits [delay] is at [time].
double _layerAt(double time, [Duration delay = Duration.zero]) {
  final elapsed = time * _bloomDuration.inMicroseconds - delay.inMicroseconds;
  return _bloomCurve.transform(
    clampDouble(elapsed / _bloomSpan.inMicroseconds, 0, 1),
  );
}

const _closedShare = 0.92;
const _cookieSize = 1.1;

/// The start button: a circle with a power glyph while stopped that blooms
/// into a cookie-9 and opens a disc inside it while the tunnel runs.
class _StartToggle extends ConsumerStatefulWidget {
  const _StartToggle({
    required this.size,
    required this.enabled,
    required this.running,
    required this.suspended,
  });

  final double size;
  final bool enabled;
  final bool running;
  final bool suspended;

  @override
  ConsumerState<_StartToggle> createState() => _StartToggleState();
}

class _StartToggleState extends ConsumerState<_StartToggle>
    with SingleTickerProviderStateMixin {
  static const _glyphShare = 0.26;

  // The disc has grown past the glyph by here, so the glyph takes the color
  // that reads on it.
  static const _glyphOnDisc = 0.6;

  late final AnimationController _controller = AnimationController(
    vsync: this,
    value: widget.running ? 1 : 0,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _controller
      ..duration = context.motionDuration(_bloomDuration)
      ..reverseDuration = context.motionDuration(_closeDuration);
  }

  @override
  void didUpdateWidget(_StartToggle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.running != widget.running) {
      widget.running ? _controller.forward() : _controller.reverse();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _toggle() {
    ref.read(commonActionProvider.notifier).toggleRunning();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final colors = DashboardColors.of(context);
    final appLocalizations = context.appLocalizations;
    final glass = LiquidGlassScope.of(context);
    final size = widget.size;
    final enabled = widget.enabled;
    final primary = colorScheme.primary;
    final ink = colorScheme.onPrimary;
    final fill = enabled ? primary : colors.tone2;
    final onFill = enabled ? ink : colorScheme.onSurfaceVariant;
    final tooltip = widget.suspended
        ? appLocalizations.suspended
        : widget.running
        ? appLocalizations.stop
        : appLocalizations.start;
    return _StartPress(
      enabled: enabled,
      tooltip: tooltip,
      onTap: _toggle,
      builder: (overlay, ring, pressed) => AnimatedBuilder(
        animation: _controller,
        builder: (_, _) {
          final time = _controller.value;
          final cookie = _layerAt(time);
          final disc = _layerAt(time, _discDelay);
          final color = Color.alphaBlend(
            onFill.withValues(alpha: overlay),
            fill,
          );
          final glyph = SizedBox.square(
            dimension: size,
            child: Center(
              child: GlyphIcon(
                widget.suspended ? AppGlyphs.wifiOff : AppGlyphs.power,
                size: size * _glyphShare,
                color: Color.lerp(
                  onFill,
                  enabled ? primary : onFill,
                  enabled ? clampDouble(disc / _glyphOnDisc, 0, 1) : 0,
                ),
                fill: 1,
              ),
            ),
          );
          return CustomPaint(
            painter: _BloomPainter(
              cookie: cookie,
              disc: disc,
              color: glass ? null : color,
              discColor: colors.card,
              shadow: enabled
                  ? primary.withValues(alpha: widget.running ? 0.3 : 0.16)
                  : Colors.transparent,
              ring: ring,
            ),
            child: glass
                ? LiquidGlass(
                    style: LiquidGlassStyle.tinted(colorScheme, color),
                    clipper: _BloomClipper(cookie),
                    pressed: pressed,
                    child: glyph,
                  )
                : glyph,
          );
        },
      ),
    );
  }
}

/// The tap, focus state and state layer the start button paints inside its
/// shape: the card's decoration covers the button, so ink on the card would
/// never show.
class _StartPress extends StatefulWidget {
  const _StartPress({
    required this.enabled,
    required this.tooltip,
    required this.onTap,
    required this.builder,
  });

  final bool enabled;
  final String tooltip;
  final VoidCallback onTap;
  final Widget Function(double overlay, BorderSide? ring, bool pressed) builder;

  @override
  State<_StartPress> createState() => _StartPressState();
}

class _StartPressState extends State<_StartPress> {
  var _hovered = false;
  var _focused = false;
  var _pressed = false;

  double get _overlay => !widget.enabled
      ? 0
      : _focused
      ? 0.1
      : _hovered
      ? 0.08
      : 0;

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final ring = _focused ? focusRingSide(colorScheme, standsOff: true) : null;
    final stateDuration = context.motionDuration(_stateDuration);
    return Tooltip(
      message: widget.tooltip,
      child: Semantics(
        button: true,
        enabled: widget.enabled,
        label: widget.tooltip,
        child: InkResponse(
          onTap: widget.enabled ? widget.onTap : null,
          onHover: (value) => setState(() => _hovered = value),
          onHighlightChanged: (value) => setState(() => _pressed = value),
          onFocusChange: (value) => setState(() => _focused = value),
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          splashFactory: NoSplash.splashFactory,
          child: ElasticPress(
            enabled: widget.enabled,
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: _overlay),
              duration: stateDuration,
              builder: (_, overlay, _) =>
                  widget.builder(overlay, ring, _pressed),
            ),
          ),
        ),
      ),
    );
  }
}

class _BloomPainter extends CustomPainter {
  const _BloomPainter({
    required this.cookie,
    required this.disc,
    required this.color,
    required this.discColor,
    required this.shadow,
    required this.ring,
  });

  static const _discSize = 0.66;
  static const _shadowOffset = Offset(0, 6);
  static const _shadowBlur = 14.0;
  static const _discShadow = Color(0x29000000);
  static const _discShadowOffset = Offset(0, 2);
  static const _discShadowSigma = 3.0;

  final double cookie;
  final double disc;
  final Color? color;
  final Color discColor;
  final Color shadow;
  final BorderSide? ring;

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    final center = size.center(Offset.zero);
    final path = _morphPath(cookie);
    final extent = side * lerpDouble(_closedShare, _cookieSize, cookie)!;
    final fillColor = color;
    if (shadow.a > 0) {
      canvas
        ..save()
        ..translate(center.dx, center.dy)
        ..scale(extent, extent)
        ..translate(-0.5, -0.5);
      if (fillColor == null) {
        canvas.clipPath(
          Path()
            ..fillType = PathFillType.evenOdd
            ..addRect(const Rect.fromLTRB(-1, -1, 2, 2))
            ..addPath(path, Offset.zero),
        );
      }
      canvas
        ..translate(_shadowOffset.dx / extent, _shadowOffset.dy / extent)
        ..drawPath(
          path,
          Paint()
            ..color = shadow
            ..maskFilter = MaskFilter.blur(
              BlurStyle.normal,
              _shadowBlur / 2 / extent,
            ),
        )
        ..restore();
    }
    canvas
      ..save()
      ..translate(center.dx, center.dy)
      ..scale(extent, extent)
      ..translate(-0.5, -0.5);
    if (fillColor != null) {
      canvas.drawPath(path, Paint()..color = fillColor);
    }
    if (ring case final ring?) {
      strokeUnitShape(canvas, path, extent, ring);
    }
    canvas.restore();
    if (disc > 0) {
      final radius = side * _discSize / 2 * disc;
      canvas
        ..drawCircle(
          center + _discShadowOffset * disc,
          radius,
          Paint()
            ..color = _discShadow
            ..maskFilter = const MaskFilter.blur(
              BlurStyle.normal,
              _discShadowSigma,
            ),
        )
        ..drawCircle(center, radius, Paint()..color = discColor);
    }
  }

  @override
  bool shouldRepaint(_BloomPainter oldDelegate) =>
      oldDelegate.cookie != cookie ||
      oldDelegate.disc != disc ||
      oldDelegate.color != color ||
      oldDelegate.discColor != discColor ||
      oldDelegate.shadow != shadow ||
      oldDelegate.ring != ring;
}

class _BloomClipper extends CustomClipper<Path> {
  const _BloomClipper(this.cookie);

  final double cookie;

  @override
  Path getClip(Size size) {
    final side = size.shortestSide;
    final transform =
        Matrix4.translationValues(size.width / 2, size.height / 2, 0)
          ..scaleByDouble(side, side, 1, 1)
          ..translateByDouble(-0.5, -0.5, 0, 1);
    return _morphPath(cookie).transform(transform.storage);
  }

  @override
  bool shouldReclip(_BloomClipper oldClipper) => oldClipper.cookie != cookie;
}
