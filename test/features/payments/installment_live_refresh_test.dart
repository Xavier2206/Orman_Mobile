import 'dart:async';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:orman/app/app.dart';
import 'package:orman/app/theme/app_theme.dart';
import 'package:orman/app/theme/orman_theme_kind.dart';
import 'package:orman/features/contracts/models/tenant_installment.dart';
import 'package:orman/features/notifications/data/notification_center.dart';
import 'package:orman/features/notifications/data/notification_refresh_signal.dart';
import 'package:orman/features/payments/presentation/installment_detail_page.dart';
import 'package:orman/features/payments/presentation/payment_form_page.dart';
import '../../support/fake_http_adapter.dart';
import '../../support/fake_portal_api.dart';
import '../../support/fake_auth_session_service.dart';

void main() {
  testWidgets(
    'detail and its form share event GET and return without duplicate requests',
    (tester) async {
      var reads = 0;
      var pending = 0.0;
      final api = createFakePortalApi(
        onRequest: (options, stream) async {
          expectSync(options.path, endsWith('/inquilino/cuotas/88'));
          reads++;
          return jsonResponse(installmentJson(montoPendienteRevision: pending));
        },
      );
      final signal = NotificationRefreshSignal()..onAuthenticated();
      final center = NotificationCenter(api, signal);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.forKind(OrmanThemeKind.orman),
          navigatorObservers: [center.routeObserver],
          builder: (_, child) =>
              NotificationCenterScope(center: center, child: child!),
          home: InstallmentDetailPage(apiClient: api, installmentCode: 88),
        ),
      );
      await tester.pumpAndSettle();
      expect(reads, 1);
      await tester.tap(find.text('Registrar pago'));
      await tester.pumpAndSettle();
      expect(reads, 2);
      pending = 175;
      signal.invalidateInstallment(88);
      await tester.pumpAndSettle();
      expect(reads, 3);
      expect(
        find.byKey(const Key('payment-pending-review-block')),
        findsOneWidget,
      );
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(reads, 3);
      expect(_register(tester).onPressed, isNull);
      pending = 0;
      signal.invalidateInstallment(88);
      await tester.pumpAndSettle();
      expect(reads, 4);
      expect(_register(tester).onPressed, isNotNull);
      await tester.pumpWidget(const SizedBox());
      center.dispose();
      signal.dispose();
    },
  );
  testWidgets(
    'resume refreshes only the visible quota even within inbox throttle',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      var reads = 0;
      final api = createFakePortalApi(
        onRequest: (options, stream) async {
          if (options.path.endsWith('/inquilino/cuotas/88')) {
            reads++;
            return jsonResponse(installmentJson(montoPendienteRevision: 0));
          }
          if (options.path.endsWith('/inquilino/contratos')) {
            return jsonResponse({
              'content': [contractJson()],
              'page': 0,
              'size': 20,
              'totalPages': 1,
              'last': true,
            });
          }
          return jsonResponse({'noLeidas': 0});
        },
      );
      final signal = NotificationRefreshSignal();
      final service = FakeAuthSessionService()
        ..onRestore = () async => testAuthContext;
      await tester.pumpWidget(
        OrmanApp(
          sessionManager: createTestSessionManager(service: service),
          apiClient: api,
          notificationRefreshSignal: signal,
        ),
      );
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.text('Mis contratos'))).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              InstallmentDetailPage(apiClient: api, installmentCode: 88),
        ),
      );
      await tester.pumpAndSettle();
      expect(reads, 1);
      signal.requestRefresh();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(reads, 2);
      await tester.pumpWidget(const SizedBox());
      signal.dispose();
    },
  );

  testWidgets('changing quota ignores the previous delayed response', (
    tester,
  ) async {
    final old = Completer<ResponseBody>();
    final api = createFakePortalApi(
      onRequest: (options, stream) async => options.path.endsWith('/88')
          ? old.future
          : jsonResponse(
              installmentJson(
                codcuo: 89,
                saldo: 123,
                montoPendienteRevision: 0,
              ),
            ),
    );
    Widget screen(int code) => MaterialApp(
      theme: AppTheme.forKind(OrmanThemeKind.orman),
      home: InstallmentDetailPage(apiClient: api, installmentCode: code),
    );
    await tester.pumpWidget(screen(88));
    await tester.pump();
    await tester.pumpWidget(screen(89));
    await tester.pumpAndSettle();
    expect(find.text('Bs 123,00'), findsOneWidget);
    old.complete(
      jsonResponse(installmentJson(saldo: 999, montoPendienteRevision: 75)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Bs 123,00'), findsOneWidget);
    expect(find.text('Bs 999,00'), findsNothing);
  });
  for (final rejected in [false, true]) {
    testWidgets(
      '${rejected ? 'rejection' : 'confirmation'} refreshes visible quota without reading notices',
      (tester) async {
        var reads = 0;
        var forbidden = 0;
        var pending = 75.0;
        var balance = 900.0;
        var confirmed = 100.0;
        var fail = false;
        final api = createFakePortalApi(
          onRequest: (options, stream) async {
            if (options.path.endsWith('/inquilino/cuotas/88')) {
              reads++;
              if (fail) {
                return jsonResponse(
                  problemJson('OFFLINE', status: 503, detail: 'Sin conexion.'),
                  statusCode: 503,
                );
              }
              return jsonResponse(
                installmentJson(saldo: balance, montoPendienteRevision: pending)
                  ..['montoConfirmado'] = confirmed,
              );
            }
            forbidden++;
            return jsonResponse({});
          },
        );
        final signal = NotificationRefreshSignal()..onAuthenticated();
        final center = NotificationCenter(api, signal);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.forKind(OrmanThemeKind.orman),
            navigatorObservers: [center.routeObserver],
            builder: (_, child) =>
                NotificationCenterScope(center: center, child: child!),
            home: InstallmentDetailPage(apiClient: api, installmentCode: 88),
          ),
        );
        await tester.pumpAndSettle();
        expect(reads, 1);
        expect(_register(tester).onPressed, isNull);
        signal.invalidateInstallment(89);
        await tester.pumpAndSettle();
        expect(reads, 1);
        pending = 0;
        if (!rejected) {
          balance = 825;
          confirmed = 175;
        }
        signal.invalidateInstallment(88);
        await tester.pumpAndSettle();
        expect(reads, 2);
        expect(_register(tester).onPressed, isNotNull);
        expect(find.text(rejected ? 'Bs 900,00' : 'Bs 825,00'), findsOneWidget);
        expect(find.text(rejected ? 'Bs 100,00' : 'Bs 175,00'), findsOneWidget);
        fail = true;
        signal.invalidateInstallment();
        await tester.pumpAndSettle();
        expect(_register(tester).onPressed, isNull);
        expect(
          find.textContaining(
            'Los datos visibles pueden estar desactualizados.',
          ),
          findsOneWidget,
        );
        expect(find.text(rejected ? 'Bs 900,00' : 'Bs 825,00'), findsOneWidget);
        fail = false;
        await tester.scrollUntilVisible(find.text('Reintentar'), 200);
        await tester.tap(find.text('Reintentar'));
        await tester.pumpAndSettle();
        expect(reads, 4);
        expect(_register(tester).onPressed, isNotNull);
        final context = tester.element(find.byType(InstallmentDetailPage));
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Covered')),
          ),
        );
        await tester.pumpAndSettle();
        pending = 175;
        signal.invalidateInstallment(88);
        await tester.pumpAndSettle();
        expect(reads, 4);
        Navigator.of(context).pop();
        await tester.pumpAndSettle();
        expect(reads, 5);
        expect(_register(tester).onPressed, isNull);
        expect(forbidden, 0);
        await tester.pumpWidget(const SizedBox());
        center.dispose();
        signal.dispose();
      },
    );
  }

  testWidgets(
    'form retains fields and UUID and waits for POST before processing invalidation',
    (tester) async {
      var reads = 0;
      var posts = 0;
      var generated = 0;
      var pending = 0.0;
      final heldPost = Completer<ResponseBody>();
      final api = createFakePortalApi(
        onRequest: (options, stream) async {
          if (options.path.endsWith('/inquilino/cuotas/88')) {
            reads++;
            return jsonResponse(
              installmentJson(montoPendienteRevision: pending),
            );
          }
          if (options.path.endsWith('/cuotas/88/pagos')) {
            posts++;
            if (posts == 1) return heldPost.future;
            return jsonResponse(
              problemJson('CONFLICT', status: 409, detail: 'Conflicto.'),
              statusCode: 409,
            );
          }
          throw StateError('Unexpected request: ${options.path}');
        },
      );
      final signal = NotificationRefreshSignal()..onAuthenticated();
      final center = NotificationCenter(api, signal);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.forKind(OrmanThemeKind.orman),
          navigatorObservers: [center.routeObserver],
          builder: (_, child) =>
              NotificationCenterScope(center: center, child: child!),
          home: PaymentFormPage(
            apiClient: api,
            installment: TenantInstallment.fromJson(installmentJson()),
            idempotencyKeyGenerator: () {
              generated++;
              return 'simulated-uuid-$generated';
            },
            proofPicker: () async => XFile.fromData(
              Uint8List.fromList([1, 2, 3]),
              path: 'prueba.png',
              name: 'prueba.png',
              mimeType: 'image/png',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('payment-amount-field')),
        '50',
      );
      final originalDate = _dateText(tester);
      await tester.ensureVisible(find.text('Seleccionar imagen'));
      await tester.tap(find.text('Seleccionar imagen'));
      await tester.pumpAndSettle();
      await _submitVisible(tester);
      await tester.tap(find.text('Enviar comprobante'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(posts, 1);
      expect(reads, 1);
      signal.invalidateInstallment(88);
      signal.invalidateInstallment();
      await tester.pump();
      expect(reads, 1);
      expect(posts, 1);
      heldPost.complete(
        jsonResponse(
          problemJson('CONFLICT', status: 409, detail: 'Conflicto.'),
          statusCode: 409,
        ),
      );
      await tester.pumpAndSettle();
      expect(reads, 2);
      expect(posts, 1);
      expect(find.text('prueba.png'), findsOneWidget);
      pending = 175;
      signal.invalidateInstallment(88);
      await tester.pumpAndSettle();
      await _submitVisible(tester);
      expect(
        tester
            .widget<ElevatedButton>(
              find.ancestor(
                of: find.text('Enviar comprobante'),
                matching: find.byType(ElevatedButton),
              ),
            )
            .onPressed,
        isNull,
      );
      expect(posts, 1);
      pending = 0;
      signal.invalidateInstallment(88);
      await tester.pumpAndSettle();
      await _submitVisible(tester);
      await tester.tap(find.text('Enviar comprobante'));
      await tester.pumpAndSettle();
      expect(posts, 2);
      expect(generated, 1);
      await tester.scrollUntilVisible(
        find.byKey(const Key('payment-amount-field')),
        -200,
        scrollable: _scroll(),
      );
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const Key('payment-amount-field')),
            )
            .controller!
            .text,
        '50',
      );
      expect(_dateText(tester), originalDate);
      await tester.pumpWidget(const SizedBox());
      center.dispose();
      signal.dispose();
    },
  );
}

ElevatedButton _register(WidgetTester tester) => tester.widget<ElevatedButton>(
  find.ancestor(
    of: find.text('Registrar pago'),
    matching: find.byType(ElevatedButton),
  ),
);
Finder _scroll() => find
    .descendant(
      of: find.byKey(const Key('payment-form-scroll')),
      matching: find.byType(Scrollable),
    )
    .first;
Future<void> _submitVisible(WidgetTester tester) => tester.scrollUntilVisible(
  find.text('Enviar comprobante'),
  200,
  scrollable: _scroll(),
);

String? _dateText(WidgetTester tester) => tester
    .widgetList<Text>(
      find.descendant(
        of: find.byKey(const Key('payment-date-button')),
        matching: find.byType(Text),
      ),
    )
    .single
    .data;
