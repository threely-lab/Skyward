import 'dart:math' as math;

import 'package:skyward/common/common.dart';
import 'package:skyward/ui/icons/icons.dart';
import 'package:skyward/ui/ui.dart';
import 'package:skyward/views/speed_test/style.dart';
import 'package:skyward/widgets/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Connection speed test: a live gauge for the stage in progress, honest
/// result cards (nothing on this page is derived or estimated — every
/// figure is measured), and per-activity quality hints. Colors follow the
/// app theme.
class SpeedTestView extends ConsumerStatefulWidget {
  const SpeedTestView({super.key});

  @override
  ConsumerState<SpeedTestView> createState() => _SpeedTestViewState();
}

enum _RunState { idle, running, done, failed }

class _SpeedRun
    extends Notifier<({_RunState state, SpeedResult? result, String? error})> {
  @override
  ({_RunState state, SpeedResult? result, String? error}) build() =>
      (state: _RunState.idle, result: null, error: null);

  void start() => state = (state: _RunState.running, result: null, error: null);
  void finish(SpeedResult result) =>
      state = (state: _RunState.done, result: result, error: null);
  void fail(String error) =>
      state = (state: _RunState.failed, result: null, error: error);
  void idle() => state = (state: _RunState.idle, result: null, error: null);
}

final speedRunProvider =
    NotifierProvider<
      _SpeedRun,
      ({_RunState state, SpeedResult? result, String? error})
    >(_SpeedRun.new);

class _SpeedPhaseState extends Notifier<SpeedPhase?> {
  @override
  SpeedPhase? build() => null;
  void set(SpeedPhase? phase) => state = phase;
}

final speedPhaseProvider = NotifierProvider<_SpeedPhaseState, SpeedPhase?>(
  _SpeedPhaseState.new,
);

class _SpeedProgress extends Notifier<double> {
  @override
  double build() => 0;
  void set(double value) => state = value;
}

final speedProgressProvider = NotifierProvider<_SpeedProgress, double>(
  _SpeedProgress.new,
);

/// Live throughput per phase, so both readouts can animate while running.
class _LiveSpeeds extends Notifier<({double down, double up})> {
  @override
  ({double down, double up}) build() => (down: 0, up: 0);
  void down(double v) => state = (down: v, up: state.up);
  void up(double v) => state = (down: state.down, up: v);
  void reset() => state = (down: 0, up: 0);
}

final liveSpeedsProvider =
    NotifierProvider<_LiveSpeeds, ({double down, double up})>(_LiveSpeeds.new);

class _SpeedTestViewState extends ConsumerState<SpeedTestView> {
  SpeedTestService? _service;
  int _runId = 0;

  @override
  void dispose() {
    _service?.clientClose();
    super.dispose();
  }

  SpeedTestService _serviceOf() {
    return _service ??= SpeedTestService(
      findProxy: (uri) =>
          SkywardHttpOverrides.findProxyForReader(ref.read, uri),
    );
  }

  Future<void> _start() async {
    final runId = ++_runId;
    final run = ref.read(speedRunProvider.notifier);
    final phaseNotifier = ref.read(speedPhaseProvider.notifier);
    final progress = ref.read(speedProgressProvider.notifier);
    final live = ref.read(liveSpeedsProvider.notifier);
    progress.set(0);
    live.reset();
    phaseNotifier.set(null);
    run.start();
    try {
      final result = await _serviceOf().run(
        onProgress: (phase, mbps) {
          if (!mounted || runId != _runId) return;
          phaseNotifier.set(phase);
          progress.set(mbps);
          if (phase == SpeedPhase.download) {
            live.down(mbps);
          } else if (phase == SpeedPhase.upload) {
            live.up(mbps);
          }
        },
      );
      if (!mounted || runId != _runId) return;
      live.down(result.downloadMbps ?? 0);
      live.up(result.uploadMbps ?? 0);
      run.finish(result);
    } catch (e) {
      if (!mounted || runId != _runId) return;
      run.fail(compactError(e));
    }
  }

