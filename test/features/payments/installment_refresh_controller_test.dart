import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:orman/features/contracts/models/tenant_installment.dart';
import 'package:orman/features/notifications/data/notification_refresh_signal.dart';
import 'package:orman/features/payments/data/installment_refresh_controller.dart';
import '../../support/fake_portal_api.dart';

TenantInstallment quota({double pending = 0, double balance = 900}) =>
    TenantInstallment.fromJson(
      installmentJson(saldo: balance, montoPendienteRevision: pending),
    );

Future<void> flush() => Future<void>.delayed(Duration.zero);

void main() {
  test(
    'targeted events bypass inbox throttle and coalesce while GET is in flight',
    () async {
      final signal = NotificationRefreshSignal()..onAuthenticated();
      final requests = <Completer<TenantInstallment>>[];
      final controller = InstallmentRefreshController(88, (_) {
        final request = Completer<TenantInstallment>();
        requests.add(request);
        return request.future;
      })..bind(signal);
      controller.setVisible('detail', true);
      signal.requestRefresh();
      signal.invalidateInstallment(89);
      expect(requests.length, 1);
      signal.invalidateInstallment(88);
      signal.invalidateInstallment(88);
      requests[0].complete(quota(pending: 75));
      await flush();
      expect(
        controller.data,
        isNull,
        reason: 'obsolete response is not published',
      );
      expect(requests.length, 2);
      requests[1].complete(quota(balance: 825));
      await flush();
      expect(controller.data!.balance, 825);
      expect(controller.verified, isTrue);
      signal.invalidateInstallment(88);
      await flush();
      expect(requests.length, 3);
      requests[2].complete(quota());
      await flush();
      controller.dispose();
      signal.dispose();
    },
  );

  test(
    'covered routes retain invalidation and shared owners issue only one GET',
    () async {
      var reads = 0;
      final signal = NotificationRefreshSignal()..onAuthenticated();
      final c = InstallmentRefreshController(88, (_) async {
        reads++;
        return quota();
      })..bind(signal);
      c.setVisible('detail', true);
      await flush();
      c.setVisible('detail', false);
      signal.invalidateInstallment(88);
      signal.invalidateInstallment();
      expect(reads, 1);
      expect(c.verified, isFalse);
      c.setVisible('form', true);
      c.setVisible('detail', true);
      await flush();
      expect(reads, 2);
      c.dispose();
      signal.dispose();
    },
  );

  test(
    'POST defers unknown and targeted invalidations without sending anything',
    () async {
      var reads = 0;
      final signal = NotificationRefreshSignal()..onAuthenticated();
      final c = InstallmentRefreshController(88, (_) async {
        reads++;
        return quota();
      })..bind(signal);
      c.setVisible('form', true);
      await flush();
      c.setPosting(true);
      signal.invalidateInstallment();
      signal.invalidateInstallment(88);
      await flush();
      expect(reads, 1);
      expect(c.verified, isFalse);
      c.setPosting(false);
      await flush();
      expect(reads, 2);
      expect(c.verified, isTrue);
      c.dispose();
      signal.dispose();
    },
  );

  test('failure keeps data unverified until explicit retry succeeds', () async {
    var fail = false;
    final c = InstallmentRefreshController(88, (_) async {
      if (fail) throw StateError('offline');
      return quota();
    });
    c.setVisible('detail', true);
    await flush();
    final previous = c.data;
    fail = true;
    await c.refresh();
    expect(c.data, same(previous));
    expect(c.verified, isFalse);
    expect(c.error, isNotNull);
    fail = false;
    await c.refresh();
    expect(c.verified, isTrue);
    expect(c.error, isNull);
    c.dispose();
  });

  for (final dispose in [false, true]) {
    test(
      'delayed GET cannot publish after ${dispose ? 'disposal' : 'logout'}',
      () async {
        final signal = NotificationRefreshSignal()..onAuthenticated();
        final request = Completer<TenantInstallment>();
        final c = InstallmentRefreshController(88, (_) => request.future)
          ..bind(signal);
        c.setVisible('detail', true);
        if (dispose) {
          c.dispose();
        } else {
          signal.onSigningOut();
        }
        request.complete(quota());
        await flush();
        expect(c.data, isNull);
        expect(c.verified, isFalse);
        if (!dispose) c.dispose();
        signal.dispose();
      },
    );
  }
}
