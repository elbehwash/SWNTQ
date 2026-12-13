import 'package:material_ui/material_ui.dart';
import 'package:swntq_core/swntq_core.dart';

import '../common.dart';
import 'backoffice.dart';

/// Categories and products, with variants (size), modifiers (extras), kitchen station, sold out and stock.
class MenuAdmin extends StatefulWidget {
  const MenuAdmin({super.key, required this.pos});
  final PosClient pos;
  @override
  State<MenuAdmin> createState() => _MenuAdminState();
}

class _MenuAdminState extends State<MenuAdmin> {
  String? _category; // null = all
  String _query = '';

  Future<Map<String, dynamic>> _load() async => (await widget.pos.api.get('/v1/pos/menu?archived=true') as Map).cast<String, dynamic>();

  Future<void> _changed(VoidCallback reload) async {
    reload();
    try {
      await widget.pos.refreshMenu();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) => Loader<Map<String, dynamic>>(
        load: _load,
        builder: (context, menu, reload) {
          final cats = (menu['categories'] as List).cast<Map<String, dynamic>>();
          final all = (menu['products'] as List).cast<Map<String, dynamic>>();
          final products = all.where((p) =>
              (_category == null || p['categoryId'] == _category) &&
              (_query.isEmpty || (p['name'] as String).toLowerCase().contains(_query.toLowerCase()))).toList();
          if (cats.isEmpty && all.isEmpty) {
            return EmptyState(
              icon: Icons.restaurant_menu,
              text: tr(context, 'Your menu is empty. Add a category, or start from a sample restaurant menu you can edit.',
                  'المنيو فارغ. أضف قسماً، أو ابدأ بمنيو مطعم تجريبي يمكنك تعديله.'),
              action: Wrap(spacing: 12, children: [
                FilledButton.icon(
                  icon: const Icon(Icons.auto_awesome),
                  label: Text(tr(context, 'Load sample menu', 'تحميل منيو تجريبي')),
                  onPressed: () async {
                    try {
                      await widget.pos.api.post('/v1/pos/menu/sample', {});
                      await _changed(reload);
                    } catch (e) {
                      if (context.mounted) showError(context, e);
                    }
                  },
                ),
                OutlinedButton(onPressed: () => _editCategory(context, null, reload), child: Text(tr(context, 'Add category', 'إضافة قسم'))),
              ]),
            );
          }
          return OfficePage(children: [
            SectionTitle(tr(context, 'Categories', 'الأقسام'),
                trailing: TextButton.icon(icon: const Icon(Icons.add), label: Text(tr(context, 'Category', 'قسم')), onPressed: () => _editCategory(context, null, reload))),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                ChoiceChip(label: Text(tr(context, 'All (${all.length})', 'الكل (${all.length})')), selected: _category == null, onSelected: (_) => setState(() => _category = null)),
                for (final c in cats)
                  InputChip(
                    label: Text('${c['name']} (${all.where((p) => p['categoryId'] == c['id']).length})'),
                    avatar: CircleAvatar(backgroundColor: _color(c['color'] as String?)),
                    selected: _category == c['id'],
                    onSelected: (_) => setState(() => _category = c['id'] as String),
                    onDeleted: () => _editCategory(context, c, reload),
                    deleteIcon: const Icon(Icons.edit, size: 16),
                  ),
              ]),
            ),
            SectionTitle(tr(context, 'Products', 'الأصناف'),
                trailing: FilledButton.icon(
                  icon: const Icon(Icons.add),
                  label: Text(tr(context, 'Product', 'صنف')),
                  onPressed: cats.isEmpty ? null : () => _editProduct(context, null, cats, reload),
                )),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: tr(context, 'Search products', 'ابحث عن صنف')),
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
            const SizedBox(height: 8),
            for (final p in products)
              ListTile(
                leading: CircleAvatar(
                  backgroundColor: _color(cats.where((c) => c['id'] == p['categoryId']).firstOrNull?['color'] as String?),
                  child: Text((p['name'] as String).characters.first, style: const TextStyle(color: Colors.white)),
                ),
                title: Text('${p['name']}', style: TextStyle(decoration: p['archived'] == true ? TextDecoration.lineThrough : null)),
                subtitle: Text([
                  egp(context, p['price'] as int),
                  if ((p['options'] as List).isNotEmpty) (p['options'] as List).length == 1 ? tr(context, '1 option group', 'مجموعة اختيارات') : tr(context, '${(p['options'] as List).length} option groups', '${(p['options'] as List).length} مجموعات اختيارات'),
                  _stationName(context, p['station'] as String),
                  if (p['trackStock'] == true) tr(context, 'stock ${p['stockQty']}', 'المخزون ${p['stockQty']}'),
                  if (p['online'] != true) tr(context, 'not in app', 'غير ظاهر في التطبيق'),
                  if (p['archived'] == true) tr(context, 'archived', 'مؤرشف'),
                ].join(' · ')),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text(p['available'] == true ? tr(context, 'On sale', 'متاح') : tr(context, 'Sold out', 'نفد'),
                      style: TextStyle(color: p['available'] == true ? PosColors.brand : PosColors.danger)),
                  Switch(
                    value: p['available'] == true,
                    onChanged: p['archived'] == true
                        ? null
                        : (v) async {
                            try {
                              await widget.pos.api.post('/v1/pos/products/${p['id']}/availability', {'available': v});
                              await _changed(reload);
                            } catch (e) {
                              if (context.mounted) showError(context, e);
                            }
                          },
                  ),
                ]),
                onTap: () => _editProduct(context, p, cats, reload),
              ),
            if (products.isEmpty) Padding(padding: const EdgeInsets.all(24), child: Text(tr(context, 'No products here yet.', 'لا توجد أصناف هنا بعد.'), textAlign: TextAlign.center)),
          ]);
        },
      );

  Future<void> _editCategory(BuildContext context, Map<String, dynamic>? c, VoidCallback reload) async {
    final name = TextEditingController(text: c?['name'] as String? ?? '');
    String color = c?['color'] as String? ?? _palette.first;
    bool active = c?['active'] as bool? ?? true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text(c == null ? tr(ctx, 'New category', 'قسم جديد') : tr(ctx, 'Edit category', 'تعديل القسم')),
          content: SizedBox(
            width: 380,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              TextField(controller: name, autofocus: true, decoration: InputDecoration(labelText: tr(ctx, 'Name', 'الاسم'))),
              const SizedBox(height: 16),
              Wrap(spacing: 8, children: [
                for (final p in _palette)
                  InkWell(
                    onTap: () => set(() => color = p),
                    child: CircleAvatar(radius: 16, backgroundColor: _color(p), child: color == p ? const Icon(Icons.check, color: Colors.white, size: 18) : null),
                  ),
              ]),
              if (c != null) SwitchListTile(contentPadding: EdgeInsets.zero, value: active, onChanged: (v) => set(() => active = v), title: Text(tr(ctx, 'Shown on the register', 'ظاهر في الكاشير'))),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr(ctx, 'Cancel', 'إلغاء'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr(ctx, 'Save', 'حفظ'))),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final body = {'name': name.text.trim(), 'color': color, 'sort': c?['sort'] ?? 0, 'active': active};
    try {
      if (c == null) {
        await widget.pos.api.post('/v1/pos/categories', body);
      } else {
        await widget.pos.api.put('/v1/pos/categories/${c['id']}', body);
      }
      await _changed(reload);
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  Future<void> _editProduct(BuildContext context, Map<String, dynamic>? p, List<Map<String, dynamic>> cats, VoidCallback reload) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => ProductEditor(pos: widget.pos, product: p, categories: cats, defaultCategory: _category ?? cats.first['id'] as String)),
    );
    if (saved == true) await _changed(reload);
  }
}

