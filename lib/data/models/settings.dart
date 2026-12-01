enum CardProviderType { external, sumupSolo, sumupBluetooth }

extension CardProviderTypeX on CardProviderType {
  String get label => switch (this) {
        CardProviderType.external => 'Standalone terminal (confirm on till)',
        CardProviderType.sumupSolo => 'SumUp Solo (Cloud API)',
        CardProviderType.sumupBluetooth => 'SumUp Bluetooth (native SDK)',
      };
}

enum PrinterType { none, system, network, usb, bluetooth }

extension PrinterTypeX on PrinterType {
  String get label => switch (this) {
        PrinterType.none => 'No printer',
        PrinterType.system => 'System print dialog / PDF',
        PrinterType.network => 'Network ESC/POS printer (LAN)',
        PrinterType.usb => 'USB ESC/POS printer (Chrome)',
        PrinterType.bluetooth => 'Bluetooth ESC/POS printer',
      };
}

enum ReceiptDefault { ask, print, email, none }

/// Per-device till settings, mirroring the Goodtill/SumUp POS settings screen.
/// Non-secret settings are also pushed to the register profile on the server.
class PosSettings {
  const PosSettings({
    this.cashEnabled = true,
    this.cashPrompt = false,
    this.cardEnabled = true,
    this.cardPrompt = true,
    this.otherEnabled = true,
    this.cardProvider = CardProviderType.external,
    this.sumupApiKey = '',
    this.sumupMerchantCode = '',
    this.sumupReaderId = '',
    this.eatInTakeAway = false,
    this.floatAfterClose = false,
    this.allergenPopup = false,
    this.outOfStockPrompt = true,
    this.sellBeyondStock = false,
    this.qrAfterOrder = false,
    this.tableQrButton = false,
    this.tableTimers = true,
    this.receiptPrompt = true,
    this.receiptDefault = ReceiptDefault.ask,
    this.autoPrintReceipts = true,
    this.pricesIncludeTax = true,
    this.vatEnabled = true,
    this.vatRate = 0.2,
    this.vatTaxCodeId = '',
    this.tipsEnabled = false,
    this.maxCashierDiscountPercent = 10,
    this.autoLockSeconds = 0,
    this.printerType = PrinterType.usb,
    this.printerHost = '',
    this.printerPort = 9100,
    this.usbVendorId = 0,
    this.usbProductId = 0,
    this.paperWidth = 80,
    this.openDrawerOnCash = true,
    this.drawerKickMethod = 0,
    this.receiptFooter = 'Thank you for shopping with us!',
    this.themeMode = 'system',
    this.gridColumns = 0,
    this.showProductImages = true,
    this.soundOnScan = true,
    this.socketCaptureEnabled = false,
    this.socketAppId = 'web:epos.zaamaitech.co.uk',
    this.socketDeveloperId = '',
    this.socketAppKey = '',
    this.customerDisplayYoutubeUrl = '',
  });

  final bool cashEnabled;
  final bool cashPrompt;
  final bool cardEnabled;
  final bool cardPrompt;
  final bool otherEnabled;
  final CardProviderType cardProvider;
  final String sumupApiKey;
  final String sumupMerchantCode;
  final String sumupReaderId;

  final bool eatInTakeAway;
  final bool floatAfterClose;
  final bool allergenPopup;
  final bool outOfStockPrompt;

  /// When false the cart never holds more units than the register's stock.
  final bool sellBeyondStock;
  final bool qrAfterOrder;
  final bool tableQrButton;
  final bool tableTimers;
  final bool receiptPrompt;
  final ReceiptDefault receiptDefault;

  /// After a sale completes, print the receipt without waiting for the Print button.
  final bool autoPrintReceipts;
  final bool pricesIncludeTax;

  /// Till default for new sales. Off = 0% VAT. On with [vatRate] applies that rate to every line.
  final bool vatEnabled;

  /// Fraction (`0.05` = 5%). Null means keep each product's own VAT while VAT is on.
  final double? vatRate;
  final String vatTaxCodeId;

