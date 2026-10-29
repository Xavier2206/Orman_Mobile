import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orman/app/app.dart';
import 'package:orman/app/theme/app_theme.dart';
import 'package:orman/app/theme/orman_theme_kind.dart';
import 'package:orman/features/contracts/presentation/contract_detail_page.dart';
import 'package:orman/features/payments/presentation/installment_detail_page.dart';
import 'package:orman/features/notifications/data/notification_center.dart';
import 'package:orman/features/notifications/data/notification_navigation_coordinator.dart';
import 'package:orman/features/notifications/data/notification_refresh_signal.dart';
import 'package:orman/features/notifications/models/push_notification_destination.dart';
import 'package:orman/features/notifications/presentation/notifications_page.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../support/fake_auth_session_service.dart';
import '../../support/fake_http_adapter.dart';
import '../../support/fake_portal_api.dart';

void main() {
  testWidgets('successful push read notifies the counter owner', (
    tester,
  ) async {
    var reads = 0;
    final coordinator = NotificationNavigationCoordinator(
      apiClient: createFakePortalApi(),
      navigateToInstallment: (_) => true,
      markRead: (_) async {},
      onRead: () => reads++,
    );
    addTearDown(coordinator.dispose);
    await tester.pumpWidget(
      const Directionality(textDirection: TextDirection.ltr, child: SizedBox()),
    );
    coordinator.onAuthenticated();
    coordinator.receive(
      const PushNotificationDestination(
        installmentCode: 88,
        notificationCode: 5,
        type: OrmanPushNotificationType.paymentConfirmed,
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(reads, 1);
  });

  testWidgets('returning from inbox preserves contract scroll offset', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 400);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final service = FakeAuthSessionService()
      ..onRestore = () async => testAuthContext;
    await tester.pumpWidget(
      OrmanApp(
        sessionManager: createTestSessionManager(service: service),
        apiClient: createFakePortalApi(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edificio ORMAN'));
    await tester.pumpAndSettle();
    final scroll = find.byKey(const Key('contract-detail-scroll'));
    await tester.drag(scroll, const Offset(0, -180));
    await tester.pumpAndSettle();
    final state = tester.state<ScrollableState>(
      find.descendant(of: scroll, matching: find.byType(Scrollable)).first,
    );
    final offset = state.position.pixels;
    expect(offset, greaterThan(0));
    await tester.tap(find.byKey(const Key('tenant-notifications-button')));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(state.position.pixels, offset);
  });
  testWidgets('reading an inbox item updates the single shared counter', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    var unread = 2;
    var summaries = 0;
    final item = notificationJson()..['referenciaTipo'] = 'PAGO';
    final api = createFakePortalApi(
      onRequest: (options, stream) async {
        if (options.path.endsWith('/resumen')) {
          summaries++;
          return jsonResponse({'noLeidas': unread});
        }
        if (options.path.endsWith('/inquilino/contratos')) {
          return jsonResponse({
            'content': [contractJson()],
            'page': 0,
            'size': 20,
            'last': true,
          });
        }
        if (options.path.endsWith('/notificaciones')) {
          return jsonResponse({
            'content': [item],
            'page': 0,
            'size': 20,
            'last': true,
          });
        }
        if (options.path.endsWith('/leer')) {
          unread = 1;
          item['leida'] = true;
          return jsonResponse(item);
        }
        if (options.path.contains('/notificaciones/')) {
          return jsonResponse(item);
        }
        return jsonResponse({});
      },
    );
    final service = FakeAuthSessionService()
      ..onRestore = () async => testAuthContext;
    await tester.pumpWidget(
      OrmanApp(
        sessionManager: createTestSessionManager(service: service),
        apiClient: api,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('2'), findsOneWidget);
    expect(summaries, 1);
    await tester.tap(find.byKey(const Key('tenant-notifications-button')));
    await tester.pumpAndSettle();
    expect(summaries, 1);
    await tester.tap(find.text('Cuota pendiente'));
    await tester.pumpAndSettle();
    expect(summaries, 2);
    await tester.tap(find.text('Cerrar'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('1'), findsOneWidget);
  });
  test(
    'shared counter coalesces reads and refreshes on invalidation',
    () async {
      var calls = 0;
      final api = createFakePortalApi(
        onRequest: (options, stream) async {
          calls++;
          await Future<void>.delayed(const Duration(milliseconds: 5));
          return jsonResponse({'noLeidas': calls == 1 ? 2 : 1});
        },
      );
      final signal = NotificationRefreshSignal()..onAuthenticated();
      final center = NotificationCenter(api, signal)..onAuthenticated();
      await Future.wait([center.refresh(), center.refresh(), center.refresh()]);
      expect(calls, 1);
      expect(center.unreadCount, 2);
      await center.invalidate();
      expect(calls, 2);
      expect(center.unreadCount, 1);
      center.dispose();
      signal.dispose();
    },
  );

  testWidgets('detail headers retain bell with enlarged text in all themes', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final kind in OrmanThemeKind.values) {
      final api = createFakePortalApi();
      final signal = NotificationRefreshSignal()..onAuthenticated();
      final center = NotificationCenter(api, signal)..onAuthenticated();
      for (final page in [
        ContractDetailPage(apiClient: api, contractCode: 12),
        InstallmentDetailPage(apiClient: api, installmentCode: 88),
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.forKind(kind),
            builder: (context, child) => NotificationCenterScope(
              center: center,
              child: MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: const TextScaler.linear(2)),
                child: child!,
              ),
            ),
            home: page,
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('tenant-notifications-button')),
          findsOneWidget,
        );
        expect(
          tester.takeException(),
          isNull,
          reason: '$kind ${page.runtimeType}',
        );
      }
      await tester.pumpWidget(const SizedBox());
      center.dispose();
      signal.dispose();
    }
  });
  testWidgets('bell opens once from contract and quota and returns to origin', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final service = FakeAuthSessionService()
      ..onRestore = () async => testAuthContext;
    await tester.pumpWidget(
      OrmanApp(
        sessionManager: createTestSessionManager(service: service),
        apiClient: createFakePortalApi(),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('tenant-notifications-button')),
      findsOneWidget,
    );
    await tester.tap(find.text('Edificio ORMAN'));
    await tester.pumpAndSettle();
    expect(find.text('Detalle del contrato'), findsOneWidget);
    await tester.tap(find.byKey(const Key('tenant-notifications-button')));
    await tester.tap(
      find.byKey(const Key('tenant-notifications-button')),
      warnIfMissed: false,
    );
    await tester.pumpAndSettle();
    expect(find.byType(NotificationsPage), findsOneWidget);
    expect(
      find.byKey(const Key('tenant-notifications-button')).hitTestable(),
      findsNothing,
    );
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Detalle del contrato'), findsOneWidget);
    await tester.tap(find.text('Septiembre 2026'));
    await tester.pumpAndSettle();
    expect(find.text('Detalle de cuota'), findsOneWidget);
    await tester.tap(find.byKey(const Key('tenant-notifications-button')));
    await tester.pumpAndSettle();
    expect(find.byType(NotificationsPage), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Detalle de cuota'), findsOneWidget);
  });

  for (final kind in ['PAGO', 'CUOTA', 'PAGO_LEGACY']) {
    testWidgets(
      'notification $kind opens quota only with a valid destination',
      (tester) async {
        final item = notificationJson();
        item['referenciaTipo'] = kind == 'CUOTA' ? 'CUOTA' : 'PAGO';
        item['referenciaId'] = kind == 'CUOTA' ? 88 : 300;
        if (kind == 'PAGO') item['codcuo'] = 88;
        final api = createFakePortalApi(
          onRequest: (options, stream) async {
            if (options.path.endsWith('/resumen')) {
              return jsonResponse({'noLeidas': 0});
            }
            if (options.path.endsWith('/notificaciones')) {
              return jsonResponse({
                'content': [item],
                'page': 0,
                'size': 20,
                'last': true,
              });
            }
            if (options.path.contains('/notificaciones/')) {
              return jsonResponse(item);
            }
            if (options.path.endsWith('/inquilino/cuotas/88')) {
              return jsonResponse(installmentJson());
            }
            return jsonResponse({});
          },
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.forKind(OrmanThemeKind.orman),
            home: NotificationsPage(
              apiClient: api,
              onUnreadCountChanged: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cuota pendiente'));
        await tester.pumpAndSettle();
        if (kind == 'PAGO_LEGACY') {
          expect(find.byType(AlertDialog), findsOneWidget);
        } else {
          expect(find.text('Detalle de cuota'), findsOneWidget);
        }
      },
    );
  }
}