const _palette = ['#0B6E4F', '#C2410C', '#1D4ED8', '#7C3AED', '#BE185D', '#A16207', '#0F766E', '#475569'];

Color _color(String? hex) {
  final h = (hex ?? '#475569').replaceFirst('#', '');
  return Color(int.tryParse('FF$h', radix: 16) ?? 0xFF475569);
}

String _stationName(BuildContext c, String s) => switch (s) {
      'KITCHEN' => tr(c, 'Kitchen', 'المطبخ'),
      'BAR' => tr(c, 'Bar', 'البار'),
      _ => tr(c, 'No preparation', 'بدون تحضير'),
    };

/// Add or edit one product with its option groups.
class ProductEditor extends StatefulWidget {
  const ProductEditor({super.key, required this.pos, required this.product, required this.categories, required this.defaultCategory});
  final PosClient pos;
  final Map<String, dynamic>? product;
  final List<Map<String, dynamic>> categories;
  final String defaultCategory;
  @override
  State<ProductEditor> createState() => _ProductEditorState();
}

class _ProductEditorState extends State<ProductEditor> {
  late final p = widget.product;
  late final _name = TextEditingController(text: p?['name'] as String? ?? '');
  late final _desc = TextEditingController(text: p?['description'] as String? ?? '');
  late final _price = TextEditingController(text: p == null ? '' : Money.plain(p!['price'] as int));
  late final _sku = TextEditingController(text: p?['sku'] as String? ?? '');
  late final _stock = TextEditingController(text: '${p?['stockQty'] ?? ''}');
  late String _cat = p?['categoryId'] as String? ?? widget.defaultCategory;
  late String _station = p?['station'] as String? ?? 'KITCHEN';
  late bool _available = p?['available'] as bool? ?? true;
  late bool _online = p?['online'] as bool? ?? true;
  late bool _track = p?['trackStock'] as bool? ?? false;
  late bool _archived = p?['archived'] as bool? ?? false;
  late final List<OptionGroup> _groups = [for (final g in (p?['options'] as List? ?? [])) OptionGroup.fromJson((g as Map).cast())];
  bool _saving = false;

