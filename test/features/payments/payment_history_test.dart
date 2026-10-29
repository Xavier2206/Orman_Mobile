import 'dart:async';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orman/app/theme/app_theme.dart';
import 'package:orman/app/theme/orman_theme_kind.dart';
import 'package:orman/features/payments/models/payment_history.dart';
import 'package:orman/features/payments/presentation/payment_history_screen.dart';
import '../../support/fake_http_adapter.dart';
import '../../support/fake_portal_api.dart';

Map<String, Object?> item(int id, {bool proof = false}) => {
  'codpag': id,
  'codcuo': 88,
  'monto': 50.5,
  'metodo': id == 1 ? 'EFECTIVO' : 'QR',
  'estado': 'RECHAZADO',
  'origenRegistro': id == 1 ? 'PROPIETARIA' : 'INQUILINO',
  'fechaPago': '2026-09-01',
  'fechaRegistro': '2026-09-01T12:00:00',
  'fechaRevision': null,
  'motivoRechazo': 'Comprobante ilegible',
  'motivoAnulacion': null,
  'tieneComprobante': proof,
};
Map<String, Object?> page(
  List<Object> items,
  int number, {
  bool last = false,
}) => {
  'content': items,
  'page': number,
  'size': 20,
  'totalElements': 2,
  'totalPages': 2,
  'first': number == 0,
  'last': last,
};

