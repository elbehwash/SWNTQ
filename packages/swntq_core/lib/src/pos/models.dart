import 'pricing.dart';

/// Menu, floor plan and order shapes, as the backend's /v1/pos API serves them.

class OptionChoice {
  OptionChoice(this.id, this.name, this.price);
  factory OptionChoice.fromJson(Map<String, dynamic> j) => OptionChoice(j['id'] as String, j['name'] as String, j['price'] as int? ?? 0);
  final String id;
  final String name;
  final int price;
  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'price': price};
}

/// A variant group (choose exactly one, e.g. size) or a modifier group (choose up to [max], e.g. extras).
class OptionGroup {
  OptionGroup(this.id, this.name, this.min, this.max, this.options);
  factory OptionGroup.fromJson(Map<String, dynamic> j) => OptionGroup(j['id'] as String, j['name'] as String, j['min'] as int? ?? 0,
      j['max'] as int? ?? 1, [for (final o in (j['options'] as List? ?? [])) OptionChoice.fromJson((o as Map).cast())]);
  final String id;
  String name;
  int min;
  int max;
  final List<OptionChoice> options;
  bool get isVariant => min == 1 && max == 1;
  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'min': min, 'max': max, 'options': [for (final o in options) o.toJson()]};
}

class PosCategory {
  PosCategory(this.id, this.name, this.color, this.sort, this.active);
  factory PosCategory.fromJson(Map<String, dynamic> j) =>
      PosCategory(j['id'] as String, j['name'] as String, j['color'] as String?, j['sort'] as int? ?? 0, j['active'] as bool? ?? true);
  final String id;
  final String name;
  final String? color;
  final int sort;
  final bool active;
}

class PosProduct {
  PosProduct(this.json);
  final Map<String, dynamic> json;
  String get id => json['id'] as String;
  String? get categoryId => json['categoryId'] as String?;
  String get name => json['name'] as String;
  String? get description => json['description'] as String?;
  int get price => json['price'] as int;
  String get station => json['station'] as String? ?? 'KITCHEN';
  bool get available => json['available'] as bool? ?? true;
  bool get online => json['online'] as bool? ?? true;
  bool get trackStock => json['trackStock'] as bool? ?? false;
  int? get stockQty => json['stockQty'] as int?;
  bool get archived => json['archived'] as bool? ?? false;
  String? get barcode => json['barcode'] as String?;
  List<OptionGroup> get options => [for (final g in (json['options'] as List? ?? [])) OptionGroup.fromJson((g as Map).cast())];
  bool get hasOptions => (json['options'] as List? ?? []).isNotEmpty;
}

class PosMenu {
  PosMenu(this.categories, this.products);
  factory PosMenu.fromJson(Map<String, dynamic> j) => PosMenu(
        [for (final c in (j['categories'] as List? ?? [])) PosCategory.fromJson((c as Map).cast())],
        [for (final p in (j['products'] as List? ?? [])) PosProduct((p as Map).cast())],
      );
  final List<PosCategory> categories;
  final List<PosProduct> products;
  PosProduct? product(String id) => products.where((p) => p.id == id).firstOrNull;
}

/// A chosen option on a line: group id + choice id.
class Chosen {
  const Chosen(this.group, this.option);
  final String group;
  final String option;
  Map<String, dynamic> toJson() => {'group': group, 'option': option};
  @override
  bool operator ==(Object other) => other is Chosen && other.group == group && other.option == option;
  @override
  int get hashCode => Object.hash(group, option);
}

/// Unit price and label of a product with its chosen options (same rules as the server).
({int unitPrice, String label, List<Map<String, dynamic>> snapshot}) priceWithOptions(PosProduct p, List<Chosen> chosen) {
  var unit = p.price;
  final variants = <String>[];
  final snapshot = <Map<String, dynamic>>[];
  for (final g in p.options) {
    for (final c in chosen.where((c) => c.group == g.id)) {
      final o = g.options.where((o) => o.id == c.option).firstOrNull;
      if (o == null) continue;
      unit += o.price;
      snapshot.add({'group': g.id, 'groupName': g.name, 'option': o.id, 'name': o.name, 'price': o.price, 'variant': g.isVariant});
      if (g.isVariant) variants.add(o.name);
    }
  }
  return (unitPrice: unit, label: variants.isEmpty ? p.name : '${p.name} (${variants.join(', ')})', snapshot: snapshot);
}