  final bool tipsEnabled;
  final int maxCashierDiscountPercent;
  final int autoLockSeconds;

  final PrinterType printerType;
  final String printerHost;
  final int printerPort;

  /// Last paired WebUSB printer (0 = unset). Used to prefer auto-reconnect.
  final int usbVendorId;
  final int usbProductId;
  final int paperWidth;
  final bool openDrawerOnCash;

  /// Index into `DrawerKickMethod` (0 = automatic / send all commands).
  final int drawerKickMethod;
  final String receiptFooter;

  final String themeMode;

  /// 0 = automatic by screen width.
  final int gridColumns;
  final bool showProductImages;
  final bool soundOnScan;

  /// Socket Mobile Application mode (CaptureJS + Companion). Basic/HID mode needs no setup.
  final bool socketCaptureEnabled;

  /// CaptureJS credentials from the Socket Mobile developer portal; the AppKey is bound to [socketAppId].
  final String socketAppId;
  final String socketDeveloperId;
  final String socketAppKey;

  /// YouTube watch/embed URL (or video id) for the customer-facing marketing screen.
  final String customerDisplayYoutubeUrl;

  PosSettings copyWith({
    bool? cashEnabled,
    bool? cashPrompt,
    bool? cardEnabled,
    bool? cardPrompt,
    bool? otherEnabled,
    CardProviderType? cardProvider,
    String? sumupApiKey,
    String? sumupMerchantCode,
    String? sumupReaderId,
    bool? eatInTakeAway,
    bool? floatAfterClose,
    bool? allergenPopup,
    bool? outOfStockPrompt,
    bool? sellBeyondStock,
    bool? qrAfterOrder,
    bool? tableQrButton,
    bool? tableTimers,
    bool? receiptPrompt,
    ReceiptDefault? receiptDefault,
    bool? autoPrintReceipts,
    bool? pricesIncludeTax,
    bool? vatEnabled,
    double? vatRate,
    bool clearVatRate = false,
    String? vatTaxCodeId,
    bool? tipsEnabled,
    int? maxCashierDiscountPercent,
    int? autoLockSeconds,
    PrinterType? printerType,
    String? printerHost,
    int? printerPort,
    int? usbVendorId,
    int? usbProductId,
    int? paperWidth,
    bool? openDrawerOnCash,
    int? drawerKickMethod,
    String? receiptFooter,
    String? themeMode,
    int? gridColumns,
    bool? showProductImages,
    bool? soundOnScan,
    bool? socketCaptureEnabled,
    String? socketAppId,
    String? socketDeveloperId,
    String? socketAppKey,
    String? customerDisplayYoutubeUrl,
  }) =>
      PosSettings(
        cashEnabled: cashEnabled ?? this.cashEnabled,
        cashPrompt: cashPrompt ?? this.cashPrompt,
        cardEnabled: cardEnabled ?? this.cardEnabled,
        cardPrompt: cardPrompt ?? this.cardPrompt,
        otherEnabled: otherEnabled ?? this.otherEnabled,
        cardProvider: cardProvider ?? this.cardProvider,
        sumupApiKey: sumupApiKey ?? this.sumupApiKey,
        sumupMerchantCode: sumupMerchantCode ?? this.sumupMerchantCode,
        sumupReaderId: sumupReaderId ?? this.sumupReaderId,
        eatInTakeAway: eatInTakeAway ?? this.eatInTakeAway,
        floatAfterClose: floatAfterClose ?? this.floatAfterClose,
        allergenPopup: allergenPopup ?? this.allergenPopup,
        outOfStockPrompt: outOfStockPrompt ?? this.outOfStockPrompt,
        sellBeyondStock: sellBeyondStock ?? this.sellBeyondStock,
        qrAfterOrder: qrAfterOrder ?? this.qrAfterOrder,
        tableQrButton: tableQrButton ?? this.tableQrButton,
        tableTimers: tableTimers ?? this.tableTimers,
        receiptPrompt: receiptPrompt ?? this.receiptPrompt,
        receiptDefault: receiptDefault ?? this.receiptDefault,
        autoPrintReceipts: autoPrintReceipts ?? this.autoPrintReceipts,
        pricesIncludeTax: pricesIncludeTax ?? this.pricesIncludeTax,
        vatEnabled: vatEnabled ?? this.vatEnabled,
        vatRate: clearVatRate ? null : (vatRate ?? this.vatRate),
        vatTaxCodeId: vatTaxCodeId ?? this.vatTaxCodeId,
        tipsEnabled: tipsEnabled ?? this.tipsEnabled,
        maxCashierDiscountPercent: maxCashierDiscountPercent ?? this.maxCashierDiscountPercent,
        autoLockSeconds: autoLockSeconds ?? this.autoLockSeconds,
        printerType: printerType ?? this.printerType,
        printerHost: printerHost ?? this.printerHost,
        printerPort: printerPort ?? this.printerPort,
        usbVendorId: usbVendorId ?? this.usbVendorId,
        usbProductId: usbProductId ?? this.usbProductId,
        paperWidth: paperWidth ?? this.paperWidth,
        openDrawerOnCash: openDrawerOnCash ?? this.openDrawerOnCash,
        drawerKickMethod: drawerKickMethod ?? this.drawerKickMethod,
        receiptFooter: receiptFooter ?? this.receiptFooter,
        themeMode: themeMode ?? this.themeMode,
        gridColumns: gridColumns ?? this.gridColumns,
        showProductImages: showProductImages ?? this.showProductImages,
        soundOnScan: soundOnScan ?? this.soundOnScan,
        socketCaptureEnabled: socketCaptureEnabled ?? this.socketCaptureEnabled,
        socketAppId: socketAppId ?? this.socketAppId,
        socketDeveloperId: socketDeveloperId ?? this.socketDeveloperId,
        socketAppKey: socketAppKey ?? this.socketAppKey,
        customerDisplayYoutubeUrl: customerDisplayYoutubeUrl ?? this.customerDisplayYoutubeUrl,
      );

