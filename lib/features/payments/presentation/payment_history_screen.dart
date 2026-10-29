import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/utils/formatters.dart';
import '../../../shared/widgets/orman_card.dart';
import '../../../shared/widgets/orman_page_background.dart';
import '../data/payment_api.dart';
import '../models/payment_history.dart';

class PaymentHistoryScreen extends StatefulWidget {
  const PaymentHistoryScreen({
    required this.apiClient,
    required this.installmentCode,
    super.key,
  });
  final ApiClient apiClient;
  final int installmentCode;
  @override
  State<PaymentHistoryScreen> createState() => _PaymentHistoryScreenState();
}

class _PaymentHistoryScreenState extends State<PaymentHistoryScreen> {
  late final PaymentApi api = PaymentApi(widget.apiClient);
  final List<PaymentHistoryItem> items = [];
  bool loading = false, last = false;
  bool refreshPending = false;
  int nextPage = 0, generation = 0;
  String? error;
  bool retryReset = false;
  @override
  void initState() {
    super.initState();
    unawaited(load(reset: true));
  }

  @override
  void dispose() {
    generation++;
    super.dispose();
  }

  Future<void> load({bool reset = false}) async {
    if (loading) {
      if (reset) refreshPending = true;
      return;
    }
    final requestGeneration = reset ? ++generation : generation;
    final page = reset ? 0 : nextPage;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final result = await api.history(widget.installmentCode, page);
      if (!mounted || requestGeneration != generation) return;
      setState(() {
        if (reset) items.clear();
        final seen = items.map((item) => item.code).toSet();
        items.addAll(result.content.where((item) => seen.add(item.code)));
        nextPage = result.page + 1;
        last = result.last;
      });
    } on Object catch (e) {
      if (mounted && requestGeneration == generation) {
        setState(() {
          retryReset = reset;
          error = e is ApiException
              ? e.detail
              : 'No se pudo cargar el historial.';
        });
      }
    } finally {
      if (mounted && requestGeneration == generation) {
        setState(() => loading = false);
        if (refreshPending) {
          refreshPending = false;
          unawaited(load(reset: true));
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) => OrmanPageBackground(
    child: Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        title: const Text('Historial de pagos'),
        backgroundColor: Colors.transparent,
      ),
      body: RefreshIndicator(
        onRefresh: () => load(reset: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            if (items.isEmpty && loading)
              const Center(child: CircularProgressIndicator.adaptive())
            else if (items.isEmpty && error == null)
              const OrmanCard(
                child: Text('No hay pagos registrados para esta cuota.'),
              ),
            for (final item in items) ...[
              _PaymentCard(item: item, api: api),
              const SizedBox(height: 12),
            ],
            if (error != null) ...[
              Text(error!),
              TextButton(
                onPressed: loading ? null : () => load(reset: retryReset),
                child: const Text('Reintentar'),
              ),
            ],
            if (items.isNotEmpty && loading)
              const Center(child: CircularProgressIndicator.adaptive()),
            if (items.isNotEmpty && !last && error == null)
              TextButton(
                onPressed: loading ? null : () => load(),
                child: const Text('Cargar más'),
              ),
          ],
        ),
      ),
    ),
  );
}

class _PaymentCard extends StatelessWidget {
  const _PaymentCard({required this.item, required this.api});
  final PaymentHistoryItem item;
  final PaymentApi api;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final origin = switch (item.origin.toUpperCase()) {
      'INQUILINO' => 'Presentado por ti',
      'PROPIETARIA' => 'Registrado por la propietaria',
      _ => item.origin,
    };
    return OrmanCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            Formatters.currency(item.amount),
            style: theme.textTheme.titleLarge,
          ),
          Text('Método: ${item.method}'),
          Text('Estado: ${item.status}'),
          if (origin.isNotEmpty) Text(origin),
          Text('Fecha de pago: ${Formatters.date(item.paymentDate)}'),
          Text('Fecha de registro: ${Formatters.dateTime(item.registeredAt)}'),
          if (item.reviewedAt != null)
            Text('Fecha de revisión: ${Formatters.dateTime(item.reviewedAt)}'),
          if (item.rejectionReason?.trim().isNotEmpty == true)
            Text('Motivo de rechazo: ${item.rejectionReason}'),
          if (item.cancellationReason?.trim().isNotEmpty == true)
            Text('Motivo de anulación: ${item.cancellationReason}'),
          if (!item.hasProof)
            const Text('Sin comprobante')
          else
            TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => _ProofDialog(api: api, code: item.code),
              ),
              child: const Text('Ver comprobante'),
            ),
        ],
      ),
    );
  }
}

class _ProofDialog extends StatefulWidget {
  const _ProofDialog({required this.api, required this.code});
  final PaymentApi api;
  final int code;
  @override
  State<_ProofDialog> createState() => _ProofDialogState();
}

class _ProofDialogState extends State<_ProofDialog> {
  Uint8List? image;
  String? error;
  bool loading = true;
  @override
  void initState() {
    super.initState();
    unawaited(load());
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      await widget.api.proofMetadata(widget.code);
      final bytes = await widget.api.proof(widget.code);
      if (mounted) setState(() => image = bytes);
    } on Object catch (e) {
      if (mounted) {
        setState(
          () => error = e is ApiException
              ? e.detail
              : 'No se pudo cargar el comprobante.',
        );
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Comprobante'),
    content: SingleChildScrollView(
      child: loading
          ? const Center(child: CircularProgressIndicator.adaptive())
          : error != null
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(error!),
                TextButton(onPressed: load, child: const Text('Reintentar')),
              ],
            )
          : Image.memory(
              image!,
              errorBuilder: (_, _, _) =>
                  const Text('No se pudo mostrar el comprobante.'),
            ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cerrar'),
      ),
    ],
  );
}