  Future<void> _save() async {
    final price = parseEgp(_price.text);
    if (_name.text.trim().isEmpty || price == null) {
      toast(context, tr(context, 'Enter a name and a price', 'أدخل الاسم والسعر'));
      return;
    }
    for (final g in _groups) {
      if (g.name.trim().isEmpty || g.options.isEmpty || g.options.any((o) => o.name.trim().isEmpty)) {
        toast(context, tr(context, 'Each option group needs a name and at least one named choice', 'كل مجموعة اختيارات تحتاج اسماً واختياراً واحداً على الأقل'));
        return;
      }
    }
    final body = {
      'categoryId': _cat,
      'name': _name.text.trim(),
      'description': _desc.text.trim().isEmpty ? null : _desc.text.trim(),
      'price': price,
      'sku': _sku.text.trim().isEmpty ? null : _sku.text.trim(),
      'options': [for (final g in _groups) g.toJson()],
      'station': _station,
      'available': _available,
      'online': _online,
      'trackStock': _track,
      'stockQty': _track ? int.tryParse(_stock.text) ?? 0 : null,
      'sort': p?['sort'] ?? 0,
      'archived': _archived,
    };
    setState(() => _saving = true);
    try {
      if (p == null) {
        await widget.pos.api.post('/v1/pos/products', body);
      } else {
        await widget.pos.api.put('/v1/pos/products/${p!['id']}', body);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => compactButtons(context, _page(context));

  Widget _page(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(p == null ? tr(context, 'New product', 'صنف جديد') : '${p!['name']}'),
          actions: [
            Padding(
              padding: const EdgeInsets.all(8),
              child: FilledButton(onPressed: _saving ? null : _save, child: Text(tr(context, 'Save', 'حفظ'))),
            ),
          ],
        ),
        body: OfficePage(maxWidth: 760, children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              TextField(controller: _name, decoration: InputDecoration(labelText: tr(context, 'Name', 'الاسم'))),
              const SizedBox(height: 12),
              TextField(controller: _desc, maxLines: 2, decoration: InputDecoration(labelText: tr(context, 'Description (shown in the app)', 'الوصف (يظهر في التطبيق)'))),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(child: TextField(controller: _price, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: tr(context, 'Price', 'السعر'), prefixText: 'EGP '))),
                const SizedBox(width: 12),
                Expanded(child: TextField(controller: _sku, decoration: InputDecoration(labelText: tr(context, 'Code (optional)', 'الكود (اختياري)')))),
              ]),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _cat,
                    decoration: InputDecoration(labelText: tr(context, 'Category', 'القسم')),
                    items: [for (final c in widget.categories) DropdownMenuItem(value: c['id'] as String, child: Text('${c['name']}'))],
                    onChanged: (v) => setState(() => _cat = v!),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _station,
                    decoration: InputDecoration(labelText: tr(context, 'Prepared at', 'يُحضَّر في')),
                    items: [for (final s in ['KITCHEN', 'BAR', 'NONE']) DropdownMenuItem(value: s, child: Text(_stationName(context, s)))],
                    onChanged: (v) => setState(() => _station = v!),
                  ),
                ),
              ]),
            ]),
          ),
          SwitchListTile(value: _available, onChanged: (v) => setState(() => _available = v), title: Text(tr(context, 'On sale (turn off when sold out)', 'متاح للبيع (أوقفه عند النفاد)'))),
          SwitchListTile(value: _online, onChanged: (v) => setState(() => _online = v), title: Text(tr(context, 'Customers can order it in the SWNTQ app', 'يمكن طلبه من تطبيق سونتك'))),
          SwitchListTile(value: _track, onChanged: (v) => setState(() => _track = v), title: Text(tr(context, 'Count stock', 'متابعة المخزون')),
              subtitle: Text(tr(context, 'Sold out automatically at zero', 'يصبح غير متاح تلقائياً عند الصفر'))),
          if (_track)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(controller: _stock, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: tr(context, 'In stock now', 'المتوفر الآن'))),
            ),
          SectionTitle(tr(context, 'Options', 'الاختيارات'),
              trailing: PopupMenuButton<String>(
                icon: const Icon(Icons.add),
                onSelected: (k) => setState(() => _groups.add(OptionGroup(newId().substring(0, 8), '', k == 'variant' ? 1 : 0, k == 'variant' ? 1 : 3, [OptionChoice(newId().substring(0, 8), '', 0)]))),
                itemBuilder: (c) => [
                  PopupMenuItem(value: 'variant', child: Text(tr(c, 'Variant: pick one (size, type)', 'نوع: اختيار واحد (الحجم، النوع)'))),
                  PopupMenuItem(value: 'modifier', child: Text(tr(c, 'Extras: pick any (add-ons)', 'إضافات: اختيار متعدد'))),
                ],
              )),
          if (_groups.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(tr(context, 'No options. Add a variant group such as Size (Small, Large) or extras such as Extra cheese.',
                  'لا توجد اختيارات. أضف مجموعة مثل الحجم (صغير، كبير) أو إضافات مثل جبنة زيادة.')),
            ),
          for (final g in _groups) _GroupEditor(group: g, onChanged: () => setState(() {}), onRemove: () => setState(() => _groups.remove(g))),
          if (p != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: OutlinedButton.icon(
                icon: Icon(_archived ? Icons.unarchive_outlined : Icons.archive_outlined),
                label: Text(_archived ? tr(context, 'Restore to the menu', 'إعادة إلى المنيو') : tr(context, 'Archive (remove from the menu)', 'أرشفة (إزالة من المنيو)')),
                onPressed: () {
                  setState(() => _archived = !_archived);
                  _save();
                },
              ),
            ),
        ]),
      );
}

