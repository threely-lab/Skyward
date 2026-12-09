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
import 'package:flutter_svg/flutter_svg.dart';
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

Future<void> showUpdateSheet(
  BuildContext context, {
  required Future<Map<String, dynamic>?> Function() check,
}) => showSheet<void>(
  context: context,
  props: const SheetProps(
    detents: [0.74, 0.94],
    backgroundColor: Colors.transparent,
  ),
  builder: (_) => UpdateSheet(check: check),
);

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
                      ? context.colorScheme.error
                      : context.colorScheme.primary,
                ),
          ),
        );
        for (final entry in group.entries) {
          spans.add(TextSpan(text: '• ${entry.text}\n'));
        }
      }
    }
    return TextSpan(
      style: AppTextStyle.subheadline.of(context),
      children: spans,
    );
  }

  Widget _header(BuildContext context) {
    final l = context.appLocalizations;
    return SheetToolBar(
      dragHandle: SheetProvider.of(context)?.type == SheetType.bottomSheet,
      appBar: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            _UpdateHeaderButton(
              glyph: AppGlyphs.close,
              tooltip: l.close,
              onPressed: () => Navigator.of(context).pop(),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text(
                  l.update,
                  textAlign: TextAlign.center,
                  style: AppTextStyle.headline.of(context),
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
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.appLocalizations;
    final scheme = context.colorScheme;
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
    final (status, caption, glyph, color) = switch (phase) {
      _UpdatePhase.checking => (
        l.versionUpdateChecking,
        l.updateCheckingDescription,
        AppGlyphs.refresh,
        scheme.primary,
      ),
      _UpdatePhase.latest => (
        l.versionUpdateLatest,
        l.updateLatestDescription,
        AppGlyphs.checkCircle,
        scheme.success,
      ),
      _UpdatePhase.found => (
        l.versionUpdateFound,
        l.updateInstalledVersion(installed),
        AppGlyphs.sparkle,
        scheme.primary,
      ),
      _UpdatePhase.downloading => (
        l.versionUpdateDownloading,
        l.updateDownloadingDescription,
        AppGlyphs.cloudDownload,
        scheme.primary,
      ),
      _UpdatePhase.ready => (
        l.updateDownloadComplete,
        system.isAndroid
            ? l.updateAndroidInstallDescription
            : l.updateReadyDescription,
        AppGlyphs.checkCircle,
        scheme.success,
      ),
      _UpdatePhase.failed => (
        l.versionUpdateFailed,
        l.updateCheckFailedDescription,
        AppGlyphs.warning,
        scheme.error,
      ),
      _UpdatePhase.downloadFailed => (
        l.updateDownloadFailed,
        l.updateDownloadFailedDescription,
        AppGlyphs.warning,
        scheme.error,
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
    return _UpdateGlassSurface(
      child: SafeArea(
        top: SheetProvider.of(context)?.type != SheetType.bottomSheet,
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(context),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final spacious =
                      constraints.maxHeight > 350 &&
                      MediaQuery.textScalerOf(context).scale(17) < 26;
                  return SingleChildScrollView(
                    key: const ValueKey('update-content'),
                    padding: EdgeInsets.fromLTRB(
                      24,
                      spacious ? 24 : 12,
                      24,
                      24,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (spacious) ...[
                          ExcludeSemantics(
                            child: Center(
                              child: SvgPicture.asset(
                                'assets/images/update_rocket.svg',
                                width: 104,
                                height: 104,
                              ),
                            ),
                          ),
                          const SizedBox(height: 20),
                        ],
                        Text(
                          globalState.isPre
                              ? l.updatePrereleaseChannel
                              : l.updateStableChannel,
                          textAlign: TextAlign.center,
                          style: AppTextStyle.footnote
                              .of(context)
                              .copyWith(color: scheme.onSurfaceVariant),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          version,
                          key: const ValueKey('update-version'),
                          textAlign: TextAlign.center,
                          style: AppTextStyle.display
                              .of(context, emphasized: true)
                              .copyWith(color: scheme.primary),
                        ),
                        const SizedBox(height: 20),
                        Semantics(
                          liveRegion: true,
                          child: Center(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 9,
                              ),
                              decoration: ShapeDecoration(
                                color: color.withValues(alpha: 0.10),
                                shape: AppShape.full,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (phase == _UpdatePhase.checking)
                                    SizedBox.square(
                                      dimension: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: color,
                                      ),
                                    )
                                  else
                                    GlyphIcon(glyph, size: 18, color: color),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      status,
                                      textAlign: TextAlign.center,
                                      style: AppTextStyle.subheadline
                                          .of(context, emphasized: true)
                                          .copyWith(color: color),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          caption,
                          textAlign: TextAlign.center,
                          style: AppTextStyle.subheadline
                              .of(context)
                              .copyWith(color: scheme.onSurfaceVariant),
                        ),
                        if (phase == _UpdatePhase.downloading) ...[
                          const SizedBox(height: 24),
                          LinearProgressIndicator(
                            key: const ValueKey('update-progress'),
                            value: progress,
                            minHeight: 6,
                            semanticsLabel: l.versionUpdateDownloading,
                          ),
                          if (progress != null) ...[
                            const SizedBox(height: 10),
                            Text(
                              '${(progress * 100).round()}%',
                              textAlign: TextAlign.center,
                              style: AppTextStyle.subheadline.of(context),
                            ),
                          ],
                        ],
                        if (notes != null &&
                            notes.toPlainText().trim().isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 28),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  l.updateReleaseNotes,
                                  style: AppTextStyle.headline.of(context),
                                ),
                                const SizedBox(height: 8),
                                Text.rich(notes),
                              ],
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
            SheetOverhangLift(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  24,
                  12,
                  24,
                  16 + context.bottomInset,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _UpdatePrimaryButton(
                      label: label,
                      busy: busy,
                      onPressed: busy
                          ? null
                          : () => unawaited(_accept(phase, release)),
                    ),
                    if (phase == _UpdatePhase.found ||
                        phase == _UpdatePhase.ready ||
                        phase == _UpdatePhase.downloadFailed)
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 48),
                        ),
                        child: Text(l.updateLater),
                      ),
                    if (phase == _UpdatePhase.downloading && !system.isAndroid)
                      TextButton(
                        onPressed: ref
                            .read(commonActionProvider.notifier)
                            .cancelUpdateDownload,
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 48),
                        ),
                        child: Text(l.cancel),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _UpdateGlassSurface extends StatelessWidget {
  const _UpdateGlassSurface({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final animation = ModalRoute.of(context)?.animation;
    final content = DecoratedBox(
      decoration: ShapeDecoration(
        color: SurfaceLevel.page
            .colorOf(scheme)
            .withValues(
              alpha: MediaQuery.highContrastOf(context) ? 0.98 : 0.88,
            ),
        shape: SheetProvider.of(context)?.type == SheetType.bottomSheet
            ? AppShape.top(AppCorner.xxl)
            : AppShape.none,
        shadows: menuShadows(scheme),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            stops: const [0, 0.32, 1],
            colors: [
              Colors.white.withValues(alpha: dark ? 0.09 : 0.48),
              scheme.surface.withValues(alpha: 0),
              scheme.primary.withValues(alpha: dark ? 0.025 : 0.035),
            ],
          ),
        ),
        child: Material(type: MaterialType.transparency, child: child),
      ),
    );
    if (animation == null || MediaQuery.disableAnimationsOf(context)) {
      return content;
    }
    return FadeTransition(
      opacity: animation.drive(CurveTween(curve: const Interval(0, 0.65))),
      child: content,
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
          backgroundColor: context.colorScheme.onSurface.withValues(
            alpha: 0.06,
          ),
        ).merge(ElasticPress.buttonStyle),
        icon: GlyphIcon(glyph, size: 22),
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
    final scheme = context.colorScheme;
    return ElasticPress(
      enabled: onPressed != null,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          shape: AppShape.md,
          gradient: LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [
              Color.lerp(scheme.primary, scheme.onPrimary, 0.07)!,
              scheme.primary,
            ],
          ),
          shadows: [
            BoxShadow(
              color: scheme.primary.withValues(alpha: 0.18),
              blurRadius: 16,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: FilledButton(
          onPressed: onPressed,
          style: FilledButton.styleFrom(
            backgroundColor: Colors.transparent,
            disabledBackgroundColor: Colors.transparent,
            foregroundColor: scheme.onPrimary,
            disabledForegroundColor: scheme.onPrimary,
            minimumSize: const Size(0, 56),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            shape: AppShape.md,
          ).merge(ElasticPress.buttonStyle),
          child: busy
              ? SizedBox.square(
                  dimension: 22,
                  child: CircularProgressIndicator(
                    color: scheme.onPrimary,
                    strokeWidth: 2,
                    semanticsLabel: label,
                  ),
                )
              : Text(
                  label,
                  textAlign: TextAlign.center,
                  style: AppTextStyle.headline.of(context),
                ),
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