  Map<String, dynamic> toJson({bool includeSecrets = true}) => {
        'cashEnabled': cashEnabled,
        'cashPrompt': cashPrompt,
        'cardEnabled': cardEnabled,
        'cardPrompt': cardPrompt,
        'otherEnabled': otherEnabled,
        'cardProvider': cardProvider.name,
        if (includeSecrets) 'sumupApiKey': sumupApiKey,
        'sumupMerchantCode': sumupMerchantCode,
        'sumupReaderId': sumupReaderId,
        'eatInTakeAway': eatInTakeAway,
        'floatAfterClose': floatAfterClose,
        'allergenPopup': allergenPopup,
        'outOfStockPrompt': outOfStockPrompt,
        'sellBeyondStock': sellBeyondStock,
        'qrAfterOrder': qrAfterOrder,
        'tableQrButton': tableQrButton,
        'tableTimers': tableTimers,
        'receiptPrompt': receiptPrompt,
        'receiptDefault': receiptDefault.name,
        'autoPrintReceipts': autoPrintReceipts,
        'pricesIncludeTax': pricesIncludeTax,
        'vatEnabled': vatEnabled,
        'vatRate': vatRate,
        'vatTaxCodeId': vatTaxCodeId,
        'tipsEnabled': tipsEnabled,
        'maxCashierDiscountPercent': maxCashierDiscountPercent,
        'autoLockSeconds': autoLockSeconds,
        'printerType': printerType.name,
        'printerHost': printerHost,
        'printerPort': printerPort,
        'usbVendorId': usbVendorId,
        'usbProductId': usbProductId,
        'paperWidth': paperWidth,
        'openDrawerOnCash': openDrawerOnCash,
        'drawerKickMethod': drawerKickMethod,
        'receiptFooter': receiptFooter,
        'themeMode': themeMode,
        'gridColumns': gridColumns,
        'showProductImages': showProductImages,
        'soundOnScan': soundOnScan,
        'socketCaptureEnabled': socketCaptureEnabled,
        'socketAppId': socketAppId,
        'socketDeveloperId': socketDeveloperId,
        'socketAppKey': socketAppKey,
        'customerDisplayYoutubeUrl': customerDisplayYoutubeUrl,
      };

