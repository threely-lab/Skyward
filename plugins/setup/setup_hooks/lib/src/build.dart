import 'dart:io';

import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

import 'build_cache.dart';
import 'error.dart';
import 'fingerprint.dart';
import 'go_builder.dart';
import 'options.dart';
import 'rust_builder.dart';
import 'target.dart';
import 'util.dart';

final _log = Logger('setup_hooks');

class BuildRequest {
  const BuildRequest({
    required this.rootDir,
    required this.target,
    this.harnessDir,
    this.rustCorePath,
  });

  final String rootDir;
  final Target target;

  final String? harnessDir;
  final String? rustCorePath;
}

class BuildReport {
  const BuildReport({
    required this.inputs,
    required this.outputs,
    required this.rebuilt,
  });

  final List<String> inputs;
  final List<String> outputs;
  final bool rebuilt;

  /// A directory dependency hashes child names, not content, so a deleted
  /// artifact still reruns the hook without rereading the Core.
  List<String> get outputDirectories =>
      {for (final output in outputs) p.dirname(output)}.toList()..sort();
}

/// The Helper embeds the Core's SHA256, so the Core is built first.
Future<BuildReport> buildPlatform(BuildRequest request) async {
  final stopwatch = Stopwatch()..start();
  final target = request.target;
  final rootDir = request.rootDir;
  final config = BuildConfig.load(rootDir: rootDir);
  final cache = BuildCache(rootDir: rootDir);
  final notice = BuildNotice();
  final harnessInputs = switch (request.harnessDir) {
    null => const <String>[],
    final dir => collectPackageInputs(dir),
  };

  final rustCore = request.rustCorePath;
  final core = rustCore == null
      ? await GoBuilder(
          rootDir: rootDir,
          config: config,
          cache: cache,
          notice: notice,
          harnessInputs: harnessInputs,
        ).build(target)
      : _stageRustCore(rootDir, config, target, rustCore);
  if (!target.hasHelper) {
    _log.info('Done in ${stopwatch.elapsed}: ${core.primaryOutput}');
    return _report([core]);
  }

  final coreSha256 = await calcSha256(core.primaryOutput);
  final helper = await RustBuilder(
    rootDir: rootDir,
    config: config,
    cache: cache,
    notice: notice,
    harnessInputs: harnessInputs,
  ).build(target, coreSha256);
  final manifestPath = p.join(
    rootDir,
    config.outputDir,
    target.platformDir,
    coreManifestName,
  );
  writeCoreManifest(path: manifestPath, coreSha256: coreSha256);

  _log.info(
    'Done in ${stopwatch.elapsed}: ${core.primaryOutput}, '
    '${helper.primaryOutput}',
  );
  return _report([core, helper], extraOutputs: [manifestPath]);
}

BuildExecution _stageRustCore(
  String rootDir,
  BuildConfig config,
  Target target,
  String source,
) {
  if (target.goos != 'windows' || target.goarch != 'amd64') {
    throw BuildException('The prebuilt Rust Core requires Windows amd64');
  }
  final input = File(p.absolute(source));
  if (!input.existsSync()) {
    throw BuildException('Rust Core not found: ${input.path}');
  }
  final output = p.join(
    rootDir,
    config.outputDir,
    target.platformDir,
    '${config.coreName}${target.executableExtension}',
  );
  ensureDir(p.dirname(output));
  copyFile(input.path, output);
  final inputs = [input.path];
  final outputs = [output];
  for (final name in ['wintun.dll', 'WINTUN-LICENSE.txt']) {
    final dependency = p.join(p.dirname(input.path), name);
    if (!File(dependency).existsSync()) {
      throw BuildException('Rust Core dependency not found: $dependency');
    }
    final staged = p.join(p.dirname(output), name);
    copyFile(dependency, staged);
    inputs.add(dependency);
    outputs.add(staged);
  }
  return BuildExecution(
    primaryOutput: output,
    rebuilt: true,
    inputs: inputs,
    outputs: outputs,
  );
}

BuildReport _report(
  List<BuildExecution> results, {
  List<String> extraOutputs = const [],
}) {
  final inputs = <String>{};
  final outputs = <String>{};
  for (final result in results) {
    inputs.addAll(result.inputs);
    outputs.addAll(result.outputs);
  }
  outputs.addAll(extraOutputs);
  return BuildReport(
    inputs: inputs.toList()..sort(),
    outputs: outputs.toList()..sort(),
    rebuilt: results.any((result) => result.rebuilt),
  );
}
