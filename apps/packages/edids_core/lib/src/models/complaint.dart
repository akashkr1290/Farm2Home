import 'json.dart';

/// Egg problem reported to app support.
class Complaint {
  Complaint({
    required this.id,
    required this.complaintNo,
    required this.orderId,
    required this.orderNo,
    required this.customerName,
    required this.shopName,
    required this.productName,
    required this.problem,
    required this.eggQty,
    required this.description,
    required this.status,
    this.decision,
    required this.refundAmount,
    this.ownerNote,
    this.shopReply,
    this.settledAt,
    this.createdAt,
    this.deliveredAt,
    this.deliveryPhotoId,
    this.photoId,
    this.customerOrders,
    this.customerComplaints,
    this.baseUnit = 'EGG',
  });

  static const problems = ['BROKEN', 'BAD', 'SHORT', 'OTHER'];

  final int id;
  final String complaintNo;
  final int orderId;
  final String orderNo;
  final String customerName;
  final String shopName;
  final String productName;
  final String problem;
  final int eggQty;
  final String description;

  /// OPEN, SOLVED or REJECTED.
  final String status;

  /// NEW_EGGS or MONEY_BACK once it is solved.
  final String? decision;

  /// What the customer paid for these eggs.
  final double refundAmount;
  final String? ownerNote;
  final String? shopReply;

  /// When the shop handed over the new eggs or the money.
  final DateTime? settledAt;
  final DateTime? createdAt;
  final DateTime? deliveredAt;
  final int? deliveryPhotoId;
  final int? photoId;

  /// Only for the owner.
  final int? customerOrders;
  final int? customerComplaints;
  final String baseUnit;

  bool get isOpen => status == 'OPEN';
  bool get toHandOver => status == 'SOLVED' && settledAt == null;

  factory Complaint.fromJson(Map<String, dynamic> j) => Complaint(
    id: asInt(j['id']),
    complaintNo: j['complaintNo'] as String,
    orderId: asInt(j['orderId']),
    orderNo: j['orderNo'] as String,
    customerName: asStr(j['customerName']) ?? '',
    shopName: j['shopName'] as String,
    productName: j['productName'] as String,
    problem: j['problem'] as String,
    eggQty: asInt(j['eggQty']),
    description: j['description'] as String,
    status: j['status'] as String,
    decision: asStr(j['decision']),
    refundAmount: asDouble(j['refundAmount']),
    ownerNote: asStr(j['ownerNote']),
    shopReply: asStr(j['shopReply']),
    settledAt: asUtcTime(j['settledAt']),
    createdAt: asUtcTime(j['createdAt']),
    deliveredAt: asUtcTime(j['deliveredAt']),
    deliveryPhotoId: asIntOrNull(j['deliveryPhotoId']),
    photoId: asIntOrNull(j['photoId']),
    customerOrders: asIntOrNull(j['customerOrders']),
    customerComplaints: asIntOrNull(j['customerComplaints']),
    baseUnit: asStr(j['baseUnit']) ?? 'EGG',
  );
}
