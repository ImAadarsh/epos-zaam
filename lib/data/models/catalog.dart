import '../../core/utils/money.dart';

class ProductOption {
  const ProductOption(this.name, this.value);
  final String name;
  final String value;

  Map<String, dynamic> toJson() => {'name': name, 'value': value};
  factory ProductOption.fromJson(Map<String, dynamic> j) => ProductOption('${j['name']}', '${j['value']}');
}

/// Quantity volume break (promo already applied server-side). Buy N → cheaper unit price.
class PriceTier {
  const PriceTier({required this.minQuantity, required this.pricePence});
  final int minQuantity;
  final int pricePence;

  Map<String, dynamic> toJson() => {'minQuantity': minQuantity, 'pricePence': pricePence};
  factory PriceTier.fromJson(Map<String, dynamic> j) => PriceTier(
        minQuantity: (j['minQuantity'] as num?)?.toInt() ?? 1,
        pricePence: (j['pricePence'] as num?)?.toInt() ?? toPence(j['price'] as num?),
      );
}

/// A sellable variant (the unit the till scans and sells).
class Product {
  const Product({
    required this.variantId,
    required this.catalogItemId,
    required this.sku,
    this.catalogItemSku,
    required this.name,
    this.variantName,
    this.options = const [],
    this.category,
    this.subCategory,
    this.brand,
    this.description,
    required this.pricePence,
    this.promoPricePence,
    this.priceTiers = const [],
    this.costPence,
    required this.taxRate,
    this.taxCode,
    this.barcodes = const [],
    this.imageUrl,
    this.stock,
    this.available = true,
    this.active = true,
    this.modifierGroupIds = const [],
    this.updatedAt,
  });

  final String variantId;
  final String catalogItemId;
  final String sku;
  /// Parent `catalog_items.sku` when it differs from the variant SKU (offline lookup).
  final String? catalogItemSku;
  final String name;
  final String? variantName;
  final List<ProductOption> options;
  final String? category;
  final String? subCategory;
  final String? brand;
  final String? description;
  final int pricePence;
  final int? promoPricePence;
  /// Sorted ascending by [PriceTier.minQuantity]. Empty = use [effectivePricePence].
  final List<PriceTier> priceTiers;
  final int? costPence;
  final double taxRate;
  final String? taxCode;
  final List<String> barcodes;
  final String? imageUrl;
  final int? stock;
  final bool available;
  final bool active;
  final List<String> modifierGroupIds;
  final String? updatedAt;

  int get effectivePricePence => promoPricePence ?? pricePence;

  /// Unit price for [quantity] using volume breaks (same rules as B2B).
  int priceForQuantity(int quantity) {
    if (priceTiers.isEmpty) return effectivePricePence;
    final qty = quantity < 1 ? 1 : quantity;
    var matched = priceTiers.first.pricePence;
    for (final t in priceTiers) {
      if (qty < t.minQuantity) break;
      matched = t.pricePence;
    }
    return matched;
  }

  bool get hasVolumeDiscount => priceTiers.any((t) => t.minQuantity > 1);

  bool get outOfStock => stock != null && stock! <= 0;

  /// Label for the variant part only, e.g. "Red / Large".
  String? get variantLabel {
    if (variantName != null && variantName!.isNotEmpty) return variantName;
    if (options.isEmpty) return null;
    return options.map((o) => o.value).join(' / ');
  }

  String get displayName => variantLabel == null ? name : '$name – $variantLabel';

