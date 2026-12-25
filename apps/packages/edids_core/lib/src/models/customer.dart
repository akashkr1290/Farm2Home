import 'catalog.dart';
import 'json.dart';

class Address {
  Address({
    this.id,
    this.label,
    required this.addressLine1,
    this.addressLine2,
    this.landmark,
    this.locality,
    required this.city,
    required this.pincode,
    required this.latitude,
    required this.longitude,
    this.isDefault = false,
    this.serviceable = false,
  });

  final int? id;
  final String? label;
  final String addressLine1;
  final String? addressLine2;
  final String? landmark;
  final String? locality;
  final String city;
  final String pincode;
  final double latitude;
  final double longitude;
  final bool isDefault;
  final bool serviceable;

  String get oneLine => [
    addressLine1,
    addressLine2,
    landmark,
    locality,
    city,
    pincode,
  ].where((s) => s != null && s.isNotEmpty).join(', ');

  /// "Home · Nawada", or only the village.
  String get shortName => label?.isNotEmpty == true ? '$label · $city' : city;

  factory Address.fromJson(Map<String, dynamic> j) => Address(
    id: asIntOrNull(j['id']),
    label: asStr(j['label']),
    addressLine1: j['addressLine1'] as String,
    addressLine2: asStr(j['addressLine2']),
    landmark: asStr(j['landmark']),
    locality: asStr(j['locality']),
    city: j['city'] as String,
    pincode: j['pincode'] as String,
    latitude: asDouble(j['latitude']),
    longitude: asDouble(j['longitude']),
    isDefault: asBool(j['isDefault']),
    serviceable: asBool(j['serviceable']),
  );

  Map<String, dynamic> toJson() => {
    'label': label,
    'addressLine1': addressLine1,
    'addressLine2': addressLine2,
    'landmark': landmark,
    'locality': locality,
    'city': city,
    'pincode': pincode,
    'latitude': latitude,
    'longitude': longitude,
    'isDefault': isDefault,
  };
}

class ProductAvailability {
  ProductAvailability({
    required this.productId,
    required this.name,
    this.nameHi,
    this.imageUrl,
    required this.availableEggs,
    required this.sizes,
    this.baseUnit = 'EGG',
    this.collectionDate,
    this.bestBeforeDate,
  });

  final int productId;
  final String name;
  final String? nameHi;
  final String? imageUrl;

  /// Free stock in the shop in [baseUnit]; every size is taken from them.
  final int availableEggs;
  final List<ProductSize> sizes;
  final String baseUnit;
  final DateTime? collectionDate;
  final DateTime? bestBeforeDate;

  String localName(bool hindi) => hindi && (nameHi?.isNotEmpty ?? false) ? nameHi! : name;

  factory ProductAvailability.fromJson(Map<String, dynamic> j) => ProductAvailability(
    productId: asInt(j['productId']),
    name: j['name'] as String,
    nameHi: asStr(j['nameHi']),
    imageUrl: asStr(j['imageUrl']),
    availableEggs: asInt(j['availableEggs']),
    sizes: asList(j['sizes'], ProductSize.fromJson),
    baseUnit: asStr(j['baseUnit']) ?? 'EGG',
    collectionDate: asDate(j['collectionDate']),
    bestBeforeDate: asDate(j['bestBeforeDate']),
  );
}

/// A shop that delivers to the customer's address, from GET /customer/shops.
class Shop {
  Shop.fromJson(Map<String, dynamic> j)
    : id = asInt(j['retailerId']),
      name = j['shopName'] as String,
      address = j['address'] as String,
      mobile = j['mobile'] as String,
      latitude = asDouble(j['latitude']),
      longitude = asDouble(j['longitude']),
      distanceKm = asDouble(j['distanceKm']),
      expectedDelivery = j['expectedDelivery'] as String,
      deliveryCharge = asDouble(j['deliveryCharge']),
      freeDeliveryAbove = asDouble(j['freeDeliveryAbove']),
      minOrderValue = asDouble(j['minOrderValue']),
      openingTime = j['openingTime'] as String,
      closingTime = j['closingTime'] as String,
      open = asBool(j['open']),
      inStock = asBool(j['inStock']),
      rating = asDoubleOrNull(j['rating']);

  final int id;
  final String name;
  final String address;
  final String mobile;
  final double latitude;
  final double longitude;
  final double distanceKm;
  final String expectedDelivery;
  final double deliveryCharge;

  /// 0 means that delivery is never free.
  final double freeDeliveryAbove;
  final double minOrderValue;
  final String openingTime;
  final String closingTime;
  final bool open;
  final bool inStock;

  /// Null before the first rating.
  final double? rating;

  /// Google Maps route from the phone's own location to the shop. Needs no API key.
  Uri get routeUrl => Uri.https('www.google.com', '/maps/dir/', {'api': '1', 'destination': '$latitude,$longitude'});
}

/// Answer of GET /customer/availability: the shop that would serve this address and its live stock.
class Availability {
  Availability({
    required this.serviceable,
    this.retailerId,
    this.shopName,
    this.distanceKm,
    this.expectedDelivery,
    this.minOrderValue,
    this.deliveryCharge,
    this.freeDeliveryAbove,
    this.chargeFrom,
    this.chargeUntil,
    this.products = const [],
    this.message,
  });

  final bool serviceable;
  final int? retailerId;
  final String? shopName;
  final double? distanceKm;
  final String? expectedDelivery;
  final double? minOrderValue;
  final double? deliveryCharge;
  final double? freeDeliveryAbove;

  /// "20:00:00" to "22:00:00" when a special charge applies now; null for the normal charge.
  final String? chargeFrom;
  final String? chargeUntil;
  final List<ProductAvailability> products;
  final String? message;

  factory Availability.fromJson(Map<String, dynamic> j) => Availability(
    serviceable: asBool(j['serviceable']),
    retailerId: asIntOrNull(j['retailerId']),
    shopName: asStr(j['shopName']),
    distanceKm: asDoubleOrNull(j['distanceKm']),
    expectedDelivery: asStr(j['expectedDelivery']),
    minOrderValue: asDoubleOrNull(j['minOrderValue']),
    deliveryCharge: asDoubleOrNull(j['deliveryCharge']),
    freeDeliveryAbove: asDoubleOrNull(j['freeDeliveryAbove']),
    chargeFrom: asStr(j['chargeFrom']),
    chargeUntil: asStr(j['chargeUntil']),
    products: asList(j['products'], ProductAvailability.fromJson),
    message: asStr(j['message']),
  );
}
