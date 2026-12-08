import 'dart:async';
import 'dart:math';

import 'package:collection/collection.dart';
import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/network/api_exception.dart';
import '../../core/sync/connectivity.dart';
import '../../core/widgets/dialogs.dart';
import '../../data/repositories/bootstrap_repository.dart';
import '../../data/repositories/catalog_repository.dart';
import '../../data/repositories/session.dart';
import '../shell/app_shell.dart';
import 'catalog_form_shared.dart';

final _twoDecimalFormatter = FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}'));

String _autoProductSku(String name) {
  final cleaned = name
      .trim()
      .toUpperCase()
      .replaceAll(RegExp(r'[^A-Z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  if (cleaned.isEmpty) return 'PROD-${DateTime.now().millisecondsSinceEpoch % 100000}';
  final prefix = cleaned.length > 8 ? cleaned.substring(0, 8) : cleaned;
  return '$prefix-${DateTime.now().millisecondsSinceEpoch % 10000}';
}

String _slugPart(String raw) => raw
    .trim()
    .toUpperCase()
    .replaceAll(RegExp(r'[^A-Z0-9]+'), '-')
    .replaceAll(RegExp(r'^-+|-+$'), '');

/// Opens unified Add Product screen after a manager gate.
Future<bool> openAddProductScreen(
  BuildContext context,
  WidgetRef ref, {
  String? initialBarcode,
}) async {
  if (!await ensureCanAddProduct(context, ref) || !context.mounted) return false;
  await Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => AddProductScreen(initialBarcode: initialBarcode),
    ),
  );
  return true;
}

class _OptionAxis {
  _OptionAxis({String name = '', List<String>? values})
      : nameCtrl = TextEditingController(text: name),
        valueCtrl = TextEditingController(),
        valueFocus = FocusNode(),
        values = values ?? [];

  final TextEditingController nameCtrl;
  final TextEditingController valueCtrl;
  final FocusNode valueFocus;
  final List<String> values;

  String get name => nameCtrl.text;

  void dispose() {
    nameCtrl.dispose();
    valueCtrl.dispose();
    valueFocus.dispose();
  }
}

class _DraftVariant {
  _DraftVariant({
    required this.key,
    required String sku,
    this.name = '',
    this.option1Name = '',
    this.option1Value = '',
    this.option2Name = '',
    this.option2Value = '',
    this.option3Name = '',
    this.option3Value = '',
    String price = '0',
    String costPrice = '',
    String qty = '0',
    String barcode = '',
  })  : skuCtrl = TextEditingController(text: sku),
        priceCtrl = TextEditingController(text: price),
        costCtrl = TextEditingController(text: costPrice),
        qtyCtrl = TextEditingController(text: qty),
        barcodeCtrl = TextEditingController(text: barcode);

  final String key;
  final String name;
  final String option1Name;
  final String option1Value;
  final String option2Name;
  final String option2Value;
  final String option3Name;
  final String option3Value;
  final TextEditingController skuCtrl;
  final TextEditingController priceCtrl;
  final TextEditingController costCtrl;
  final TextEditingController qtyCtrl;
  final TextEditingController barcodeCtrl;

  String get label {
    final parts = [option1Value, option2Value, option3Value].where((e) => e.isNotEmpty).toList();
    if (parts.isNotEmpty) return parts.join(' / ');
    return name.isNotEmpty ? name : 'Default';
  }

  String get optKey => '$option1Value|$option2Value|$option3Value';

  void dispose() {
    skuCtrl.dispose();
    priceCtrl.dispose();
    costCtrl.dispose();
    qtyCtrl.dispose();
    barcodeCtrl.dispose();
  }
}

class _DraftGroup {
  _DraftGroup({
    required this.variantKey,
    String name = '',
    String qty = '10',
    String unitPrice = '',
    String totalPrice = '',
    String groupSku = '',
  })  : nameCtrl = TextEditingController(text: name),
        qtyCtrl = TextEditingController(text: qty),
        unitPriceCtrl = TextEditingController(text: unitPrice),
        totalPriceCtrl = TextEditingController(text: totalPrice),
        groupSkuCtrl = TextEditingController(text: groupSku);

  String variantKey;
  String status = 'active';
  final TextEditingController nameCtrl;
  final TextEditingController qtyCtrl;
  final TextEditingController unitPriceCtrl;
  final TextEditingController totalPriceCtrl;
  final TextEditingController groupSkuCtrl;

  void dispose() {
    nameCtrl.dispose();
    qtyCtrl.dispose();
    unitPriceCtrl.dispose();
    totalPriceCtrl.dispose();
    groupSkuCtrl.dispose();
  }
}

class _PendingImage {
  _PendingImage({
    required this.id,
    required this.bytes,
    required this.name,
    this.isPrimary = false,
  });

  final String id;
  final Uint8List bytes;
  final String name;
  bool isPrimary;
}

/// Unified Create Product screen matching ERP Product Editor layout (Title, Media, Category, Inventory, Variants, Bulk Groups, Zaam Extras, Status, Organization, Tax & Currency).
class AddProductScreen extends ConsumerStatefulWidget {
  const AddProductScreen({super.key, this.embedded = false, this.initialBarcode});
  final bool embedded;
  final String? initialBarcode;

  @override
  ConsumerState<AddProductScreen> createState() => _AddProductScreenState();
}

class _AddProductScreenState extends ConsumerState<AddProductScreen> {
  final _name = TextEditingController();
  final _sku = TextEditingController();
  final _description = TextEditingController();
  final _totalQty = TextEditingController();
  final _manufacturer = TextEditingController();
  final _supplierSku = TextEditingController();
  final _leadTimeDays = TextEditingController();
  final _hsCode = TextEditingController();
  final _countryOfOrigin = TextEditingController();
  final _remarks = TextEditingController();

  bool _autoGenerateSku = true;
  bool _trackInventory = true;
  bool _isImpulse = false;
  String _currency = 'GBP';
  String _status = 'active';
  String? _taxCodeId;
  String? _warehouseId;
  String? _categoryId;
  String? _subCategoryId;
  String? _brandId;
  String? _uomId;
  String? _packSizeId;

  final List<_OptionAxis> _axes = [];
  List<_DraftVariant> _variants = [];
  final List<_DraftGroup> _groups = [];
  final List<_PendingImage> _pendingImages = [];
  List<Map<String, dynamic>> _channelTargets = [];
  final Map<String, TextEditingController> _channelOverrideCtrls = {};

  TextEditingController _ctrlForChannel(String variantKey, String channelKey) {
    final key = '$variantKey::$channelKey';
    return _channelOverrideCtrls.putIfAbsent(key, () => TextEditingController());
  }

  Map<String, List<({String id, String name})>> _classifications = const {
    'category': [],
    'sub_category': [],
    'brand': [],
    'uom': [],
    'pack_size': [],
  };

  String? _formError;
  bool _saving = false;
  bool _defaultsReady = false;