  void _stop() {
    _runId++;
    _service?.clientClose();
    ref.read(speedRunProvider.notifier).idle();
    ref.read(speedPhaseProvider.notifier).set(null);
    ref.read(liveSpeedsProvider.notifier).reset();
  }

  @override
  Widget build(BuildContext context) {
    final run = ref.watch(speedRunProvider);
    final phase = ref.watch(speedPhaseProvider);
    final live = ref.watch(liveSpeedsProvider);
    final cs = context.colorScheme;
    final zh = Localizations.localeOf(context).languageCode == 'zh';

    final result = run.result;
    final running = run.state == _RunState.running;
    final down = _figure(live.down, result?.downloadMbps);
    final up = _figure(live.up, result?.uploadMbps);
    // The gauge's arrow follows the phase; both speeds share one accent so
    // direction, not hue, tells upload from download.
    final gaugePhase = running
        ? (phase ?? SpeedPhase.latency)
        : SpeedPhase.download;
    final gaugeValue = switch (run.state) {
      _RunState.done => result?.downloadMbps ?? 0,
      _RunState.running when gaugePhase == SpeedPhase.upload => live.up,
      _RunState.running when gaugePhase == SpeedPhase.latency => 0.0,
      _RunState.running => live.down,
      _ => 0.0,
    };
    final gaugeColor = gaugePhase == SpeedPhase.latency
        ? SpeedColors.muted
        : SpeedColors.accent;

    final body = Builder(
      builder: (context) => Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          context.appBarInset + 12,
          16,
          24 + context.bottomInset,
        ),
        child: Column(
          children: [
            Expanded(
              child: _GaugeCard(
                value: gaugeValue,
                color: gaugeColor,
                running: running,
                phase: gaugePhase,
                done: run.state == _RunState.done,
                result: result,
                endpoint: speedTestCloudflare,
                zh: zh,
                down: down,
                up: up,
                downActive: running && phase == SpeedPhase.download,
                upActive: running && phase == SpeedPhase.upload,
                downBytes: result?.downloadBytes,
                upBytes: result?.uploadBytes,
              ),
            ),
            const SizedBox(height: 12),
            _QualityIcons(result: result, zh: zh),
            if (run.error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '${context.appLocalizations.speedTestFailed}: ${run.error}',
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: SpeedType.label(context).copyWith(color: cs.error),
                ),
              ),
            const SizedBox(height: 12),
            _StartButton(
              state: run.state,
              onStart: _start,
              onStop: _stop,
              zh: zh,
            ),
          ],
        ),
      ),
    );

    return CommonScaffold(
      titleWidget: Text(
        zh ? '连接测速' : 'Speed test',
        style: SpeedType.barTitle(context),
      ),
      backgroundColor: SpeedColors.page,
      body: body,
    );
  }

  String _figure(double live, double? finalValue) {
    final v = finalValue ?? live;
    return v > 0 ? v.toStringAsFixed(1) : '—';
  }
}

enum _StepState { pending, active, done, skipped }

/// The gauge in a card, with the three stage steps along its bottom edge:
/// each step lights up while it runs and keeps its measured value after.
class _GaugeCard extends StatelessWidget {
  const _GaugeCard({
    required this.value,
    required this.color,
    required this.running,
    required this.phase,
    required this.done,
    required this.result,
    required this.endpoint,
    required this.zh,
    required this.down,
    required this.up,
    required this.downActive,
    required this.upActive,
    required this.downBytes,
    required this.upBytes,
  });

  final double value;
  final Color color;
  final bool running;
  final SpeedPhase? phase;
  final bool done;
  final SpeedResult? result;
  final SpeedTestEndpoint endpoint;
  final bool zh;
  final String down;
  final String up;
  final bool downActive;
  final bool upActive;
  final int? downBytes;
  final int? upBytes;

