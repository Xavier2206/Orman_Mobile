import 'package:flutter/material.dart';

import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/app_theme_extensions.dart';
import '../../../app/theme/orman_semantic_colors.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/utils/formatters.dart';
import '../../../features/contracts/data/contract_api.dart';
import '../../../features/contracts/models/tenant_installment.dart';
import '../../../features/contracts/models/portal_status.dart';
import '../models/payment_amount_policy.dart';
import '../../../shared/widgets/orman_buttons.dart';
import '../../../shared/widgets/orman_card.dart';
import '../../../shared/widgets/orman_page_background.dart';
import '../../../shared/widgets/orman_status_badge.dart';
import 'payment_form_page.dart';
import 'payment_history_screen.dart';
import '../data/installment_refresh_controller.dart';
import 'installment_refresh_binding.dart';
import 'qr_collection_sheet.dart';
import '../../notifications/presentation/notification_bell.dart';

class InstallmentDetailPage extends StatefulWidget {
  const InstallmentDetailPage({
    required this.apiClient,
    required this.installmentCode,
    super.key,
  });

  final ApiClient apiClient;
  final int installmentCode;

  @override
  State<InstallmentDetailPage> createState() => _InstallmentDetailPageState();
}

class _InstallmentDetailPageState extends State<InstallmentDetailPage>
    with InstallmentRefreshBinding<InstallmentDetailPage> {
  ContractApi get _api => ContractApi(widget.apiClient);
  @override
  late InstallmentRefreshController quotaController =
      InstallmentRefreshController(widget.installmentCode, _api.getInstallment);
  TenantInstallment? get _installment => quotaController.data;
  bool get _loading => quotaController.loading;
  String? get _error => quotaController.error == null
      ? null
      : _friendlyError(quotaController.error!);

  @override
  void initState() {
    super.initState();
    quotaController.addListener(_onQuotaChanged);
  }

  @override
  void didUpdateWidget(covariant InstallmentDetailPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.installmentCode != widget.installmentCode ||
        oldWidget.apiClient != widget.apiClient) {
      quotaController.removeListener(_onQuotaChanged);
      quotaController.dispose();
      quotaController = InstallmentRefreshController(
        widget.installmentCode,
        _api.getInstallment,
      )..addListener(_onQuotaChanged);
      bindQuotaRoute();
    }
  }

  void _onQuotaChanged() => rebuildQuota();

  @override
  void dispose() {
    quotaController.removeListener(_onQuotaChanged);
    super.dispose();
    quotaController.dispose();
  }

  Future<void> _load() => quotaController.refresh();

  Future<void> _showQr() async {
    final colors = context.ormanColors;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: colors.surface,
      showDragHandle: true,
      builder: (context) => QrCollectionSheet(
        apiClient: widget.apiClient,
        installmentCode: widget.installmentCode,
      ),
    );
  }

  Future<void> _showPaymentHistoryNotice() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => PaymentHistoryScreen(
          apiClient: widget.apiClient,
          installmentCode: widget.installmentCode,
        ),
      ),
    );
  }

  Future<void> _registerPayment(TenantInstallment installment) async {
    final submitted = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (context) => PaymentFormPage(
          apiClient: widget.apiClient,
          installment: installment,
          refreshController: quotaController,
        ),
      ),
    );
    if (!mounted) return;
    if (submitted == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Comprobante enviado correctamente.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.ormanColors;
    final installment = _installment;
    final status = installment?.status.toUpperCase();
    final maximumRegistrableCents = PaymentAmountPolicy.maximumRegistrableCents(
      balance: installment?.balance,
      pendingReviewAmount: installment?.pendingReviewAmount,
    );
    final pendingReviewAmount = installment?.pendingReviewAmount ?? 0;
    final hasPendingReview = pendingReviewAmount > 0;
    final paymentBlocked =
        !quotaController.verified ||
        status == 'PAGADA' ||
        status == 'ANULADA' ||
        hasPendingReview ||
        maximumRegistrableCents <= 0;
    final showPaymentButton =
        status != 'PAGADA' &&
        status != 'ANULADA' &&
        (hasPendingReview || maximumRegistrableCents > 0);
    final statusRole = installment == null
        ? OrmanSemanticRole.neutral
        : installmentStatusRole(installment.status);

    return OrmanPageBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('Detalle de cuota'),
          actions: const [NotificationBell()],
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
        ),
        body: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            key: const Key('installment-detail-scroll'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.x4,
              AppSpacing.x2,
              AppSpacing.x4,
              AppSpacing.x6,
            ),
            children: [
              if (_loading && installment == null)
                const Padding(
                  padding: EdgeInsets.all(AppSpacing.x8),
                  child: Center(child: CircularProgressIndicator.adaptive()),
                )
              else if (_error != null && installment == null)
                OrmanCard(
                  child: Column(
                    children: [
                      Text(_error!, textAlign: TextAlign.center),
                      const SizedBox(height: AppSpacing.x3),
                      OrmanSecondaryButton(
                        label: 'Reintentar',
                        icon: Icons.refresh,
                        onPressed: _load,
                      ),
                    ],
                  ),
                )
              else if (installment != null) ...[
                OrmanCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              Formatters.period(installment.period),
                              style: theme.textTheme.titleLarge,
                            ),
                          ),
                          OrmanStatusBadge(
                            label: installment.status,
                            role: statusRole,
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.x4),
                      _BalanceRow(
                        label: 'Monto de la cuota',
                        value: Formatters.currency(installment.amount),
                      ),
                      _BalanceRow(
                        label: 'Pagado confirmado',
                        value: Formatters.currency(installment.confirmedAmount),
                      ),
                      if ((installment.pendingReviewAmount ?? 0) > 0)
                        _BalanceRow(
                          label: 'Pendiente de revisión',
                          value: Formatters.currency(
                            installment.pendingReviewAmount,
                          ),
                          role: OrmanSemanticRole.warning,
                        ),
                      _BalanceRow(
                        label: 'Saldo',
                        value: Formatters.currency(installment.balance),
                        emphasize: true,
                      ),
                      const SizedBox(height: AppSpacing.x3),
                      _BalanceRow(
                        label: 'Vencimiento',
                        value: Formatters.date(installment.dueDate),
                      ),
                      if (installment.dueSituation?.isNotEmpty == true)
                        _BalanceRow(
                          label: 'Situación',
                          value: installment.dueSituation!,
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.x4),
                OrmanSecondaryButton(
                  label: 'Ver QR de cobro',
                  icon: Icons.qr_code_2_rounded,
                  onPressed: _showQr,
                ),
                const SizedBox(height: AppSpacing.x2),
                OrmanSecondaryButton(
                  label: 'Historial de pagos',
                  icon: Icons.history_rounded,
                  onPressed: _showPaymentHistoryNotice,
                ),
                if (showPaymentButton) ...[
                  const SizedBox(height: AppSpacing.x2),
                  OrmanPrimaryButton(
                    label: 'Registrar pago',
                    icon: Icons.receipt_long_outlined,
                    onPressed: paymentBlocked
                        ? null
                        : () => _registerPayment(installment),
                  ),
                ],
                if (hasPendingReview) ...[
                  const SizedBox(height: AppSpacing.x3),
                  OrmanCard(
                    child: Text(
                      'Tienes ${Formatters.currency(pendingReviewAmount)} '
                      'pendientes de revisión para esta cuota. Espera a que '
                      'se resuelvan antes de presentar otro pago.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.textFor(OrmanSemanticRole.warning),
                      ),
                    ),
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: AppSpacing.x3),
                  Text(
                    'No se pudo actualizar la cuota. Los datos visibles pueden estar desactualizados. ${_error!}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.textFor(OrmanSemanticRole.danger),
                    ),
                  ),
                ],
                if (_error != null)
                  OrmanSecondaryButton(
                    label: 'Reintentar',
                    icon: Icons.refresh,
                    onPressed: _load,
                  ),
                if (quotaController.stale && !_loading && _error == null)
                  const Text('La cuota está pendiente de actualización.'),
                if (_loading) ...[
                  const SizedBox(height: AppSpacing.x3),
                  const LinearProgressIndicator(),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _BalanceRow extends StatelessWidget {
  const _BalanceRow({
    required this.label,
    required this.value,
    this.emphasize = false,
    this.role,
  });

  final String label;
  final String value;
  final bool emphasize;
  final OrmanSemanticRole? role;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.ormanColors;
    final valueColor = role == null ? colors.text : colors.textFor(role!);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.x2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.textMuted,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.x2),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: valueColor,
                fontWeight: emphasize ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String _friendlyError(Object error) => error is ApiException
    ? error.detail
    : error is FormatException
    ? error.message
    : 'No se pudo cargar la cuota. Inténtalo nuevamente.';
