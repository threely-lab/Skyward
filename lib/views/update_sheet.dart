import 'dart:async';

import 'package:skyward/common/common.dart';
import 'package:skyward/enum/enum.dart';
import 'package:skyward/features/features.dart';
import 'package:skyward/models/models.dart';
import 'package:skyward/providers/providers.dart';
import 'package:skyward/state.dart';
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

const _updateAccent = Color(0xff3687ed);
const _updateBlack = Color(0xff000000);
const _updatePrimaryForeground = Color(0xffffffff);
const _updateText = Color(0xff1c1b1f);
const _updateSecondaryText = Color(0xff5f636b);
const _updateSurface = Color(0xfff4f5f8);
const _updateSuccess = Color(0xff188038);
const _updateError = Color(0xffb3261e);

Future<void> showUpdateSheet(
  BuildContext context, {
  required Future<Map<String, dynamic>?> Function() check,
}) {
  return showFormSheet<void>(
    context: context,
    forceCenter: true,
    props: const SheetProps(backgroundColor: Colors.transparent),
    builder: (_) => UpdateSheet(check: check),
  );
}

class UpdateSheet extends ConsumerStatefulWidget {
  const UpdateSheet({super.key, required this.check});

  final Future<Map<String, dynamic>?> Function() check;

  @override
  ConsumerState<UpdateSheet> createState() => _UpdateSheetState();
}