  _StepState _step(SpeedPhase step, bool supported) {
    if (!supported) return _StepState.skipped;
    if (result != null) return _StepState.done;
    if (!running || phase == null) return _StepState.pending;
    const order = [SpeedPhase.latency, SpeedPhase.download, SpeedPhase.upload];
    final current = order.indexOf(phase!);
    final mine = order.indexOf(step);
    if (mine < current) return _StepState.done;
    if (mine == current) return _StepState.active;
    return _StepState.pending;
  }

  @override
  Widget build(BuildContext context) {
    // Gauge, three-step summary, the two speed tiles and the measured facts
    // are one card: the same figures no longer appear on three surfaces.
    return DecoratedBox(
      decoration: const ShapeDecoration(
        color: SpeedColors.card,
        shape: AppShape.xl,
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _Gauge(
              value: value,
              color: color,
              running: running,
              phase: phase,
              done: done,
              zh: zh,
            ),
            Row(
              children: [
                _Step(
                  label: zh ? '延迟' : 'Ping',
                  value: result?.latencyMs == null
                      ? null
                      : '${result!.latencyMs} ms',
                  state: _step(SpeedPhase.latency, endpoint.ping != null),
                  color: SpeedColors.muted,
                ),
                _StepDivider(),
                _Step(
                  label: context.appLocalizations.download,
                  value: result?.downloadMbps == null
                      ? null
                      : result!.downloadMbps!.toStringAsFixed(1),
                  state: _step(SpeedPhase.download, true),
                  color: SpeedColors.accent,
                ),
                _StepDivider(),
                _Step(
                  label: context.appLocalizations.upload,
                  value: result?.uploadMbps == null
                      ? null
                      : result!.uploadMbps!.toStringAsFixed(1),
                  state: _step(SpeedPhase.upload, endpoint.upload != null),
                  color: SpeedColors.accent,
                ),
              ],
            ),
            const _SectionRule(),
            _ReadoutRow(
              down: down,
              up: up,
              downActive: downActive,
              upActive: upActive,
              downBytes: downBytes,
              upBytes: upBytes,
              zh: zh,
            ),
            const _SectionRule(),
            _StatsStrip(result: result, zh: zh),
          ],
        ),
      ),
    );
  }
}

class _SectionRule extends StatelessWidget {
  const _SectionRule();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(vertical: 7),
    child: Divider(height: 1, color: SpeedColors.line),
  );
}

class _StepDivider extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(width: 1, height: 28, color: SpeedColors.line);
  }
}

class _Step extends StatelessWidget {
  const _Step({
    required this.label,
    required this.value,
    required this.state,
    required this.color,
  });

  final String label;
  final String? value;
  final _StepState state;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final (dotColor, textColor) = switch (state) {
      _StepState.active => (color, SpeedColors.ink),
      _StepState.done => (color, SpeedColors.ink),
      _StepState.pending => (SpeedColors.line, SpeedColors.muted),
      _StepState.skipped => (SpeedColors.line, SpeedColors.muted),
    };
    return Expanded(
      child: Column(
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (state == _StepState.done)
                GlyphIcon(AppGlyphs.checkCircle, size: 13, color: color)
              else
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
              const SizedBox(width: 5),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    style: AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: textColor),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            state == _StepState.skipped
                ? '—'
                : (value ?? (state == _StepState.active ? '···' : '—')),
            style: AppTextStyle.footnote
                .of(context, emphasized: true)
                .copyWith(color: textColor),
          ),
        ],
      ),
    );
  }
}

class _Gauge extends StatelessWidget {
  const _Gauge({
    required this.value,
    required this.color,
    required this.running,
    required this.phase,
    required this.done,
    required this.zh,
  });

  final double value;
  final Color color;
  final bool running;
  final SpeedPhase? phase;
  final bool done;
  final bool zh;

