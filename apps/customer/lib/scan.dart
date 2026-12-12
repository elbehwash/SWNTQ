import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:swntq_core/swntq_core.dart';

import 'pay.dart';

/// Scans a merchant QR (static shop code or a one-time payment request) and opens the payment screen.
class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key, required this.api, this.egyptPost});
  final ApiClient api;
  final Map<String, dynamic>? egyptPost;

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  final _controller = MobileScannerController(formats: const [BarcodeFormat.qrCode]);
  bool _handling = false;

  Future<void> _handle(String code) async {
    if (_handling) return;
    _handling = true;
    try {
      final payee = await widget.api.post('/v1/qr/resolve', {'qr': code}) as Map<String, dynamic>;
      if (!mounted) return;
      await _controller.stop();
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => PayScreen(api: widget.api, payee: payee, egyptPost: widget.egyptPost)),
      );
    } catch (e) {
      if (mounted) showError(context, e);
      await Future<void>.delayed(const Duration(seconds: 2));
      _handling = false;
    }
  }

  /// For emulators without a camera: paste the code text.
  Future<void> _paste() async {
    final c = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: TextField(controller: c, decoration: const InputDecoration(hintText: 'swntq://pay/…')),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('OK'))],
      ),
    );
    if (code != null && code.isNotEmpty) _handle(code);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(s.t('scan.title')),
        actions: [IconButton(onPressed: _paste, icon: const Icon(Icons.keyboard))],
      ),
      body: MobileScanner(
        controller: _controller,
        onDetect: (capture) {
          final v = capture.barcodes.firstOrNull?.rawValue;
          if (v != null && v.startsWith('swntq://')) _handle(v);
        },
      ),
    );
  }
}