class _GroupEditor extends StatelessWidget {
  const _GroupEditor({required this.group, required this.onChanged, required this.onRemove});
  final OptionGroup group;
  final VoidCallback onChanged;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(
                child: TextFormField(
                  initialValue: group.name,
                  decoration: InputDecoration(labelText: group.isVariant ? tr(context, 'Variant group (e.g. Size)', 'مجموعة النوع (مثلاً الحجم)') : tr(context, 'Extras group (e.g. Add-ons)', 'مجموعة الإضافات')),
                  onChanged: (v) => group.name = v,
                ),
              ),
              if (!group.isVariant) ...[
                const SizedBox(width: 12),
                SizedBox(
                  width: 110,
                  child: TextFormField(
                    initialValue: '${group.max}',
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(labelText: tr(context, 'Up to', 'حتى')),
                    onChanged: (v) => group.max = (int.tryParse(v) ?? 1).clamp(1, 20),
                  ),
                ),
              ],
              IconButton(tooltip: tr(context, 'Remove group', 'حذف المجموعة'), icon: const Icon(Icons.delete_outline), onPressed: onRemove),
            ]),
            for (var i = 0; i < group.options.length; i++)
              Row(key: ValueKey(group.options[i].id), children: [
                const SizedBox(width: 16),
                Expanded(
                  child: TextFormField(
                    initialValue: group.options[i].name,
                    decoration: InputDecoration(labelText: tr(context, 'Choice', 'الاختيار')),
                    onChanged: (v) => group.options[i] = OptionChoice(group.options[i].id, v, group.options[i].price),
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 140,
                  child: TextFormField(
                    initialValue: group.options[i].price == 0 ? '' : Money.plain(group.options[i].price),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: tr(context, 'Adds', 'يضيف'), prefixText: '+ '),
                    onChanged: (v) => group.options[i] = OptionChoice(group.options[i].id, group.options[i].name, parseEgp(v) ?? 0),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: group.options.length == 1 ? null : () {
                    group.options.removeAt(i);
                    onChanged();
                  },
                ),
              ]),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                icon: const Icon(Icons.add),
                label: Text(tr(context, 'Add choice', 'إضافة اختيار')),
                onPressed: () {
                  group.options.add(OptionChoice(newId().substring(0, 8), '', 0));
                  onChanged();
                },
              ),
            ),
          ]),
        ),
      );
}