  @override
  Widget build(BuildContext context) {
    final measuringLatency = running && phase == SpeedPhase.latency;
    final label = running
        ? switch (phase) {
            SpeedPhase.download =>
              context.appLocalizations.speedTestDownloading,
            SpeedPhase.upload => context.appLocalizations.speedTestUploading,
            SpeedPhase.latency => context.appLocalizations.speedTestPinging,
            null => context.appLocalizations.speedTestTesting,
          }
        : done
        ? (zh ? '测试完成' : 'Done')
        : context.appLocalizations.speedTestReady;
    return SizedBox(
      height: 170,
      child: CustomPaint(
        painter: _GaugePainter(
          fraction: _logFraction(value),
          color: color,
          track: SpeedColors.track,
          tick: SpeedColors.muted,
          tickLabel: SpeedType.tick(context),
        ),
        child: Align(
          alignment: const Alignment(0, 0.45),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (measuringLatency)
                GlyphIcon(AppGlyphs.wifi, color: color, size: 40)
              else
                Text(
                  value > 0 ? value.toStringAsFixed(1) : '0.0',
                  style: SpeedType.gaugeValue(context),
                ),
              const SizedBox(height: 2),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!measuringLatency)
                    GlyphIcon(
                      phase == SpeedPhase.upload
                          ? AppGlyphs.arrowUp
                          : AppGlyphs.arrowDown,
                      color: color,
                      size: 14,
                    ),
                  Text(
                    measuringLatency
                        ? ' ms'
                        : ' ${context.appLocalizations.speedTestMbps}',
                    style: SpeedType.label(context),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                label,
                style: AppTextStyle.footnote.of(context).copyWith(color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

double _logFraction(double mbps) {
  if (mbps <= 0) return 0;
  final clamped = mbps.clamp(1.0, 1000.0);
  return (math.log(clamped) / math.log(1000)).clamp(0.0, 1.0).toDouble();
}

class _GaugePainter extends CustomPainter {
  _GaugePainter({
    required this.fraction,
    required this.color,
    required this.track,
    required this.tick,
    required this.tickLabel,
  });

  final double fraction;
  final Color color;
  final Color track;
  final Color tick;
  final TextStyle tickLabel;

  static const _ticks = <String>[
    '0',
    '5',
    '10',
    '50',
    '100',
    '250',
    '500',
    '750',
    '1k',
  ];
  static const _start = math.pi;
  static const _sweep = math.pi;

  @override
  void paint(Canvas canvas, Size size) {
    // Leave room on both sides for the labels: they sit past the arc, not on
    // it, and each is anchored to the tick it names.
    final center = Offset(size.width / 2, size.height * 0.9);
    final radius = math.min(size.width / 2 - 42, size.height * 0.74);
    final rect = Rect.fromCircle(center: center, radius: radius);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 12
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, _start, _sweep, false, stroke..color = track);
    if (fraction > 0) {
      canvas.drawArc(
        rect,
        _start,
        _sweep * fraction,
        false,
        stroke..color = color,
      );
    }
    final textPainter = TextPainter(textDirection: TextDirection.ltr);
    for (var i = 0; i < _ticks.length; i++) {
      final angle = _start + _sweep * i / (_ticks.length - 1);
      final cos = math.cos(angle);
      final sin = math.sin(angle);
      canvas.drawLine(
        Offset(center.dx + (radius + 8) * cos, center.dy + (radius + 8) * sin),
        Offset(
          center.dx + (radius + 14) * cos,
          center.dy + (radius + 14) * sin,
        ),
        Paint()
          ..color = tick
          ..strokeWidth = 1.5,
      );
      final labelPos = Offset(
        center.dx + (radius + 24) * cos,
        center.dy + (radius + 24) * sin,
      );
      textPainter
        ..text = TextSpan(text: _ticks[i], style: tickLabel)
        ..layout();
      // At the ends the label hugs its tick; in the middle it is centred.
      final dx = cos > 0.3
          ? 0.0
          : cos < -0.3
          ? -textPainter.width
          : -textPainter.width / 2;
      textPainter.paint(canvas, labelPos + Offset(dx, -textPainter.height / 2));
    }
  }

  @override
  bool shouldRepaint(_GaugePainter old) =>
      old.fraction != fraction ||
      old.color != color ||
      old.track != track ||
      old.tick != tick ||
      old.tickLabel != tickLabel;
}

class _ReadoutRow extends StatelessWidget {
  const _ReadoutRow({
    required this.down,
    required this.up,
    required this.downActive,
    required this.upActive,
    required this.downBytes,
    required this.upBytes,
    required this.zh,
  });

  final String down;
  final String up;
  final bool downActive;
  final bool upActive;
  final int? downBytes;
  final int? upBytes;
  final bool zh;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _ReadoutCard(
            icon: AppGlyphs.arrowDown,
            label: context.appLocalizations.download,
            value: down,
            active: downActive,
            bytes: downBytes,
            zh: zh,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _ReadoutCard(
            icon: AppGlyphs.arrowUp,
            label: context.appLocalizations.upload,
            value: up,
            active: upActive,
            bytes: upBytes,
            zh: zh,
          ),
        ),
      ],
    );
  }
}

class _ReadoutCard extends StatelessWidget {
  const _ReadoutCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.active,
    required this.bytes,
    required this.zh,
  });

