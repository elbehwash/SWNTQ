import 'demo_storage.dart';

DemoStorage platformDemoStorage(String key) => MemoryDemoStorage();

class BrowserSecretStore {
  BrowserSecretStore(this.prefix);
  final String prefix;
  final Map<String, String> _m = {};
  Future<String?> read(String key) async => _m['$prefix.$key'];
  Future<void> write(String key, String value) async => _m['$prefix.$key'] = value;
  Future<void> delete(String key) async => _m.remove('$prefix.$key');
}
