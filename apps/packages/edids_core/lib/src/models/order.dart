import 'json.dart';

/// Order statuses (backend OrderStatus).
class OrderStatus {
  OrderStatus._();
  static const confirmed = 'CONFIRMED';
  static const accepted = 'ACCEPTED_BY_RETAILER';
  static const preparing = 'PREPARING';
  static const out = 'OUT_FOR_DELIVERY';
  static const delivered = 'DELIVERED';
  static const failed = 'DELIVERY_FAILED';
  static const cancelled = 'CANCELLED';

  /// Happy path, used for the tracking stepper.
  static const flow = [confirmed, accepted, preparing, out, delivered];
  static const open = {confirmed, accepted, preparing, out, failed};

  /// Next status the retailer can move to.
  static String? retailerNext(String s) => switch (s) {
    confirmed => accepted,
    accepted => preparing,
    preparing => out,
    out => delivered,
    failed => out,
    _ => null,
  };
}

class OrderLine {
  OrderLine(
    this.productId,
    this.productName,
    this.saleUnit,
    this.unitCount,
    this.eggQty,
    this.unitPrice,
    this.lineTotal,
    this.imageUrl,
  );
  final int productId;
  final String productName;
  final String saleUnit;
  final int unitCount;
  final int eggQty;
  final double unitPrice;
  final double lineTotal;
  final String? imageUrl;

  /// "2 × Desi egg (Tray of 30)"; pass `context.tr`.
  String text(String Function(String key) tr) =>
      '$unitCount × $productName${saleUnit == 'PIECE' ? '' : ' (${tr('unit.$saleUnit')})'}';

  factory OrderLine.fromJson(Map<String, dynamic> j) => OrderLine(
    asInt(j['productId']),
    j['productName'] as String,
    asStr(j['saleUnit']) ?? 'PIECE',
    asInt(j['unitCount']),
    asInt(j['eggQty']),
    asDouble(j['unitPrice']),
    asDouble(j['lineTotal']),
    asStr(j['imageUrl']),
  );
}

class OrderEvent {
  OrderEvent(this.fromStatus, this.toStatus, this.changedByRole, this.reason, this.changedAt);
  final String? fromStatus;
  final String toStatus;
  final String? changedByRole;
  final String? reason;
  final DateTime? changedAt;

  factory OrderEvent.fromJson(Map<String, dynamic> j) => OrderEvent(
    asStr(j['fromStatus']),
    j['toStatus'] as String,
    asStr(j['changedByRole']),
    asStr(j['reason']),
    asUtcTime(j['changedAt']),
  );
}

/// Full order (GET /…/orders/{id}).
class Order {
  Order({
    required this.id,
    required this.orderNo,
    this.customerName,
    this.customerMobile,
    this.deliveryAddress,
    required this.retailerId,
    this.shopName,
    this.shopMobile,
    required this.status,
    required this.paymentMethod,
    required this.paymentStatus,
    required this.itemsTotal,
    required this.deliveryCharge,
    required this.grandTotal,
    this.latitude,
    this.longitude,
    this.deliveryCode,
    this.cancelReason,
    this.confirmedAt,
    this.expectedAt,
    this.deliveredAt,
    this.deliveryPhotoId,
    this.rating,
    this.ratingRemarks,
    this.supportUntil,
    this.complaintId,
    this.items = const [],
    this.timeline = const [],
  });

  final int id;
  final String orderNo;
  final String? customerName;
  final String? customerMobile;
  final String? deliveryAddress;

  /// Where the customer saved their address with GPS; null when contact details are hidden.
  final double? latitude;
  final double? longitude;
  final int retailerId;
  final String? shopName;
  final String? shopMobile;
  final String status;
  final String paymentMethod;
  final String paymentStatus;
  final double itemsTotal;
  final double deliveryCharge;
  final double grandTotal;
  final String? deliveryCode;
  final String? cancelReason;
  final DateTime? confirmedAt;

  /// Packing time and the time for the distance to the shop; not the live position of the shop's person.
  final DateTime? expectedAt;
  final DateTime? deliveredAt;

  /// The shop's photo at the customer's door; gone after a month.
  final int? deliveryPhotoId;

  /// 1 to 5 stars from the customer; null until they rate. Never sent to the shop.
  final int? rating;
  final String? ratingRemarks;

  /// Egg problems can be reported until this time.
  final DateTime? supportUntil;
  final int? complaintId;
  final List<OrderLine> items;
  final List<OrderEvent> timeline;

