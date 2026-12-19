## Unreleased

* Add an optional synchronous `beforeDispatch` guard to `UniversalBle.write` (pass a synchronous function, not an async one): it runs once at dispatch, immediately before the platform write, including on idle queues and `QueueType.none`, and never at enqueue or for cleared, superseded or rejected commands. A synchronous throw reaches that write's caller unchanged without a platform call, retry or queue fault. It is not cancellation after submission and not a radio delivery guarantee.
* Add `ScanFilter.withDeviceIds`: an OS-level device-address scan filter on Android, a plugin-side filter on Linux, and `notSupported` on Apple, Windows and Web.
* Android: bound explicit disconnect completion with an exact-GATT fallback, preserving GATT ownership and cache when close fails.
* Android: reject a STATE_CONNECTED callback whose GATT status is not success instead of publishing a connection.
* Android: prevent delayed disconnect notifications from a closed GATT from affecting a replacement connection to the same device.
* Windows: cancel pending connection attempts before they can publish a late connection.
* Windows: release scan watchers, connection callbacks, and GATT resources when the plugin is destroyed.
* Android: close central GATT resources and unregister the host channel when the Flutter engine detaches.
* Darwin: normalize device IDs before tracking native operations so CoreBluetooth callbacks complete across UUID case differences.
* Darwin: complete writes without response when CoreBluetooth accepts them and fail buffered writes on disconnect.
* Confirm the link state before a disconnect drains a device's command queue: the queue is preserved only when the platform authoritatively reports `connected`; a `connecting` link (a reconnect in progress) does not keep the previous link's queued work alive and its pending commands are cleared, and commands held during a `connected` confirmation resume only after the active command completes.

## 2.2.6

* Linux: cancel the original in-flight BlueZ connection attempt when disconnecting after a timeout or racing connect.
* Android: report scans as active only after `BluetoothLeScanner` starts.
* Linux: attach value listeners when BlueZ already reports a characteristic as notifying.
* Build the Windows, macOS, and iOS examples in pull request CI.

## 2.2.5

* Rebuild the Linux BlueZ runtime after D-Bus owner replacement.
* Add bounded Linux service discovery and `servicesNotResolved` errors.
* Support Linux GATT cache reset while preserving paired devices.

## 2.2.4

* Android: serialize GATT state and callback completion on the main handler, close temporary service-discovery clients on every terminal path, and isolate pending operations from stale GATT instances.
* Android: enable local notification routing before CCCD writes and restore it when descriptor setup fails.
* Android: report synchronous scan-start failures to callers, keep scan state truthful across failures and duplicate starts, and use monotonic scan throttling.
* Propagate disconnect failures and timeouts to callers instead of completing successfully.

## 2.2.3

* Android: enforce a two-second gap between GATT disconnect and reconnect, measured from the latest disconnect event.
* Android: report delayed connection startup failures, cancel stale pending reconnects, and normalize device IDs across connection lifecycle state.

## 2.2.2

* iOS/macOS: connecting a peripheral returned by `getSystemDevices()` now attaches to an existing system connection and reports it as connected.

## 2.2.1

Queue timeout recovery and diagnostics.

* **BREAKING (behavior)**: a queued command timeout now faults that queue generation because Dart cannot cancel its underlying native Future. Pending and new commands fail with `operationCancelled` until the queue is explicitly cleared or its per-device connection disconnects; late native completion cannot dispatch them. `QueueType.none` remains unprotected by design.
* Add `getQueueDiagnostics(id)` with payload-free pending/unresolved-active counts and a dedicated `QueueDiagnosticsState`; clear results retain the existing `QueueLifecycleState` values.
* Add `UniversalBle.globalQueueId` for targeted recovery of the global queue without importing internal implementation files.
* Replacing the `UniversalBle` platform instance now wires the replacement before clearing old queue generations, so re-entrant commands from clear callbacks use the new platform and old fault state cannot leak across instances.
* Add `clearQueueWithError(id, error: ...)` to complete pending commands in a selected queue with the caller-supplied error. Existing `clearQueue()` calls keep their default cancellation behavior; already-running BLE operations are not cancelled.
* Add `clearQueueWithResult()` with deterministic per-queue and aggregate cancellation diagnostics, including pending/active counts, typed error codes, and final queue state without BLE payloads.

