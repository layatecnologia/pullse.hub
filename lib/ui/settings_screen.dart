import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'hub_view_model.dart';
import '../data/providers.dart';
import '../auth/auth_service.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _urlCtrl    = TextEditingController(text: 'http://10.0.2.2:5296');
  final _loginCtrl  = TextEditingController();
  final _senhaCtrl  = TextEditingController();
  final _macCtrl    = TextEditingController();
  final _apiKeyCtrl = TextEditingController();
  String _msg = '';

  @override
  void initState() {
    super.initState();
    _loadPrefs();
  }

  Future<void> _loadPrefs() async {
    final p = await SharedPreferences.getInstance();
    setState(() {
      _urlCtrl.text    = p.getString('api_base_url') ?? 'http://10.0.2.2:5296';
      _loginCtrl.text  = p.getString('auth_login')   ?? '';
      _apiKeyCtrl.text = p.getString('api_key')       ?? '';
    });
  }

  Future<void> _saveUrl() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('api_base_url', _urlCtrl.text.trim());
    setState(() => _msg = 'URL salva');
  }

  Future<void> _login() async {
    try {
      final auth = ref.read(authServiceProvider);
      await auth.login(_loginCtrl.text.trim(), _senhaCtrl.text.trim());
      setState(() => _msg = 'Login OK');
    } catch (_) {
      setState(() => _msg = 'Falha no login');
    }
  }

  Future<void> _saveApiKey() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('api_key', _apiKeyCtrl.text.trim());
    setState(() => _msg = 'API Key salva');
  }

  void _addDevice() {
    final mac = _macCtrl.text.trim().toUpperCase();
    if (mac.length != 17) {
      setState(() => _msg = 'MAC inválido (formato: AA:BB:CC:DD:EE:FF)');
      return;
    }
    // H59 começa com 30:38 — heurística; pode ajustar conforme o ambiente
    final isNus = mac.startsWith('30:38') || mac.startsWith('30:3');
    ref.read(hubViewModelProvider.notifier).addDevice(mac, isNus: isNus);
    setState(() => _msg = 'Device adicionado: \$mac');
    _macCtrl.clear();
  }

  @override
  Widget build(BuildContext context) {
    final devices = ref.watch(hubViewModelProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Configurações')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // ── API URL ─────────────────────────────────────────────────────
          _Section('API URL', [
            TextField(controller: _urlCtrl, decoration: const InputDecoration(labelText: 'Base URL')),
            const SizedBox(height: 8),
            ElevatedButton(onPressed: _saveUrl, child: const Text('Salvar URL')),
          ]),
          // ── Auth ─────────────────────────────────────────────────────────
          _Section('Autenticação', [
            TextField(controller: _loginCtrl, decoration: const InputDecoration(labelText: 'Login')),
            TextField(controller: _senhaCtrl, decoration: const InputDecoration(labelText: 'Senha'),
                obscureText: true),
            const SizedBox(height: 8),
            ElevatedButton(onPressed: _login, child: const Text('Entrar')),
          ]),
          // ── API Key ───────────────────────────────────────────────────────
          _Section('API Key', [
            TextField(controller: _apiKeyCtrl, decoration: const InputDecoration(labelText: 'X-Api-Key')),
            const SizedBox(height: 8),
            ElevatedButton(onPressed: _saveApiKey, child: const Text('Salvar API Key')),
          ]),
          // ── Devices ───────────────────────────────────────────────────────
          _Section('Devices (\${devices.length}/6)', [
            TextField(controller: _macCtrl,
                decoration: const InputDecoration(labelText: 'MAC (AA:BB:CC:DD:EE:FF)')),
            const SizedBox(height: 8),
            ElevatedButton(onPressed: _addDevice, child: const Text('Adicionar device')),
            const SizedBox(height: 8),
            ...devices.values.map((d) => ListTile(
              title: Text(d.mac),
              subtitle: Text(d.isNus ? 'H59 (NUS)' : 'GATT'),
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline),
                onPressed: () => ref.read(hubViewModelProvider.notifier).removeDevice(d.mac),
              ),
            )),
          ]),
          if (_msg.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(_msg, style: const TextStyle(color: Colors.blue)),
            ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const _Section(this.title, this.children);

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 16),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    ),
  );
}
