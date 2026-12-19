import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:universal_ble/universal_ble.dart';

import 'universal_ble_test_mock.dart';

typedef _Write = ({
  String deviceId,
  String service,
  String characteristic,
  Uint8List value,
  BleOutputProperty output,
});

Uint8List _payload(int tag) => Uint8List.fromList([tag]);

/// Captures a write's outcome without leaving an unhandled error behind.
Future<Object?> _outcome(Future<void> future) =>
    future.then<Object?>((_) => null, onError: (Object error) => error);

class _BeforeDispatchMockPlatform extends UniversalBlePlatformMock {
  final List<_Write> writes = [];
  final List<String> events = [];
  final Map<int, Completer<void>> blockers = {};
  final Map<String, BleConnectionState> connectionStates = {};
  Completer<BleConnectionState>? connectionStateBlocker;

  @override
  Future<BleConnectionState> getConnectionState(String deviceId) {
    final blocker = connectionStateBlocker;
    if (blocker != null) return blocker.future;
    return Future.value(
      connectionStates[deviceId.toLowerCase()] ?? BleConnectionState.connected,
    );
  }

  @override
  Future<void> writeValue(
    String deviceId,
    String service,
    String characteristic,
    Uint8List value,
    BleOutputProperty bleOutputProperty,
  ) async {
    events.add('platform:${value.first}');
    writes.add((
      deviceId: deviceId,
      service: service,
      characteristic: characteristic,
      value: value,
      output: bleOutputProperty,
    ));
    await blockers[value.first]?.future;
  }
}

