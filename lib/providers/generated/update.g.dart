// GENERATED CODE - DO NOT MODIFY BY HAND

part of '../update.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The download that finished verification and is waiting for installation.

@ProviderFor(PreparedUpdateState)
final preparedUpdateStateProvider = PreparedUpdateStateProvider._();

/// The download that finished verification and is waiting for installation.
final class PreparedUpdateStateProvider
    extends $NotifierProvider<PreparedUpdateState, PreparedUpdate?> {
  /// The download that finished verification and is waiting for installation.
  PreparedUpdateStateProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'preparedUpdateStateProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$preparedUpdateStateHash();

  @$internal
  @override
  PreparedUpdateState create() => PreparedUpdateState();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(PreparedUpdate? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PreparedUpdate?>(value),
    );
  }
}

String _$preparedUpdateStateHash() =>
    r'cd9db9186c6988b7c738aceab515c1c8fe28f260';

/// The download that finished verification and is waiting for installation.

abstract class _$PreparedUpdateState extends $Notifier<PreparedUpdate?> {
  PreparedUpdate? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<PreparedUpdate?, PreparedUpdate?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<PreparedUpdate?, PreparedUpdate?>,
              PreparedUpdate?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}

@ProviderFor(UpdateDownloadState)
final updateDownloadStateProvider = UpdateDownloadStateProvider._();

final class UpdateDownloadStateProvider
    extends
        $NotifierProvider<
          UpdateDownloadState,
          ({String? error, Map<String, dynamic>? release})
        > {
  UpdateDownloadStateProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'updateDownloadStateProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$updateDownloadStateHash();

  @$internal
  @override
  UpdateDownloadState create() => UpdateDownloadState();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(
    ({String? error, Map<String, dynamic>? release}) value,
  ) {
    return $ProviderOverride(
      origin: this,
      providerOverride:
          $SyncValueProvider<({String? error, Map<String, dynamic>? release})>(
            value,
          ),
    );
  }
}

String _$updateDownloadStateHash() =>
    r'9c760eaa99076a1fe8252e62a9daf00692520712';

abstract class _$UpdateDownloadState
    extends $Notifier<({String? error, Map<String, dynamic>? release})> {
  ({String? error, Map<String, dynamic>? release}) build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref
            as $Ref<
              ({String? error, Map<String, dynamic>? release}),
              ({String? error, Map<String, dynamic>? release})
            >;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<
                ({String? error, Map<String, dynamic>? release}),
                ({String? error, Map<String, dynamic>? release})
              >,
              ({String? error, Map<String, dynamic>? release}),
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