void main() {
  testWidgets('connection error is shown and can be retried', (tester) async {
    var offline = true;
    final api = createFakePortalApi(
      onRequest: (options, stream) async {
        if (offline) {
          throw DioException.connectionError(
            requestOptions: options,
            reason: 'simulated offline',
          );
        }
        return jsonResponse(page([], 0, last: true));
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.forKind(OrmanThemeKind.orman),
        home: PaymentHistoryScreen(apiClient: api, installmentCode: 88),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('No se pudo conectar con ORMAN'),
      findsOneWidget,
    );
    offline = false;
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(
      find.text('No hay pagos registrados para esta cuota.'),
      findsOneWidget,
    );
  });
  testWidgets(
    'refresh during a delayed page waits and then requests page zero',
    (tester) async {
      final held = Completer<ResponseBody>();
      final pages = <Object?>[];
      var active = 0;
      var maximumActive = 0;
      final api = createFakePortalApi(
        onRequest: (o, s) async {
          final number = o.queryParameters['page'];
          pages.add(number);
          active++;
          if (active > maximumActive) maximumActive = active;
          try {
            if (number == 1) return await held.future;
            return jsonResponse(page([item(1)], 0));
          } finally {
            active--;
          }
        },
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.forKind(OrmanThemeKind.orman),
          home: PaymentHistoryScreen(apiClient: api, installmentCode: 88),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cargar más'));
      for (var i = 0; i < 20 && pages.length < 2; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(pages, [0, 1]);
      await tester.drag(find.byType(ListView), const Offset(0, 400));
      await tester.pump();
      expect(pages, [0, 1]);
      expect(maximumActive, 1);
      held.complete(jsonResponse(page([item(2)], 1, last: true)));
      await tester.pumpAndSettle();
      expect(pages, [0, 1, 0]);
      expect(maximumActive, 1);
      expect(find.text('Presentado por ti'), findsNothing);
    },
  );
  testWidgets('manual refresh requests page zero again', (tester) async {
    final requestedPages = <Object?>[];
    final api = createFakePortalApi(
      onRequest: (o, s) async {
        requestedPages.add(o.queryParameters['page']);
        return jsonResponse(page([item(1)], 0, last: true));
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.forKind(OrmanThemeKind.orman),
        home: PaymentHistoryScreen(apiClient: api, installmentCode: 88),
      ),
    );
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(requestedPages, [0, 0]);
    expect(find.text('Registrado por la propietaria'), findsOneWidget);
    expect(find.text('Método: EFECTIVO'), findsOneWidget);
    expect(find.text('Sin comprobante'), findsOneWidget);
  });

  for (final status in [
    'PENDIENTE_REVISION',
    'CONFIRMADO',
    'RECHAZADO',
    'ANULADO',
  ]) {
    testWidgets('shows payment state $status and cancellation reason', (
      tester,
    ) async {
      final movement = item(1)
        ..['estado'] = status
        ..['motivoAnulacion'] = 'Anulación simulada';
      final api = createFakePortalApi(
        onRequest: (o, s) async =>
            jsonResponse(page([movement], 0, last: true)),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.forKind(OrmanThemeKind.orman),
          home: PaymentHistoryScreen(apiClient: api, installmentCode: 88),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Estado: $status'), findsOneWidget);
      expect(
        find.text('Motivo de anulación: Anulación simulada'),
        findsOneWidget,
      );
    });
  }
  testWidgets('available proof loads metadata and image only after tap', (
    tester,
  ) async {
    final paths = <String>[];
    final api = createFakePortalApi(
      onRequest: (o, s) async {
        paths.add(o.path);
        if (o.path.endsWith('/metadata')) {
          return jsonResponse({'tieneComprobante': true});
        }
        if (o.path.endsWith('/comprobante')) {
          return ResponseBody.fromBytes(
            base64Decode(
              'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/aS0AAAAASUVORK5CYII=',
            ),
            200,
          );
        }
        return jsonResponse(page([item(2, proof: true)], 0, last: true));
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.forKind(OrmanThemeKind.orman),
        home: PaymentHistoryScreen(apiClient: api, installmentCode: 88),
      ),
    );
    await tester.pumpAndSettle();
    expect(paths, hasLength(1));
    await tester.tap(find.text('Ver comprobante'));
    await tester.pumpAndSettle();
    expect(paths, hasLength(3));
    expect(find.byType(Image), findsOneWidget);
    await tester.tap(find.text('Cerrar'));
    await tester.pumpAndSettle();
    expect(find.text('Ver comprobante'), findsOneWidget);
  });
  test('maps paginated responses and optional fields', () {
    final result = PaymentHistoryPage.fromJson(page([item(1)], 0));
    expect(result.content.single.amount, 50.5);
    expect(result.content.single.reviewedAt, isNull);
    expect(result.content.single.hasProof, isFalse);
    expect(result.totalElements, 2);
    expect(result.content.single.rejectionReason, 'Comprobante ilegible');
  });
  testWidgets('page failure preserves earlier rows and retry deduplicates', (
    tester,
  ) async {
    var pageOne = 0;
    var calls = 0;
    final api = createFakePortalApi(
      onRequest: (options, stream) async {
        calls++;
        if (options.queryParameters['page'] == 0) {
          return jsonResponse(page([item(1)], 0));
        }
        pageOne++;
        if (pageOne == 1) {
          return jsonResponse(
            problemJson('FAIL', status: 503, detail: 'Sin conexión'),
            statusCode: 503,
          );
        }
        return jsonResponse(page([item(1), item(2)], 1, last: true));
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.forKind(OrmanThemeKind.orman),
        home: PaymentHistoryScreen(apiClient: api, installmentCode: 88),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Registrado por la propietaria'), findsOneWidget);
    await tester.tap(find.text('Cargar más'));
    await tester.pumpAndSettle();
    expect(find.text('Sin conexión'), findsOneWidget);
    expect(find.text('Registrado por la propietaria'), findsOneWidget);
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.text('Registrado por la propietaria'), findsOneWidget);
    expect(find.text('Presentado por ti'), findsOneWidget);
    expect(find.text('Método: QR'), findsOneWidget);
    expect(find.text('Cargar más'), findsNothing);
    expect(calls, 3);
  });
  for (final status in [403, 404, 503]) {
    testWidgets('HTTP $status shows error and retry', (tester) async {
      final api = createFakePortalApi(
        onRequest: (o, s) async => jsonResponse(
          problemJson('FAIL', status: status, detail: 'Error $status'),
          statusCode: status,
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.forKind(OrmanThemeKind.orman),
          home: PaymentHistoryScreen(apiClient: api, installmentCode: 88),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Error $status'), findsOneWidget);
      expect(find.text('Reintentar'), findsOneWidget);
    });
  }
  testWidgets('proof is lazy and download failure stays an error', (
    tester,
  ) async {
    final paths = <String>[];
    final api = createFakePortalApi(
      onRequest: (o, s) async {
        paths.add(o.path);
        if (o.path.endsWith('/metadata')) return jsonResponse({});
        if (o.path.endsWith('/comprobante')) {
          return jsonResponse(
            problemJson('FAIL', status: 503, detail: 'No disponible'),
            statusCode: 503,
          );
        }
        return jsonResponse(page([item(2, proof: true)], 0, last: true));
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.forKind(OrmanThemeKind.orman),
        home: PaymentHistoryScreen(apiClient: api, installmentCode: 88),
      ),
    );
    await tester.pumpAndSettle();
    expect(paths, hasLength(1));
    await tester.tap(find.text('Ver comprobante'));
    await tester.pumpAndSettle();
    expect(
      find.text('No se pudo completar la solicitud. Inténtalo nuevamente.'),
      findsOneWidget,
    );
    expect(find.text('Reintentar'), findsOneWidget);
    expect(find.text('Sin comprobante'), findsNothing);
    expect(paths, hasLength(3));
  });
  for (final theme in OrmanThemeKind.values) {
    testWidgets('long reason fits $theme at enlarged text', (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final long = item(1)..['motivoRechazo'] = 'Texto extenso ' * 40;
      final api = createFakePortalApi(
        onRequest: (o, s) async => jsonResponse(page([long], 0, last: true)),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.forKind(theme),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: PaymentHistoryScreen(apiClient: api, installmentCode: 88),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
