import 'json.dart';

/// Sale units and how many eggs each holds (CatalogService.UNIT_SIZE).
const saleUnits = {'PIECE': 1, 'PACK_6': 6, 'PACK_12': 12, 'TRAY_30': 30};

/// One way a variety is sold, for example a tray of 30 eggs, with its own price.
class ProductSize {
  ProductSize(this.saleUnit, this.unitSize, this.price);
  final String saleUnit;
  final int unitSize;
  final double price;

  factory ProductSize.fromJson(Map<String, dynamic> j) =>
      ProductSize(j['saleUnit'] as String, asInt(j['unitSize']), asDouble(j['price']));
}

class Product {
  Product({
    required this.id,
    required this.name,
    this.nameHi,
    this.description,
    required this.saleUnit,
    required this.unitSize,
    required this.currentPrice,
    this.imageUrl,
    this.lowStockThreshold = 0,
    this.nearExpiryDays = 0,
    this.status = 'ACTIVE',
    this.sizes = const [],
  });

  final int id;
  final String name;
  final String? nameHi;
  final String? description;
  final String saleUnit;
  final int unitSize;
  final double currentPrice;
  final String? imageUrl;
  final int lowStockThreshold;
  final int nearExpiryDays;
  final String status;

  /// All sizes on sale, smallest first; the main size above is one of them.
  final List<ProductSize> sizes;

  bool get active => status == 'ACTIVE';
  String localName(bool hindi) => hindi && (nameHi?.isNotEmpty ?? false) ? nameHi! : name;

  factory Product.fromJson(Map<String, dynamic> j) => Product(
    id: asInt(j['id']),
    name: j['name'] as String,
    nameHi: asStr(j['nameHi']),
    description: asStr(j['description']),
    saleUnit: j['saleUnit'] as String,
    unitSize: asInt(j['unitSize']),
    currentPrice: asDouble(j['currentPrice']),
    imageUrl: asStr(j['imageUrl']),
    lowStockThreshold: asInt(j['lowStockThreshold']),
    nearExpiryDays: asInt(j['nearExpiryDays']),
    status: asStr(j['status']) ?? 'ACTIVE',
    sizes: asList(j['sizes'], ProductSize.fromJson),
  );
}