  Product copyWith({
    bool? available,
    int? stock,
    bool clearStock = false,
    int? pricePence,
    int? promoPricePence,
    bool clearPromoPrice = false,
    List<PriceTier>? priceTiers,
    String? updatedAt,
  }) =>
      Product(
        variantId: variantId,
        catalogItemId: catalogItemId,
        sku: sku,
        catalogItemSku: catalogItemSku,
        name: name,
        variantName: variantName,
        options: options,
        category: category,
        subCategory: subCategory,
        brand: brand,
        description: description,
        pricePence: pricePence ?? this.pricePence,
        promoPricePence: clearPromoPrice ? null : (promoPricePence ?? this.promoPricePence),
        priceTiers: priceTiers ?? this.priceTiers,
        costPence: costPence,
        taxRate: taxRate,
        taxCode: taxCode,
        barcodes: barcodes,
        imageUrl: imageUrl,
        stock: clearStock ? null : (stock ?? this.stock),
        available: available ?? this.available,
        active: active,
        modifierGroupIds: modifierGroupIds,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  static List<PriceTier> _tiersFromApi(Map<String, dynamic> j, int fallbackPence) {
    final raw = j['priceTiers'];
    if (raw is! List || raw.isEmpty) {
      return [PriceTier(minQuantity: 1, pricePence: fallbackPence)];
    }
    final tiers = [
      for (final t in raw)
        if (t is Map)
          PriceTier(
            minQuantity: (t['minQuantity'] as num?)?.toInt() ?? 1,
            pricePence: t.containsKey('pricePence') ? (t['pricePence'] as num?)?.toInt() ?? 0 : toPence(t['price'] as num?),
          ),
    ]..sort((a, b) => a.minQuantity.compareTo(b.minQuantity));
    return tiers.isEmpty ? [PriceTier(minQuantity: 1, pricePence: fallbackPence)] : tiers;
  }

  /// Parses the `/api/pos/catalog` product shape.
  factory Product.fromApi(Map<String, dynamic> j) {
    final pricePence = toPence(j['price'] as num?);
    final promoPricePence = j['promoPrice'] == null ? null : toPence(j['promoPrice'] as num);
    return Product(
      variantId: '${j['variantId']}',
      catalogItemId: '${j['catalogItemId']}',
      sku: '${j['sku'] ?? ''}',
      catalogItemSku: j['catalogItemSku'] == null || '${j['catalogItemSku']}'.isEmpty ? null : '${j['catalogItemSku']}',
      name: '${j['name'] ?? 'Item'}',
      variantName: j['variantName'] as String?,
      options: ((j['options'] as List?) ?? []).map((o) => ProductOption.fromJson(Map<String, dynamic>.from(o as Map))).toList(),
      category: j['category'] as String?,
      subCategory: j['subCategory'] as String?,
      brand: j['brand'] as String?,
      description: j['description'] as String?,
      pricePence: pricePence,
      promoPricePence: promoPricePence,
      priceTiers: _tiersFromApi(j, promoPricePence ?? pricePence),
      costPence: j['costPrice'] == null ? null : toPence(j['costPrice'] as num),
      taxRate: () {
        final raw = ((j['taxRate'] as num?) ?? 0.2).toDouble();
        return raw > 1 ? raw / 100 : raw;
      }(),
      taxCode: j['taxCode'] as String?,
      barcodes: ((j['barcodes'] as List?) ?? []).map((e) => '$e').toList(),
      imageUrl: j['imageUrl'] as String?,
      stock: (j['stock'] as num?)?.toInt(),
      available: j['available'] != false,
      active: j['active'] != false,
      modifierGroupIds: ((j['modifierGroupIds'] as List?) ?? []).map((e) => '$e').toList(),
      updatedAt: j['updatedAt'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'variantId': variantId,
        'catalogItemId': catalogItemId,
        'sku': sku,
        'catalogItemSku': catalogItemSku,
        'name': name,
        'variantName': variantName,
        'options': options.map((o) => o.toJson()).toList(),
        'category': category,
        'subCategory': subCategory,
        'brand': brand,
        'description': description,
        'pricePence': pricePence,
        'promoPricePence': promoPricePence,
        'priceTiers': priceTiers.map((t) => t.toJson()).toList(),
        'costPence': costPence,
        'taxRate': taxRate,
        'taxCode': taxCode,
        'barcodes': barcodes,
        'imageUrl': imageUrl,
        'stock': stock,
        'available': available,
        'active': active,
        'modifierGroupIds': modifierGroupIds,
        'updatedAt': updatedAt,
      };

  factory Product.fromJson(Map<String, dynamic> j) {
    final pricePence = (j['pricePence'] as num?)?.toInt() ?? 0;
    final promoPricePence = (j['promoPricePence'] as num?)?.toInt();
    return Product(
      variantId: '${j['variantId']}',
      catalogItemId: '${j['catalogItemId']}',
      sku: '${j['sku'] ?? ''}',
      catalogItemSku: j['catalogItemSku'] == null || '${j['catalogItemSku']}'.isEmpty ? null : '${j['catalogItemSku']}',
      name: '${j['name'] ?? 'Item'}',
      variantName: j['variantName'] as String?,
      options: ((j['options'] as List?) ?? []).map((o) => ProductOption.fromJson(Map<String, dynamic>.from(o as Map))).toList(),
      category: j['category'] as String?,
      subCategory: j['subCategory'] as String?,
      brand: j['brand'] as String?,
      description: j['description'] as String?,
      pricePence: pricePence,
      promoPricePence: promoPricePence,
      priceTiers: _tiersFromApi(j, promoPricePence ?? pricePence),
      costPence: (j['costPence'] as num?)?.toInt(),
      taxRate: () {
        final raw = ((j['taxRate'] as num?) ?? 0.2).toDouble();
        return raw > 1 ? raw / 100 : raw;
      }(),
      taxCode: j['taxCode'] as String?,
      barcodes: ((j['barcodes'] as List?) ?? []).map((e) => '$e').toList(),
      imageUrl: j['imageUrl'] as String?,
      stock: (j['stock'] as num?)?.toInt(),
      available: j['available'] != false,
      active: j['active'] != false,
      modifierGroupIds: ((j['modifierGroupIds'] as List?) ?? []).map((e) => '$e').toList(),
      updatedAt: j['updatedAt'] as String?,
    );
  }
}

/// Parent catalogue product for Add Vt's. parent picker (`GET /api/pos/catalog-items`).
class CatalogItemRef {
  const CatalogItemRef({
    required this.id,
    required this.sku,
    required this.name,
    this.category,
    this.brand,
    this.status = 'active',
    this.variantCount = 0,
    this.imageUrl,
  });

  final String id;
  final String sku;
  final String name;
  final String? category;
  final String? brand;
  final String status;
  final int variantCount;
  final String? imageUrl;

  String get label {
    final bits = <String>[name];
    if (sku.isNotEmpty) bits.add(sku);
    if (brand != null && brand!.isNotEmpty) bits.add(brand!);
    return bits.join(' · ');
  }

  factory CatalogItemRef.fromApi(Map<String, dynamic> j) => CatalogItemRef(
        id: '${j['id']}',
        sku: '${j['sku'] ?? ''}',
        name: '${j['name'] ?? 'Item'}',
        category: j['category'] as String?,
        brand: j['brand'] as String?,
        status: '${j['status'] ?? 'active'}',
        variantCount: (j['variantCount'] as num?)?.toInt() ?? 0,
        imageUrl: j['imageUrl'] as String?,
      );
}

/// Rack or bin option from `GET /api/pos/racks` / `/bins` (warehouse-scoped).
class StockLocationOption {
  const StockLocationOption({
    required this.id,
    required this.code,
    this.name,
    this.warehouseId,
    this.rackId,
    this.rackCode,
    this.label,
  });

  final String id;
  final String code;
  final String? name;
  final String? warehouseId;
  final String? rackId;
  final String? rackCode;
  final String? label;

  String get displayLabel {
    final custom = label?.trim();
    if (custom != null && custom.isNotEmpty) return custom;
    final n = name?.trim();
    if (n != null && n.isNotEmpty && n != code) return '$code — $n';
    return code;
  }

  factory StockLocationOption.fromApi(Map<String, dynamic> j) => StockLocationOption(
        id: '${j['id']}',
        code: '${j['code'] ?? ''}',
        name: j['name'] as String?,
        warehouseId: j['warehouseId'] != null ? '${j['warehouseId']}' : null,
        rackId: j['rackId'] != null ? '${j['rackId']}' : null,
        rackCode: j['rackCode'] as String?,
        label: j['label'] as String?,
      );
}

class Modifier {
  const Modifier({required this.id, required this.name, this.priceDeltaPence = 0, this.available = true});
  final String id;
  final String name;
  final int priceDeltaPence;
  final bool available;

  Modifier copyWith({bool? available}) =>
      Modifier(id: id, name: name, priceDeltaPence: priceDeltaPence, available: available ?? this.available);

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'priceDeltaPence': priceDeltaPence, 'available': available};

  factory Modifier.fromJson(Map<String, dynamic> j) => Modifier(
        id: '${j['id']}',
        name: '${j['name']}',
        priceDeltaPence: (j['priceDeltaPence'] as num?)?.toInt() ?? toPence(j['priceDelta'] as num?),
        available: j['available'] != false,
      );
}

class ModifierGroup {
  const ModifierGroup({
    required this.id,
    required this.name,
    this.minSelect = 0,
    this.maxSelect = 1,
    this.catalogItemIds = const [],
    this.modifiers = const [],
  });

  final String id;
  final String name;
  final int minSelect;
  final int maxSelect;
  final List<String> catalogItemIds;
  final List<Modifier> modifiers;

  ModifierGroup copyWith({List<Modifier>? modifiers}) => ModifierGroup(
        id: id,
        name: name,
        minSelect: minSelect,
        maxSelect: maxSelect,
        catalogItemIds: catalogItemIds,
        modifiers: modifiers ?? this.modifiers,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'minSelect': minSelect,
        'maxSelect': maxSelect,
        'catalogItemIds': catalogItemIds,
        'modifiers': modifiers.map((m) => m.toJson()).toList(),
      };

  factory ModifierGroup.fromJson(Map<String, dynamic> j) => ModifierGroup(
        id: '${j['id']}',
        name: '${j['name']}',
        minSelect: (j['minSelect'] as num?)?.toInt() ?? 0,
        maxSelect: (j['maxSelect'] as num?)?.toInt() ?? 1,
        catalogItemIds: ((j['catalogItemIds'] as List?) ?? []).map((e) => '$e').toList(),
        modifiers: ((j['modifiers'] as List?) ?? []).map((m) => Modifier.fromJson(Map<String, dynamic>.from(m as Map))).toList(),
      );
}

/// Bulk selling group derived from a single variant (e.g. "200-unit pack of Variant B").
class VariantGroup {
  const VariantGroup({
    required this.id,
    required this.catalogItemId,
    required this.variantId,
    required this.name,
    this.groupSku,
    required this.quantity,
    required this.unitPricePence,
    required this.totalPricePence,
    this.currency = 'GBP',
    this.active = true,
    this.deleted = false,
    this.updatedAt,
  });

  final String id;
  final String catalogItemId;
  final String variantId;
  final String name;
  final String? groupSku;
  final int quantity;
  final int unitPricePence;
  final int totalPricePence;
  final String currency;
  final bool active;
  final bool deleted;
  final String? updatedAt;

  int availableGroupsForStock(int? variantStock) {
    if (variantStock == null || variantStock <= 0 || quantity <= 0) return 0;
    return variantStock ~/ quantity;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'catalogItemId': catalogItemId,
        'variantId': variantId,
        'name': name,
        'groupSku': groupSku,
        'quantity': quantity,
        'unitPricePence': unitPricePence,
        'totalPricePence': totalPricePence,
        'currency': currency,
        'active': active,
        'deleted': deleted,
        'updatedAt': updatedAt,
      };

  factory VariantGroup.fromJson(Map<String, dynamic> j) => VariantGroup(
        id: '${j['id']}',
        catalogItemId: '${j['catalogItemId'] ?? ''}',
        variantId: '${j['variantId'] ?? ''}',
        name: '${j['name'] ?? ''}',
        groupSku: j['groupSku'] as String?,
        quantity: ((j['quantity'] as num?)?.toInt() ?? 1).clamp(1, 100000000),
        unitPricePence: (j['unitPricePence'] as num?)?.toInt() ?? toPence(j['unitPrice'] as num?),
        totalPricePence: (j['totalPricePence'] as num?)?.toInt() ?? toPence(j['totalPrice'] as num?),
        currency: '${j['currency'] ?? 'GBP'}',
        active: j['active'] != false,
        deleted: j['deleted'] == true,
        updatedAt: j['updatedAt'] as String?,
      );
}
