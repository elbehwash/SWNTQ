import 'package:material_ui/material_ui.dart';
import 'package:swntq_core/swntq_core.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key, required this.api, required this.onDone});
  final ApiClient api;
  final VoidCallback onDone;

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _name = TextEditingController();
  final _iban = TextEditingController();
  String _category = 'RESTAURANT';
  bool _busy = false;

  Future<void> _submit() async {
    if (_name.text.trim().isEmpty) return;
    setState(() => _busy = true);
    try {
      await widget.api.post('/v1/merchant', {
        'name': _name.text.trim(),
        'category': _category,
        if (_iban.text.trim().isNotEmpty) 'payoutIban': _iban.text.trim().replaceAll(' ', ''),
      });
      widget.onDone();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.t('merchant.register'))),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          TextField(controller: _name, decoration: InputDecoration(labelText: s.t('merchant.name'))),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: _category,
            decoration: InputDecoration(labelText: s.t('merchant.category')),
            items: [
              for (final c in ['RESTAURANT', 'CAFE', 'GROCERY', 'PHARMACY', 'RETAIL', 'SERVICES', 'OTHER'])
                DropdownMenuItem(value: c, child: Text(s.t('cat.$c'))),
            ],
            onChanged: (v) => setState(() => _category = v!),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _iban,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(labelText: s.t('merchant.iban'), hintText: 'EG..'),
          ),
          const SizedBox(height: 24),
          FilledButton(onPressed: _busy ? null : _submit, child: Text(s.t('common.continue'))),
        ],
      ),
    );
  }
}
