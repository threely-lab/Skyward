import 'dart:async';

import 'package:skyward/common/common.dart';
import 'package:skyward/enum/enum.dart';
import 'package:skyward/features/features.dart';
import 'package:skyward/models/models.dart';
import 'package:skyward/providers/providers.dart';
import 'package:skyward/state.dart';
import 'package:skyward/ui/icons/android_settings_glyphs.dart';
import 'package:skyward/ui/icons/icons.dart';
import 'package:skyward/ui/ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

enum _UpdatePhase {
  checking,
  latest,
  found,
  downloading,
  ready,
  failed,
  downloadFailed,
}

/// MIUI-style accents, matching the dashboard cards: one saturated hue per
/// meaning on a quiet gray page with white cards. Dark mode keeps the same
/// accents and takes its surfaces from the scheme instead of forcing light.
const _miuiBlue = Color(0xff0a84ff);
const _miuiOrange = Color(0xffff6700);
const _miuiPurple = Color(0xff7d5cff);
const _miuiPink = Color(0xffff4d7e);
const _miuiGreen = Color(0xff00b578);
const _onAccent = Color(0xffffffff);

class _UpdatePalette {
  const _UpdatePalette({
    required this.text,
    required this.secondary,
    required this.surface,
    required this.card,
    required this.error,
  });

  factory _UpdatePalette.of(BuildContext context) {
    final scheme = context.colorScheme;
    final light = scheme.brightness == Brightness.light;
    return _UpdatePalette(
      text: light ? const Color(0xff1c1b1f) : scheme.onSurface,
      secondary: light ? const Color(0xff5f636b) : scheme.onSurfaceVariant,
      surface: light ? const Color(0xfff5f5f7) : scheme.surfaceContainer,
      card: light ? const Color(0xffffffff) : scheme.surfaceContainerHigh,
      error: scheme.error,
    );
  }

  final Color text;
  final Color secondary;
  final Color surface;
  final Color card;
  final Color error;
}

/// The colored rounded icon badge MIUI settings rows lead with.
class _MiuiBadge extends StatelessWidget {
  const _MiuiBadge({required this.glyph, required this.color, this.size = 30});

  final Glyph glyph;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: ShapeDecoration(color: color, shape: AppShape.sm),
      child: Center(
        child: GlyphIcon(glyph, size: size * 0.62, color: _onAccent),
      ),
    );
  }
}

Future<void> showAndroidUpdateSheet(
  BuildContext context, {
  required Future<Map<String, dynamic>?> Function() check,
  bool wifiOnly = false,
}) {
  return showFormSheet<void>(
    context: context,
    forceCenter: true,
    props: const SheetProps(backgroundColor: Colors.transparent),
    builder: (_) => AndroidUpdateSheet(check: check, wifiOnly: wifiOnly),
  );
}

class AndroidUpdatePresentation implements UpdatePresentationPort {
  const AndroidUpdatePresentation();

  @override
  Future<void> showAndroidUpdate(
    BuildContext context, {
    required Map<String, dynamic> data,
    required bool wifiOnly,
  }) => showAndroidUpdateSheet(
    context,
    check: () async => data,
    wifiOnly: wifiOnly,
  );
}

class AndroidUpdateSheet extends ConsumerStatefulWidget {
  const AndroidUpdateSheet({
    super.key,
    required this.check,
    this.wifiOnly = false,
  });

  final bool wifiOnly;

  final Future<Map<String, dynamic>?> Function() check;

  @override
  ConsumerState<AndroidUpdateSheet> createState() => _UpdateSheetState();
}

class _UpdateSheetState extends ConsumerState<AndroidUpdateSheet> {
  _UpdatePhase _phase = _UpdatePhase.checking;
  Map<String, dynamic>? _release;
  bool _checking = false;
  bool _working = false;
  bool _openingPreferences = false;

  @override
  void initState() {
    super.initState();
    _release = ref.read(updateDownloadStateProvider).release;
    if (_release != null) _phase = _UpdatePhase.found;
    if (ref.read(preparedUpdateStateProvider) == null &&
        ref.read(updateDownloadStateProvider).error == null &&
        !ref.read(loadingProvider(LoadingTag.updateDownload))) {
      unawaited(_run());
    }
  }

  Future<void> _run() async {
    if (_checking) return;
    _checking = true;
    setState(() => _phase = _UpdatePhase.checking);
    try {
      final release = await widget.check();
      if (!mounted) return;
      setState(() {
        _release = release;
        _phase = release == null ? _UpdatePhase.latest : _UpdatePhase.found;
      });
    } catch (_) {
      if (mounted) setState(() => _phase = _UpdatePhase.failed);
    } finally {
      _checking = false;
    }
  }

