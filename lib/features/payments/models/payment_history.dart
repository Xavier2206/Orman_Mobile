import '../../../core/network/json_readers.dart';

class PaymentHistoryItem {
  PaymentHistoryItem.fromJson(JsonMap json)
    : code =
          jsonInt(json['codpag']) ??
          (throw const FormatException('Falta codpag.')),
      installmentCode =
          jsonInt(json['codcuo']) ??
          (throw const FormatException('Falta codcuo.')),
      amount = jsonDouble(json['monto']),
      method = jsonString(json['metodo']) ?? '',
      status = jsonString(json['estado']) ?? '',
      origin = jsonString(json['origenRegistro']) ?? '',
      paymentDate = jsonDate(json['fechaPago']),
      registeredAt = jsonDate(json['fechaRegistro']),
      reviewedAt = jsonDate(json['fechaRevision']),
      rejectionReason = jsonString(json['motivoRechazo']),
      cancellationReason = jsonString(json['motivoAnulacion']),
      hasProof = json['tieneComprobante'] == true;
  final int code, installmentCode;
  final double? amount;
  final String method, status, origin;
  final String? rejectionReason, cancellationReason;
  final DateTime? paymentDate, registeredAt, reviewedAt;
  final bool hasProof;
}

class PaymentHistoryPage {
  PaymentHistoryPage.fromJson(Object? value) : this._parse(jsonMap(value));
  PaymentHistoryPage._parse(JsonMap? json)
    : content = json == null || json['content'] is! List
          ? (throw const FormatException('La respuesta no es paginada.'))
          : jsonMapList(
              json['content'],
            ).map(PaymentHistoryItem.fromJson).toList(),
      page = jsonInt(json['page']) ?? 0,
      size = jsonInt(json['size']) ?? 20,
      totalElements = jsonInt(json['totalElements']) ?? 0,
      totalPages = jsonInt(json['totalPages']) ?? 0,
      first = json['first'] == true,
      last = json['last'] == true;
  final List<PaymentHistoryItem> content;
  final int page, size, totalElements, totalPages;
  final bool first, last;
}
