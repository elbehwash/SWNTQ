import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../money.dart';
import '../strings.dart';
import 'models.dart';

/// Pick variants and extras, a kitchen note and the quantity for one product. Used by the register and the customer app.
/// Pops with a [DraftLine].
class OptionsSheet extends StatefulWidget {
  const OptionsSheet({super.key, required this.product, this.forCustomer = false});
  final PosProduct product;
  final bool forCustomer;
  @override
  State<OptionsSheet> createState() => _OptionsSheetState();
}

class _OptionsSheetState extends State<OptionsSheet> {
  final Map<String, Set<String>> _picked = {};
  int _qty = 1;
  final _note = TextEditingController();

  @override
  void initState() {
    super.initState();
    for (final g in widget.product.options) {
      _picked[g.id] = g.isVariant ? {g.options.first.id} : {};
    }
  }

  List<Chosen> get _chosen => [for (final e in _picked.entries) for (final o in e.value) Chosen(e.key, o)];
  bool get _valid => widget.product.options.every((g) => (_picked[g.id]!.length >= g.min) && (_picked[g.id]!.length <= g.max));

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    final priced = priceWithOptions(p, _chosen);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 20), children: [
          Text(p.name, style: Theme.of(context).textTheme.headlineSmall),
          if (p.description != null) Text(p.description!),
          for (final g in p.options) ...[
            const SizedBox(height: 16),
            Text(g.isVariant ? g.name : '${g.name} · ${tr(context, 'up to ${g.max}', 'حتى ${g.max}')}', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final o in g.options)
                FilterChip(
                  showCheckmark: !g.isVariant,
                  selected: _picked[g.id]!.contains(o.id),
                  label: Text(o.price > 0 ? '${o.name}  +${Money.format(o.price, locale: S.of(context).lang)}' : o.name),
                  onSelected: (on) => setState(() {
                    final set = _picked[g.id]!;
                    if (g.isVariant) {
                      set..clear()..add(o.id);
                    } else if (on && set.length < g.max) {
                      set.add(o.id);
                    } else if (!on) {
                      set.remove(o.id);
                    }
                  }),
                ),
            ]),
          ],
          const SizedBox(height: 16),
          TextField(controller: _note, maxLength: 200, decoration: InputDecoration(labelText: widget.forCustomer ? tr(context, 'Special request (e.g. no onions)', 'طلب خاص (مثلاً بدون بصل)') : tr(context, 'Note for the kitchen', 'ملاحظة للمطبخ'), isDense: true)),
          Row(children: [
            IconButton.outlined(onPressed: _qty > 1 ? () => setState(() => _qty--) : null, icon: const Icon(Icons.remove)),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text('$_qty', style: Theme.of(context).textTheme.headlineSmall)),
            IconButton.outlined(onPressed: () => setState(() => _qty++), icon: const Icon(Icons.add)),
            const SizedBox(width: 16),
            Expanded(
              child: FilledButton(
                onPressed: _valid
                    ? () => Navigator.pop(context, DraftLine(
                          id: const Uuid().v4(), productId: p.id, name: priced.label, unitPrice: priced.unitPrice, qty: _qty, options: _chosen,
                          optionLabels: [for (final s in priced.snapshot) if (s['variant'] != true) s['name'] as String],
                          note: _note.text.trim().isEmpty ? null : _note.text.trim(), station: p.station,
                        ))
                    : null,
                child: Text('${tr(context, 'Add', 'أضف')}  ${Money.format(priced.unitPrice * _qty, locale: S.of(context).lang)}'),
              ),
            ),
          ]),
        ]),
      ),
    );
  }
}

