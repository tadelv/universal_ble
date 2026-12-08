import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:universal_ble/src/universal_ble.g.dart';
import 'package:universal_ble/src/universal_ble_pigeon/universal_ble_pigeon_channel.dart';
import 'package:universal_ble/universal_ble.dart';

const _prefix = 'dev.flutter.pigeon.universal_ble.UniversalBlePlatformChannel';
const _codec = UniversalBlePlatformChannel.pigeonChannelCodec;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final sentFilters = <UniversalScanFilter?>[];

  setUp(() {
    sentFilters.clear();
    messenger.setMockMessageHandler('$_prefix.requestPermissions', (_) async {
      return _codec.encodeMessage(<Object?>[null]);
    });
    messenger.setMockMessageHandler('$_prefix.startScan', (message) async {
      final args = _codec.decodeMessage(message) as List<Object?>;
      sentFilters.add(args[0] as UniversalScanFilter?);
      return _codec.encodeMessage(<Object?>[null]);
    });
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMessageHandler('$_prefix.requestPermissions', null);
    messenger.setMockMessageHandler('$_prefix.startScan', null);
  });

  test('Android receives the device ids', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;

    await UniversalBlePigeonChannel.instance.startScan(
      scanFilter: ScanFilter(withDeviceIds: ['AA:BB:CC:DD:EE:01']),
    );

    expect(sentFilters.single!.withDeviceIds, ['AA:BB:CC:DD:EE:01']);
  });

  test('a filter without device ids sends an empty list', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;

    await UniversalBlePigeonChannel.instance.startScan(
      scanFilter: ScanFilter(withNamePrefix: ['PEARL']),
    );
    await UniversalBlePigeonChannel.instance.startScan();

    expect(sentFilters.map((filter) => filter!.withDeviceIds), [
      isEmpty,
      isEmpty,
    ]);
  });

  for (final platform in [
    TargetPlatform.iOS,
    TargetPlatform.macOS,
    TargetPlatform.windows,
  ]) {
    test('${platform.name} rejects device ids without scanning', () async {
      debugDefaultTargetPlatformOverride = platform;

      await expectLater(
        UniversalBlePigeonChannel.instance.startScan(
          scanFilter: ScanFilter(withDeviceIds: ['AA:BB:CC:DD:EE:01']),
        ),
        throwsA(
          isA<UniversalBleException>().having(
            (e) => e.code,
            'code',
            UniversalBleErrorCode.notSupported,
          ),
        ),
      );
      expect(sentFilters, isEmpty);
    });

    test('${platform.name} scans as before without device ids', () async {
      debugDefaultTargetPlatformOverride = platform;

      await UniversalBlePigeonChannel.instance.startScan(
        scanFilter: ScanFilter(withNamePrefix: ['PEARL']),
      );

      expect(sentFilters.single!.withNamePrefix, ['PEARL']);
    });
  }
}