  static const _currencies = ['GBP', 'EUR', 'USD', 'AED', 'AUD', 'CAD', 'CHF', 'INR', 'NZD', 'SAR', 'ZAR'];

  @override
  void initState() {
    super.initState();
    _sku.text = _autoProductSku('');
    _variants = [_makeDefaultVariant()];
    WidgetsBinding.instance.addPostFrameCallback((_) => _bootstrapDefaults());
  }

  _DraftVariant _makeDefaultVariant() => _DraftVariant(
        key: 'default-${DateTime.now().microsecondsSinceEpoch}',
        sku: _sku.text.trim(),
        name: _name.text.trim(),
        price: '0',
        barcode: widget.initialBarcode?.trim() ?? '',
      );

  Future<void> _bootstrapDefaults() async {
    final boot = ref.read(bootstrapProvider);
    final register = ref.read(currentRegisterProvider);
    final registerWh = register?.warehouseId;

    String? defaultWh;
    if (registerWh != null && registerWh.isNotEmpty) {
      defaultWh = registerWh;
    } else if (boot.warehouses.isNotEmpty) {
      defaultWh = boot.warehouses.first.id;
    }

    final defaultTax = boot.taxCodes.firstWhereOrNull((t) => t.isDefault) ?? boot.taxCodes.firstOrNull;
    setState(() {
      _warehouseId = defaultWh;
      _taxCodeId = defaultTax?.id;
      _currency = 'GBP';
      _defaultsReady = true;
    });
    try {
      final targets = await ref.read(catalogProvider.notifier).getChannelPricingTargets();
      if (mounted) {
        setState(() => _channelTargets = targets);
      }
    } catch (_) {
      // non-blocking
    }
    try {
      final cls = await ref.read(catalogProvider.notifier).listClassifications();
      if (mounted) {
        setState(() {
          _classifications = {
            'category': cls.options['category'] ?? [],
            'sub_category': cls.options['sub_category'] ?? [],
            'brand': cls.options['brand'] ?? [],
            'uom': cls.options['uom'] ?? [],
            'pack_size': cls.options['pack_size'] ?? [],
          };
        });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _name.dispose();
    _sku.dispose();
    _description.dispose();
    _totalQty.dispose();
    _manufacturer.dispose();
    _supplierSku.dispose();
    _leadTimeDays.dispose();
    _hsCode.dispose();
    _countryOfOrigin.dispose();
    _remarks.dispose();
    for (final a in _axes) {
      a.dispose();
    }
    for (final v in _variants) {
      v.dispose();
    }
    for (final g in _groups) {
      g.dispose();
    }
    super.dispose();
  }

  void _distributeTotalQty(String rawTotal) {
    if (rawTotal.trim().isEmpty || _variants.isEmpty) return;
    final total = max(0, int.tryParse(rawTotal.trim()) ?? 0);
    final base = total ~/ _variants.length;
    final rem = total % _variants.length;
    for (var i = 0; i < _variants.length; i++) {
      _variants[i].qtyCtrl.text = '${base + (i < rem ? 1 : 0)}';
    }
  }

  void _commitAxisValue(_OptionAxis axis, String raw, {bool keepFocus = true}) {
    final parts = raw.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    if (parts.isEmpty) return;
    var changed = false;
    for (final p in parts) {
      if (!axis.values.any((v) => v.toLowerCase() == p.toLowerCase())) {
        axis.values.add(p);
        changed = true;
      }
    }
    axis.valueCtrl.clear();
    if (changed) {
      _regenerateVariants();
    } else {
      setState(() {});
    }
    if (keepFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) axis.valueFocus.requestFocus();
      });
    }
  }

  void _regenerateVariants() {
    final activeAxes = _axes.where((a) => a.name.trim().isNotEmpty && a.values.isNotEmpty).toList();
    final baseSku = _sku.text.trim().isNotEmpty ? _sku.text.trim() : 'SKU';
    final baseName = _name.text.trim();

    final combos = <Map<String, String>>[];
    if (activeAxes.isEmpty) {
      combos.add({});
    } else {
      var acc = <List<String>>[[]];
      for (final ax in activeAxes) {
        acc = [
          for (final prefix in acc)
            for (final val in ax.values) [...prefix, val],
        ];
      }
      for (final c in acc) {
        final m = <String, String>{};
        for (var i = 0; i < activeAxes.length && i < 3; i++) {
          m['o${i + 1}n'] = activeAxes[i].name.trim();
          m['o${i + 1}v'] = c[i];
        }
        combos.add(m);
      }
    }

    final byOpt = {for (final v in _variants) v.optKey: v};
    final next = <_DraftVariant>[];

    for (var i = 0; i < combos.length; i++) {
      final c = combos[i];
      final o1n = c['o1n'] ?? '';
      final o1v = c['o1v'] ?? '';
      final o2n = c['o2n'] ?? '';
      final o2v = c['o2v'] ?? '';
      final o3n = c['o3n'] ?? '';
      final o3v = c['o3v'] ?? '';
      final optKey = '$o1v|$o2v|$o3v';

      var existing = byOpt[optKey];
      if (existing == null && _variants.length == 1 && _variants[0].optKey == '||' && i == 0 && combos.isNotEmpty) {
        existing = _variants[0];
      }

      if (existing != null) {
        final parts = [o1v, o2v, o3v].where((e) => e.isNotEmpty).map(_slugPart).where((e) => e.isNotEmpty).toList();
        final genSku = parts.isNotEmpty ? '$baseSku-${parts.join('-')}' : baseSku;
        next.add(_DraftVariant(
          key: existing.key,
          sku: existing.skuCtrl.text.trim().isNotEmpty && existing.optKey != '||' ? existing.skuCtrl.text.trim() : genSku,
          name: [baseName, ...[o1v, o2v, o3v].where((e) => e.isNotEmpty)].where((e) => e.isNotEmpty).join(' / '),
          option1Name: o1n,
          option1Value: o1v,
          option2Name: o2n,
          option2Value: o2v,
          option3Name: o3n,
          option3Value: o3v,
          price: existing.priceCtrl.text,
          costPrice: existing.costCtrl.text,
          qty: existing.qtyCtrl.text,
          barcode: existing.barcodeCtrl.text,
        ));
      } else {
        final parts = [o1v, o2v, o3v].where((e) => e.isNotEmpty).map(_slugPart).where((e) => e.isNotEmpty).toList();
        final genSku = parts.isNotEmpty ? '$baseSku-${parts.join('-')}' : '$baseSku-${i + 1}';
        next.add(_DraftVariant(
          key: 'v-${DateTime.now().microsecondsSinceEpoch}-$i',
          sku: genSku,
          name: [baseName, ...[o1v, o2v, o3v].where((e) => e.isNotEmpty)].where((e) => e.isNotEmpty).join(' / '),
          option1Name: o1n,
          option1Value: o1v,
          option2Name: o2n,
          option2Value: o2v,
          option3Name: o3n,
          option3Value: o3v,
          price: '0',
        ));
      }
    }

    for (final old in _variants) {
      old.dispose();
    }
    _variants = next;
    if (_trackInventory && _totalQty.text.trim().isNotEmpty) {
      _distributeTotalQty(_totalQty.text);
    }
    for (final g in _groups) {
      if (!_variants.any((v) => v.key == g.variantKey) && _variants.isNotEmpty) {
        g.variantKey = _variants.first.key;
      }
    }
    setState(() {});
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      final picker = ImagePicker();
      if (source == ImageSource.camera) {
        final photo = await picker.pickImage(
          source: ImageSource.camera,
          maxWidth: 1920,
          maxHeight: 1920,
          imageQuality: 85,
        );
        if (photo == null) return;
        final bytes = await photo.readAsBytes();
        setState(() {
          final isFirst = _pendingImages.isEmpty;
          _pendingImages.add(_PendingImage(
            id: 'img-${DateTime.now().microsecondsSinceEpoch}',
            bytes: bytes,
            name: photo.name.isNotEmpty ? photo.name : 'camera_${DateTime.now().millisecondsSinceEpoch}.jpg',
            isPrimary: isFirst,
          ));
        });
      } else {
        final photos = await picker.pickMultiImage(
          maxWidth: 1920,
          maxHeight: 1920,
          imageQuality: 85,
        );
        if (photos.isEmpty) return;
        for (final photo in photos) {
          final bytes = await photo.readAsBytes();
          setState(() {
            final isFirst = _pendingImages.isEmpty;
            _pendingImages.add(_PendingImage(
              id: 'img-${DateTime.now().microsecondsSinceEpoch}-${_pendingImages.length}',
              bytes: bytes,
              name: photo.name.isNotEmpty ? photo.name : 'gallery_${DateTime.now().millisecondsSinceEpoch}.jpg',
              isPrimary: isFirst,
            ));
          });
        }
      }
    } catch (e) {
      if (mounted) showMessage(context, 'Could not access camera or photos: $e', error: true);
    }
  }

  Future<void> _pickFiles() async {
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.image,
      );
      if (files.isEmpty) return;
      for (final file in files) {
        final bytes = await file.readAsBytes();
        if (bytes.isEmpty) continue;
        setState(() {
          final isFirst = _pendingImages.isEmpty;
          _pendingImages.add(_PendingImage(
            id: 'img-${DateTime.now().microsecondsSinceEpoch}-${_pendingImages.length}',
            bytes: bytes,
            name: file.name,
            isPrimary: isFirst,
          ));
        });
      }
    } catch (e) {
      if (mounted) showMessage(context, 'Could not pick files: $e', error: true);
    }
  }

  void _showMediaSourceDialog(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) {
        final theme = Theme.of(ctx);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                  child: Text(
                    'Add Product Images',
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
                const Divider(),
                ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: Colors.blueAccent,
                    child: Icon(Icons.camera_alt, color: Colors.white),
                  ),
                  title: const Text('Take Photo (Camera)'),
                  subtitle: const Text('Capture directly using device/tablet camera'),
                  onTap: () {
                    Navigator.pop(ctx);
                    _pickImage(ImageSource.camera);
                  },
                ),
                ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: Colors.purpleAccent,
                    child: Icon(Icons.photo_library, color: Colors.white),
                  ),
                  title: const Text('Choose from Gallery'),
                  subtitle: const Text('Pick one or more images from photo library'),
                  onTap: () {
                    Navigator.pop(ctx);
                    _pickImage(ImageSource.gallery);
                  },
                ),
                ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: Colors.teal,
                    child: Icon(Icons.folder_open, color: Colors.white),
                  ),
                  title: const Text('Browse Files'),
                  subtitle: const Text('Select image files from local storage'),
                  onTap: () {
                    Navigator.pop(ctx);
                    _pickFiles();
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _save() async {
    // Commit any pending option value text before saving
    for (final ax in _axes) {
      if (ax.valueCtrl.text.trim().isNotEmpty) {
        _commitAxisValue(ax, ax.valueCtrl.text, keepFocus: false);
      }
    }

    setState(() => _formError = null);
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _formError = 'Product title is required.');
      return;
    }
    final sku = _sku.text.trim().isNotEmpty ? _sku.text.trim() : _autoProductSku(name);
    if (_sku.text.trim().isEmpty) _sku.text = sku;

    if (_variants.isEmpty) {
      setState(() => _formError = 'Add at least one variant.');
      return;
    }

    final seenSkus = <String>{};
    for (final v in _variants) {
      final vSku = v.skuCtrl.text.trim();
      if (vSku.isEmpty) {
        setState(() => _formError = 'Every variant requires a SKU.');
        return;
      }
      if (!seenSkus.add(vSku)) {
        setState(() => _formError = 'Duplicate variant SKU: $vSku');
        return;
      }
      final price = double.tryParse(v.priceCtrl.text.trim()) ?? 0;
      if (price <= 0) {
        setState(() => _formError = 'Price is required and must be greater than 0 for ${v.label}.');
        return;
      }
      if (_trackInventory) {
        final rawQty = v.qtyCtrl.text.trim();
        final q = int.tryParse(rawQty);
        if (rawQty.isEmpty || q == null || q < 0) {
          setState(() => _formError = 'Available quantity is required for ${v.label} (enter 0 or more).');
          return;
        }
      }
    }

    final orgId = ref.read(sessionProvider).user?.orgId;
    if (orgId == null || orgId.isEmpty) {
      setState(() => _formError = 'Organization context missing.');
      return;
    }

    setState(() => _saving = true);
    try {
      final api = ref.read(apiClientProvider);
      final variantPayloads = [
        for (var i = 0; i < _variants.length; i++)
          {
            'variantSku': _variants[i].skuCtrl.text.trim(),
            'name': _variants[i].name.isNotEmpty ? _variants[i].name : name,
            if (_variants[i].option1Name.isNotEmpty) 'option1Name': _variants[i].option1Name,
            if (_variants[i].option1Value.isNotEmpty) 'option1Value': _variants[i].option1Value,
            if (_variants[i].option2Name.isNotEmpty) 'option2Name': _variants[i].option2Name,
            if (_variants[i].option2Value.isNotEmpty) 'option2Value': _variants[i].option2Value,
            if (_variants[i].option3Name.isNotEmpty) 'option3Name': _variants[i].option3Name,
            if (_variants[i].option3Value.isNotEmpty) 'option3Value': _variants[i].option3Value,
            'sellingPrice': double.parse((double.tryParse(_variants[i].priceCtrl.text.trim()) ?? 0).toStringAsFixed(2)),
            if (_variants[i].costCtrl.text.trim().isNotEmpty)
              'costPrice': double.parse((double.tryParse(_variants[i].costCtrl.text.trim()) ?? 0).toStringAsFixed(2)),
            'costCurrency': _currency,
            if (_variants[i].barcodeCtrl.text.trim().isNotEmpty) 'barcode': _variants[i].barcodeCtrl.text.trim(),
            'autoGenerateBarcode': _variants[i].barcodeCtrl.text.trim().isEmpty,
            if (_warehouseId != null) 'warehouseId': _warehouseId,
            if (_trackInventory) 'openingQuantity': int.tryParse(_variants[i].qtyCtrl.text.trim()) ?? 0,
            'position': i,
            'status': _status,
          },
      ];

      final res = Map<String, dynamic>.from(await api.post('/api/pos/products-with-variants', data: {
        'organizationId': orgId,
        'sku': sku,
        'name': name,
        if (_description.text.trim().isNotEmpty) 'description': _description.text.trim(),
        if (_categoryId != null) 'categoryId': _categoryId,
        if (_subCategoryId != null) 'subCategoryId': _subCategoryId,
        if (_brandId != null) 'brandId': _brandId,
        if (_uomId != null) 'uomId': _uomId,
        if (_packSizeId != null) 'packSizeId': _packSizeId,
        if (_manufacturer.text.trim().isNotEmpty) 'manufacturer': _manufacturer.text.trim(),
        if (_supplierSku.text.trim().isNotEmpty) 'supplierSku': _supplierSku.text.trim(),
        if (_leadTimeDays.text.trim().isNotEmpty) 'leadTimeDays': int.tryParse(_leadTimeDays.text.trim()),
        if (_hsCode.text.trim().isNotEmpty) 'hsCode': _hsCode.text.trim(),
        if (_countryOfOrigin.text.trim().isNotEmpty) 'countryOfOrigin': _countryOfOrigin.text.trim(),
        if (_remarks.text.trim().isNotEmpty) 'remarks': _remarks.text.trim(),
        'currency': _currency,
        if (_taxCodeId != null) 'taxCodeId': _taxCodeId,
        'status': _status,
        'isImpulse': _isImpulse,
        'variants': variantPayloads,
      }) as Map);

      final data = Map<String, dynamic>.from((res['data'] as Map?) ?? res);
      final newItemId = '${data['id']}';
      final createdVariants = ((data['variants'] as List?) ?? []).map((e) => Map<String, dynamic>.from(e as Map)).toList();

      // Ensure groupSku is unique and non-empty for every group ("if user removed it or something like that")
      final seenGroupSkus = <String>{};
      for (final v in _variants) {
        final vSku = v.skuCtrl.text.trim();
        if (vSku.isNotEmpty) seenGroupSkus.add(vSku.toUpperCase());
      }
      for (var i = 0; i < _groups.length; i++) {
        final g = _groups[i];
        final draftIdx = _variants.indexWhere((v) => v.key == g.variantKey);
        final draftVar = draftIdx >= 0 ? _variants[draftIdx] : _variants.firstOrNull;
        final vSku = draftVar?.skuCtrl.text.trim().isNotEmpty == true ? draftVar!.skuCtrl.text.trim() : 'SKU';
        final gQty = max(1, int.tryParse(g.qtyCtrl.text.trim()) ?? 10);

        var gSku = g.groupSkuCtrl.text.trim();
        if (gSku.isEmpty) {
          gSku = '$vSku-G$gQty';
        }
        var finalGroupSku = gSku;
        var suffix = 2;
        while (seenGroupSkus.contains(finalGroupSku.toUpperCase())) {
          finalGroupSku = '$gSku-$suffix';
          suffix++;
        }
        seenGroupSkus.add(finalGroupSku.toUpperCase());
        g.groupSkuCtrl.text = finalGroupSku;
      }

      // Create variant groups (bulk packs)
      for (final g in _groups) {
        final gName = g.nameCtrl.text.trim();
        final gQty = int.tryParse(g.qtyCtrl.text.trim()) ?? 0;
        if (gName.isEmpty || gQty < 1) continue;
        final draftIdx = _variants.indexWhere((v) => v.key == g.variantKey);
        if (draftIdx < 0) continue;
        final draftSku = _variants[draftIdx].skuCtrl.text.trim();
        final matched = createdVariants.firstWhereOrNull((cv) => '${cv['variantSku']}' == draftSku) ??
            (draftIdx < createdVariants.length ? createdVariants[draftIdx] : null);
        if (matched == null) continue;

        await ref.read(catalogProvider.notifier).createVariantGroup(
              catalogItemId: newItemId,
              variantId: '${matched['id']}',
              name: gName,
              groupSku: g.groupSkuCtrl.text.trim(),
              quantity: gQty,
              unitPrice: double.tryParse(g.unitPriceCtrl.text.trim()),
              totalPrice: double.tryParse(g.totalPriceCtrl.text.trim()),
              status: g.status,
            );
      }

      // Upload pending product media
      if (_pendingImages.isNotEmpty) {
        for (final img in _pendingImages) {
          try {
            final formData = FormData.fromMap({
              'catalogItemId': newItemId,
              'type': 'image',
              'isPrimary': img.isPrimary ? 'true' : 'false',
              'file': MultipartFile.fromBytes(img.bytes, filename: img.name),
            });
            await api.postMultipart('/api/pos/media', data: formData);
          } catch (_) {
            // Non-blocking for product creation
          }
        }
      }

      // Save multichannel price overrides if entered
      if (_channelTargets.isNotEmpty) {
        final overrideEntries = <Map<String, dynamic>>[];
        for (var idx = 0; idx < _variants.length; idx++) {
          final v = _variants[idx];
          final draftSku = v.skuCtrl.text.trim();
          final matched = createdVariants.firstWhereOrNull((cv) => '${cv['variantSku']}' == draftSku) ??
              (idx < createdVariants.length ? createdVariants[idx] : null);
          if (matched == null) continue;
          for (final t in _channelTargets) {
            final chKey = '${t['channelKey']}';
            final raw = _channelOverrideCtrls['${v.key}::$chKey']?.text.trim() ?? '';
            if (raw.isEmpty) continue;
            final val = double.tryParse(raw);
            if (val != null) {
              overrideEntries.add({
                'targetType': 'variant',
                'targetId': '${matched['id']}',
                'channelKey': chKey,
                'overridePrice': val,
              });
            }
          }
        }
        if (overrideEntries.isNotEmpty) {
          try {
            await ref.read(catalogProvider.notifier).saveItemChannelPricing(newItemId, overrideEntries);
          } catch (_) {
            // Non-blocking
          }
        }
      }

      await ref.read(catalogProvider.notifier).sync(full: true);
      if (!mounted) return;
      showMessage(context, '$name created with ${createdVariants.length} variant(s), ${_groups.length} group(s), and ${_pendingImages.length} image(s).');
      if (!widget.embedded) Navigator.of(context).pop();
      ref.read(shellTabProvider.notifier).go(0);
    } catch (e) {
      if (!mounted) return;
      final msg = e is ApiException ? e.message : '$e';
      setState(() => _formError = msg);
      showMessage(context, msg, error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _sectionCard(BuildContext context, {required String title, Widget? trailing, required Widget child}) {
    final theme = Theme.of(context);
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 14),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(title, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
                ),
                if (trailing != null) trailing,
              ],
            ),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }

  Widget _defaultChip(BuildContext context, IconData icon, String label, String value) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: theme.colorScheme.primary),
          const SizedBox(width: 6),
          Text('$label: ', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          Text(value, style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final online = ref.watch(onlineProvider);
    final boot = ref.watch(bootstrapProvider);
    final theme = Theme.of(context);
    final allocated = _variants.fold<int>(0, (s, v) => s + (int.tryParse(v.qtyCtrl.text.trim()) ?? 0));

    final warehouseName = boot.warehouses.firstWhereOrNull((w) => w.id == _warehouseId)?.name ?? 'None';
    final taxName = boot.taxCodes.firstWhereOrNull((t) => t.id == _taxCodeId)?.name ?? 'Default';

    final defaultsBanner = Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer.withValues(alpha: 0.28),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.primary.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.tune, size: 17, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Text(
                'Active Defaults (applied automatically unless changed below)',
                style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _defaultChip(context, Icons.warehouse_outlined, 'Warehouse', warehouseName),
              _defaultChip(context, Icons.currency_exchange, 'Currency', _currency),
              _defaultChip(context, Icons.receipt_long_outlined, 'Tax Code', taxName),
              _defaultChip(context, Icons.toggle_on_outlined, 'Status', _status == 'active' ? 'Active' : 'Inactive'),
              _defaultChip(context, Icons.qr_code, 'Product SKU', _autoGenerateSku ? 'Auto-generated' : 'Manual'),
              _defaultChip(context, Icons.inventory_2_outlined, 'Inventory', _trackInventory ? 'Tracked' : 'Untracked'),
            ],
          ),
        ],
      ),
    );

    final mainColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Title
        _sectionCard(
          context,
          title: 'Title',
          child: Column(
            children: [
              TextField(
                controller: _name,
                decoration: InputDecoration(label: catalogRequiredLabel('Title'), hintText: 'e.g. Dosa Parosa? (Millet Dosa Mix)'),
                onChanged: (val) {
                  if (_autoGenerateSku) {
                    setState(() => _sku.text = _autoProductSku(val));
                  }
                },
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _sku,
                      decoration: InputDecoration(label: catalogRequiredLabel('Product SKU')),
                      onChanged: (_) {
                        if (_autoGenerateSku) setState(() => _autoGenerateSku = false);
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilterChip(
                    selected: _autoGenerateSku,
                    onSelected: (v) {
                      setState(() {
                        _autoGenerateSku = v;
                        if (v) _sku.text = _autoProductSku(_name.text);
                      });
                    },
                    label: const Text('Auto SKU'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _description,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Description (optional)', hintText: 'Ingredients, benefits, serving suggestions…', alignLabelWithHint: true),
              ),
            ],
          ),
        ),

        // 2. Media (Images & Camera) — exact match with ERP
        _sectionCard(
          context,
          title: 'Media',
          trailing: OutlinedButton.icon(
            onPressed: () => _showMediaSourceDialog(context),
            icon: const Icon(Icons.add_a_photo_outlined, size: 16),
            label: const Text('Add media'),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_pendingImages.isEmpty)
                InkWell(
                  onTap: () => _showMediaSourceDialog(context),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    width: double.infinity,
                    height: 120,
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: theme.colorScheme.outlineVariant,
                        width: 1.5,
                      ),
                      borderRadius: BorderRadius.circular(10),
                      color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.25),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.add_photo_alternate_outlined, size: 36, color: theme.colorScheme.primary),
                        const SizedBox(height: 8),
                        Text(
                          'Add images or capture with camera',
                          style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w500),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Tap to use Camera, Gallery, or Files (JPG, PNG, WEBP)',
                          style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                )
              else
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (var i = 0; i < _pendingImages.length; i++)
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Container(
                            width: 104,
                            height: 104,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: _pendingImages[i].isPrimary ? theme.colorScheme.primary : theme.colorScheme.outlineVariant,
                                width: _pendingImages[i].isPrimary ? 2.5 : 1,
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Image.memory(
                              _pendingImages[i].bytes,
                              fit: BoxFit.cover,
                            ),
                          ),
                          if (_pendingImages[i].isPrimary)
                            Positioned(
                              top: 4,
                              left: 4,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.75),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.star, size: 12, color: Colors.amber),
                                    SizedBox(width: 3),
                                    Text('Primary', style: TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold)),
                                  ],
                                ),
                              ),
                            )
                          else
                            Positioned(
                              bottom: 4,
                              left: 4,
                              child: InkWell(
                                onTap: () {
                                  setState(() {
                                    for (final img in _pendingImages) {
                                      img.isPrimary = false;
                                    }
                                    _pendingImages[i].isPrimary = true;
                                  });
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.65),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: const Text('Set primary', style: TextStyle(color: Colors.white, fontSize: 9)),
                                ),
                              ),
                            ),
                          Positioned(
                            top: -6,
                            right: -6,
                            child: InkWell(
                              onTap: () {
                                setState(() {
                                  final wasPrimary = _pendingImages[i].isPrimary;
                                  _pendingImages.removeAt(i);
                                  if (wasPrimary && _pendingImages.isNotEmpty) {
                                    _pendingImages.first.isPrimary = true;
                                  }
                                });
                              },
                              child: Container(
                                padding: const EdgeInsets.all(3),
                                decoration: BoxDecoration(
                                  color: theme.colorScheme.error,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(Icons.close, size: 13, color: Colors.white),
                              ),
                            ),
                          ),
                        ],
                      ),
                    InkWell(
                      onTap: () => _showMediaSourceDialog(context),
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        width: 104,
                        height: 104,
                        decoration: BoxDecoration(
                          border: Border.all(color: theme.colorScheme.outlineVariant),
                          borderRadius: BorderRadius.circular(10),
                          color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.2),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.add, size: 24, color: theme.colorScheme.primary),
                            const SizedBox(height: 4),
                            Text('Add', style: theme.textTheme.labelSmall),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),

        // 3. Category
        _sectionCard(
          context,
          title: 'Category',
          child: Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String?>(
                  value: _categoryId,
                  decoration: const InputDecoration(labelText: 'Category'),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('None')),
                    for (final c in _classifications['category'] ?? const [])
                      DropdownMenuItem(value: c.id, child: Text(c.name)),
                  ],
                  onChanged: (v) => setState(() => _categoryId = v),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: DropdownButtonFormField<String?>(
                  value: _subCategoryId,
                  decoration: const InputDecoration(labelText: 'Sub-category'),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('None')),
                    for (final sc in _classifications['sub_category'] ?? const [])
                      DropdownMenuItem(value: sc.id, child: Text(sc.name)),
                  ],
                  onChanged: (v) => setState(() => _subCategoryId = v),
                ),
              ),
            ],
          ),
        ),

        // 4. Inventory
        _sectionCard(
          context,
          title: 'Inventory',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Track quantity'),
              const SizedBox(width: 6),
              Switch(value: _trackInventory, onChanged: (v) => setState(() => _trackInventory = v)),
            ],
          ),
          child: _trackInventory
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String?>(
                            value: _warehouseId,
                            decoration: const InputDecoration(labelText: 'Warehouse'),
                            items: [
                              for (final w in boot.warehouses) DropdownMenuItem(value: w.id, child: Text(w.name)),
                            ],
                            onChanged: (v) => setState(() => _warehouseId = v),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            key: ValueKey('total-qty-$allocated'),
                            readOnly: true,
                            decoration: InputDecoration(
                              labelText: 'Total Quantity (Sum of Variants)',
                              hintText: '$allocated',
                              filled: true,
                              fillColor: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
                            ),
                            controller: TextEditingController(text: '$allocated'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Total units: $allocated (auto-summed across all variant quantities)',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                )
              : Text(
                  'Inventory tracking is off. Stock levels will not be maintained.',
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
        ),

        // 5. Variants
        _sectionCard(
          context,
          title: 'Variants',
          trailing: OutlinedButton.icon(
            onPressed: _axes.length >= 3
                ? null
                : () => setState(() {
                      final axisNames = ['Size', 'Color', 'Material', 'Style'];
                      final nextName = _axes.length < axisNames.length ? axisNames[_axes.length] : 'Option ${_axes.length + 1}';
                      _axes.add(_OptionAxis(name: nextName));
                    }),
            icon: const Icon(Icons.add, size: 17),
            label: const Text('Add option'),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < _axes.length; i++)
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: theme.colorScheme.outlineVariant),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _axes[i].nameCtrl,
                              decoration: InputDecoration(
                                labelText: 'Option name ${i + 1}',
                                hintText: 'e.g. Color, Size, Flavor',
                                isDense: true,
                              ),
                              onChanged: (_) => _regenerateVariants(),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline, size: 20),
                            onPressed: () {
                              _axes[i].dispose();
                              _axes.removeAt(i);
                              _regenerateVariants();
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (_axes[i].values.isNotEmpty) ...[
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (var vi = 0; vi < _axes[i].values.length; vi++)
                              InputChip(
                                label: Text(_axes[i].values[vi]),
                                onDeleted: () {
                                  _axes[i].values.removeAt(vi);
                                  _regenerateVariants();
                                },
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                      ],
                      TextField(
                        controller: _axes[i].valueCtrl,
                        focusNode: _axes[i].valueFocus,
                        textInputAction: TextInputAction.done,
                        onEditingComplete: () {},
                        decoration: const InputDecoration(
                          labelText: 'Option values',
                          hintText: 'Type a value and press Enter or comma (e.g. White)',
                          isDense: true,
                        ),
                        onChanged: (val) {
                          if (val.contains(',')) {
                            _commitAxisValue(_axes[i], val, keepFocus: true);
                          }
                        },
                        onSubmitted: (val) {
                          _commitAxisValue(_axes[i], val, keepFocus: true);
                        },
                      ),
                    ],
                  ),
                ),
              for (var i = 0; i < _variants.length; i++)
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: theme.colorScheme.outlineVariant),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_variants[i].label, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller: _variants[i].skuCtrl,
                              decoration: InputDecoration(label: catalogRequiredLabel('Variant SKU'), isDense: true),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _variants[i].priceCtrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              inputFormatters: [_twoDecimalFormatter],
                              decoration: InputDecoration(label: catalogRequiredLabel('Price'), isDense: true),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _variants[i].costCtrl,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              inputFormatters: [_twoDecimalFormatter],
                              decoration: const InputDecoration(labelText: 'Cost Price', isDense: true),
                            ),
                          ),
                          if (_trackInventory) ...[
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                controller: _variants[i].qtyCtrl,
                                keyboardType: TextInputType.number,
                                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                                decoration: InputDecoration(label: catalogRequiredLabel('Available Qty'), isDense: true),
                                onChanged: (_) => setState(() {}),
                              ),
                            ),
                          ],
                          const SizedBox(width: 8),
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller: _variants[i].barcodeCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Barcode (auto if blank)',
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),

        // 6. Groups (Bulk Packs) — exact match with ERP
        _sectionCard(
          context,
          title: 'Groups (Bulk Packs)',
          trailing: OutlinedButton.icon(
            onPressed: _variants.isEmpty
                ? null
                : () => setState(() {
                      final v = _variants.first;
                      final vLabel = v.label;
                      final defaultQty = 10;
                      final defaultUnit = double.tryParse(v.priceCtrl.text.trim()) ?? 0;
                      final defaultTotal = defaultUnit > 0 ? (defaultUnit * defaultQty).toStringAsFixed(2) : '';
                      final baseSku = v.skuCtrl.text.trim().isNotEmpty ? v.skuCtrl.text.trim() : 'SKU';
                      final uniqueNum = (DateTime.now().millisecondsSinceEpoch % 10000).toString().padLeft(4, '0');
                      var autoGroupSku = '$baseSku-G$defaultQty-$uniqueNum';
                      final existingGroupSkus = _groups.map((g) => g.groupSkuCtrl.text.trim().toUpperCase()).toSet();
                      var suffix = 2;
                      while (existingGroupSkus.contains(autoGroupSku.toUpperCase())) {
                        autoGroupSku = '$baseSku-G$defaultQty-$uniqueNum-$suffix';
                        suffix++;
                      }
                      _groups.add(_DraftGroup(
                        variantKey: v.key,
                        name: '$vLabel × $defaultQty',
                        qty: '$defaultQty',
                        unitPrice: defaultUnit > 0 ? defaultUnit.toStringAsFixed(2) : '',
                        totalPrice: defaultTotal,
                        groupSku: autoGroupSku,
                      ));
                    }),
            icon: const Icon(Icons.add, size: 17),
            label: const Text('Add group'),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Create bulk selling groups from your variants (e.g., 200-unit pack or 5-unit pack). Selling a group deducts the group\'s unit quantity from the variant\'s stock.',
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 12),
              if (_groups.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: theme.colorScheme.outlineVariant, style: BorderStyle.solid),
                    color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.2),
                  ),
                  child: Text(
                    'No bulk groups configured yet. Click "Add group" to create pack sizes (e.g. 200 units, 50 units, 5 units) for any variant.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                )
              else
                Column(
                  children: [
                    for (var i = 0; i < _groups.length; i++)
                      Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: theme.colorScheme.outlineVariant),
                          color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.15),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Row 1: Variant, Group Name, Group SKU, Status, Remove button
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Expanded(
                                  flex: 3,
                                  child: DropdownButtonFormField<String>(
                                    value: _variants.any((v) => v.key == _groups[i].variantKey)
                                        ? _groups[i].variantKey
                                        : _variants.first.key,
                                    decoration: const InputDecoration(labelText: 'Variant', isDense: true),
                                    items: [
                                      for (final v in _variants)
                                        DropdownMenuItem(
                                          value: v.key,
                                          child: Text(
                                            '${v.label}${_trackInventory ? ' (${v.qtyCtrl.text.trim().isEmpty ? '0' : v.qtyCtrl.text.trim()} avail)' : ''}',
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                    ],
                                    onChanged: (val) {
                                      if (val != null) {
                                        setState(() {
                                          _groups[i].variantKey = val;
                                          final sel = _variants.firstWhereOrNull((v) => v.key == val);
                                          if (sel != null) {
                                            final q = int.tryParse(_groups[i].qtyCtrl.text.trim()) ?? 10;
                                            final baseSku = sel.skuCtrl.text.trim().isNotEmpty ? sel.skuCtrl.text.trim() : 'SKU';
                                            var autoSku = '$baseSku-G$q';
                                            final otherSkus = _groups.asMap().entries.where((e) => e.key != i).map((e) => e.value.groupSkuCtrl.text.trim().toUpperCase()).toSet();
                                            var s = 2;
                                            while (otherSkus.contains(autoSku.toUpperCase())) {
                                              autoSku = '$baseSku-G$q-$s';
                                              s++;
                                            }
                                            _groups[i].groupSkuCtrl.text = autoSku;
                                          }
                                        });
                                      }
                                    },
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  flex: 3,
                                  child: TextField(
                                    controller: _groups[i].nameCtrl,
                                    decoration: const InputDecoration(labelText: 'Group Name', hintText: 'e.g. Pack of 200', isDense: true),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  flex: 2,
                                  child: Focus(
                                    onFocusChange: (hasFocus) {
                                      if (!hasFocus && _groups[i].groupSkuCtrl.text.trim().isEmpty) {
                                        final sel = _variants.firstWhereOrNull((v) => v.key == _groups[i].variantKey) ?? _variants.firstOrNull;
                                        final baseSku = sel?.skuCtrl.text.trim().isNotEmpty == true ? sel!.skuCtrl.text.trim() : 'SKU';
                                        final q = int.tryParse(_groups[i].qtyCtrl.text.trim()) ?? 10;
                                        final uniqueNum = (DateTime.now().millisecondsSinceEpoch % 10000).toString().padLeft(4, '0');
                                        var autoSku = '$baseSku-G$q-$uniqueNum';
                                        final otherSkus = _groups.asMap().entries.where((e) => e.key != i).map((e) => e.value.groupSkuCtrl.text.trim().toUpperCase()).toSet();
                                        var s = 2;
                                        while (otherSkus.contains(autoSku.toUpperCase())) {
                                          autoSku = '$baseSku-G$q-$uniqueNum-$s';
                                          s++;
                                        }
                                        setState(() => _groups[i].groupSkuCtrl.text = autoSku);
                                      }
                                    },
                                    child: TextField(
                                      controller: _groups[i].groupSkuCtrl,
                                      decoration: InputDecoration(
                                        label: catalogRequiredLabel('Group SKU'),
                                        hintText: 'e.g. SKU-G10',
                                        isDense: true,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                SizedBox(
                                  width: 100,
                                  child: DropdownButtonFormField<String>(
                                    value: _groups[i].status,
                                    decoration: const InputDecoration(labelText: 'Status', isDense: true),
                                    items: const [
                                      DropdownMenuItem(value: 'active', child: Text('Active')),
                                      DropdownMenuItem(value: 'inactive', child: Text('Inactive')),
                                    ],
                                    onChanged: (val) {
                                      if (val != null) setState(() => _groups[i].status = val);
                                    },
                                  ),
                                ),
                                const SizedBox(width: 4),
                                IconButton(
                                  tooltip: 'Remove group',
                                  icon: Icon(Icons.delete_outline, color: theme.colorScheme.error),
                                  onPressed: () {
                                    _groups[i].dispose();
                                    setState(() => _groups.removeAt(i));
                                  },
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            const Divider(height: 1),
                            const SizedBox(height: 12),
                            // Row 2: Units / Group, Price / Unit, Total Group Price, Avail Groups
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _groups[i].qtyCtrl,
                                    keyboardType: TextInputType.number,
                                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                                    decoration: const InputDecoration(labelText: 'Units / Group', isDense: true),
                                    onChanged: (val) {
                                      final q = max(1, int.tryParse(val.trim()) ?? 1);
                                      final u = double.tryParse(_groups[i].unitPriceCtrl.text.trim());
                                      final t = double.tryParse(_groups[i].totalPriceCtrl.text.trim());
                                      if (u != null && u > 0) {
                                        _groups[i].totalPriceCtrl.text = (u * q).toStringAsFixed(2);
                                      } else if (t != null && t > 0) {
                                        _groups[i].unitPriceCtrl.text = (t / q).toStringAsFixed(2);
                                      }
                                      final sel = _variants.firstWhereOrNull((v) => v.key == _groups[i].variantKey) ?? _variants.firstOrNull;
                                      final baseSku = sel?.skuCtrl.text.trim().isNotEmpty == true ? sel!.skuCtrl.text.trim() : 'SKU';
                                      if (_groups[i].groupSkuCtrl.text.trim().isEmpty || _groups[i].groupSkuCtrl.text.trim().startsWith(baseSku)) {
                                        var autoSku = '$baseSku-G$q';
                                        final otherSkus = _groups.asMap().entries.where((e) => e.key != i).map((e) => e.value.groupSkuCtrl.text.trim().toUpperCase()).toSet();
                                        var s = 2;
                                        while (otherSkus.contains(autoSku.toUpperCase())) {
                                          autoSku = '$baseSku-G$q-$s';
                                          s++;
                                        }
                                        _groups[i].groupSkuCtrl.text = autoSku;
                                      }
                                      setState(() {});
                                    },
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TextField(
                                    controller: _groups[i].unitPriceCtrl,
                                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                    inputFormatters: [_twoDecimalFormatter],
                                    decoration: InputDecoration(labelText: 'Price / Unit ($_currency)', isDense: true),
                                    onChanged: (val) {
                                      final u = double.tryParse(val.trim());
                                      final q = int.tryParse(_groups[i].qtyCtrl.text.trim()) ?? 1;
                                      if (u != null && q > 0) {
                                        _groups[i].totalPriceCtrl.text = (u * q).toStringAsFixed(2);
                                      }
                                    },
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TextField(
                                    controller: _groups[i].totalPriceCtrl,
                                    readOnly: true,
                                    decoration: InputDecoration(
                                      labelText: 'Total Group Price ($_currency)',
                                      isDense: true,
                                      filled: true,
                                      fillColor: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
                                      helperText: 'Auto-calculated',
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                    decoration: BoxDecoration(
                                      color: theme.colorScheme.surface,
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(color: theme.colorScheme.outlineVariant),
                                    ),
                                    child: Builder(
                                      builder: (_) {
                                        final matchedVar = _variants.firstWhereOrNull((v) => v.key == _groups[i].variantKey) ?? _variants.firstOrNull;
                                        final stock = int.tryParse(matchedVar?.qtyCtrl.text.trim() ?? '') ?? 0;
                                        final packQty = max(1, int.tryParse(_groups[i].qtyCtrl.text.trim()) ?? 1);
                                        final avail = _trackInventory ? (stock ~/ packQty) : null;
                                        return Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text('Avail. Groups', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant, fontSize: 10)),
                                            Text(
                                              avail != null ? '$avail pack${avail == 1 ? '' : 's'}' : 'Tracked stock N/A',
                                              style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.bold),
                                            ),
                                          ],
                                        );
                                      },
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),

        // 7. Zaam extras
        _sectionCard(
          context,
          title: 'Zaam extras',
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String?>(
                      value: _uomId,
                      decoration: const InputDecoration(labelText: 'Unit of measure (UOM)', isDense: true),
                      items: [
                        const DropdownMenuItem(value: null, child: Text('None')),
                        for (final u in _classifications['uom'] ?? const [])
                          DropdownMenuItem(value: u.id, child: Text(u.name)),
                      ],
                      onChanged: (v) => setState(() => _uomId = v),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<String?>(
                      value: _packSizeId,
                      decoration: const InputDecoration(labelText: 'Pack size', isDense: true),
                      items: [
                        const DropdownMenuItem(value: null, child: Text('None')),
                        for (final ps in _classifications['pack_size'] ?? const [])
                          DropdownMenuItem(value: ps.id, child: Text(ps.name)),
                      ],
                      onChanged: (v) => setState(() => _packSizeId = v),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _supplierSku,
                      decoration: const InputDecoration(labelText: 'Supplier SKU', isDense: true),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _leadTimeDays,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(labelText: 'Lead time (days)', isDense: true),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _manufacturer,
                      decoration: const InputDecoration(labelText: 'Manufacturer / Vendor', isDense: true),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _hsCode,
                      decoration: const InputDecoration(labelText: 'HS Code', isDense: true),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _countryOfOrigin,
                      decoration: const InputDecoration(labelText: 'Country of origin', isDense: true),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _isImpulse,
                onChanged: (v) => setState(() => _isImpulse = v ?? false),
                title: const Text('Impulse product'),
                subtitle: const Text('Counts toward Sales Analytics impulse mix.'),
                controlAffinity: ListTileControlAffinity.leading,
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _remarks,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Remarks', isDense: true),
              ),
            ],
          ),
        ),
        if (_channelTargets.isNotEmpty)
          _sectionCard(
            context,
            title: 'Multichannel Pricing (Channel Overrides)',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Precedence: Channel Override → Channel Rule → Base Price. Leave blank to inherit the channel rule or base price.',
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 12),
                for (var idx = 0; idx < _variants.length; idx++) ...[
                  Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      border: Border.all(color: theme.colorScheme.outlineVariant),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${_variants[idx].name.trim().isNotEmpty ? _variants[idx].name.trim() : (_variants[idx].skuCtrl.text.trim().isNotEmpty ? _variants[idx].skuCtrl.text.trim() : "Variant ${idx + 1}")} (Base: ${_variants[idx].priceCtrl.text.trim().isNotEmpty ? _variants[idx].priceCtrl.text.trim() : "0.00"})',
                          style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          children: [
                            for (final t in _channelTargets)
                              SizedBox(
                                width: 170,
                                child: TextField(
                                  controller: _ctrlForChannel(_variants[idx].key, '${t['channelKey']}'),
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  inputFormatters: [_twoDecimalFormatter],
                                  decoration: InputDecoration(
                                    labelText: '${t['label']}',
                                    hintText: 'Rule / Base',
                                    isDense: true,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );

    final sideColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Status
        _sectionCard(
          context,
          title: 'Status',
          child: DropdownButtonFormField<String>(
            value: _status,
            decoration: const InputDecoration(labelText: 'Product status'),
            items: const [
              DropdownMenuItem(value: 'active', child: Text('Active')),
              DropdownMenuItem(value: 'inactive', child: Text('Inactive')),
              DropdownMenuItem(value: 'discontinued', child: Text('Discontinued')),
            ],
            onChanged: (v) => setState(() => _status = v ?? 'active'),
          ),
        ),

        // 2. Publishing info (matches ERP sidecard)
        _sectionCard(
          context,
          title: 'Publishing',
          child: Text(
            'ERP catalogue is always the source of truth. Map this product to sales channels (Shopify, WooCommerce, B2B) from Channel mappings. POS availability follows warehouse stock.',
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ),

        // 3. Product organization
        _sectionCard(
          context,
          title: 'Product organization',
          child: Column(
            children: [
              DropdownButtonFormField<String?>(
                value: _brandId,
                decoration: const InputDecoration(labelText: 'Type / Brand'),
                items: [
                  const DropdownMenuItem(value: null, child: Text('None')),
                  for (final b in _classifications['brand'] ?? const [])
                    DropdownMenuItem(value: b.id, child: Text(b.name)),
                ],
                onChanged: (v) => setState(() => _brandId = v),
              ),
            ],
          ),
        ),

        // 4. Tax & currency
        _sectionCard(
          context,
          title: 'Tax & currency',
          child: Column(
            children: [
              DropdownButtonFormField<String>(
                value: _currency,
                decoration: const InputDecoration(labelText: 'Currency'),
                items: [
                  for (final cur in _currencies) DropdownMenuItem(value: cur, child: Text(cur)),
                ],
                onChanged: (v) => setState(() => _currency = v ?? 'GBP'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String?>(
                value: _taxCodeId,
                decoration: const InputDecoration(labelText: 'Tax Code'),
                items: [
                  for (final t in boot.taxCodes)
                    DropdownMenuItem(
                      value: t.id,
                      child: Text('${t.name} (${(t.rate * 100).toStringAsFixed(1)}%)'),
                    ),
                ],
                onChanged: (v) => setState(() => _taxCodeId = v),
              ),
            ],
          ),
        ),

        const SizedBox(height: 8),
        FilledButton.icon(
          style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
          onPressed: _saving || !online ? null : _save,
          icon: _saving
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Icon(Icons.check),
          label: Text(_saving ? 'Saving product…' : 'Save product'),
        ),
      ],
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Add Product'),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.of(context).pop(),
            child: const Text('Discard'),
          ),
          const SizedBox(width: 8),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton.icon(
              onPressed: _saving || !online ? null : _save,
              icon: _saving
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.save, size: 18),
              label: Text(_saving ? 'Saving…' : 'Save product'),
            ),
          ),
        ],
      ),
      body: !_defaultsReady
          ? const Center(child: CircularProgressIndicator())
          : LayoutBuilder(
              builder: (ctx, constraints) {
                final isWide = constraints.maxWidth >= 960;
                return SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1300),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          defaultsBanner,
                          if (_formError != null) ...[
                            Container(
                              margin: const EdgeInsets.only(bottom: 14),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.errorContainer,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                _formError!,
                                style: TextStyle(color: theme.colorScheme.onErrorContainer, fontWeight: FontWeight.w500),
                              ),
                            ),
                          ],
                          if (isWide)
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(child: mainColumn),
                                const SizedBox(width: 16),
                                SizedBox(width: 340, child: sideColumn),
                              ],
                            )
                          else ...[
                            mainColumn,
                            const SizedBox(height: 14),
                            sideColumn,
                          ],
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
    );
  }
}
