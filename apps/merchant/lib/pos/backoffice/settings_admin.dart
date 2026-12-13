import 'package:material_ui/material_ui.dart';
import 'package:swntq_core/swntq_core.dart';

import '../common.dart';
import 'backoffice.dart';

/// Tax, service charge, discount approval, business day, online ordering with opening hours, receipt text.
class SettingsAdmin extends StatelessWidget {
  const SettingsAdmin({super.key, required this.pos});
  final PosClient pos;
  @override
  Widget build(BuildContext context) => Loader<Map<String, dynamic>>(
        load: () async => (await pos.api.get('/v1/pos/settings') as Map).cast<String, dynamic>(),
        builder: (context, s, reload) => _SettingsForm(pos: pos, initial: s),
      );
}

class _SettingsForm extends StatefulWidget {
  const _SettingsForm({required this.pos, required this.initial});
  final PosClient pos;
  final Map<String, dynamic> initial;
  @override
  State<_SettingsForm> createState() => _SettingsFormState();
}

String _pct(int bps) => bps % 100 == 0 ? '${bps ~/ 100}' : (bps / 100).toStringAsFixed(2);
int? _bps(String s) {
  final v = double.tryParse(s.trim());
  return v == null || v < 0 || v > 100 ? null : (v * 100).round();
}

class _SettingsFormState extends State<_SettingsForm> {
  late final s = widget.initial;
  late bool _inclTax = s['pricesIncludeTax'] as bool? ?? true;
  late final _tax = TextEditingController(text: _pct(s['taxBps'] as int? ?? 1400));
  late final _service = TextEditingController(text: _pct(s['serviceBps'] as int? ?? 0));
  late final _discount = TextEditingController(text: _pct(s['discountApprovalBps'] as int? ?? 1000));
  late int _dayStart = s['dayStartHour'] as int? ?? 4;
  late bool _online = s['onlineOrdering'] as bool? ?? false;
  late int _accept = s['acceptMinutes'] as int? ?? 5;
  late final Map<String, List<String>> _hours = {
    for (final e in ((s['openingHours'] as Map?) ?? {}).entries) '${e.key}': [for (final v in e.value as List) '$v'],
  };
  late final _header = TextEditingController(text: s['receiptHeader'] as String? ?? '');
  late final _footer = TextEditingController(text: s['receiptFooter'] as String? ?? '');
  late final _taxNo = TextEditingController(text: s['taxRegistrationNo'] as String? ?? '');
  bool _saving = false;

  List<String> _days(BuildContext c) => S.of(c).lang == 'ar'
      ? ['الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد']
      : ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

  Future<void> _save() async {
    final tax = _bps(_tax.text), service = _bps(_service.text), discount = _bps(_discount.text);
    if (tax == null || service == null || discount == null) {
      toast(context, tr(context, 'Percentages must be between 0 and 100', 'النسب يجب أن تكون بين ٠ و ١٠٠'));
      return;
    }
    final body = {
      'pricesIncludeTax': _inclTax,
      'taxBps': tax,
      'serviceBps': service,
      'discountApprovalBps': discount,
      'dayStartHour': _dayStart,
      'onlineOrdering': _online,
      'acceptMinutes': _accept,
      'openingHours': _hours,
      'receiptHeader': _header.text.trim().isEmpty ? null : _header.text.trim(),
      'receiptFooter': _footer.text.trim().isEmpty ? null : _footer.text.trim(),
      'taxRegistrationNo': _taxNo.text.trim().isEmpty ? null : _taxNo.text.trim(),
    };
    setState(() => _saving = true);
    await withApproval(context, widget.pos, (_) async {
      await widget.pos.api.put('/v1/pos/settings', body);
      await widget.pos.refreshMe();
      if (mounted) toast(context, tr(context, 'Settings saved', 'تم حفظ الإعدادات'));
      return true;
    });
    if (mounted) setState(() => _saving = false);
  }