  final Glyph icon;
  final String label;
  final String value;
  final bool active;
  final int? bytes;
  final bool zh;

  @override
  Widget build(BuildContext context) {
    // One accent for both directions; the arrow is the only difference.
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: SpeedColors.track,
        shape: active
            ? const RoundedSuperellipseBorder(
                borderRadius: AppRadius.lg,
                side: BorderSide(color: SpeedColors.accent, width: 1.5),
              )
            : AppShape.lg,
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 9, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                GlyphIcon(icon, color: SpeedColors.accent, size: 15),
                const SizedBox(width: 5),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(label, style: SpeedType.headline(context)),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  context.appLocalizations.speedTestMbps,
                  style: SpeedType.small(context),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              value,
              style: AppTextStyle.custom(
                context,
                size: 26,
                leading: 30,
                weight: FontWeight.w700,
              ).copyWith(color: SpeedColors.ink),
            ),
            Text(
              bytes == null
                  ? ' '
                  : '${zh ? '传输' : 'Transferred'} ${_formatBytes(bytes!)}',
              style: SpeedType.small(context),
            ),
          ],
        ),
      ),
    );
  }
}

/// Measured facts only: ping and jitter from the latency stage, then the
/// server used and, once finished, how long the run took and how much data
/// it moved.
class _StatsStrip extends StatelessWidget {
  const _StatsStrip({required this.result, required this.zh});

  final SpeedResult? result;
  final bool zh;

  @override
  Widget build(BuildContext context) {
    final totalBytes =
        (result?.downloadBytes ?? 0) + (result?.uploadBytes ?? 0);
    return Row(
      children: [
        _StatItem(
          label: 'Ping',
          value: result?.latencyMs == null ? '—' : '${result!.latencyMs} ms',
        ),
        _StatItem(
          label: 'Jitter',
          value: result?.jitterMs == null ? '—' : '${result!.jitterMs} ms',
        ),
        _StatItem(
          label: zh ? '用时' : 'Time',
          value: result == null
              ? '—'
              : '${(result!.elapsedMs / 1000).toStringAsFixed(0)}s',
        ),
        _StatItem(
          label: zh ? '流量' : 'Data',
          value: result == null ? '—' : _formatBytes(totalBytes),
        ),
      ],
    );
  }
}

class _StatItem extends StatelessWidget {
  const _StatItem({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text(label, style: SpeedType.small(context)),
          const SizedBox(height: 3),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: SpeedType.value(context),
          ),
        ],
      ),
    );
  }
}

String _formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

