import 'package:material_ui/material_ui.dart';
import 'package:swntq_core/swntq_core.dart';
import 'package:uuid/uuid.dart';

class TopUpScreen extends StatefulWidget {
  const TopUpScreen({super.key, required this.api});
  final ApiClient api;

  @override
  State<TopUpScreen> createState() => _TopUpScreenState();
}

class _TopUpScreenState extends State<TopUpScreen> {
  final _amount = TextEditingController();
  String _method = 'POST_OFFICE_CASH';
  bool _busy = false;
  // One key per top-up attempt: pressing again after a network error cannot top up twice.
  String _key = const Uuid().v4();

  Future<void> _submit() async {
    final s = S.of(context);
    final amount = Money.parse(_amount.text);
    if (amount == null || amount <= 0) return;
    setState(() => _busy = true);
    try {
      final r = await widget.api.signedPost('/v1/wallet/topups', {'amount': amount, 'method': _method},
          idempotencyKey: _key) as Map<String, dynamic>;
      if (!mounted) return;
      final status = r['status'] as String;
      final msg = switch (status) {
        'COMPLETED' => s.t('topup.done'),
        'PENDING' => s.t('topup.pending'),
        _ => '${s.t('topup.failed')}: ${r['failureReason'] ?? ''}',
      };
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      if (status == 'FAILED') {
        _key = const Uuid().v4(); // a declined attempt is final; a new attempt gets a new key
      } else {
        Navigator.of(context).pop();
      }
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
      appBar: AppBar(title: Text(s.t('topup.title'))),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          TextField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: s.t('topup.amount')),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: _method,
            decoration: InputDecoration(labelText: s.t('topup.method')),
            items: [
              for (final m in ['POST_OFFICE_CASH', 'CARD', 'BANK_TRANSFER'])
                DropdownMenuItem(value: m, child: Text(s.t('topup.$m'))),
            ],
            onChanged: (v) => setState(() => _method = v!),
          ),
          const SizedBox(height: 24),
          FilledButton(onPressed: _busy ? null : _submit, child: Text(s.t('wallet.topup'))),
          if (_busy) const Padding(padding: EdgeInsets.only(top: 16), child: LinearProgressIndicator()),
        ],
      ),
    );
  }
}