/// A line on the device's copy of an order.
class DraftLine {
  DraftLine({required this.id, required this.productId, required this.name, required this.unitPrice, this.qty = 1,
      this.options = const [], this.optionLabels = const [], this.note, this.discountBps = 0, this.sentQty = 0, this.voided = false,
      this.station = 'KITCHEN', this.refundedQty = 0});
  final String id;
  final String productId;
  String name;
  int unitPrice;
  int qty;
  List<Chosen> options;
  List<String> optionLabels;
  String? note;
  int discountBps;
  int sentQty;
  int refundedQty;
  bool voided;
  String station;

  int get total => PosPricing.lineTotal(unitPrice, qty, discountBps);
  bool get unsent => qty > sentQty;

  Map<String, dynamic> toInput() => {
        'id': id, 'productId': productId, 'qty': qty, 'options': [for (final o in options) o.toJson()],
        if (note != null && note!.isNotEmpty) 'note': note, 'discountBps': discountBps,
      };

  factory DraftLine.fromJson(Map<String, dynamic> j) {
    final opts = [for (final o in (j['options'] as List? ?? [])) (o as Map).cast<String, dynamic>()];
    return DraftLine(
      id: j['id'] as String, productId: j['productId'] as String, name: j['name'] as String, unitPrice: j['unitPrice'] as int,
      qty: j['qty'] as int, options: [for (final o in opts) Chosen(o['group'] as String, o['option'] as String)],
      optionLabels: [for (final o in opts) if (o['variant'] != true) o['name'] as String],
      note: j['note'] as String?, discountBps: j['discountBps'] as int? ?? 0, sentQty: j['sentQty'] as int? ?? 0,
      voided: j['voided'] as bool? ?? false, station: j['station'] as String? ?? 'KITCHEN', refundedQty: j['refundedQty'] as int? ?? 0,
    );
  }
}

/// The device's copy of an order: edited locally, priced locally, saved to the server (or queued when offline).
class OrderDraft {
  OrderDraft({required this.id, this.service = 'DINE_IN', this.tableId, this.tableName, this.guests, this.note, this.discountBps = 0,
      List<DraftLine>? lines, this.server}) : lines = lines ?? [];
  final String id;
  String service;
  String? tableId;
  String? tableName;
  int? guests;
  String? note;
  int discountBps;
  final List<DraftLine> lines;
  /// The last copy the server returned (status, payments, receipt number); null while only local.
  Map<String, dynamic>? server;

  List<DraftLine> get live => lines.where((l) => !l.voided).toList();
  String get status => server?['status'] as String? ?? 'DRAFT';
  int get paid => server?['paid'] as int? ?? 0;
  int get number => server?['number'] as int? ?? 0;
  bool get hasUnsent => live.any((l) => l.unsent && l.station != 'NONE');
  PosTotals totals(PosTaxRules r) => PosPricing.totals([for (final l in live) l.total], discountBps, service == 'DINE_IN', r);

  Map<String, dynamic> toInput({Map<String, dynamic>? approval}) => {
        'service': service, if (tableId != null) 'tableId': tableId, if (guests != null) 'guests': guests,
        if (note != null && note!.isNotEmpty) 'note': note, 'discountBps': discountBps,
        'lines': [for (final l in live) l.toInput()],
        'approval': ?approval,
      };

  factory OrderDraft.fromJson(Map<String, dynamic> j) => OrderDraft(
        id: j['id'] as String, service: j['service'] as String, tableId: j['tableId'] as String?, tableName: j['tableName'] as String?,
        guests: j['guests'] as int?, note: j['note'] as String?, discountBps: j['discountBps'] as int? ?? 0,
        lines: [for (final l in (j['lines'] as List? ?? [])) DraftLine.fromJson((l as Map).cast())], server: j,
      );
}