class _UpdateSheetState extends ConsumerState<UpdateSheet> {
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
        await action.downloadUpdate(release);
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
                      ? _updateError
                      : _updateAccent,
                ),
          ),
        );
        for (final entry in group.entries) {
          spans.add(TextSpan(text: '• ${entry.text}\n'));
        }
      }
    }
    return TextSpan(
      style: AppTextStyle.subheadline.of(context).copyWith(color: _updateText),
      children: spans,
    );
  }

  Widget _header(BuildContext context) {
    final l = context.appLocalizations;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      child: Row(
        children: [
          _UpdateHeaderButton(
            glyph: AppGlyphs.close,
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
                    .copyWith(color: _updateText),
              ),
            ),
          ),
          _UpdateHeaderButton(
            glyph: AppGlyphs.settings,
            tooltip: l.settings,
            onPressed: () => unawaited(_preferences()),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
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
          .copyWith(color: _updateBlack),
    );
    final (status, caption, glyph, color) = switch (phase) {
      _UpdatePhase.checking => (
        l.versionUpdateChecking,
        l.updateCheckingDescription,
        AppGlyphs.refresh,
        _updateAccent,
      ),
      _UpdatePhase.latest => (
        l.versionUpdateLatest,
        null,
        AppGlyphs.checkCircle,
        _updateSuccess,
      ),
      _UpdatePhase.found => (
        l.versionUpdateFound,
        l.updateInstalledVersion(installed),
        AppGlyphs.sparkle,
        _updateAccent,
      ),
      _UpdatePhase.downloading => (
        l.versionUpdateDownloading,
        l.updateDownloadingDescription,
        AppGlyphs.cloudDownload,
        _updateAccent,
      ),
      _UpdatePhase.ready => (
        l.updateDownloadComplete,
        system.isAndroid
            ? l.updateAndroidInstallDescription
            : l.updateReadyDescription,
        AppGlyphs.checkCircle,
        _updateSuccess,
      ),
      _UpdatePhase.failed => (
        l.versionUpdateFailed,
        l.updateCheckFailedDescription,
        AppGlyphs.warning,
        _updateError,
      ),
      _UpdatePhase.downloadFailed => (
        l.updateDownloadFailed,
        l.updateDownloadFailedDescription,
        AppGlyphs.warning,
        _updateError,
      ),
    };
    final label = switch (phase) {
      _UpdatePhase.found => l.update,
      _UpdatePhase.downloading => l.updateDownloadInBackground,
      _UpdatePhase.ready =>
        system.isAndroid ? l.updateInstall : l.updateInstallAndRestart,
      _UpdatePhase.failed => l.updateCheckAgain,
      _UpdatePhase.downloadFailed => l.retry,
      _ => l.updateGotIt,
    };
    final busy = (_working || _checking) && phase != _UpdatePhase.downloading;
    final body = release?['body'] as String?;
    final notes =
        body?.trim().isNotEmpty == true &&
            phase != _UpdatePhase.checking &&
            phase != _UpdatePhase.latest &&
            phase != _UpdatePhase.failed
        ? _releaseNotes(context, body)
        : null;
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact =
            largeText ||
            constraints.maxWidth < 320 ||
            constraints.maxHeight < 460;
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
                          Align(
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              key: const ValueKey('update-summary'),
                              widthFactor: compact ? 1 : 0.66,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    globalState.isPre
                                        ? l.updatePrereleaseChannel
                                        : l.updateStableChannel,
                                    style: AppTextStyle.footnote
                                        .of(context)
                                        .copyWith(color: _updateSecondaryText),
                                  ),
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
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 4,
                                      ),
                                      decoration: ShapeDecoration(
                                        color: color.withValues(alpha: 0.10),
                                        shape: AppShape.full,
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (phase == _UpdatePhase.checking)
                                            CommonCircleLoading(
                                              size: 18,
                                              color: color,
                                            )
                                          else
                                            GlyphIcon(
                                              glyph,
                                              size: 18,
                                              color: color,
                                            ),
                                          const SizedBox(width: 6),
                                          Flexible(
                                            child: Text(
                                              status,
                                              style: AppTextStyle.footnote
                                                  .of(context, emphasized: true)
                                                  .copyWith(color: color),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  if (caption != null)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 6),
                                      child: Text(
                                        caption,
                                        key: const ValueKey('update-caption'),
                                        style: AppTextStyle.footnote
                                            .of(context)
                                            .copyWith(
                                              color: _updateSecondaryText,
                                            ),
                                      ),
                                    ),
                                ],
                              ),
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
                                      color: _updateAccent,
                                      minHeight: 6,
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
                                          .copyWith(color: _updateText),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          if (notes != null &&
                              notes.toPlainText().trim().isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(
                                    l.updateReleaseNotes,
                                    style: AppTextStyle.headline
                                        .of(context)
                                        .copyWith(color: _updateText),
                                  ),
                                  const SizedBox(height: 8),
                                  Text.rich(notes),
                                ],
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
                                  foregroundColor: _updateAccent,
                                  minimumSize: const Size(48, 48),
                                ),
                                child: Text(l.updateLater),
                              )
                            : phase == _UpdatePhase.downloading &&
                                  !system.isAndroid
                            ? TextButton(
                                onPressed: ref
                                    .read(commonActionProvider.notifier)
                                    .cancelUpdateDownload,
                                style: TextButton.styleFrom(
                                  foregroundColor: _updateAccent,
                                  minimumSize: const Size(48, 48),
                                ),
                                child: Text(l.cancel),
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

  static const _backdrop = 'assets/images/update_backdrop.jpg';
  static const _backdropLift = 60.0;
  static const _backdropRightInset = 72.0;

  @override
  Widget build(BuildContext context) {
    final plain = MediaQuery.highContrastOf(context);
    return DecoratedBox(
      key: const ValueKey('update-surface'),
      decoration: ShapeDecoration(
        color: _updateSurface,
        shape: AppShape.all(AppCorner.alert),
        shadows: const [
          BoxShadow(
            color: Color(0x1f000000),
            blurRadius: 29,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          if (!plain)
            Positioned(
              top: -_backdropLift,
              right: 0,
              bottom: _backdropLift,
              left: 0,
              child: IgnorePointer(
                child: Transform.translate(
                  offset: const Offset(-_backdropRightInset, 0),
                  child: Align(
                    alignment: Alignment.bottomRight,
                    child: FractionallySizedBox(
                      widthFactor: 0.72,
                      child: AspectRatio(
                        aspectRatio: 1.5,
                        child: ShaderMask(
                          blendMode: BlendMode.dstIn,
                          shaderCallback: (bounds) => const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.transparent,
                              Colors.black,
                              Colors.black,
                              Colors.transparent,
                            ],
                            stops: [0, 0.16, 0.84, 1],
                          ).createShader(bounds),
                          child: ColorFiltered(
                            colorFilter: const ColorFilter.matrix([
                              0.74816,
                              0.2288,
                              0.02304,
                              0,
                              0,
                              0.06816,
                              0.9088,
                              0.02304,
                              0,
                              0,
                              0.06816,
                              0.2288,
                              0.70304,
                              0,
                              0,
                              0,
                              0,
                              0,
                              1,
                              0,
                            ]),
                            child: Image.asset(
                              _backdrop,
                              key: const ValueKey('update-backdrop'),
                              fit: BoxFit.cover,
                              filterQuality: FilterQuality.medium,
                              excludeFromSemantics: true,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    stops: const [0, 0.30, 0.55, 0.78, 1],
                    colors: [
                      _updateSurface,
                      _updateSurface.withValues(alpha: 0.96),
                      _updateSurface.withValues(alpha: 0.72),
                      _updateSurface.withValues(alpha: 0.28),
                      _updateSurface.withValues(alpha: 0.02),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Material(type: MaterialType.transparency, child: child),
        ],
      ),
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
    return ElasticPress(
      child: IconButton(
        onPressed: onPressed,
        tooltip: tooltip,
        style: IconButton.styleFrom(
          minimumSize: const Size.square(48),
          fixedSize: const Size.square(48),
          shape: AppShape.circle,
          foregroundColor: _updateText,
          backgroundColor: _updatePrimaryForeground.withValues(alpha: 0.72),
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
          backgroundColor: _updateBlack,
          foregroundColor: _updatePrimaryForeground,
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.all(12),
          shape: AppShape.md,
        ).merge(ElasticPress.buttonStyle),
        child: busy
            ? CommonCircleLoading(
                size: 22,
                color: _updatePrimaryForeground,
                semanticLabel: label,
              )
            : Text(
                label,
                textAlign: TextAlign.center,
                style: AppTextStyle.headline
                    .of(context)
                    .copyWith(color: _updatePrimaryForeground),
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

  Widget _toggle(String title, bool value, ValueChanged<bool> onChanged) =>
      ListItem.toggle(
        title: Text(title),
        value: value,
        onChanged: _saving ? null : onChanged,
      );

  Future<void> _setAutomatic(bool enabled) async {
    if (!enabled) {
      setState(() => _autoInstall = false);
      return;
    }
    final l = context.appLocalizations;
    final allowed = await dialogs.showMessage(
      title: l.updateAutomaticInstallTitle,
      message: TextSpan(text: l.updateAutomaticInstallDescription),
      confirmText: l.updateAutomaticInstallAllow,
      cancelText: l.updateAutomaticInstallManual,
    );
    if (allowed == true && mounted) setState(() => _autoInstall = true);
  }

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
        glyph: AppGlyphs.check,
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
              ),
              _toggle(
                l.updateDownloadWifiOnly,
                _preloadWifi,
                (value) => setState(() => _preloadWifi = value),
              ),
              _toggle(
                l.updateNotifyOnUpdate,
                _notifyOnUpdate,
                (value) => setState(() => _notifyOnUpdate = value),
              ),
              if (system.isDesktop)
                _toggle(
                  l.updateAutoInstallDesktop,
                  _autoInstall,
                  (value) => unawaited(_setAutomatic(value)),
                ),
            ],
          ),
          generateSection(
            items: [
              IgnorePointer(
                ignoring: _saving,
                child: ListItem<UpdateChannel>.options(
                  title: Text(l.updateChannel),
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
