import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:skyward/common/constant.dart';
import 'package:skyward/core/controller.dart';
import 'package:skyward/enum/enum.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('initial geo files match the selected core', () {
    const rustCore = String.fromEnvironment('APP_CHANNEL') == 'rust';
    expect(
      CoreController.initialGeoFileNames,
      rustCore
          ? ['GEOIP.dat', 'GEOSITE.dat']
          : ['GEOIP.metadb', 'GEOIP.dat', 'GEOSITE.dat', 'ASN.mmdb'],
    );
    expect(
      supportedGeoResources,
      rustCore ? [GeoResource.GEOIP, GeoResource.GEOSITE] : GeoResource.values,
    );
  });

  test('every initial geo file is present in the asset bundle', () async {
    for (final name in CoreController.initialGeoFileNames) {
      final data = await rootBundle.load('assets/data/$name');
      expect(data.lengthInBytes, greaterThan(0), reason: name);
    }
  });
}
