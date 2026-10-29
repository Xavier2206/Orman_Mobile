import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:orman/app/theme/app_theme.dart';
import 'package:orman/app/theme/orman_theme_kind.dart';
import 'package:orman/core/network/api_client.dart';
import 'package:orman/features/contracts/models/tenant_installment.dart';
import 'package:orman/features/payments/presentation/payment_form_page.dart';

import '../../support/fake_http_adapter.dart';
import '../../support/fake_portal_api.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('fresh pending amount blocks the form and reports the total', (
    tester,
  ) async {
    var paymentRequests = 0;
    final api = createFakePortalApi(
      onRequest: (options, requestStream) async {
        if (options.path.endsWith('/inquilino/cuotas/88')) {
          return jsonResponse(
            installmentJson(saldo: 900, montoPendienteRevision: 75),
          );
        }
        if (options.path.endsWith('/cuotas/88/pagos')) paymentRequests++;
        return jsonResponse({});
      },
    );
    await _pumpForm(tester, api);

    expect(
      tester
          .widget<TextFormField>(find.byKey(const Key('payment-amount-field')))
          .enabled,
      isFalse,
    );
    expect((await _visibleSubmitButton(tester)).onPressed, isNull);
    expect(
      find.text(
        'Tienes Bs 75,00 pendientes de revisión para esta cuota. '
        'Espera a que se resuelvan antes de presentar otro pago.',
      ),
      findsOneWidget,
    );
    expect(paymentRequests, 0);
  });

  testWidgets('only the verified quota decides if a payment is available', (
    tester,
  ) async {
    for (final fixture in [
      (code: 88, state: 'PARCIAL', balance: 900.0, enabled: true),
      (code: 89, state: 'PARCIAL', balance: 900.0, enabled: true),
      (code: 90, state: 'PARCIAL', balance: 0.0, enabled: false),
      (code: 91, state: 'ANULADA', balance: 900.0, enabled: false),
    ]) {
      final api = createFakePortalApi(
        onRequest: (options, requestStream) async =>
            options.path.endsWith('/inquilino/cuotas/${fixture.code}')
            ? jsonResponse(
                installmentJson(
                  codcuo: fixture.code,
                  estado: fixture.state,
                  saldo: fixture.balance,
                  montoPendienteRevision: 0,
                ),
              )
            : jsonResponse({}),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.forKind(OrmanThemeKind.orman),
          home: PaymentFormPage(
            key: ValueKey(fixture.code),
            apiClient: api,
            installment: TenantInstallment.fromJson(
              installmentJson(codcuo: fixture.code),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        (await _visibleSubmitButton(tester)).onPressed != null,
        fixture.enabled,
        reason: 'quota ${fixture.code}',
      );
    }
  });

  testWidgets('422 business rule refreshes the quota without replaying POST', (
    tester,
  ) async {
    var quotaReads = 0;
    var paymentRequests = 0;
    final api = createFakePortalApi(
      onRequest: (options, requestStream) async {
        if (options.path.endsWith('/inquilino/cuotas/88')) {
          quotaReads++;
          return jsonResponse(
            installmentJson(
              saldo: 900,
              montoPendienteRevision: quotaReads == 1 ? 0 : 175,
            ),
          );
        }
        if (options.path.endsWith('/cuotas/88/pagos')) {
          paymentRequests++;
          return jsonResponse(
            problemJson(
              'BUSINESS_RULE_VIOLATION',
              status: 422,
              detail: 'Existe un pago pendiente de revisión para esta cuota.',
            ),
            statusCode: 422,
          );
        }
        return jsonResponse({});
      },
    );
    await _pumpForm(tester, api, proofPicker: _mockProofPicker);
    await _prepareAndSubmit(tester);

    expect(paymentRequests, 1);
    expect(quotaReads, 2);
    expect(
      find.text('Existe un pago pendiente de revisión para esta cuota.'),
      findsOneWidget,
    );
    expect(
      find.text(
        'Tienes Bs 175,00 pendientes de revisión para esta cuota. '
        'Espera a que se resuelvan antes de presentar otro pago.',
      ),
      findsOneWidget,
    );
    expect((await _visibleSubmitButton(tester)).onPressed, isNull);
  });

  testWidgets(
    '422 unrelated business rule stays an error without false pending',
    (tester) async {
      var quotaReads = 0;
      var paymentRequests = 0;
      final api = createFakePortalApi(
        onRequest: (options, requestStream) async {
          if (options.path.endsWith('/inquilino/cuotas/88')) {
            quotaReads++;
            return jsonResponse(installmentJson(montoPendienteRevision: 0));
          }
          if (options.path.endsWith('/cuotas/88/pagos')) {
            paymentRequests++;
            return jsonResponse(
              problemJson(
                'BUSINESS_RULE_VIOLATION',
                status: 422,
                detail: 'La fecha indicada no es válida para este registro.',
              ),
              statusCode: 422,
            );
          }
          return jsonResponse({});
        },
      );
      await _pumpForm(tester, api, proofPicker: _mockProofPicker);
      await _prepareAndSubmit(tester);

      expect(paymentRequests, 1);
      expect(quotaReads, 2);
      expect(
        find.text('La fecha indicada no es válida para este registro.'),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('payment-pending-review-block')),
        findsNothing,
      );
      expect((await _visibleSubmitButton(tester)).onPressed, isNotNull);
    },
  );

  testWidgets('409 remains an error and retries with the same UUID', (
    tester,
  ) async {
    final generatedKeys = <String>[];
    final api = createFakePortalApi(
      onRequest: (options, requestStream) async {
        if (options.path.endsWith('/inquilino/cuotas/88')) {
          return jsonResponse(installmentJson(montoPendienteRevision: 0));
        }
        if (options.path.endsWith('/cuotas/88/pagos')) {
          return jsonResponse(
            problemJson(
              'CONFLICT',
              status: 409,
              detail: 'La solicitud entra en conflicto con el estado actual.',
            ),
            statusCode: 409,
          );
        }
        return jsonResponse({});
      },
    );
    await _pumpForm(
      tester,
      api,
      proofPicker: _mockProofPicker,
      idempotencyKeyGenerator: () {
        final key = 'simulated-key-${generatedKeys.length + 1}';
        generatedKeys.add(key);
        return key;
      },
    );
    await _prepareAndSubmit(tester);

    expect(
      find.text('La solicitud entra en conflicto con el estado actual.'),
      findsOneWidget,
    );
    expect(find.text('Registrar pago QR'), findsOneWidget);
    await _scrollToSubmit(tester);
    await tester.tap(find.text('Enviar comprobante'));
    await tester.pumpAndSettle();

    expect(generatedKeys, ['simulated-key-1']);
    expect(find.text('Comprobante enviado correctamente.'), findsNothing);
  });

  testWidgets(
    'failed quota verification can be retried before enabling submit',
    (tester) async {
      var quotaReads = 0;
      final api = createFakePortalApi(
        onRequest: (options, requestStream) async {
          if (options.path.endsWith('/inquilino/cuotas/88')) {
            quotaReads++;
            if (quotaReads == 1) {
              return jsonResponse(
                problemJson(
                  'TEMPORARY_FAILURE',
                  status: 503,
                  detail: 'No se pudo consultar la cuota.',
                ),
                statusCode: 503,
              );
            }
            return jsonResponse(installmentJson(montoPendienteRevision: 0));
          }
          return jsonResponse({});
        },
      );
      await _pumpForm(tester, api);

      expect(find.text('No se pudo consultar la cuota.'), findsOneWidget);
      expect((await _visibleSubmitButton(tester)).onPressed, isNull);
      await tester.tap(find.text('Reintentar consulta'));
      await tester.pumpAndSettle();

      expect(quotaReads, 2);
      expect((await _visibleSubmitButton(tester)).onPressed, isNotNull);
      expect(find.byKey(const Key('payment-installment-error')), findsNothing);
    },
  );
}

