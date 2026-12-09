import 'package:skyward/models/models.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'generated/update.g.dart';

/// The download that finished verification and is waiting for installation.
@Riverpod(keepAlive: true)
class PreparedUpdateState extends _$PreparedUpdateState {
  @override
  PreparedUpdate? build() => null;

  void set(PreparedUpdate? update) => state = update;
}

@Riverpod(keepAlive: true)
class UpdateDownloadState extends _$UpdateDownloadState {
  @override
  ({Map<String, dynamic>? release, String? error}) build() =>
      (release: null, error: null);

  void start(Map<String, dynamic> release) =>
      state = (release: release, error: null);

  void fail(Object error) =>
      state = (release: state.release, error: error.toString());
}
