import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';

import '../../../app/theme/app_spacing.dart';
import '../../../app/theme/app_theme_extensions.dart';
import '../../../app/theme/orman_semantic_colors.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/utils/formatters.dart';
import '../../../features/contracts/data/contract_api.dart';
import '../../../features/contracts/models/tenant_installment.dart';
import '../../../shared/widgets/orman_buttons.dart';
import '../../../shared/widgets/orman_card.dart';
import '../../../shared/widgets/orman_page_background.dart';
import '../../../shared/widgets/orman_status_badge.dart';
import '../data/payment_api.dart';
import '../data/installment_refresh_controller.dart';
import 'installment_refresh_binding.dart';
import '../models/payment_amount_policy.dart';
import '../models/payment_submission.dart';

class PaymentFormPage extends StatefulWidget {
  const PaymentFormPage({
    required this.apiClient,
    required this.installment,
    this.idempotencyKeyGenerator,
    this.proofPicker,
    this.refreshController,
    super.key,
  });

  final InstallmentRefreshController? refreshController;
  final ApiClient apiClient;
  final TenantInstallment installment;
  final String Function()? idempotencyKeyGenerator;
  final Future<XFile?> Function()? proofPicker;

  @override
  State<PaymentFormPage> createState() => _PaymentFormPageState();
}