Future<void> _pumpForm(
  WidgetTester tester,
  ApiClient api, {
  Future<XFile?> Function()? proofPicker,
  String Function()? idempotencyKeyGenerator,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.forKind(OrmanThemeKind.orman),
      home: PaymentFormPage(
        apiClient: api,
        installment: TenantInstallment.fromJson(installmentJson()),
        proofPicker: proofPicker,
        idempotencyKeyGenerator: idempotencyKeyGenerator,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

ElevatedButton _submitButton(WidgetTester tester) =>
    tester.widget<ElevatedButton>(
      find.ancestor(
        of: find.text('Enviar comprobante'),
        matching: find.byType(ElevatedButton),
      ),
    );

Future<ElevatedButton> _visibleSubmitButton(WidgetTester tester) async {
  await _scrollToSubmit(tester);
  return _submitButton(tester);
}

Future<void> _scrollToSubmit(WidgetTester tester) => tester.scrollUntilVisible(
  find.text('Enviar comprobante'),
  250,
  scrollable: find
      .descendant(
        of: find.byKey(const Key('payment-form-scroll')),
        matching: find.byType(Scrollable),
      )
      .first,
);

Future<XFile?> _mockProofPicker() async {
  return XFile.fromData(
    Uint8List.fromList([0x89, 0x50, 0x4e, 0x47]),
    path: 'prueba.png',
    name: 'prueba.png',
    mimeType: 'image/png',
  );
}

Future<void> _prepareAndSubmit(WidgetTester tester) async {
  await tester.enterText(find.byKey(const Key('payment-amount-field')), '50');
  await tester.ensureVisible(find.text('Seleccionar imagen'));
  await tester.tap(find.text('Seleccionar imagen'));
  await tester.pumpAndSettle();
  expect(find.text('prueba.png'), findsOneWidget);
  await _scrollToSubmit(tester);
  await tester.tap(find.text('Enviar comprobante'));
  await tester.pumpAndSettle();
}