  bool get isOpen => OrderStatus.open.contains(status);
  bool get canComplain =>
      status == OrderStatus.delivered && complaintId == null && (supportUntil?.isAfter(DateTime.now()) ?? false);
  bool get isPaid => paymentStatus == 'PAID';
  bool get needsOnlinePayment => paymentMethod == 'ONLINE' && !isPaid && status != OrderStatus.cancelled;

  /// Google Maps route from the phone's own location to the customer. Needs no API key.
  Uri? get routeUrl => latitude == null || longitude == null
      ? null
      : Uri.https('www.google.com', '/maps/dir/', {'api': '1', 'destination': '$latitude,$longitude'});

  /// The backend ends the address text with the saved position: "House 1, Town [25.61,85.14]".
  static final _position = RegExp(r'\s*\[(-?\d+(?:\.\d+)?),(-?\d+(?:\.\d+)?)\]$');

  /// Delivery address is stored as a JSON snapshot; the backend may send it as text or object.
  static String? _address(Object? v) {
    if (v == null) return null;
    if (v is Map) {
      return [
        'addressLine1',
        'addressLine2',
        'landmark',
        'locality',
        'city',
        'pincode',
      ].map((k) => v[k]?.toString()).where((s) => s != null && s.isNotEmpty).join(', ');
    }
    return v.toString().replaceFirst(_position, '');
  }

  static double? _coordinate(Object? address, int group) =>
      address is String ? double.tryParse(_position.firstMatch(address)?.group(group) ?? '') : null;

  factory Order.fromJson(Map<String, dynamic> j) => Order(
    id: asInt(j['id']),
    orderNo: j['orderNo'] as String,
    customerName: asStr(j['customerName']),
    customerMobile: asStr(j['customerMobile']),
    deliveryAddress: _address(j['deliveryAddress']),
    latitude: _coordinate(j['deliveryAddress'], 1),
    longitude: _coordinate(j['deliveryAddress'], 2),
    retailerId: asInt(j['retailerId']),
    shopName: asStr(j['shopName']),
    shopMobile: asStr(j['shopMobile']),
    status: j['status'] as String,
    paymentMethod: j['paymentMethod'] as String,
    paymentStatus: j['paymentStatus'] as String,
    itemsTotal: asDouble(j['itemsTotal']),
    deliveryCharge: asDouble(j['deliveryCharge']),
    grandTotal: asDouble(j['grandTotal']),
    deliveryCode: asStr(j['deliveryCode']),
    cancelReason: asStr(j['cancelReason']),
    confirmedAt: asUtcTime(j['confirmedAt']),
    expectedAt: asUtcTime(j['expectedAt']),
    deliveredAt: asUtcTime(j['deliveredAt']),
    deliveryPhotoId: asIntOrNull(j['deliveryPhotoId']),
    rating: asIntOrNull(j['rating']),
    ratingRemarks: asStr(j['ratingRemarks']),
    supportUntil: asUtcTime(j['supportUntil']),
    complaintId: asIntOrNull(j['complaintId']),
    items: asList(j['items'], OrderLine.fromJson),
    timeline: asList(j['timeline'], OrderEvent.fromJson),
  );
}

/// Row of an order list.
class OrderSummary {
  OrderSummary({
    required this.id,
    required this.orderNo,
    required this.status,
    required this.paymentMethod,
    required this.paymentStatus,
    required this.grandTotal,
    this.retailerId,
    this.shopName,
    this.pincode,
    this.summary,
    this.confirmedAt,
    this.deliveredAt,
  });

  final int id;
  final String orderNo;
  final String status;
  final String paymentMethod;
  final String paymentStatus;
  final double grandTotal;
  final int? retailerId;
  final String? shopName;
  final String? pincode;
  final String? summary;
  final DateTime? confirmedAt;
  final DateTime? deliveredAt;

  factory OrderSummary.fromJson(Map<String, dynamic> j) => OrderSummary(
    id: asInt(j['id']),
    orderNo: j['orderNo'] as String,
    status: j['status'] as String,
    paymentMethod: j['paymentMethod'] as String,
    paymentStatus: j['paymentStatus'] as String,
    grandTotal: asDouble(j['grandTotal']),
    retailerId: asIntOrNull(j['retailerId']),
    shopName: asStr(j['shopName']),
    pincode: asStr(j['pincode']),
    summary: asStr(j['summary']),
    confirmedAt: asUtcTime(j['confirmedAt']),
    deliveredAt: asUtcTime(j['deliveredAt']),
  );
}
