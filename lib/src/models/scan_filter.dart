import 'package:universal_ble/universal_ble.dart';

class ScanFilter {
  List<String> withServices;
  List<ManufacturerDataFilter> withManufacturerData;
  List<String> withNamePrefix;

  /// Matches devices whose [BleDevice.deviceId] is one of these ids,
  /// compared case-insensitively. As with the other conditions, an empty list
  /// is ignored and the conditions are in `OR` relation.
  ///
  /// Platform notes: on `Android` each id must be a Bluetooth address
  /// (`AA:BB:CC:DD:EE:FF`) and is applied as an OS-level scan filter, so the
  /// scan stays filtered while the app is in the background. On `Linux` it is
  /// applied by the plugin. `Apple`, `Windows` and `Web` throw
  /// [UniversalBleErrorCode.notSupported] when the list is not empty.
  List<String> withDeviceIds;
  List<ExclusionFilter> exclusionFilters;

  ScanFilter({
    this.withServices = const [],
    this.withManufacturerData = const [],
    this.withNamePrefix = const [],
    this.withDeviceIds = const [],
    this.exclusionFilters = const [],
  });

  @override
  String toString() {
    return 'ScanFilter(withServices: $withServices, withManufacturerData: $withManufacturerData, withNamePrefix: $withNamePrefix, withDeviceIds: $withDeviceIds, exclusionFilters: $exclusionFilters)';
  }
}

class ExclusionFilter {
  List<String> services;
  List<ManufacturerDataFilter> manufacturerDataFilter;
  String? namePrefix;

  ExclusionFilter({
    this.services = const [],
    this.manufacturerDataFilter = const [],
    this.namePrefix,
  });

  bool get hasValidFilters =>
      services.isNotEmpty ||
      manufacturerDataFilter.isNotEmpty ||
      (namePrefix?.isNotEmpty ?? false);
}