  Future<String?> _pickTime(String current) async {
    final p = current.split(':');
    final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: int.parse(p[0]), minute: int.parse(p[1])));
    if (t == null) return null;
    return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final days = _days(context);
    return OfficePage(maxWidth: 820, children: [
      SectionTitle(tr(context, 'Prices and tax', 'الأسعار والضريبة'),
          trailing: FilledButton(onPressed: _saving ? null : _save, child: Text(tr(context, 'Save', 'حفظ')))),
      SwitchListTile(
        value: _inclTax,
        onChanged: (v) => setState(() => _inclTax = v),
        title: Text(tr(context, 'Menu prices include VAT', 'أسعار المنيو شاملة ضريبة القيمة المضافة')),
        subtitle: Text(tr(context, 'Usual for restaurants in Egypt. Turn off to add VAT on top.', 'المعتاد في مطاعم مصر. أوقفه لإضافة الضريبة على السعر.')),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(children: [
          Expanded(child: TextField(controller: _tax, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: tr(context, 'VAT', 'الضريبة'), suffixText: '%'))),
          const SizedBox(width: 12),
          Expanded(child: TextField(controller: _service, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: tr(context, 'Service (dine-in)', 'الخدمة (داخل المطعم)'), suffixText: '%'))),
          const SizedBox(width: 12),
          Expanded(child: TextField(controller: _discount, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: tr(context, 'Discounts above this need a manager', 'خصم أعلى من هذا يحتاج مديراً'), suffixText: '%'))),
        ]),
      ),
      ListTile(
        title: Text(tr(context, 'Business day starts at', 'يبدأ يوم العمل الساعة')),
        subtitle: Text(tr(context, 'Sales after midnight count for the day before until this hour.', 'المبيعات بعد منتصف الليل تُحسب لليوم السابق حتى هذه الساعة.')),
        trailing: DropdownButton<int>(
          value: _dayStart,
          items: [for (var h = 0; h <= 8; h++) DropdownMenuItem(value: h, child: Text('${h.toString().padLeft(2, '0')}:00'))],
          onChanged: (v) => setState(() => _dayStart = v!),
        ),
      ),
      SectionTitle(tr(context, 'Ordering from the SWNTQ app', 'الطلب من تطبيق سونتك')),
      SwitchListTile(
        value: _online,
        onChanged: (v) => setState(() {
          _online = v;
          // First time on: open every day, all day; the owner narrows it down below.
          if (v && _hours.isEmpty) {
            for (var d = 1; d <= 7; d++) {
              _hours['$d'] = ['00:00', '23:59'];
            }
          }
        }),
        title: Text(tr(context, 'Take orders from the app', 'استقبال الطلبات من التطبيق')),
        subtitle: Text(tr(context, 'Customers see your menu, order for pickup or from a table QR, and pay with SWNTQ.', 'يرى العملاء المنيو ويطلبون للاستلام أو من كود الطاولة ويدفعون بسونتك.')),
      ),
      ListTile(
        enabled: _online,
        title: Text(tr(context, 'Accept new orders within', 'اقبل الطلبات الجديدة خلال')),
        subtitle: Text(tr(context, 'If nobody accepts in time, the order is cancelled and the customer is refunded.', 'إذا لم يُقبل الطلب في الوقت يُلغى ويُرد المبلغ للعميل.')),
        trailing: DropdownButton<int>(
          value: _accept,
          items: [for (final m in [2, 3, 5, 10, 15]) DropdownMenuItem(value: m, child: Text(tr(context, '$m min', '$m دقيقة')))],
          onChanged: _online ? (v) => setState(() => _accept = v!) : null,
        ),
      ),
      for (var d = 1; d <= 7; d++)
        ListTile(
          enabled: _online,
          dense: true,
          leading: Checkbox(
            value: _hours.containsKey('$d'),
            onChanged: !_online ? null : (v) => setState(() => v == true ? _hours['$d'] = ['00:00', '23:59'] : _hours.remove('$d')),
          ),
          title: Text(days[d - 1]),
          trailing: !_hours.containsKey('$d')
              ? Text(tr(context, 'Closed', 'مغلق'))
              : Row(mainAxisSize: MainAxisSize.min, children: [
                  for (var i = 0; i < 2; i++) ...[
                    if (i == 1) const Text('–'),
                    TextButton(
                      onPressed: !_online ? null : () async {
                        final t = await _pickTime(_hours['$d']![i]);
                        if (t != null) setState(() => _hours['$d']![i] = t);
                      },
                      child: Text(_hours['$d']![i]),
                    ),
                  ],
                ]),
        ),
      SectionTitle(tr(context, 'Receipt', 'الإيصال')),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(children: [
          TextField(controller: _header, maxLines: 2, decoration: InputDecoration(labelText: tr(context, 'Header (address, phone)', 'الرأس (العنوان، الهاتف)'))),
          const SizedBox(height: 12),
          TextField(controller: _footer, maxLines: 2, decoration: InputDecoration(labelText: tr(context, 'Footer (thank-you note)', 'التذييل (رسالة شكر)'))),
          const SizedBox(height: 12),
          TextField(controller: _taxNo, decoration: InputDecoration(labelText: tr(context, 'Tax registration number', 'رقم التسجيل الضريبي'))),
        ]),
      ),
    ]);
  }
}