## 2.2.0

Multi-device queue isolation + connect-lifecycle hardening (fbp-inspired).

* **BREAKING**: `disconnect()` no longer goes through the command queue (its `queueId` parameter was removed). Teardown must never wait behind pending — possibly stalled — commands of the device being torn down. Writes you `await` before disconnecting still complete first.
* Queue drain on disconnect: when a device disconnects, its pending queued commands fail immediately with `UniversalBleErrorCode.deviceDisconnected` instead of each burning its own timeout. Only queues keyed by deviceId are affected (`QueueType.perDevice`); the global queue and custom `queueId` queues are untouched.
* `connect()` timeout now cancels the pending native connect attempt (best-effort platform disconnect). Previously the OS could complete the connection later with nobody listening — a stranded "zombie" link.
* **BREAKING (behavior)**: removed the Android-native GATT-133 retry added in 2.1.1. It forwarded the disconnect to Dart *before* retrying, so app-level reconnects raced the native retry with competing `connectGatt` clients — itself a classic 133 cause. GATT-133 is still surfaced as `gattError`; retry policy belongs to the caller, which should retry only operations that are safe to repeat.
* Android: enforce a 2s minimum gap between `connectGatt` and disconnect (flutter_blue_plus `androidDelay` pattern, Google issue 37121040) to avoid stranding connections the stack no longer tracks.
* Android: close the GATT client when cancelling a connect attempt that never reached `STATE_CONNECTED` — Android delivers no callback for those, and leaked clients (capped at 32) surface as GATT-133 later.
* Android: on adapter off, fail all pending operations and close all GATT clients (Android does not reliably deliver per-device callbacks when the adapter goes down). Devices report disconnect with error `"ADAPTER_OFF"`.
* Add `UniversalBle.scanFailureStream` + `onScanFailure` — surfaces Android `ScanCallback.onScanFailed`, previously swallowed (log-only). Notably `ScanFailureReason.scanningTooFrequently` (Android's 5-scans/30s throttle), which is otherwise indistinguishable from an empty scan.
* Add `UniversalBle.clearGattCache(deviceId)` (Android only, `BleCapabilities.supportsClearGattCacheApi`) — clears Android's GATT service cache via `BluetoothGatt#refresh()`; remedy for stale service caches after peripheral firmware updates.
* Removed stale plugin-template Kotlin test that referenced a nonexistent `onMethodCall` and broke `testDebugUnitTest` compilation.

## 2.1.2
* Add `gattError` to `UniversalBleErrorCode` — Android GATT status 133 (GATT_ERROR) is now surfaced as a distinct error code instead of collapsing to `unknownError`. Status 133 is often transient, but retry policy belongs to the consumer because not every operation is safe to repeat. The raw GATT status code is included in the exception details.

## 2.1.1
* Android: GATT 133 retry — up to 3 attempts with 500ms→1000ms→1500ms backoff on ERROR_GATT disconnect. Common on older Android BLE stacks; retry often succeeds on the second attempt.
* Add `connectionUpdateStream` to public API — unlike `connectionStream` which emits only bool, this stream emits full `(deviceId, isConnected, error)` record so callers can log native disconnect reason codes (e.g. 'GATT_CONN_TIMEOUT') for diagnostics.
* Add write coalescing support: `coalesceKey` parameter on `writeValue` deduplicates pending writes to the same characteristic, preventing queue bloat from rapid repeated writes.
* Merged upstream v2.1.0 (queueId, legacy scan, Kotlin 2.x fix, manufacturer data merge)
* Android: Fix BluetoothDevice null-safety compile error under Kotlin 2.x
* Android: Make Android write-completion delivery thread-safe
* Fix `BleCharacteristic` equality and `hashCode` to compare `properties` by value
* Handle device IDs case-insensitively

## 2.1.0
* Add optional `queueId` parameter to all APIs
* iOS/macOS: add opt-in `AppleConnectionOptions` to `connect` (via `ConnectionPlatformConfig`) — map to `CBConnectPeripheralOptionNotifyOnConnectionKey`, `NotifyOnDisconnectionKey` and `NotifyOnNotificationKey`, so a suspended app is relaunched into the background to handle connection events (e.g. auto-reconnect while the phone is locked)
* Android: add `legacy` to `AndroidOptions` — set `legacy: true` to scan legacy BLE 4.x advertisements (e.g. ESP32) on API 26+; default (`null`/`false`) keeps extended-advertisement scanning unchanged from prior releases
* Android: add `addServicesInScanResponse` to `PeripheralAndroidOptions` - set `addServicesInScanResponse: true` to Put advertised service UUIDs in the scan response instead of the primary advertisement
* Android: merge manufacturer data with duplicate company id in scan results

## 2.0.4
* iOS: make Bluetooth state restoration optional by enabling it only when the `bluetooth-central` background mode is declared
* iOS: when state restoration is enabled, init `CBCentralManager` at launch only if Bluetooth permission is granted

## 2.0.3
* iOS/macOS: defer `CBPeripheralManager` creation until peripheral APIs are used, fixing Bluetooth permission prompt on app launch
* iOS: add CoreBluetooth state preservation/restoration so the app can be relaunched in the background by a connected peripheral and resume the live connection. Requires the `bluetooth-central` background mode in `Info.plist` (see README → Permissions → iOS / macOS).
* Android: Fix missing scan name after reconnection
* Windows: Fix null pointer crash when BLE device is unpaired during active scanCommits on May 28, * Windows: Refactor property value lookups to use a safe lookup function
* Fix Dart primary constructor compatibility

## 2.0.2
* iOS/macOS: retain peripheral from retrievePeripherals to fix API MISUSE on connect
* Android: migrate to built-in Kotlin (removes Kotlin Gradle Plugin usage)
* Use conditional imports for the Linux backend so the package is compatible with the WASM runtime on pub.dev

## 2.0.1
* Android peripheral: eager Kotlin initialization, thread-safe GATT connection cache, and pairing only via `pair()` or when encryption requires it
* Add `onConnectionParametersChange` to notify when Android link-layer connection parameters change (API 26+)
* Android: expose `callbackType`, `matchMode`, and `numOfMatches` on `AndroidOptions` so callers can configure `ScanSettings` to defeat aggressive chip-side advert de-duplication on Pixel devices. `callbackType` accepts a `List<AndroidScanCallbackType>` (OR-folded on the native side) and includes a new `allMatchesAutoBatch` value (API 34+).

## 2.0.0
* Add peripheral mode on Android, iOS, macOS, and Windows
* Add `requestConnectionPriority` to allow tuning BLE connection intervals on Android
* Add SPM support on Apple

## 1.2.0
* Add `autoConnect` parameter to `connect()` method for automatic reconnection support on Android and iOS/macOS
* Add `serviceData` in `BleDevice`
* Add `AndroidScanMode` and `reportDelayMillis` to `AndroidOptions` for scanning
* Add support for BLE scanning from background services (ForegroundTask) on Android. `PermissionHandler` is now activity-aware and succeeds silently if permissions are already granted when no activity is available
* Always use custom scan filter on Windows
* Fix Windows crash by handling WinRT exceptions in BLE callback paths
* Add serviceData tracking in Linux advertisements

## 1.1.0
* Add readRssi method

## 1.0.1
* Enforce C++20 standard for Windows builds

## 1.0.0
* BREAKING CHANGE: `OnValueChange` callback also includes timestamp
* BREAKING CHANGE: Bump minimum IOS version to 13.1
* BREAKING CHANGE: Bump minimum MacOS version to 10.15
* Fix Windows 11 crash on cancelling pairing
* Unified error codes for all platforms
* Add `isScanning` api
* Add `hasPermissions` api
* Add `requestPermissions` api and auto ask permission on `startScan`
* `disconnect` now waits for disconnection confirmation before returning
* Improve Windows disconnection event handling and cleanup
* Add `withDescriptors` parameter in `discoverServices` API
* Add `timestamp` in `BleDevice` 
* Add `setLogLevel` api for configuring logs

## 0.21.1
* Fix device name resolution on Windows
* Add `exclusionFilters` to filter out devices from scan results

## 0.21.0
* BREAKING CHANGE: `connectionTimeout` argument from `connect`, `isPaired` and `pair` API renamed to `timeout`
* Add `timeout` argument to all APIs
* Add `clearQueue()` API

## 0.20.2
* Fix `BleCharacteristic.onValueReceived`

## 0.20.1
* Fix `writeWithoutResponse()` which was not properly waiting for completion on Android and Apple

## 0.20.0
* Add new high level API. Services are auto-discovered. the BleDevice class offers convenient member methods and properties.
* BREAKING CHANGE: `bleDevice.isPaired` is now `bleDevice.paired`
* Deprecate `readValue` in favor of `read`
* Deprecate `writeValue` in favor of `write`
* Deprecate `setNotifiable` in favor of `subscribeNotifications`, `subscribeIndications`, `unsubscribe`
* Fix `getBluetoothAvailabilityState` reporting wrong Bluetooth status on browsers where Web Bluetooth can globally be disabled
* `startScan` on web now throws a `WebBluetoothGloballyDisabled` exception if scanning cannot proceed due to Web Bluetooth being globally disabled
* EXAMPLE APP: Migrate to the new high level API

## 0.19.0
* Get and prefer advertised name of scanned devices on Apple
* Improve Android runtime permissions docs
* Cache and return advertised name for system devices on Apple
* Add app showcase in Readme
* EXAMPLE APP: Don't disconnect on leaving the details page
* EXAMPLE APP: Fix Android builds
* EXAMPLE APP: Fix service filter warning on macOS
* EXAMPLE APP: Add types to callbacks

## 0.18.0
* Add Streams: `scanStream`, `availabilityStream`, `connectionStream`, `characteristicValueStream`, `pairingStateStream`
* Fix `connect` api bug to detect proper connection state
* Fix `getSystemDevices()` on Linux
* Improve docs for isPaired

## 0.17.0
* Fix Windows crash when calling pair APIs with an unknown deviceId
* Fix Windows crash when calling startScan again after some time
* Fix Windows warning `Unable to establish connection on channel` when hot restarting
* Refactor native Windows code
* Improve Android permission documentation

## 0.16.0
* BREAKING CHANGE: `payload` is now `payloadPrefix`
* BREAKING CHANGE: `mask` is now `payloadMask`
* Bump bluez to 0.8.3
* Do not normalize UUIDs on native side
* Reverse _permissionStatus return values in example app
* Improve readme
* Improve ManufacturerDataFilter

## 0.15.0
* `getSystemDevices(withServices:)` now sets several generic services by default as filter
* `getConnectionState` on Android will now return `BleConnectionState.disconnected` if device is connected to the system but not to the app
* Improve callback error handling

## 0.14.0
* BREAKING CHANGE: `bleDevice.name` now filters out non-printable characters
* Add `bleDevice.rawName`
* Add `disableBluetooth` API
* Fix Apple CBCentralManager lazy initialization on `startScan`
* Fix Android error `scan too frequently` and auto retry scan once sufficient time has passed
* Fix duplicate `onValueChanged` events on Android 11 or earlier
* Fix Windows `withServices` filter
* Fix Windows Bluetooth availability state in release builds
* Throw error on Apple if Bluetooth permission is denied on `startScan`
* Do not throw `Characteristic already notifying` error. Subscribing to characteristic notifications multiple times is now handled safely
* Bump flutter_web_bluetooth to 1.0.0

## 0.13.0
* BREAKING CHANGE: `scanFilter` filters are now in OR relation 
* BREAKING CHANGE: `manufacturerDataHead` is removed from `BleDevice`
* BREAKING CHANGE: `WebConfig` is now `WebOptions`
* BREAKING CHANGE: `ManufacturerDataFilter.data` is now `ManufacturerDataFilter.payload`
* BREAKING CHANGE: `connect()` does not return a boolean anymore. It will throw error on connection failure
* BREAKING CHANGE: `pair()` does not return a boolean anymore. It will throw error on connection failure
* BREAKING CHANGE: `onConnectionChange` returns error as well
* BREAKING CHANGE: rename in-app pairing capabilities
* Deprecation: `manufacturerData` is deprecated in BleDevice and will be removed in the future
* Improve `scanFilter` handling
* Use `ManufacturerData` object instead of `Uint8List` for manufacturerData
* Add `manufacturerDataList` as `List<ManufacturerData>` in `BleDevice`
* Auto convert all services passed to `getSystemDevices()`
* Return false for receivesAdvertisements on Linux/Web
* Add 1s delay in discoverServices on Linux
* Add `connectionStream` API to get connection updates as stream

## 0.12.0
* BREAKING CHANGE: `unPair` is now `unpair`
* BREAKING CHANGE: `onPairingStateChange` does not return error anymore
* Add `pair()`, `isPaired` and `onPairingStateChange` support for Apple and web
* `connect()` and `pair()` now return a bool result
* Add `PlatformConfig` property in `StartScan`
* Add `WebConfig` property in `PlatformConfig`
* Fix notifications for characteristics without cccd on Android
* Promote Linux to stable

## 0.11.1
* Trim spaces in UUIDs
* Receive advertisement events on web
* Improve cleanup after disconnection on web

## 0.11.0
* Unify UUID format across all platforms, 128-bit lowercase
* Add BleUuidParser utility methods for UUID parsing

## 0.10.1
* Improve Android error handling
* Fix Android disconnection events sometimes missed
* Improve cleanup after disconnection on Apple and Android
* Support pairing on Apple
* Improve code level documentation

## 0.10.0
* BREAKING CHANGE: `ScanResult` is now `BleDevice`
* BREAKING CHANGE: `getConnectedDevices` is now `getSystemDevices`
* BREAKING CHANGE: `isPaired` is now nullable
* BREAKING CHANGE: `onValueChanged` is now `onValueChange`
* BREAKING CHANGE: `onConnectionChanged` is now `onConnectionChange`
* Add `connectionState` property to BleDevice
* Add `isSystemDevice` property to BleDevice
* Add `.perDevice` queue
* Support "ProvidePin" pairing on Windows 10/11
* Get RRSI updates on Apple platforms
* Improve enum parsing performance
* Improve code level documentation

## 0.9.11
* Add device name prefix filtering

## 0.9.10
* Fix Windows scan filter
* Remove scan result caching on Windows
* Improve service discovery on Linux
* Use asynchronous callbacks for SetNotifiable
* Remove dependency on `convert`
* Remove dependency on `collection`
* Update Android example app Gradle

## 0.9.9
* Improve service discovery on Apple
* Improve reconnection on Apple
* Persist long scan result name on Windows
* Fix Android serviceUuids in scanResults
* Example app improvements

## 0.9.8
* Improve manufacturer data discovery on Windows
* Example app improvements

## 0.9.7
* Fix characteristic keying on linux allowing receiving data from multiple BLE devices at the same time

## 0.9.6
* Fix a Windows issue where characteristics of certain services would not be discovered
* Improve readme

## 0.9.5
* Windows support has graduated from beta to stable
* Support filtering by manufacturer data
* Unify web's optionalServices API with filtering API
* Implement requestMtu in Linux 
* Fix wrong manufacturer data in Windows release builds
* Improve logging

## 0.9.4
* Fix Windows crash when no Bluetooth adapter is present

## 0.9.3
* Add scan filter (withServices:) in `startScan()`
* Add service UUIDs from advertisements in `BleScanResult`
* Fix Windows release build compilation

## 0.9.2
* Add command queue
* Improve error handling on Android, iOS, macOS, Windows, Linux and web

## 0.9.1
* Improve logging

## 0.9.0
* Improve windows device name discovery
* Improve linux implementation
* Improve titles in example app

## 0.8.4
* Add `WebRequestOptionsBuilder.defaultServices` for convenience when setting `optionalServices` when scanning on web
* Add "try online" URL in readme
* Improve readme
* Improve example app

## 0.8.3
* Rename onPairStateChange *> onPairingStateChange
* Improve readme

## 0.8.2
* Improve readme

## 0.8.1
* Update supported platforms

## 0.8.0
* Initial release
