import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:orman/app/app.dart';
import 'package:orman/features/auth/presentation/login_page.dart';
import 'package:orman/app/theme/app_theme.dart';
import 'package:orman/app/theme/orman_theme_kind.dart';
import 'package:orman/features/notifications/data/notification_permission_controller.dart';
import 'package:orman/features/notifications/presentation/notification_permission_prompt.dart';
import 'package:orman/features/notifications/presentation/notifications_page.dart';
import '../../support/fake_auth_session_service.dart';
import '../../support/fake_portal_api.dart';

class FakePermissionGateway implements NotificationPermissionGateway {
  NotificationPermissionState value = const NotificationPermissionState(
    enabled: false,
    channelEnabled: true,
    canRequest: true,
  );
  bool fail = false, grant = false;
  int requests = 0, settings = 0, inspections = 0;
  String epoch = 'installation-one';
  Completer<void>? held;
  @override
  Future<NotificationPermissionState> inspect() async {
    inspections++;
    if (fail) throw StateError('offline');
    return value;
  }

  @override
  Future<void> request() async {
    requests++;
    if (held != null) await held!.future;
    if (grant) {
      value = const NotificationPermissionState(
        enabled: true,
        channelEnabled: true,
        canRequest: true,
      );
    }
  }

  @override
  Future<bool> openSettings() async {
    settings++;
    return true;
  }

  @override
  Future<String> installationEpoch() async => epoch;
}

void main() {
  testWidgets(
    'return from settings rechecks before login with and without changes',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final g = FakePermissionGateway()
        ..value = const NotificationPermissionState(
          enabled: false,
          channelEnabled: true,
          canRequest: false,
        );
      final c = NotificationPermissionController(g);
      await tester.pumpWidget(
        OrmanApp(
          sessionManager: createTestSessionManager(),
          apiClient: createFakePortalApi(),
          notificationPermissions: c,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(LoginPage), findsNothing);
      await tester.tap(find.text('Activar notificaciones'));
      await tester.pumpAndSettle();
      expect(g.settings, 1);
      expect(g.requests, 0);
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pumpAndSettle();
      expect(c.state!.ready, isFalse);
      expect(find.text('Abrir ajustes'), findsOneWidget);
      g.value = const NotificationPermissionState(
        enabled: true,
        channelEnabled: true,
        canRequest: false,
      );
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pumpAndSettle();
      expect(find.byType(LoginPage), findsOneWidget);
      expect(g.requests, 0);
    },
  );
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('already allowed skips invitation and never requests', () async {
    final gateway = FakePermissionGateway()..grant = true;
    await gateway.request();
    gateway.requests = 0;
    final c = NotificationPermissionController(gateway);
    await c.initialize();
    expect(c.complete, isTrue);
    expect(c.invitation, isFalse);
    expect(gateway.requests, 0);
    c.dispose();
  });
  test(
    'Now no survives restart and accounts but a new installation is offered',
    () async {
      final gateway = FakePermissionGateway();
      final c = NotificationPermissionController(gateway);
      await c.initialize();
      expect(c.invitation, isTrue);
      c.continueToApp();
      c.dispose();
      final next = NotificationPermissionController(gateway);
      await next.initialize();
      expect(next.complete, isTrue);
      expect(gateway.requests, 0);
      next.dispose();
      gateway.epoch = 'installation-two';
      final fresh = NotificationPermissionController(gateway);
      await fresh.initialize();
      expect(fresh.invitation, isTrue);
      fresh.dispose();
    },
  );
  for (final grant in [false, true]) {
    test(
      'Android 13 request grants=$grant without inferring permanent denial',
      () async {
        final g = FakePermissionGateway()..grant = grant;
        final c = NotificationPermissionController(g);
        await c.initialize();
        await c.activate();
        expect(g.requests, 1);
        expect(c.state!.ready, grant);
        expect(c.requested, isTrue);
        if (!grant) {
          await c.openSettings();
          expect(g.settings, 1);
        }
        c.dispose();
      },
    );
  }
  test(
    'Android 11 disabled opens settings and rechecks actual state',
    () async {
      final g = FakePermissionGateway()
        ..value = const NotificationPermissionState(
          enabled: false,
          channelEnabled: true,
          canRequest: false,
        );
      final c = NotificationPermissionController(g);
      await c.initialize();
      await c.activate();
      expect(g.requests, 0);
      expect(g.settings, 1);
      await c.refresh();
      expect(c.state!.ready, isFalse);
      g.value = const NotificationPermissionState(
        enabled: true,
        channelEnabled: true,
        canRequest: false,
      );
      await c.refresh();
      expect(c.complete, isTrue);
      c.dispose();
    },
  );
  test(
    'blocked channel opens settings without requesting global permission',
    () async {
      final g = FakePermissionGateway()
        ..value = const NotificationPermissionState(
          enabled: true,
          channelEnabled: false,
          canRequest: true,
        );
      final c = NotificationPermissionController(g);
      await c.initialize();
      await c.activate();
      expect(g.requests, 0);
      expect(g.settings, 1);
      c.dispose();
    },
  );
  test('unknown state is not allowed and can continue', () async {
    final g = FakePermissionGateway()..fail = true;
    final c = NotificationPermissionController(g);
    await c.initialize();
    expect(c.state, isNull);
    expect(c.error, isNotNull);
    c.continueToApp();
    expect(c.complete, isTrue);
    c.dispose();
  });
  test(
    'double activation and discarded dialog do not duplicate requests',
    () async {
      final g = FakePermissionGateway()..held = Completer<void>();
      final c = NotificationPermissionController(g);
      await c.initialize();
      final first = c.activate();
      await c.activate();
      await Future<void>.delayed(Duration.zero);
      expect(g.requests, 1);
      g.held!.complete();
      await first;
      expect(c.state!.ready, isFalse);
      await c.activate();
      expect(g.requests, 1);
      expect(g.settings, 1);
      c.dispose();
    },
  );
  testWidgets(
    'invitation precedes restored session without Firebase and Now no proceeds',
    (tester) async {
      final g = FakePermissionGateway();
      final c = NotificationPermissionController(g);
      final service = FakeAuthSessionService()
        ..onRestore = () async => testAuthContext;
      await tester.pumpWidget(
        OrmanApp(
          sessionManager: createTestSessionManager(service: service),
          apiClient: createFakePortalApi(),
          notificationPermissions: c,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Recibe avisos de tus pagos'), findsOneWidget);
      expect(find.text('Mis contratos'), findsNothing);
      await tester.tap(find.text('Ahora no'));
      await tester.pumpAndSettle();
      expect(find.text('Mis contratos'), findsOneWidget);
      expect(g.requests, 0);
    },
  );
  testWidgets('inbox retains voluntary access after declining invitation', (
    tester,
  ) async {
    final g = FakePermissionGateway();
    final c = NotificationPermissionController(g);
    await c.initialize();
    c.continueToApp();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.forKind(OrmanThemeKind.orman),
        builder: (_, child) =>
            NotificationPermissionScope(controller: c, child: child!),
        home: NotificationsPage(
          apiClient: createFakePortalApi(),
          onUnreadCountChanged: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Activar notificaciones'), findsOneWidget);
    await tester.tap(find.text('Activar notificaciones'));
    await tester.pumpAndSettle();
    expect(find.text('Abrir ajustes'), findsOneWidget);
    expect(g.requests, 1);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });
}
