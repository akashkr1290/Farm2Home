import 'json.dart';

/// One variety in a request, counted in trays, packs or pieces.
class BatchRequestItem {
  BatchRequestItem({
    required this.productId,
    required this.productName,
    this.productNameHi,
    required this.saleUnit,
    required this.unitSize,
    required this.requestedUnits,
    this.acceptedUnits,
    required this.farmAvailableUnits,
  });

  final int productId;
  final String productName;
  final String? productNameHi;
  final String saleUnit;
  final int unitSize;
  final int requestedUnits;

  /// What the owner agreed to send; null until the request is accepted.
  final int? acceptedUnits;
  final int farmAvailableUnits;

  String localName(bool hindi) => hindi && (productNameHi?.isNotEmpty ?? false) ? productNameHi! : productName;

  factory BatchRequestItem.fromJson(Map<String, dynamic> j) => BatchRequestItem(
    productId: asInt(j['productId']),
    productName: j['productName'] as String,
    productNameHi: asStr(j['productNameHi']),
    saleUnit: j['saleUnit'] as String,
    unitSize: asInt(j['unitSize']),
    requestedUnits: asInt(j['requestedUnits']),
    acceptedUnits: asIntOrNull(j['acceptedUnits']),
    farmAvailableUnits: asInt(j['farmAvailableUnits']),
  );
}

class BatchRequestEvent {
  BatchRequestEvent(this.status, this.note, this.changedAt);
  final String status;
  final String? note;
  final DateTime? changedAt;

  factory BatchRequestEvent.fromJson(Map<String, dynamic> j) =>
      BatchRequestEvent(j['status'] as String, asStr(j['note']), asUtcTime(j['changedAt']));
}

/// A shop asking the farm for eggs.
class BatchRequest {
  BatchRequest({
    required this.id,
    required this.requestNo,
    required this.retailerId,
    required this.shopName,
    required this.status,
    this.neededBy,
    this.remarks,
    this.ownerNote,
    this.dispatchId,
    this.dispatchNo,
    this.createdAt,
    this.items = const [],
    this.history = const [],
  });

  /// Steps shown to the shop; REJECTED and WITHDRAWN end a request early.
  static const flow = ['PENDING', 'ACCEPTED', 'DISPATCHED', 'RECEIVED'];

  final int id;
  final String requestNo;
  final int retailerId;
  final String shopName;
  final String status;
  final DateTime? neededBy;
  final String? remarks;
  final String? ownerNote;
  final int? dispatchId;
  final String? dispatchNo;
  final DateTime? createdAt;
  final List<BatchRequestItem> items;
  final List<BatchRequestEvent> history;

  factory BatchRequest.fromJson(Map<String, dynamic> j) => BatchRequest(
    id: asInt(j['id']),
    requestNo: j['requestNo'] as String,
    retailerId: asInt(j['retailerId']),
    shopName: j['shopName'] as String,
    status: j['status'] as String,
    neededBy: asDate(j['neededBy']),
    remarks: asStr(j['remarks']),
    ownerNote: asStr(j['ownerNote']),
    dispatchId: asIntOrNull(j['dispatchId']),
    dispatchNo: asStr(j['dispatchNo']),
    createdAt: asUtcTime(j['createdAt']),
    items: asList(j['items'], BatchRequestItem.fromJson),
    history: asList(j['history'], BatchRequestEvent.fromJson),
  );
}