  Future<void> _accept(
    _UpdatePhase phase,
    Map<String, dynamic>? release,
  ) async {
    if (_checking || phase == _UpdatePhase.checking) return;
    if (phase == _UpdatePhase.downloading) {
      Navigator.of(context).pop();
      return;
    }
    if (_working) return;
    if (phase == _UpdatePhase.failed) {
      await _run();
      return;
    }
    if (phase != _UpdatePhase.found &&
        phase != _UpdatePhase.downloadFailed &&
        phase != _UpdatePhase.ready) {
      Navigator.of(context).pop();
      return;
    }
    setState(() => _working = true);
    final action = ref.read(commonActionProvider.notifier);
    try {
      if (phase == _UpdatePhase.ready) {
        await action.installUpdate();
      } else if (release != null) {
        await action.downloadUpdate(release, wifiOnly: widget.wifiOnly);
      }
    } catch (error) {
      if (mounted) {
        ref.read(updateDownloadStateProvider.notifier).fail(error);
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _preferences() async {
    if (_openingPreferences) return;
    _openingPreferences = true;
    try {
      await BaseNavigator.push<void>(context, const UpdatePreferencesSheet());
    } finally {
      _openingPreferences = false;
    }
  }

  TextSpan _releaseNotes(BuildContext context, String? body) {
    final palette = _UpdatePalette.of(context);
    final spans = <TextSpan>[];
    final version = parseReleaseChangelog(
      body,
      languageCode: Localizations.localeOf(context).languageCode,
    );
    if (version == null) {
      for (final line in parseReleaseBody(body)) {
        spans.add(TextSpan(text: '• $line\n'));
      }
    } else {
      for (final group in version.visibleGroups) {
        spans.add(
          TextSpan(
            text:
                '\n${changelogGroupTitle(context.appLocalizations, group.type)}\n',
            style: AppTextStyle.subheadline
                .of(context, emphasized: true)
                .copyWith(
                  color: group.type == ChangelogType.breaking
                      ? palette.error
                      : _miuiBlue,
                ),
          ),
        );
        for (final entry in group.entries) {
          spans.add(TextSpan(text: '• ${entry.text}\n'));
        }
      }
    }
    return TextSpan(
      style: AppTextStyle.subheadline
          .of(context)
          .copyWith(color: palette.text),
      children: spans,
    );
  }

  Widget _header(BuildContext context) {
    final palette = _UpdatePalette.of(context);
    final l = context.appLocalizations;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      child: Row(
        children: [
          _UpdateHeaderButton(
            glyph: AndroidSettingsGlyphs.close,
            tooltip: l.close,
            onPressed: () => Navigator.of(context).pop(),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                l.update,
                key: const ValueKey('update-title'),
                maxLines: 2,
                softWrap: true,
                textAlign: TextAlign.center,
                style: AppTextStyle.headline
                    .of(context)
                    .copyWith(color: palette.text),
              ),
            ),
          ),
          _UpdateHeaderButton(
            glyph: AndroidSettingsGlyphs.settings,
            tooltip: l.settings,
            onPressed: () => unawaited(_preferences()),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = _UpdatePalette.of(context);
    final l = context.appLocalizations;
    final largeText =
        MediaQuery.textScalerOf(context).scale(AppTextStyle.body.size) >
        AppTextStyle.body.size * 1.3;
    final transfer = ref.watch(updateDownloadStateProvider);
    final prepared = ref.watch(preparedUpdateStateProvider);
    final loading = ref.watch(loadingProvider(LoadingTag.updateDownload));
    final progress = ref.watch(updateDownloadProgressProvider);
    final phase = prepared != null
        ? _UpdatePhase.ready
        : transfer.error != null
        ? _UpdatePhase.downloadFailed
        : loading
        ? _UpdatePhase.downloading
        : _phase;
    final release = switch (phase) {
      _UpdatePhase.downloading ||
      _UpdatePhase.downloadFailed ||
      _UpdatePhase.ready => transfer.release ?? _release,
      _ => _release,
    };
    final installed = globalState.hasPackageInfo
        ? globalState.packageInfo.labeledVersion
        : '';
    final remote = releaseVersionOf(
      release?['tag_name'] as String? ?? prepared?.tag ?? '',
      release?['name'] as String?,
    );
    final version = switch (phase) {
      _UpdatePhase.found ||
      _UpdatePhase.downloading ||
      _UpdatePhase.ready ||
      _UpdatePhase.downloadFailed => remote,
      _ => installed,
    };
    final versionText = Text(
      version,
      key: const ValueKey('update-version'),
      style: (largeText ? AppTextStyle.title1 : AppTextStyle.largeTitle)
          .of(context, emphasized: true)
          .copyWith(color: palette.text),
    );
    final (status, caption, glyph, color) = switch (phase) {
      _UpdatePhase.checking => (
        l.versionUpdateChecking,
        l.updateCheckingDescription,
        AndroidSettingsGlyphs.refresh,
        _miuiBlue,
      ),
      _UpdatePhase.latest => (
        l.versionUpdateLatest,
        null,
        AndroidSettingsGlyphs.checkCircle,
        _miuiGreen,
      ),
      _UpdatePhase.found => (
        l.versionUpdateFound,
        l.updateInstalledVersion(installed),
        AndroidSettingsGlyphs.sparkle,
        _miuiBlue,
      ),
      _UpdatePhase.downloading => (
        l.versionUpdateDownloading,
        l.updateDownloadingDescription,
        AndroidSettingsGlyphs.cloudDownload,
        _miuiBlue,
      ),
      _UpdatePhase.ready => (
        l.updateDownloadComplete,
        l.updateAndroidInstallDescription,
        AndroidSettingsGlyphs.checkCircle,
        _miuiGreen,
      ),
      _UpdatePhase.failed => (
        l.versionUpdateFailed,
        l.updateCheckFailedDescription,
        AndroidSettingsGlyphs.warning,
        palette.error,
      ),
      _UpdatePhase.downloadFailed => (
        l.updateDownloadFailed,
        l.updateDownloadFailedDescription,
        AndroidSettingsGlyphs.warning,
        palette.error,
      ),
    };
    final label = switch (phase) {
      _UpdatePhase.found => l.update,
      _UpdatePhase.downloading => l.updateDownloadInBackground,
      _UpdatePhase.ready => l.updateInstall,
      _UpdatePhase.failed => l.updateCheckAgain,
      _UpdatePhase.downloadFailed => l.retry,
      _ => l.updateGotIt,
    };
    final busy = (_working || _checking) && phase != _UpdatePhase.downloading;
    final body = release?['body'] as String?;
    final prerelease =
        release == null ? globalState.isPre : isPrereleaseRelease(release);
    final notes =
        body?.trim().isNotEmpty == true &&
            phase != _UpdatePhase.checking &&
            phase != _UpdatePhase.latest &&
            phase != _UpdatePhase.failed
        ? _releaseNotes(context, body)
        : null;
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxHeight = largeText ? constraints.maxHeight : 360.0;
        return _UpdateGlassSurface(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: SafeArea(
              bottom: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _header(context),
                  Flexible(
                    child: SingleChildScrollView(
                      key: const ValueKey('update-content'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 8,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Container(
                            key: const ValueKey('update-summary'),
                            padding: const EdgeInsets.all(16),
                            decoration: ShapeDecoration(
                              color: palette.card,
                              shape: AppShape.xl,
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 48,
                                  height: 48,
                                  decoration: ShapeDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: prerelease
                                          ? const [_miuiOrange, _miuiPink]
                                          : const [_miuiBlue, _miuiPurple],
                                    ),
                                    shape: AppShape.md,
                                  ),
                                  child: Center(
                                    child: phase == _UpdatePhase.checking
                                        ? const CommonCircleLoading(
                                            size: 24,
                                            color: _onAccent,
                                          )
                                        : GlyphIcon(
                                            glyph,
                                            size: 26,
                                            color: _onAccent,
                                          ),
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 9,
                                          vertical: 3,
                                        ),
                                        decoration: ShapeDecoration(
                                          color:
                                              (prerelease
                                                      ? _miuiOrange
                                                      : _miuiBlue)
                                                  .withValues(alpha: 0.12),
                                          shape: AppShape.full,
                                        ),
                                        child: Text(
                                          prerelease
                                              ? l.updatePrereleaseChannel
                                              : l.updateStableChannel,
                                          style: AppTextStyle.footnote
                                              .of(context, emphasized: true)
                                              .copyWith(
                                                color: prerelease
                                                    ? _miuiOrange
                                                    : _miuiBlue,
                                              ),
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      if (largeText)
                                        versionText
                                      else
                                        FittedBox(
                                          fit: BoxFit.scaleDown,
                                          alignment: Alignment.centerLeft,
                                          child: versionText,
                                        ),
                                      const SizedBox(height: 6),
                                      Semantics(
                                        liveRegion: true,
                                        child: Text(
                                          status,
                                          style: AppTextStyle.footnote
                                              .of(context, emphasized: true)
                                              .copyWith(color: color),
                                        ),
                                      ),
                                      if (caption != null)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            top: 4,
                                          ),
                                          child: Text(
                                            caption,
                                            key: const ValueKey(
                                              'update-caption',
                                            ),
                                            style: AppTextStyle.footnote
                                                .of(context)
                                                .copyWith(
                                                  color: palette.secondary,
                                                ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (phase == _UpdatePhase.downloading)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: LinearProgressIndicator(
                                      key: const ValueKey('update-progress'),
                                      value: progress,
                                      color: _miuiBlue,
                                      backgroundColor: _miuiBlue.withValues(
                                        alpha: 0.14,
                                      ),
                                      minHeight: 8,
                                      semanticsLabel:
                                          l.versionUpdateDownloading,
                                    ),
                                  ),
                                  if (progress != null) ...[
                                    const SizedBox(width: 8),
                                    Text(
                                      '${(progress * 100).round()}%',
                                      style: AppTextStyle.footnote
                                          .of(context)
                                          .copyWith(color: palette.text),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          if (notes != null &&
                              notes.toPlainText().trim().isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: Container(
                                padding: const EdgeInsets.all(16),
                                decoration: ShapeDecoration(
                                  color: palette.card,
                                  shape: AppShape.xl,
                                ),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                  Text(
                                    l.updateReleaseNotes,
                                    style: AppTextStyle.headline
                                        .of(context)
                                        .copyWith(color: palette.text),
                                  ),
                                  const SizedBox(height: 8),
                                  Text.rich(notes),
                                ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                    child: Builder(
                      builder: (context) {
                        final secondary =
                            phase == _UpdatePhase.found ||
                                phase == _UpdatePhase.ready ||
                                phase == _UpdatePhase.downloadFailed
                            ? TextButton(
                                onPressed: () => Navigator.of(context).pop(),
                                style: TextButton.styleFrom(
                                  foregroundColor: _miuiBlue,
                                  minimumSize: const Size(48, 48),
                                ),
                                child: Text(l.updateLater),
                              )
                            : null;
                        final primary = _UpdatePrimaryButton(
                          label: label,
                          busy: busy,
                          onPressed: busy
                              ? null
                              : () => unawaited(_accept(phase, release)),
                        );
                        if (largeText) {
                          return Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              primary,
                              if (secondary != null) ...[
                                const SizedBox(height: 4),
                                secondary,
                              ],
                            ],
                          );
                        }
                        return Row(
                          children: [
                            Expanded(child: primary),
                            if (secondary != null) ...[
                              const SizedBox(width: 8),
                              secondary,
                            ],
                          ],
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _UpdateGlassSurface extends StatelessWidget {
  const _UpdateGlassSurface({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      key: const ValueKey('update-surface'),
      decoration: ShapeDecoration(
        color: _UpdatePalette.of(context).surface,
        shape: AppShape.all(AppCorner.alert),
        shadows: const [
          BoxShadow(
            color: Color(0x1f000000),
            blurRadius: 29,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Material(type: MaterialType.transparency, child: child),
    );
  }
}

class _UpdateHeaderButton extends StatelessWidget {
  const _UpdateHeaderButton({
    required this.glyph,
    required this.tooltip,
    required this.onPressed,
  });

  final Glyph glyph;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = _UpdatePalette.of(context);
    return ElasticPress(
      child: IconButton(
        onPressed: onPressed,
        tooltip: tooltip,
        style: IconButton.styleFrom(
          minimumSize: const Size.square(48),
          fixedSize: const Size.square(48),
          shape: AppShape.circle,
          foregroundColor: palette.text,
          backgroundColor: palette.card,
        ).merge(ElasticPress.buttonStyle),
        icon: GlyphIcon(glyph, size: 20),
      ),
    );
  }
}

class _UpdatePrimaryButton extends StatelessWidget {
  const _UpdatePrimaryButton({
    required this.label,
    required this.busy,
    required this.onPressed,
  });

  final String label;
  final bool busy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return ElasticPress(
      enabled: onPressed != null,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: _miuiBlue,
          foregroundColor: _onAccent,
          minimumSize: const Size(0, 52),
          padding: const EdgeInsets.all(12),
          shape: AppShape.full,
        ).merge(ElasticPress.buttonStyle),
        child: busy
            ? CommonCircleLoading(
                size: 22,
                color: _onAccent,
                semanticLabel: label,
              )
            : Text(
                label,
                textAlign: TextAlign.center,
                style: AppTextStyle.headline
                    .of(context)
                    .copyWith(color: _onAccent),
              ),
      ),
    );
  }
}

class UpdatePreferencesSheet extends ConsumerStatefulWidget {
  const UpdatePreferencesSheet({super.key});

  @override
  ConsumerState<UpdatePreferencesSheet> createState() =>
      _UpdatePreferencesSheetState();
}

class _UpdatePreferencesSheetState
    extends ConsumerState<UpdatePreferencesSheet> {
  late bool _check;
  late bool _preloadWifi;
  late bool _autoInstall;
  late bool _notifyOnUpdate;
  late UpdateChannel _channel;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _check = ref.read(appSettingProvider).autoCheckUpdate;
    const extra = UpdatePreferencesData.defaults;
    loadUpdatePreferences().then((loaded) {
      if (!mounted) return;
      setState(() {
        _preloadWifi = loaded.preloadWifi;
        _autoInstall = loaded.autoInstall;
        _notifyOnUpdate = loaded.notifyOnUpdate;
        _channel = effectiveUpdateChannel(
          configured: loaded.channel,
          isPreBuild: globalState.isPre,
        );
      });
    });
    _preloadWifi = extra.preloadWifi;
    _autoInstall = extra.autoInstall;
    _notifyOnUpdate = extra.notifyOnUpdate;
    _channel = effectiveUpdateChannel(
      configured: extra.channel,
      isPreBuild: globalState.isPre,
    );
  }

  Widget _toggle(
    String title,
    bool value,
    ValueChanged<bool> onChanged, {
    required Glyph glyph,
    required Color color,
  }) => ListItem.toggle(
    leading: _MiuiBadge(glyph: glyph, color: color),
    title: Text(title),
    value: value,
    onChanged: _saving ? null : onChanged,
  );

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    ref
        .read(appSettingProvider.notifier)
        .update((state) => state.copyWith(autoCheckUpdate: _check));
    final configured =
        _channel == defaultUpdateChannel(isPreBuild: globalState.isPre)
        ? null
        : _channel;
    await storeUpdatePreferences(
      UpdatePreferencesData(
        preloadWifi: _preloadWifi,
        autoInstall: _autoInstall,
        notifyOnUpdate: _notifyOnUpdate,
        channel: configured,
      ),
    );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    return CommonScaffold(
      title: l.updatePreferencesTitle,
      isLoading: _saving,
      confirmationAction: IconButtonData(
        glyph: AndroidSettingsGlyphs.check,
        tooltip: l.save,
        onPressed: _saving ? null : _save,
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16).copyWith(
          top: context.contentTopPadding,
          bottom: 20 + context.bottomInset,
        ),
        children: [
          generateSection(
            leadingGap: false,
            items: [
              _toggle(
                l.autoCheckUpdate,
                _check,
                (value) => setState(() => _check = value),
                glyph: AndroidSettingsGlyphs.refresh,
                color: _miuiBlue,
              ),
              _toggle(
                l.updateDownloadWifiOnly,
                _preloadWifi,
                (value) => setState(() => _preloadWifi = value),
                glyph: AndroidSettingsGlyphs.cloudDownload,
                color: _miuiGreen,
              ),
              _toggle(
                l.updateNotifyOnUpdate,
                _notifyOnUpdate,
                (value) => setState(() => _notifyOnUpdate = value),
                glyph: AndroidSettingsGlyphs.sparkle,
                color: _miuiOrange,
              ),
            ],
          ),
          generateSection(
            items: [
              IgnorePointer(
                ignoring: _saving,
                child: ListItem<UpdateChannel>.options(
                  leading: const _MiuiBadge(
                    glyph: AndroidSettingsGlyphs.sliders,
                    color: _miuiPurple,
                  ),
                  title: Text(l.updateChannel),
                  subtitle: Text(
                    Localizations.localeOf(context).languageCode == 'zh'
                        ? '预发布只收预发布版，正式版只收正式版'
                        : 'Each channel only receives its own releases',
                  ),
                  options: UpdateChannel.values,
                  value: _channel,
                  textBuilder: (channel) => channel == UpdateChannel.release
                      ? l.updateStableChannel
                      : l.updatePrereleaseChannel,
                  onChanged: (channel) {
                    if (mounted && !_saving) {
                      setState(() => _channel = channel);
                    }
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