  factory PosSettings.fromJson(Map<String, dynamic> j) {
    const d = PosSettings();
    bool b(String k, bool def) => j[k] is bool ? j[k] as bool : def;
    int i(String k, int def) => j[k] is num ? (j[k] as num).toInt() : def;
    String s(String k, String def) => j[k] is String ? j[k] as String : def;
    return PosSettings(
      cashEnabled: b('cashEnabled', d.cashEnabled),
      cashPrompt: b('cashPrompt', d.cashPrompt),
      cardEnabled: b('cardEnabled', d.cardEnabled),
      cardPrompt: b('cardPrompt', d.cardPrompt),
      otherEnabled: b('otherEnabled', d.otherEnabled),
      cardProvider: CardProviderType.values.firstWhere((v) => v.name == j['cardProvider'], orElse: () => d.cardProvider),
      sumupApiKey: s('sumupApiKey', d.sumupApiKey),
      sumupMerchantCode: s('sumupMerchantCode', d.sumupMerchantCode),
      sumupReaderId: s('sumupReaderId', d.sumupReaderId),
      eatInTakeAway: b('eatInTakeAway', d.eatInTakeAway),
      floatAfterClose: b('floatAfterClose', d.floatAfterClose),
      allergenPopup: b('allergenPopup', d.allergenPopup),
      outOfStockPrompt: b('outOfStockPrompt', d.outOfStockPrompt),
      sellBeyondStock: b('sellBeyondStock', d.sellBeyondStock),
      qrAfterOrder: b('qrAfterOrder', d.qrAfterOrder),
      tableQrButton: b('tableQrButton', d.tableQrButton),
      tableTimers: b('tableTimers', d.tableTimers),
      receiptPrompt: b('receiptPrompt', d.receiptPrompt),
      receiptDefault: ReceiptDefault.values.firstWhere((v) => v.name == j['receiptDefault'], orElse: () => d.receiptDefault),
      autoPrintReceipts: b('autoPrintReceipts', d.autoPrintReceipts),
      pricesIncludeTax: b('pricesIncludeTax', d.pricesIncludeTax),
      vatEnabled: b('vatEnabled', d.vatEnabled),
      vatRate: j['vatRate'] is num ? (j['vatRate'] as num).toDouble() : d.vatRate,
      vatTaxCodeId: s('vatTaxCodeId', d.vatTaxCodeId),
      tipsEnabled: b('tipsEnabled', d.tipsEnabled),
      maxCashierDiscountPercent: i('maxCashierDiscountPercent', d.maxCashierDiscountPercent),
      autoLockSeconds: i('autoLockSeconds', d.autoLockSeconds),
      printerType: PrinterType.values.firstWhere((v) => v.name == j['printerType'], orElse: () => d.printerType),
      printerHost: s('printerHost', d.printerHost),
      printerPort: i('printerPort', d.printerPort),
      usbVendorId: i('usbVendorId', d.usbVendorId),
      usbProductId: i('usbProductId', d.usbProductId),
      paperWidth: i('paperWidth', d.paperWidth),
      openDrawerOnCash: b('openDrawerOnCash', d.openDrawerOnCash),
      drawerKickMethod: i('drawerKickMethod', d.drawerKickMethod),
      receiptFooter: s('receiptFooter', d.receiptFooter),
      themeMode: s('themeMode', d.themeMode),
      gridColumns: i('gridColumns', d.gridColumns),
      showProductImages: b('showProductImages', d.showProductImages),
      soundOnScan: b('soundOnScan', d.soundOnScan),
      socketCaptureEnabled: b('socketCaptureEnabled', d.socketCaptureEnabled),
      socketAppId: s('socketAppId', d.socketAppId),
      socketDeveloperId: s('socketDeveloperId', d.socketDeveloperId),
      socketAppKey: s('socketAppKey', d.socketAppKey),
      customerDisplayYoutubeUrl: s('customerDisplayYoutubeUrl', d.customerDisplayYoutubeUrl),
    );
  }
}
