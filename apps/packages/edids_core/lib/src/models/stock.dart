import 'json.dart';

class Retailer {
  Retailer({
    required this.id,
    required this.code,
    required this.shopName,
    required this.contactPerson,
    required this.contactMobile,
    required this.address,
    required this.pincode,
    required this.latitude,
    required this.longitude,
    required this.serviceRadiusKm,
    required this.openingTime,
    required this.closingTime,
    required this.autoAccept,
    required this.status,
  });

  final int id;
  final String code;
  final String shopName;
  final String contactPerson;
  final String contactMobile;
  final String address;
  final String pincode;
  final double latitude;
  final double longitude;
  final double serviceRadiusKm;
  final String openingTime; // HH:mm[:ss]
  final String closingTime;
  final bool autoAccept;
  final String status;

  bool get active => status == 'ACTIVE';

  factory Retailer.fromJson(Map<String, dynamic> j) => Retailer(
    id: asInt(j['id']),
    code: j['code'] as String,
    shopName: j['shopName'] as String,
    contactPerson: j['contactPerson'] as String,
    contactMobile: j['contactMobile'] as String,
    address: j['address'] as String,
    pincode: j['pincode'] as String,
    latitude: asDouble(j['latitude']),
    longitude: asDouble(j['longitude']),
    serviceRadiusKm: asDouble(j['serviceRadiusKm']),
    openingTime: j['openingTime'].toString(),
    closingTime: j['closingTime'].toString(),
    autoAccept: asBool(j['autoAccept']),
    status: j['status'] as String,
  );
}

/// Farm batch (owner view).
class Batch {
  Batch({
    required this.id,
    required this.batchCode,
    required this.productId,
    required this.productName,
    this.collectionDate,
    this.packingDate,
    this.bestBeforeDate,
    required this.initialQty,
    required this.status,
    required this.farmOnHand,
    required this.farmBlocked,
    required this.farmInTransit,
    this.baseUnit = 'EGG',
  });

  final int id;
  final String batchCode;
  final int productId;
  final String productName;
  final DateTime? collectionDate;
  final DateTime? packingDate;
  final DateTime? bestBeforeDate;
  final int initialQty;
  final String status;
  final int farmOnHand;
  final int farmBlocked;
  final int farmInTransit;
  final String baseUnit;

  int get farmAvailable => farmOnHand - farmBlocked;

  factory Batch.fromJson(Map<String, dynamic> j) => Batch(
    id: asInt(j['id']),
    batchCode: j['batchCode'] as String,
    productId: asInt(j['productId']),
    productName: j['productName'] as String,
    collectionDate: asDate(j['collectionDate']),
    packingDate: asDate(j['packingDate']),
    bestBeforeDate: asDate(j['bestBeforeDate']),
    initialQty: asInt(j['initialQty']),
    status: j['status'] as String,
    farmOnHand: asInt(j['farmOnHand']),
    farmBlocked: asInt(j['farmBlocked']),
    farmInTransit: asInt(j['farmInTransit']),
    baseUnit: asStr(j['baseUnit']) ?? 'EGG',
  );
}

/// Stock of one batch at one shop.
class ShopBatch {
  ShopBatch({
    required this.batchId,
    required this.batchCode,
    required this.productId,
    required this.productName,
    this.collectionDate,
    this.bestBeforeDate,
    required this.batchStatus,
    required this.onHand,
    required this.reserved,
    required this.blocked,
    required this.available,
    this.baseUnit = 'EGG',
  });

  final int batchId;
  final String batchCode;
  final int productId;
  final String productName;
  final DateTime? collectionDate;
  final DateTime? bestBeforeDate;
  final String batchStatus;
  final int onHand;
  final int reserved;
  final int blocked;
  final int available;
  final String baseUnit;

  factory ShopBatch.fromJson(Map<String, dynamic> j) => ShopBatch(
    batchId: asInt(j['batchId']),
    batchCode: j['batchCode'] as String,
    productId: asInt(j['productId']),
    productName: j['productName'] as String,
    collectionDate: asDate(j['collectionDate']),
    bestBeforeDate: asDate(j['bestBeforeDate']),
    batchStatus: j['batchStatus'] as String,
    onHand: asInt(j['onHand']),
    reserved: asInt(j['reserved']),
    blocked: asInt(j['blocked']),
    available: asInt(j['available']),
    baseUnit: asStr(j['baseUnit']) ?? 'EGG',
  );
}

class DispatchItem {
  DispatchItem({
    required this.id,
    required this.batchId,
    required this.batchCode,
    required this.productId,
    required this.productName,
    this.bestBeforeDate,
    required this.dispatchedQty,
    this.receivedQty,
    this.damagedQty,
    this.shortQty,
    this.discrepancyResolution,
    this.baseUnit = 'EGG',
  });

  final int id;
  final int batchId;
  final String batchCode;
  final int productId;
  final String productName;
  final DateTime? bestBeforeDate;
  final int dispatchedQty;
  final int? receivedQty;
  final int? damagedQty;
  final int? shortQty;
  final String? discrepancyResolution;
  final String baseUnit;

  bool get hasDiscrepancy => (damagedQty ?? 0) + (shortQty ?? 0) > 0;

  factory DispatchItem.fromJson(Map<String, dynamic> j) => DispatchItem(
    id: asInt(j['id']),
    batchId: asInt(j['batchId']),
    batchCode: j['batchCode'] as String,
    productId: asInt(j['productId']),
    productName: j['productName'] as String,
    bestBeforeDate: asDate(j['bestBeforeDate']),
    dispatchedQty: asInt(j['dispatchedQty']),
    receivedQty: asIntOrNull(j['receivedQty']),
    damagedQty: asIntOrNull(j['damagedQty']),
    shortQty: asIntOrNull(j['shortQty']),
    discrepancyResolution: asStr(j['discrepancyResolution']),
    baseUnit: asStr(j['baseUnit']) ?? 'EGG',
  );
}

class Dispatch {
  Dispatch({
    required this.id,
    required this.dispatchNo,
    required this.retailerId,
    required this.shopName,
    required this.status,
    this.dispatchedAt,
    this.receivedAt,
    this.vehicleOrNote,
    this.remarks,
    this.createdAt,
    this.items = const [],
    this.cash,
  });

  final int id;
  final String dispatchNo;
  final int retailerId;
  final String shopName;
  final String status;
  final DateTime? dispatchedAt;
  final DateTime? receivedAt;
  final String? vehicleOrNote;
  final String? remarks;
  final DateTime? createdAt;
  final List<DispatchItem> items;

  /// Money the shop sent back with the vehicle; only known for a single dispatch.
  final Map<String, dynamic>? cash;

  int get totalQty => items.fold(0, (s, i) => s + i.dispatchedQty);

  factory Dispatch.fromJson(Map<String, dynamic> j) => Dispatch(
    id: asInt(j['id']),
    dispatchNo: j['dispatchNo'] as String,
    retailerId: asInt(j['retailerId']),
    shopName: j['shopName'] as String,
    status: j['status'] as String,
    dispatchedAt: asUtcTime(j['dispatchedAt']),
    receivedAt: asUtcTime(j['receivedAt']),
    vehicleOrNote: asStr(j['vehicleOrNote']),
    remarks: asStr(j['remarks']),
    createdAt: asUtcTime(j['createdAt']),
    items: asList(j['items'], DispatchItem.fromJson),
    cash: j['cash'] as Map<String, dynamic>?,
  );
}
