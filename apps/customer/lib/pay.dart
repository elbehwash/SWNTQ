import 'package:material_ui/material_ui.dart';
import 'package:swntq_core/swntq_core.dart';
import 'package:uuid/uuid.dart';

/// Confirms a payment with the PIN. The idempotency key is fixed for this screen, so a retry after a
/// dropped connection returns the original result instead of paying twice.
class PayScreen extends StatefulWidget {
  const PayScreen({super.key, required this.api, required this.payee});
  final ApiClient api;
  final Map<String, dynamic> payee;

  @override
  State<PayScreen> createState() => _PayScreenState();
}

class _PayScreenState extends State<PayScreen> {
  final _key = const Uuid().v4();
  final _amount = TextEditingController();
  bool _busy = false;
  bool _askPin = false;
  Map<String, dynamic>? _receipt;

  int? get _fixedAmount => widget.payee['amount'] as int?;
  int? get _amountValue => _fixedAmount ?? Money.parse(_amount.text);

  Future<void> _pay(String pin) async {
    setState(() => _busy = true);
    try {
      final body = <String, dynamic>{
        'pin': pin,
        if (widget.payee['intentId'] != null) 'intentId': widget.payee['intentId'],
        if (widget.payee['intentId'] == null) 'merchantCode': widget.payee['merchantCode'],
        if (widget.payee['intentId'] == null) 'amount': _amountValue,
      };
      final r = await widget.api.signedPost('/v1/payments', body, idempotencyKey: _key);
      if (mounted) setState(() => _receipt = r as Map<String, dynamic>);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    if (_receipt != null) {
      return Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.check_circle, size: 96, color: Colors.green.shade600),
                const SizedBox(height: 16),
                Text(s.t('pay.success'), style: theme.textTheme.headlineSmall),
                const SizedBox(height: 8),
                Text(Money.format(_receipt!['amount'] as int, locale: s.lang), style: theme.textTheme.displaySmall),
                Text(_receipt!['merchantName'] as String),
                const SizedBox(height: 16),
                Text('${s.t('pay.newBalance')}: ${Money.format(_receipt!['balanceAfter'] as int, locale: s.lang)}'),
                const SizedBox(height: 32),
                FilledButton(onPressed: () => Navigator.of(context).pop(), child: Text(s.t('common.done'))),
              ],
            ),
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(s.t('pay.to'))),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          ListTile(
            leading: const CircleAvatar(child: Icon(Icons.storefront)),
            title: Text(widget.payee['merchantName'] as String, style: theme.textTheme.titleLarge),
            subtitle: Text(s.t('cat.${widget.payee['merchantCategory']}')),
          ),
          if (widget.payee['note'] != null) Text(widget.payee['note'] as String),
          const SizedBox(height: 16),
          if (_fixedAmount != null)
            Text(Money.format(_fixedAmount!, locale: s.lang), style: theme.textTheme.displaySmall, textAlign: TextAlign.center)
          else
            TextField(
              controller: _amount,
              autofocus: true,
              enabled: !_askPin,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: s.t('topup.amount')),
              onChanged: (_) => setState(() {}),
            ),
          const SizedBox(height: 24),
          if (!_askPin)
            FilledButton(
              onPressed: (_amountValue ?? 0) > 0 ? () => setState(() => _askPin = true) : null,
              child: Text(s.t('pay.confirm')),
            )
          else
            PinPad(title: s.t('pin.enter'), busy: _busy, onComplete: _pay),
        ],
      ),
    );
  }
}
