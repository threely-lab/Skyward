import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skyward/common/constant.dart';
import 'package:skyward/core/controller.dart';
import 'package:skyward/enum/enum.dart';

import '../helpers/app_paths.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('initial geo files match the selected core', () {
    const rustCore = String.fromEnvironment('APP_CHANNEL') == 'rust';
    expect(
      CoreController.initialGeoFileNames,
      rustCore
          ? ['GEOIP.metadb', 'ASN.mmdb']
          : ['GEOIP.metadb', 'GEOIP.dat', 'GEOSITE.dat', 'ASN.mmdb'],
    );
    expect(supportedGeoResources, GeoResource.values);
  });

  test('every initial geo file is present in the asset bundle', () async {
    for (final name in CoreController.initialGeoFileNames) {
      final data = await rootBundle.load('assets/data/$name');
      expect(data.lengthInBytes, greaterThan(0), reason: name);
    }
  });

  test(
    'initialization copies bundled files and preserves downloaded updates',
    () async {
      final home = await Directory.systemTemp.createTemp('skyward-geo-assets-');
      addTearDown(() => home.delete(recursive: true));
      await useAppPaths(home);
      await CoreController.initGeo();
      for (final name in CoreController.initialGeoFileNames) {
        final bundled = await rootBundle.load('assets/data/$name');
        final file = File('${home.path}/$name');
        expect(await file.length(), bundled.lengthInBytes);
        expect(
          await sha256.bind(file.openRead()).first,
          sha256.convert(
            bundled.buffer.asUint8List(
              bundled.offsetInBytes,
              bundled.lengthInBytes,
            ),
          ),
        );
        await file.writeAsBytes([1, 2, 3]);
      }

      await CoreController.initGeo();
      for (final name in CoreController.initialGeoFileNames) {
        expect(await File('${home.path}/$name').readAsBytes(), [1, 2, 3]);
      }
    },
  );

  test(
    'Rust bundles MMDB and ASN for use before the first VPN connection',
    () async {
      if (const String.fromEnvironment('APP_CHANNEL') != 'rust') return;
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      expect(
        manifest.listAssets().where((name) => name.startsWith('assets/data/')),
        unorderedEquals(['assets/data/GEOIP.metadb', 'assets/data/ASN.mmdb']),
      );
    },
  );
}
