import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orman/features/notifications/data/push_notification_service.dart';

class FakeDeviceInfo extends DeviceInfoPlugin {
  FakeDeviceInfo(this.sdk);
  final int sdk;
  @override
  Future<AndroidDeviceInfo> get androidInfo async => AndroidDeviceInfo.fromMap({
    'version': {
      'sdkInt': sdk,
      'baseOS': '',
      'codename': 'REL',
      'incremental': '',
      'release': '',
      'securityPatch': '',
      'previewSdkInt': 0,
    },
    for (final key in [
      'board',
      'bootloader',
      'brand',
      'device',
      'display',
      'fingerprint',
      'hardware',
      'host',
      'id',
      'manufacturer',
      'model',
      'product',
      'tags',
      'type',
    ])
      key: 'test',
    'isPhysicalDevice': false,
    'freeDiskSize': 0,
    'totalDiskSize': 0,
    'isLowRamDevice': false,
    'physicalRamSize': 0,
    'availableRamSize': 0,
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('dexterous.com/flutter/local_notifications');
  final methods = <String>[];
  setUp(() {
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    methods.clear();
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          methods.add(call.method);
          switch (call.method) {
            case 'areNotificationsEnabled':
              return false;
            case 'getNotificationChannels':
              return [
                {
                  'id': 'orman_notificaciones',
                  'name': 'ORMAN',
                  'importance': 0,
                  'showBadge': true,
                  'bypassDnd': false,
                  'playSound': true,
                  'enableLights': false,
                  'enableVibration': true,
                  'ledColor': 0,
                  'audioAttributesUsage': 5,
                },
              ];
            case 'openAppNotificationSettings':
              return true;
            case 'requestNotificationsPermission':
              return false;
            default:
              return null;
          }
        });
  });
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });
  test(
    'Android 11 reads actual global permission, channel and opens notification settings',
    () async {
      final gateway = FlutterLocalNotificationGateway(
        deviceInfo: FakeDeviceInfo(30),
      );
      final state = await gateway.inspect();
      expect(state.enabled, isFalse);
      expect(state.channelEnabled, isFalse);
      expect(state.canRequest, isFalse);
      expect(await gateway.requestAndroidPermission(), isFalse);
      expect(await gateway.openSettings(), isTrue);
      expect(
        methods.where((m) => m == 'areNotificationsEnabled'),
        hasLength(2),
      );
      expect(methods, contains('openAppNotificationSettings'));
      expect(methods, isNot(contains('requestNotificationsPermission')));
    },
  );
  test('Android 13 uses system request through the existing plugin', () async {
    final gateway = FlutterLocalNotificationGateway(
      deviceInfo: FakeDeviceInfo(33),
    );
    await gateway.request();
    expect(methods, ['requestNotificationsPermission']);
  });
  test('Android 7 does not require a notification channel', () async {
    final state = await FlutterLocalNotificationGateway(
      deviceInfo: FakeDeviceInfo(24),
    ).inspect();
    expect(state.channelEnabled, isTrue);
    expect(state.enabled, isFalse);
    expect(methods, ['areNotificationsEnabled']);
  });
}
