import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orman/app/theme/app_theme.dart';
import 'package:orman/app/theme/orman_theme_kind.dart';
import 'package:orman/features/contracts/presentation/contract_detail_page.dart';
import 'package:orman/features/notifications/presentation/notifications_page.dart';
import 'package:orman/features/notifications/data/notification_refresh_signal.dart';
import 'package:orman/features/payments/presentation/installment_detail_page.dart';
import 'package:orman/features/payments/presentation/payment_form_page.dart';
import 'package:orman/features/contracts/models/tenant_installment.dart';

import '../../support/fake_http_adapter.dart';
import '../../support/fake_portal_api.dart';

void main() {
  testWidgets('contract detail shows the real contract fields and its quotas', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.forKind(OrmanThemeKind.orman),
        home: ContractDetailPage(
          apiClient: createFakePortalApi(),
          contractCode: 12,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Edificio ORMAN'), findsOneWidget);
    expect(find.text('Unidad A-3'), findsOneWidget);
    expect(find.text('Monto mensual'), findsOneWidget);
    expect(find.text('Garantía'), findsOneWidget);
    expect(find.text('Cuotas'), findsOneWidget);
    expect(find.text('Septiembre 2026'), findsOneWidget);
    expect(find.text('En revisión: Bs 500,00'), findsOneWidget);
  });

  testWidgets(
    'contract and installment details fit long data at narrow widths and enlarged text',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final statusValues = ['PENDIENTE', 'PARCIAL', 'PAGADA', 'ANULADA'];
      var caseIndex = 0;

      for (final themeKind in OrmanThemeKind.values) {
        for (final width in [320.0, 360.0, 412.0]) {
          for (final textScale in [1.0, 2.0]) {
            final status = statusValues[caseIndex++ % statusValues.length];
            final contract = contractJson()
              ..['nombrePropiedad'] =
                  'Edificio residencial con denominación extensa para evaluar ajuste'
              ..['nombreUnidad'] =
                  'Departamento familiar ubicado en el último nivel, unidad A-300'
              ..['fechaRescision'] = '2026-10-01'
              ..['motivoRescision'] =
                  'Rescisión anticipada por acuerdo entre las partes contratantes'
              ..['montoMensual'] = 987654321.99
              ..['garantia'] = 876543210.99;
            final installment = installmentJson(estado: status)
              ..['monto'] = 987654321.99
              ..['montoConfirmado'] = 456789123.45
              ..['montoPendienteRevision'] = 123456789.12
              ..['saldo'] = 530864199.42;
            final api = createFakePortalApi(
              onRequest: (options, requestStream) async {
                if (options.path.endsWith('/inquilino/contratos/12/cuotas')) {
                  return jsonResponse([installment]);
                }
                if (options.path.endsWith('/inquilino/contratos/12')) {
                  return jsonResponse(contract);
                }
                return jsonResponse({});
              },
            );

            tester.view.physicalSize = Size(width, 900);
            await tester.pumpWidget(
              MaterialApp(
                theme: AppTheme.forKind(themeKind),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: TextScaler.linear(textScale)),
                  child: child!,
                ),
                home: ContractDetailPage(
                  key: ValueKey('$themeKind-$width-$textScale'),
                  apiClient: api,
                  contractCode: 12,
                ),
              ),
            );
            await tester.pumpAndSettle();
            await tester.scrollUntilVisible(
              find.text('Septiembre 2026'),
              240,
              scrollable: find
                  .descendant(
                    of: find.byKey(const Key('contract-detail-scroll')),
                    matching: find.byType(Scrollable),
                  )
                  .first,
            );

            expect(
              find.text(
                'Edificio residencial con denominación extensa para evaluar ajuste',
              ),
              findsOneWidget,
            );
            expect(find.text('Fecha de rescisión'), findsOneWidget);
            expect(
              find.text(
                'Rescisión anticipada por acuerdo entre las partes contratantes',
              ),
              findsOneWidget,
            );
            expect(find.text('En revisión: Bs 123.456.789,12'), findsOneWidget);
            expect(find.text(status), findsOneWidget);
            expect(
              find.text('VENCIDA'),
              findsOneWidget,
              reason: '$themeKind width=$width textScale=$textScale',
            );
            expect(
              tester.takeException(),
              isNull,
              reason: '$themeKind width=$width textScale=$textScale',
            );
          }
        }
      }
    },
  );

  testWidgets('installment detail shows backend saldo and review amount', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.forKind(OrmanThemeKind.orman),
        home: InstallmentDetailPage(
          apiClient: createFakePortalApi(),
          installmentCode: 88,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Pagado confirmado'), findsOneWidget);
    expect(find.text('Pendiente de revisión'), findsOneWidget);
    expect(find.text('Saldo'), findsOneWidget);
    expect(find.text('Vencida'), findsNothing);
    expect(find.text('VENCIDA'), findsOneWidget);
    expect(find.text('Registrar pago'), findsOneWidget);
  });

  testWidgets('paid and annulled installments cannot register a payment', (
    tester,
  ) async {
    for (final status in ['PAGADA', 'ANULADA']) {
      final api = createFakePortalApi(
        onRequest: (options, stream) async {
          if (options.path.endsWith('/inquilino/cuotas/88')) {
            return jsonResponse(
              installmentJson(
                estado: status,
                saldo: status == 'PAGADA' ? 0 : 1500,
              ),
            );
          }
          return jsonResponse({});
        },
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.forKind(OrmanThemeKind.orman),
          home: InstallmentDetailPage(
            key: ValueKey(status),
            apiClient: api,
            installmentCode: 88,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Registrar pago'), findsNothing, reason: status);
      expect(find.text(status), findsOneWidget);
    }
  });

  testWidgets(
    'any amount pending review blocks another payment on that installment',
    (tester) async {
      final api = createFakePortalApi(
        onRequest: (options, stream) async {
          if (options.path.endsWith('/inquilino/cuotas/88')) {
            return jsonResponse(
              installmentJson(
                estado: 'PENDIENTE',
                saldo: 1000,
                montoPendienteRevision: 75,
              ),
            );
          }
          return jsonResponse({});
        },
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.forKind(OrmanThemeKind.orman),
          home: InstallmentDetailPage(apiClient: api, installmentCode: 88),
        ),
      );
      await tester.pumpAndSettle();

      final submitButton = tester.widget<ElevatedButton>(
        find.ancestor(
          of: find.text('Registrar pago'),
          matching: find.byType(ElevatedButton),
        ),
      );
      expect(submitButton.onPressed, isNull);
      expect(
        find.text(
          'Tienes Bs 75,00 pendientes de revisión para esta cuota. '
          'Espera a que se resuelvan antes de presentar otro pago.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'multiple historical pending payments stay blocked by their sum',
    (tester) async {
      final api = createFakePortalApi(
        onRequest: (options, requestStream) async =>
            options.path.endsWith('/inquilino/cuotas/88')
            ? jsonResponse(
                installmentJson(
                  estado: 'PARCIAL',
                  saldo: 900,
                  montoPendienteRevision: 175,
                ),
              )
            : jsonResponse({}),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.forKind(OrmanThemeKind.orman),
          home: InstallmentDetailPage(apiClient: api, installmentCode: 88),
        ),
      );
      await tester.pumpAndSettle();

      final button = tester.widget<ElevatedButton>(
        find.ancestor(
          of: find.text('Registrar pago'),
          matching: find.byType(ElevatedButton),
        ),
      );
      expect(button.onPressed, isNull);
      expect(
        find.text(
          'Tienes Bs 175,00 pendientes de revisión para esta cuota. '
          'Espera a que se resuelvan antes de presentar otro pago.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'a different installment without pending review stays available',
    (tester) async {
      final api = createFakePortalApi(
        onRequest: (options, requestStream) async =>
            options.path.endsWith('/inquilino/cuotas/89')
            ? jsonResponse(
                installmentJson(
                  codcuo: 89,
                  estado: 'PARCIAL',
                  saldo: 900,
                  montoPendienteRevision: 0,
                ),
              )
            : jsonResponse({}),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.forKind(OrmanThemeKind.orman),
          home: InstallmentDetailPage(apiClient: api, installmentCode: 89),
        ),
      );
      await tester.pumpAndSettle();

      final button = tester.widget<ElevatedButton>(
        find.ancestor(
          of: find.text('Registrar pago'),
          matching: find.byType(ElevatedButton),
        ),
      );
      expect(button.onPressed, isNotNull);
      expect(
        find.textContaining('pendientes de revisión para esta cuota'),
        findsNothing,
      );
    },
  );

  testWidgets(
    'payment form blocks amount entry when nothing remains to register',
    (tester) async {
      final installment = TenantInstallment.fromJson(
        installmentJson(saldo: 500, montoPendienteRevision: 500),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.forKind(OrmanThemeKind.orman),
          home: PaymentFormPage(
            apiClient: createFakePortalApi(),
            installment: installment,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final amountField = tester.widget<TextFormField>(
        find.byKey(const Key('payment-amount-field')),
      );
      expect(amountField.enabled, isFalse);
      expect(
        find.text(
          'Tienes Bs 500,00 pendientes de revisión para esta cuota. '
          'Espera a que se resuelvan antes de presentar otro pago.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('history button opens tenant history and returns to quota', (
    tester,
  ) async {
    final requestedPaths = <String>[];
    final api = createFakePortalApi(
      onRequest: (options, stream) async {
        requestedPaths.add(options.path);
        if (options.path.endsWith('/inquilino/cuotas/88')) {
          return jsonResponse(installmentJson());
        }
        if (options.path.endsWith('/inquilino/cuotas/88/pagos')) {
          return jsonResponse({'content': [], 'page': 0, 'last': true});
        }
        return jsonResponse({});
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.forKind(OrmanThemeKind.orman),
        home: InstallmentDetailPage(apiClient: api, installmentCode: 88),
      ),
    );
    await tester.pumpAndSettle();
    requestedPaths.clear();

    await tester.tap(find.text('Historial de pagos'));
    await tester.pumpAndSettle();

    expect(
      find.text('No hay pagos registrados para esta cuota.'),
      findsOneWidget,
    );
    expect(
      requestedPaths.where(
        (path) => path.endsWith('/inquilino/cuotas/88/pagos'),
      ),
      hasLength(1),
    );
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Detalle de cuota'), findsOneWidget);
  });

  testWidgets('QR sheet explains when the owner has no current QR', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.forKind(OrmanThemeKind.orman),
        home: InstallmentDetailPage(
          apiClient: createFakePortalApi(),
          installmentCode: 88,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ver QR de cobro'));
    await tester.pumpAndSettle();

    expect(
      find.text('La propietaria no tiene un QR de cobro vigente.'),
      findsOneWidget,
    );
  });

  testWidgets('payment form enforces saldo and requires a proof image', (
    tester,
  ) async {
    final installment = TenantInstallment.fromJson(installmentJson());
    final requestPaths = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.forKind(OrmanThemeKind.orman),
        home: PaymentFormPage(
          apiClient: createFakePortalApi(
            onRequest: (options, stream) async {
              if (options.path.endsWith('/inquilino/cuotas/88')) {
                return jsonResponse(installmentJson(montoPendienteRevision: 0));
              }
              requestPaths.add(options.path);
              return jsonResponse({});
            },
          ),
          installment: installment,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Saldo pendiente'), findsOneWidget);
    expect(find.text('Saldo disponible'), findsNothing);
    expect(find.text('En revisión'), findsOneWidget);
    expect(
      find.text(
        'Puedes registrar hasta Bs 1.500,00. Se permiten pagos parciales.',
      ),
      findsOneWidget,
    );

    await tester.enterText(
      find.byKey(const Key('payment-amount-field')),
      '1500,01',
    );
    await tester.ensureVisible(find.text('Enviar comprobante'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enviar comprobante'));
    await tester.pumpAndSettle();
    expect(
      find.text('El monto supera el máximo que puedes registrar: Bs 1.500,00.'),
      findsOneWidget,
    );

    await tester.enterText(
      find.byKey(const Key('payment-amount-field')),
      '500',
    );
    await tester.ensureVisible(find.text('Enviar comprobante'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enviar comprobante'));
    await tester.pumpAndSettle();
    expect(find.text('Selecciona el comprobante del pago.'), findsOneWidget);
    expect(requestPaths.where((path) => path.endsWith('/pagos')), isEmpty);
  });

  testWidgets('CUOTA notification opens a freshly loaded quota detail', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.forKind(OrmanThemeKind.orman),
        home: NotificationsPage(
          apiClient: createFakePortalApi(),
          onUnreadCountChanged: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cuota pendiente'));
    await tester.pumpAndSettle();

    expect(find.text('Detalle de cuota'), findsOneWidget);
    expect(find.text('Septiembre 2026'), findsOneWidget);
    expect(find.text('Bs 1.500,00'), findsOneWidget);
  });

  testWidgets(
    'an inbox refresh reloads the open list and REST unread summary',
    (tester) async {
      final requestPaths = <String>[];
      final signal = NotificationRefreshSignal()..onAuthenticated();
      addTearDown(signal.dispose);
      final api = createFakePortalApi(
        onRequest: (options, stream) async {
          requestPaths.add(options.path);
          if (options.path.endsWith('/notificaciones/resumen')) {
            return jsonResponse({'noLeidas': 4});
          }
          if (options.path.endsWith('/notificaciones')) {
            return jsonResponse({
              'content': [notificationJson()],
              'page': 0,
              'size': 20,
              'totalPages': 1,
              'last': true,
            });
          }
          return jsonResponse({});
        },
      );
      final unreadCounts = <int>[];

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.forKind(OrmanThemeKind.orman),
          home: NotificationsPage(
            apiClient: api,
            onUnreadCountChanged: unreadCounts.add,
            refreshSignal: signal,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        requestPaths.where((path) => path.endsWith('/notificaciones')),
        hasLength(1),
      );
      expect(unreadCounts, [4]);

      signal.requestRefresh();
      await tester.pumpAndSettle();

      expect(
        requestPaths.where((path) => path.endsWith('/notificaciones')),
        hasLength(2),
      );
      expect(
        requestPaths.where((path) => path.endsWith('/notificaciones/resumen')),
        hasLength(2),
      );
      expect(unreadCounts, [4, 4]);
      expect(find.text('Cuota pendiente'), findsOneWidget);
    },
  );

  testWidgets('tenant portal contract cards fit narrow phone widths', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    for (final width in [360.0, 390.0, 412.0]) {
      tester.view.physicalSize = Size(width, 800);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.forKind(OrmanThemeKind.orman),
          home: NotificationsPage(
            apiClient: createFakePortalApi(),
            onUnreadCountChanged: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'width $width');
    }
  });
}