/// Quality hints, each rated on the metric that actually governs it:
/// browsing and video on download throughput, gaming on latency and
/// jitter, calls on jitter.
class _QualityIcons extends StatelessWidget {
  const _QualityIcons({required this.result, required this.zh});

  final SpeedResult? result;
  final bool zh;

  int _byDownload(double mbps, List<double> cuts) =>
      cuts.where((c) => mbps >= c).length;

  int _byLatency(int ms, List<int> cuts) => cuts.where((c) => ms <= c).length;

  @override
  Widget build(BuildContext context) {
    final down = result?.downloadMbps;
    final ping = result?.latencyMs;
    final jitter = result?.jitterMs;
    final items = <(Glyph, String, int)>[
      (
        AppGlyphs.language,
        zh ? '网页' : 'Web',
        down == null ? 0 : _byDownload(down, [1, 3, 5, 10, 25]),
      ),
      (
        AppGlyphs.puzzle,
        zh ? '游戏' : 'Game',
        ping == null || jitter == null
            ? 0
            : math.min(
                _byLatency(ping, [200, 120, 80, 50, 30]),
                _byLatency(jitter, [50, 30, 20, 10, 5]),
              ),
      ),
      (
        AppGlyphs.photos,
        zh ? '视频' : 'Video',
        down == null ? 0 : _byDownload(down, [3, 5, 10, 25, 50]),
      ),
      (
        AppGlyphs.verified,
        zh ? '通话' : 'VoIP',
        jitter == null ? 0 : _byLatency(jitter, [100, 60, 30, 15, 8]),
      ),
    ];
    // Each activity reads as a card: a name, a state line and a five-step
    // bar instead of unexplained dots. The whole tile is a >=48dp target.
    return DecoratedBox(
      decoration: const ShapeDecoration(
        color: SpeedColors.card,
        shape: AppShape.xl,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        child: Row(
          children: [
            for (final (icon, label, dots) in items)
              Expanded(
                child: _ScenarioTile(
                  icon: icon,
                  label: label,
                  dots: dots,
                  untested: result == null,
                  zh: zh,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ScenarioTile extends StatelessWidget {
  const _ScenarioTile({
    required this.icon,
    required this.label,
    required this.dots,
    required this.untested,
    required this.zh,
  });

  final Glyph icon;
  final String label;
  final int dots;
  final bool untested;
  final bool zh;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: SizedBox(
        height: 72,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                GlyphIcon(
                  icon,
                  color: dots > 0 ? SpeedColors.accent : SpeedColors.muted,
                  size: 16,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: SpeedType.small(context),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              untested ? (zh ? '待测试' : 'Not tested') : ' ',
              style: SpeedType.small(context),
            ),
            const SizedBox(height: 6),
            Row(
              spacing: 3,
              children: [
                for (var i = 0; i < 5; i++)
                  Expanded(
                    child: Container(
                      height: 4,
                      decoration: ShapeDecoration(
                        color: i < dots
                            ? SpeedColors.accent
                            : SpeedColors.track,
                        shape: AppShape.full,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StartButton extends StatelessWidget {
  const _StartButton({
    required this.state,
    required this.onStart,
    required this.onStop,
    required this.zh,
  });
  final _RunState state;
  final VoidCallback onStart;
  final VoidCallback onStop;
  final bool zh;

  @override
  Widget build(BuildContext context) {
    final running = state == _RunState.running;
    return SizedBox(
      width: double.infinity,
      height: 56,
      child: FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: SpeedColors.accent,
          foregroundColor: SpeedColors.onAccent,
          shape: AppShape.full,
          textStyle: SpeedType.headline(context),
        ),
        onPressed: running ? onStop : onStart,
        icon: GlyphIcon(running ? AppGlyphs.block : AppGlyphs.speed, fill: 1),
        label: Text(
          running
              ? context.appLocalizations.speedTestStop
              : context.appLocalizations.speedTestStart,
        ),
      ),
    );
  }
}