class _PaymentFormPageState extends State<PaymentFormPage>
    with InstallmentRefreshBinding<PaymentFormPage> {
  static const _uuid = Uuid();

  late final PaymentApi _api = PaymentApi(widget.apiClient);
  late final ContractApi _contractApi = ContractApi(widget.apiClient);
  final ImagePicker _imagePicker = ImagePicker();
  final TextEditingController _amountController = TextEditingController();
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late DateTime _paymentDate;
  PaymentProof? _proof;
  String? _idempotencyKey;
  String? _error;
  @override
  late final InstallmentRefreshController quotaController =
      widget.refreshController ??
      InstallmentRefreshController(
        widget.installment.code,
        _contractApi.getInstallment,
      );
  String? get _verificationError => quotaController.error == null
      ? null
      : _friendlyError(quotaController.error!);
  TenantInstallment? get _verifiedInstallment => quotaController.data;
  bool get _verificationLoading =>
      quotaController.loading ||
      (quotaController.stale && quotaController.error == null);
  bool _submitting = false;
  bool _picking = false;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _paymentDate = DateTime(now.year, now.month, now.day);
    _amountController.addListener(_clearRetryKeyOnAmountChange);
    quotaController.addListener(_onQuotaChanged);
    if (widget.refreshController != null) unawaited(quotaController.refresh());
  }

  @override
  void dispose() {
    _amountController
      ..removeListener(_clearRetryKeyOnAmountChange)
      ..dispose();
    quotaController.removeListener(_onQuotaChanged);
    super.dispose();
    if (widget.refreshController == null) quotaController.dispose();
  }

  void _onQuotaChanged() => rebuildQuota();

  void _clearRetryKeyOnAmountChange() {
    _idempotencyKey = null;
  }

  Future<void> _selectDate() async {
    if (_submitting || !_canRegisterPayment) return;
    final today = DateTime.now();
    final selected = await showDatePicker(
      context: context,
      initialDate: _paymentDate.isAfter(today) ? today : _paymentDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(today.year, today.month, today.day),
      helpText: 'Fecha en que realizaste el pago',
      cancelText: 'Cancelar',
      confirmText: 'Aceptar',
    );
    if (selected != null && mounted) {
      setState(() {
        _paymentDate = DateTime(selected.year, selected.month, selected.day);
        _idempotencyKey = null;
        _error = null;
      });
    }
  }

  Future<void> _pickProof() async {
    if (_submitting || _picking || !_canRegisterPayment) return;
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      final selected = widget.proofPicker == null
          ? await _imagePicker.pickImage(
              source: ImageSource.gallery,
              requestFullMetadata: false,
            )
          : await widget.proofPicker!.call();
      if (selected == null || !mounted) return;
      final size = await selected.length();
      if (size > PaymentProofValidator.maxSizeInBytes) {
        setState(() => _error = 'El comprobante no puede superar 5 MiB.');
        return;
      }
      final extension = selected.name.split('.').last.toLowerCase();
      final contentType =
          selected.mimeType ??
          switch (extension) {
            'png' => 'image/png',
            'jpg' || 'jpeg' => 'image/jpeg',
            _ => 'application/octet-stream',
          };
      final candidate = PaymentProof(
        bytes: Uint8List.fromList(await selected.readAsBytes()),
        fileName: selected.name,
        contentType: contentType,
      );
      final validation = PaymentProofValidator.validate(candidate);
      if (validation != null) {
        setState(() => _error = validation);
        return;
      }
      setState(() {
        _proof = candidate;
        _idempotencyKey = null;
      });
    } on Object {
      if (mounted) setState(() => _error = 'No se pudo abrir la galería.');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  TenantInstallment get _displayInstallment =>
      _verifiedInstallment ?? widget.installment;

  double get _pendingReviewAmount =>
      _verifiedInstallment?.pendingReviewAmount ?? 0;

  bool get _hasPendingReview => _pendingReviewAmount > 0;

  int get _maximumRegistrableCents {
    final installment = _verifiedInstallment;
    if (installment == null ||
        installment.status.toUpperCase() == 'PAGADA' ||
        installment.status.toUpperCase() == 'ANULADA') {
      return 0;
    }
    return PaymentAmountPolicy.maximumRegistrableCents(
      balance: installment.balance,
      pendingReviewAmount: installment.pendingReviewAmount,
    );
  }

  bool get _canRegisterPayment =>
      quotaController.verified &&
      !_verificationLoading &&
      _verificationError == null &&
      _verifiedInstallment != null &&
      !_hasPendingReview &&
      _maximumRegistrableCents > 0;

  String? get _registrationBlockedReason {
    final installment = _verifiedInstallment;
    if (installment == null) return null;
    final status = installment.status.toUpperCase();
    if (status == 'PAGADA') return 'Esta cuota ya está pagada.';
    if (status == 'ANULADA') {
      return 'No se pueden registrar pagos para una cuota anulada.';
    }
    if (_hasPendingReview) {
      return 'Tienes ${Formatters.currency(_pendingReviewAmount)} '
          'pendientes de revisión para esta cuota. Espera a que se resuelvan '
          'antes de presentar otro pago.';
    }
    if (_maximumRegistrableCents <= 0) {
      return 'No queda saldo disponible para registrar otro pago.';
    }
    return null;
  }

  Future<void> _loadInstallment() => quotaController.refresh();

  PaymentAmountValidation _validateAmountValue(String? value) =>
      PaymentAmountPolicy.validateInput(
        value,
        maximumCents: _maximumRegistrableCents,
      );

  String? _validateAmount(String? value) =>
      _validateAmountValue(value).messageFor(_maximumRegistrableCents);

  Future<void> _submit() async {
    if (_submitting || !_canRegisterPayment) return;
    final formValid = _formKey.currentState?.validate() ?? false;
    final amountValidation = _validateAmountValue(_amountController.text);
    if (!formValid || !amountValidation.isValid) return;
    final today = DateTime.now();
    final todayDate = DateTime(today.year, today.month, today.day);
    if (_paymentDate.isAfter(todayDate)) {
      setState(() => _error = 'La fecha del pago no puede ser futura.');
      return;
    }
    final proofValidation = PaymentProofValidator.validate(_proof);
    if (proofValidation != null) {
      setState(() => _error = proofValidation);
      return;
    }
    final cents = amountValidation.amountCents!;

    setState(() {
      _submitting = true;
      _error = null;
      _idempotencyKey ??= widget.idempotencyKeyGenerator?.call() ?? _uuid.v4();
    });
    quotaController.setPosting(true);
    try {
      final result = await _api.submitPayment(
        installmentCode: _verifiedInstallment!.code,
        submission: PaymentSubmission(
          amountCents: cents,
          paymentDate: _paymentDate,
          idempotencyKey: _idempotencyKey!,
        ),
        proof: _proof!,
      );
      if (!mounted || !quotaController.active) return;
      if (result.status != 'PENDIENTE_REVISION') {
        setState(
          () => _error =
              'El pago fue recibido con estado ${result.status}. Actualiza la cuota para ver su estado.',
        );
        return;
      }
      unawaited(quotaController.refresh());
      Navigator.of(context).pop(true);
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.detail);
      if (error.statusCode == 422 &&
          error.errorCode == 'BUSINESS_RULE_VIOLATION' &&
          mounted) {
        await _loadInstallment();
      }
    } on Object catch (error) {
      if (mounted) {
        setState(
          () => _error = error is ArgumentError
              ? error.message.toString()
              : 'No se pudo enviar el comprobante. Revisa tu conexión e inténtalo nuevamente.',
        );
      }
    } finally {
      quotaController.setPosting(false);
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.ormanColors;
    final installment = _displayInstallment;
    final balance = installment.balance;
    final pendingReviewAmount = installment.pendingReviewAmount ?? 0;
    final maximumRegistrableCents = _maximumRegistrableCents;
    final canRegisterPayment = _canRegisterPayment;
    return OrmanPageBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('Registrar pago QR'),
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
        ),
        body: SafeArea(
          top: false,
          child: Form(
            key: _formKey,
            child: ListView(
              key: const Key('payment-form-scroll'),
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.x4,
                AppSpacing.x2,
                AppSpacing.x4,
                AppSpacing.x6,
              ),
              children: [
                OrmanCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        Formatters.period(installment.period),
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: AppSpacing.x2),
                      Text(
                        'Saldo pendiente',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.textMuted,
                        ),
                      ),
                      Text(
                        Formatters.currency(balance),
                        style: theme.textTheme.headlineSmall,
                      ),
                      const SizedBox(height: AppSpacing.x2),
                      Text(
                        'En revisión',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.textMuted,
                        ),
                      ),
                      Text(
                        Formatters.currency(pendingReviewAmount),
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: colors.textFor(OrmanSemanticRole.warning),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.x2),
                      const OrmanStatusBadge(
                        label: 'Método QR',
                        role: OrmanSemanticRole.info,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.x4),
                Text('Monto pagado', style: theme.textTheme.titleSmall),
                const SizedBox(height: AppSpacing.x1),
                TextFormField(
                  key: const Key('payment-amount-field'),
                  controller: _amountController,
                  enabled: !_submitting && canRegisterPayment,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [LengthLimitingTextInputFormatter(16)],
                  decoration: const InputDecoration(
                    prefixText: 'Bs ',
                    hintText: '0,00',
                  ),
                  validator: _validateAmount,
                ),
                const SizedBox(height: AppSpacing.x1),
                if (_verificationLoading) ...[
                  const SizedBox(height: AppSpacing.x2),
                  const LinearProgressIndicator(),
                  const SizedBox(height: AppSpacing.x1),
                  Text(
                    'Verificando los datos actuales de la cuota…',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.textMuted,
                    ),
                  ),
                ] else if (_verificationError != null) ...[
                  const SizedBox(height: AppSpacing.x2),
                  if (_verifiedInstallment != null)
                    const Text(
                      'No se pudo actualizar la cuota. Los datos visibles pueden estar desactualizados.',
                    ),
                  Text(
                    _verificationError!,
                    key: const Key('payment-installment-error'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.textFor(OrmanSemanticRole.danger),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.x1),
                  OrmanSecondaryButton(
                    label: 'Reintentar consulta',
                    icon: Icons.refresh,
                    isLoading: _verificationLoading,
                    onPressed: _verificationLoading ? null : _loadInstallment,
                  ),
                ] else if (_hasPendingReview) ...[
                  const SizedBox(height: AppSpacing.x2),
                  Text(
                    _registrationBlockedReason!,
                    key: const Key('payment-pending-review-block'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.textFor(OrmanSemanticRole.warning),
                    ),
                  ),
                ] else if (canRegisterPayment)
                  Text(
                    'Puedes registrar hasta '
                    '${Formatters.currencyFromCents(maximumRegistrableCents)}. '
                    'Se permiten pagos parciales.',
                    key: const Key('payment-maximum-help'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.textMuted,
                    ),
                  )
                else if (_registrationBlockedReason != null) ...[
                  const SizedBox(height: AppSpacing.x2),
                  Text(
                    _registrationBlockedReason!,
                    key: const Key('payment-blocked-reason'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.textFor(OrmanSemanticRole.warning),
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.x4),
                Text('Fecha del pago', style: theme.textTheme.titleSmall),
                const SizedBox(height: AppSpacing.x1),
                OutlinedButton.icon(
                  key: const Key('payment-date-button'),
                  onPressed: _submitting || !canRegisterPayment
                      ? null
                      : _selectDate,
                  icon: const Icon(Icons.calendar_today_outlined),
                  label: Text(Formatters.date(_paymentDate)),
                ),
                const SizedBox(height: AppSpacing.x4),
                Text('Comprobante', style: theme.textTheme.titleSmall),
                const SizedBox(height: AppSpacing.x1),
                if (_proof == null)
                  OrmanSecondaryButton(
                    label: _picking
                        ? 'Abriendo galería…'
                        : 'Seleccionar imagen',
                    icon: Icons.add_photo_alternate_outlined,
                    isLoading: _picking,
                    onPressed: _submitting || _picking || !canRegisterPayment
                        ? null
                        : _pickProof,
                  )
                else
                  OrmanCard(
                    padding: const EdgeInsets.all(AppSpacing.x3),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxHeight: 220),
                            child: Image.memory(
                              _proof!.bytes,
                              fit: BoxFit.contain,
                              errorBuilder: (context, error, stackTrace) =>
                                  const SizedBox(
                                    height: 100,
                                    child: Center(
                                      child: Icon(Icons.broken_image_outlined),
                                    ),
                                  ),
                            ),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.x2),
                        Text(
                          _proof!.fileName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium,
                        ),
                        Text(
                          Formatters.fileSize(_proof!.sizeInBytes),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.textMuted,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.x2),
                        OrmanSecondaryButton(
                          label: _picking
                              ? 'Abriendo galería…'
                              : 'Cambiar imagen',
                          icon: Icons.swap_horiz,
                          isLoading: _picking,
                          onPressed:
                              _submitting || _picking || !canRegisterPayment
                              ? null
                              : _pickProof,
                        ),
                      ],
                    ),
                  ),
                if (_error != null) ...[
                  const SizedBox(height: AppSpacing.x3),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _error!,
                      key: const Key('payment-form-error'),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.textFor(OrmanSemanticRole.danger),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.x5),
                OrmanPrimaryButton(
                  label: 'Enviar comprobante',
                  icon: Icons.upload_file_outlined,
                  isLoading: _submitting,
                  onPressed: _submitting || !canRegisterPayment
                      ? null
                      : _submit,
                ),
                const SizedBox(height: AppSpacing.x2),
                Text(
                  'ORMAN no procesa el dinero. Paga desde tu banco y registra aquí el comprobante.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _friendlyError(Object error) => error is ApiException
    ? error.detail
    : error is FormatException
    ? error.message
    : 'No se pudo cargar la cuota. Inténtalo nuevamente.';
