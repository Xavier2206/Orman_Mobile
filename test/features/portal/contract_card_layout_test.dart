import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orman/app/theme/app_theme.dart';
import 'package:orman/app/app.dart';
import 'package:orman/app/theme/orman_theme_kind.dart';
import 'package:orman/features/auth/presentation/authenticated_home_page.dart';
import 'package:orman/features/contracts/models/tenant_contract.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fake_auth_session_service.dart';
import '../../support/fake_portal_api.dart';

void main() {
  testWidgets('home card opens contract detail and returns', (tester) async {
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
    expect(find.text('Detalle del contrato'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Mis contratos'), findsOneWidget);
  });
  testWidgets('contract card adapts and remains tappable', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const property = 'Edificio Los Jardines de la Avenida Principal';
    const unit = 'Unidad Departamento muy amplio de la planta superior';
    for (final theme in OrmanThemeKind.values) {
      for (final width in [320.0, 390.0]) {
        for (final scale in [1.0, 2.0]) {
          for (final state in [
            'VIGENTE',
            'PROGRAMADO',
            'FINALIZADO',
            'RESCINDIDO',
          ]) {
            tester.view.physicalSize = Size(width, 1200);
            final data = contractJson(estado: state)
              ..['nombrePropiedad'] = property
              ..['nombreUnidad'] = unit.substring(7)
              ..['montoMensual'] = state == 'PROGRAMADO' ? 125.50 : 2500;
            var taps = 0;
            await tester.pumpWidget(
              MaterialApp(
                theme: AppTheme.forKind(theme),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: TextScaler.linear(scale)),
                  child: child!,
                ),
                home: Scaffold(
                  body: Padding(
                    padding: const EdgeInsets.all(16),
                    child: TenantContractCard(
                      contract: TenantContract.fromJson(data),
                      onTap: () => taps++,
                    ),
                  ),
                ),
              ),
            );
            final reason = '$theme $width $scale $state';
            expect(find.text(property), findsOneWidget, reason: reason);
            expect(find.text(unit), findsOneWidget, reason: reason);
            expect(find.text(state), findsOneWidget, reason: reason);
            expect(find.text('Mensualidad'), findsOneWidget, reason: reason);
            expect(
              find.text(state == 'PROGRAMADO' ? 'Bs 125,50' : 'Bs 2.500,00'),
              findsOneWidget,
              reason: reason,
            );
            final start = tester.getTopLeft(find.text('Inicio'));
            final end = tester.getTopLeft(find.text('Fin'));
            if (scale == 1) {
              expect(end.dx, greaterThan(start.dx), reason: reason);
            } else {
              expect(end.dy, greaterThan(start.dy), reason: reason);
            }
            expect(tester.takeException(), isNull, reason: reason);
            await tester.tap(find.text(property));
            expect(taps, 1, reason: reason);
          }
        }
      }
    }
  });
}