void main() {
  const service = '180a';
  const characteristic = '2a29';

  late _BeforeDispatchMockPlatform mock;

  Completer<void> hold(int tag) {
    final blocker = Completer<void>();
    mock.blockers[tag] = blocker;
    return blocker;
  }

  Future<void> write(
    Uint8List value, {
    bool withoutResponse = false,
    String? queueId,
    String? coalesceKey,
    void Function()? beforeDispatch,
  }) => UniversalBle.write(
    'device-a',
    service,
    characteristic,
    value,
    withoutResponse: withoutResponse,
    queueId: queueId,
    coalesceKey: coalesceKey,
    beforeDispatch: beforeDispatch,
  );

  setUp(() {
    mock = _BeforeDispatchMockPlatform();
    UniversalBle.setInstance(mock);
    UniversalBle.queueType = QueueType.perDevice;
  });

  tearDown(() {
    final probe = mock.connectionStateBlocker;
    if (probe != null && !probe.isCompleted) {
      probe.complete(BleConnectionState.disconnected);
    }
    UniversalBle.clearQueue();
    for (final blocker in mock.blockers.values) {
      if (!blocker.isCompleted) blocker.complete();
    }
    UniversalBle.queueType = QueueType.global;
  });

  test('queued revocation rejects and next write recovers', () async {
    final release = hold(1);
    final predecessor = write(_payload(1), queueId: 'custom');
    await pumpEventQueue();
    expect(mock.writes, hasLength(1));

    var allowed = true;
    var rejectedGuardCalls = 0;
    var nextGuardCalls = 0;
    final rejection = StateError('revoked-before-dispatch');

    final rejectedError = _outcome(
      write(
        _payload(2),
        queueId: 'custom',
        beforeDispatch: () {
          rejectedGuardCalls++;
          mock.events.add('guard:rejected');
          if (!allowed) throw rejection;
        },
      ),
    );
    final nextDone = _outcome(
      write(
        _payload(3),
        queueId: 'custom',
        beforeDispatch: () {
          nextGuardCalls++;
          mock.events.add('guard:next');
        },
      ),
    );
    await pumpEventQueue();

    expect(rejectedGuardCalls, 0, reason: 'guard must not run at enqueue');
    expect(nextGuardCalls, 0, reason: 'guard must not run at enqueue');
    expect(mock.events, ['platform:1']);

    allowed = false;
    release.complete();
    await predecessor;
    expect(await rejectedError, same(rejection));
    expect(await nextDone, isNull);

    expect(rejectedGuardCalls, 1, reason: 'guard must run once, never retried');
    expect(nextGuardCalls, 1);
    expect(mock.writes.map((w) => w.value.first).toList(), [1, 3]);
    expect(mock.events, [
      'platform:1',
      'guard:rejected',
      'guard:next',
      'platform:3',
    ]);
    final diagnostics = UniversalBle.getQueueDiagnostics('custom');
    expect(diagnostics.state, QueueDiagnosticsState.running);
    expect(diagnostics.activeOperations, 0);
    expect(diagnostics.pendingOperations, 0);
  });

  test('disconnect hold keeps queued guard uncalled until clear', () async {
    final release = hold(1);
    final probe = Completer<BleConnectionState>();
    mock.connectionStateBlocker = probe;
    var guardCalls = 0;

    final predecessor = write(_payload(1));
    await pumpEventQueue();
    expect(mock.writes, hasLength(1));

    final clearedError = _outcome(
      write(
        _payload(2),
        beforeDispatch: () {
          guardCalls++;
          throw StateError('cleared-write-guard-must-not-run');
        },
      ),
    );
    await pumpEventQueue();
    expect(guardCalls, 0);

    mock.updateConnection('device-a', false);
    await pumpEventQueue();

    release.complete();
    await predecessor;
    await pumpEventQueue();
    expect(guardCalls, 0, reason: 'unresolved probe must hold queued write');
    expect(mock.writes, hasLength(1));

    mock.connectionStates['device-a'] = BleConnectionState.disconnected;
    probe.complete(BleConnectionState.disconnected);
    expect(
      await clearedError,
      isA<UniversalBleException>().having(
        (e) => e.code,
        'code',
        UniversalBleErrorCode.deviceDisconnected,
      ),
    );
    expect(guardCalls, 0);
    expect(mock.writes, hasLength(1));

    mock.connectionStateBlocker = null;
    mock.connectionStates['device-a'] = BleConnectionState.connected;
    var laterGuardCalls = 0;
    final laterValue = _payload(3);
    await write(laterValue, beforeDispatch: () => laterGuardCalls++);
    expect(laterGuardCalls, 1);
    expect(mock.writes, hasLength(2));
    expect(mock.writes.last.value, same(laterValue));
    await pumpEventQueue();
    expect(UniversalBle.getQueueDiagnostics('device-a').activeOperations, 0);
  });

  test('allowed write runs guard before unchanged platform write', () async {
    final value = Uint8List.fromList([1, 2, 3]);
    var guardCalls = 0;

    await UniversalBle.write(
      'device-a',
      '0000180A-0000-1000-8000-00805F9B34FB',
      '00002A29-0000-1000-8000-00805F9B34FB',
      value,
      beforeDispatch: () {
        guardCalls++;
        mock.events.add('guard');
        expect(mock.writes, isEmpty);
        scheduleMicrotask(() => mock.events.add('microtask'));
      },
    );

    expect(guardCalls, 1);
    expect(mock.events, [
      'guard',
      'platform:1',
      'microtask',
    ], reason: 'no async gap between guard and platform write');
    final call = mock.writes.single;
    expect(call.deviceId, 'device-a');
    expect(call.service, '0000180a-0000-1000-8000-00805f9b34fb');
    expect(call.characteristic, '00002a29-0000-1000-8000-00805f9b34fb');
    expect(call.value, same(value));
    expect(call.output, BleOutputProperty.withResponse);

    final withoutResponseValue = _payload(4);
    var withoutResponseGuardCalls = 0;
    await write(
      withoutResponseValue,
      withoutResponse: true,
      beforeDispatch: () => withoutResponseGuardCalls++,
    );
    expect(withoutResponseGuardCalls, 1);
    expect(mock.writes, hasLength(2));
    expect(mock.writes.last.value, same(withoutResponseValue));
    expect(mock.writes.last.output, BleOutputProperty.withoutResponse);
  });

  test('QueueType.none runs guard for allowed and throwing writes', () async {
    UniversalBle.queueType = QueueType.none;
    final release = hold(1);
    final first = write(_payload(1));
    await pumpEventQueue();
    expect(mock.writes, hasLength(1));

    final allowedValue = _payload(2);
    var allowedGuardCalls = 0;
    await write(
      allowedValue,
      beforeDispatch: () {
        allowedGuardCalls++;
        mock.events.add('guard:2');
      },
    );
    expect(allowedGuardCalls, 1);
    expect(mock.events, ['platform:1', 'guard:2', 'platform:2']);
    expect(mock.writes.last.value, same(allowedValue));

    final sentinel = StateError('bypass-rejection');
    var rejectedGuardCalls = 0;
    await expectLater(
      write(
        _payload(3),
        beforeDispatch: () {
          rejectedGuardCalls++;
          throw sentinel;
        },
      ),
      throwsA(same(sentinel)),
    );
    expect(rejectedGuardCalls, 1);
    expect(mock.writes, hasLength(2));
    expect(
      UniversalBle.getQueueDiagnostics('device-a').state,
      QueueDiagnosticsState.notFound,
    );

    release.complete();
    await first;
  });

  test('omitted beforeDispatch keeps queue behavior unchanged', () async {
    final release = hold(1);
    final first = write(_payload(1), withoutResponse: true);
    await pumpEventQueue();
    expect(mock.writes, hasLength(1));

    final secondValue = _payload(2);
    final secondDone = _outcome(write(secondValue));
    await pumpEventQueue();
    expect(
      mock.writes,
      hasLength(1),
      reason: 'queued write must still wait for the predecessor',
    );

    release.complete();
    await first;
    expect(await secondDone, isNull);
    expect(mock.writes, hasLength(2));
    expect(mock.writes.first.output, BleOutputProperty.withoutResponse);
    expect(mock.writes.last.output, BleOutputProperty.withResponse);
    expect(mock.writes.last.value, same(secondValue));
    expect(
      UniversalBle.getQueueDiagnostics('device-a').state,
      QueueDiagnosticsState.running,
    );
  });

  test('superseded coalesced write never invokes its guard', () async {
    final release = hold(1);
    final predecessor = write(_payload(1));
    await pumpEventQueue();
    expect(mock.writes, hasLength(1));

    var supersededGuardCalls = 0;
    var winningGuardCalls = 0;
    final supersededError = _outcome(
      write(
        _payload(2),
        coalesceKey: 'coalesced',
        beforeDispatch: () => supersededGuardCalls++,
      ),
    );
    final winningDone = _outcome(
      write(
        _payload(3),
        coalesceKey: 'coalesced',
        beforeDispatch: () {
          winningGuardCalls++;
          mock.events.add('guard:winning');
        },
      ),
    );
    await pumpEventQueue();

    expect(supersededGuardCalls, 0);
    expect(winningGuardCalls, 0);
    expect(mock.events, ['platform:1']);

    release.complete();
    await predecessor;
    expect(
      await supersededError,
      isA<Exception>().having(
        (e) => e.toString(),
        'message',
        contains('Replaced by newer write'),
      ),
    );
    expect(await winningDone, isNull);
    expect(supersededGuardCalls, 0);
    expect(winningGuardCalls, 1);
    expect(mock.writes.map((w) => w.value.first).toList(), [1, 3]);
    expect(mock.events, ['platform:1', 'guard:winning', 'platform:3']);
  });
}
