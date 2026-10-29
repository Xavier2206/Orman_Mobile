import 'dart:async';
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import 'app/app.dart';
import 'app/configuration/app_config.dart';
import 'core/auth/auth_session_factory.dart';
import 'features/notifications/data/fcm_fid_registration_bridge.dart';
import 'features/notifications/data/notification_refresh_signal.dart';
import 'features/notifications/data/push_installation_service.dart';
import 'features/notifications/data/push_notification_service.dart';
import 'features/notifications/data/notification_permission_controller.dart';

/// Inicialización y arranque global de la aplicación ORMAN.
Future<void> bootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();
  final config = AppConfig.fromEnvironment();
  runApp(_BootstrapApp(config: config));
}

class _BootstrapApp extends StatefulWidget {
  const _BootstrapApp({required this.config});
  final AppConfig config;
  @override
  State<_BootstrapApp> createState() => _BootstrapAppState();
}

class _BootstrapAppState extends State<_BootstrapApp> {
  late final ApplicationDependencies dependencies =
      createApplicationDependencies(widget.config);
  final refreshSignal = NotificationRefreshSignal();
  final localNotifications = FlutterLocalNotificationGateway();
  late final NotificationPermissionController? permissions =
      defaultTargetPlatform == TargetPlatform.android
      ? NotificationPermissionController(localNotifications)
      : null;
  PushNotificationService? push;
  PushInstallationService? installation;
  @override
  void initState() {
    super.initState();
    unawaited(_initializePush());
  }

  Future<void> _initializePush() async {
    final ids = await _initializeFirebaseForAndroid();
    if (!mounted || ids == null) return;
    final registration = PushInstallationService(
      apiClient: dependencies.apiClient,
      installationIds: ids,
      registrationBridge: MethodChannelFcmFidRegistrationBridge(),
    )..start();
    dependencies.sessionManager.addLifecycle(registration);
    setState(() {
      installation = registration;
      push = PushNotificationService(
        messaging: FirebasePushMessagingGateway(),
        localNotifications: localNotifications,
      );
    });
  }

  @override
  Widget build(BuildContext context) => OrmanApp(
    sessionManager: dependencies.sessionManager,
    apiClient: dependencies.apiClient,
    pushInstallationService: installation,
    pushNotificationService: push,
    notificationRefreshSignal: refreshSignal,
    notificationPermissions: permissions,
  );
  @override
  void dispose() {
    refreshSignal.dispose();
    super.dispose();
  }
}

Future<InstallationIdSource?> _initializeFirebaseForAndroid() async {
  if (defaultTargetPlatform != TargetPlatform.android) return null;
  try {
    await Firebase.initializeApp();
    return FirebaseInstallationIdSource();
  } on Object {
    // Firebase push is optional; a startup failure leaves the app usable.
    return null;
  }
}
