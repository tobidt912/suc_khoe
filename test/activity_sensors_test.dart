import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:suc_khoe/features/activity/tracking/activity_sensors.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = EventChannel('step_detection');
  final sensors = PedometerActivitySensors(permission: () async => true);
  test(
    'Android phát trạng thái từ bước đầu tiên và hủy lắng nghe khi dừng',
    () async {
      var cancelled = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockStreamHandler(
            channel,
            MockStreamHandler.inline(
              onListen: (_, sink) => sink.success(1),
              onCancel: (_) => cancelled = true,
            ),
          );
      final events = <String>[];
      final sub = sensors.pedestrianStatus().listen(events.add);
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();
      await Future<void>.delayed(Duration.zero);
      expect(events, ['walking']);
      expect(cancelled, isTrue);
    },
  );

  test('Thiếu step detector không chặn luồng đếm bước', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockStreamHandler(
      channel,
      MockStreamHandler.inline(
        onListen: (_, sink) =>
            sink.error(code: '1', message: 'StepDetection not available'),
      ),
    );
    messenger.setMockStreamHandler(
      const EventChannel('step_count'),
      MockStreamHandler.inline(onListen: (_, sink) => sink.success(1042)),
    );
    final events = <String>[];
    final counts = <int>[];
    final sub = sensors.pedestrianStatus().listen(events.add);
    final counter = sensors.rawSteps().listen(counts.add);
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();
    await counter.cancel();
    expect(counts, [1042]);
    expect(events, isEmpty);
  });
}
