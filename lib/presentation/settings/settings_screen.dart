import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:unlimit_hub_flutter/data/providers.dart';
import 'package:unlimit_hub_flutter/presentation/auth/login_screen.dart';
import 'package:unlimit_hub_flutter/presentation/debug/ble_debug_screen.dart';
import 'package:unlimit_hub_flutter/presentation/theme/app_theme.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  // ── API Key ───────────────────────────────────────────────────────────────
  final _apiKeyCtrl   = TextEditingController();
  bool  _apiKeySaved  = false;
  bool  _apiKeyLoaded = false;
  bool  _apiKeyHidden = true;

  // ── Auth state ────────────────────────────────────────────────────────────
  String? _loggedInAs;      // login do usuário autenticado, null = não autenticado
  String? _nomeUnidade;     // unidade associada ao usuário
  String? _nomeMarca;       // marca (empresa) da unidade
  bool    _authLoaded = false;

  // ── Login JWT (quando não autenticado) ────────────────────────────────────
  final _loginCtrl    = TextEditingController();
  final _senhaCtrl    = TextEditingController();
  bool  _loginLoading = false;
  bool  _senhaHidden  = true;
  String? _loginError;

  @override
  void dispose() {
    _apiKeyCtrl.dispose();
    _loginCtrl.dispose();
    _senhaCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadApiKey() async {
    if (_apiKeyLoaded) return;
    _apiKeyLoaded = true;
    final key = await ref.read(apiKeyProvider.future);
    if (mounted) setState(() => _apiKeyCtrl.text = key);
  }

  Future<void> _loadAuthState() async {
    if (_authLoaded) return;
    _authLoaded = true;
    final auth    = ref.read(authServiceProvider);
    final login   = await auth.getLogin();
    final unidade = await auth.getNomeUnidade();
    final marca   = await auth.getNomeMarca();
    if (mounted) setState(() {
      _loggedInAs   = login;
      _nomeUnidade  = unidade;
      _nomeMarca    = marca;
    });
  }

  Future<void> _saveApiKey() async {
    final key = _apiKeyCtrl.text.trim();
    await saveApiKey(key);
    ref.invalidate(apiKeyProvider);
    ref.invalidate(apiClientProvider);
    ref.invalidate(readingSyncServiceProvider);
    if (mounted) setState(() => _apiKeySaved = true);
    await Future.delayed(const Duration(seconds: 2));
    if (mounted) setState(() => _apiKeySaved = false);
  }

  Future<void> _doLogin() async {
    final login = _loginCtrl.text.trim();
    final senha = _senhaCtrl.text;
    if (login.isEmpty || senha.isEmpty) {
      setState(() => _loginError = 'Informe login e senha.');
      return;
    }
    setState(() { _loginLoading = true; _loginError = null; });
    try {
      // Usar AuthService diretamente para obter os dados do login em uma
      // única chamada, evitando invalidar o apiClientProvider durante o fluxo.
      // O interceptor JWT do ApiClient já lê o token fresh do SharedPreferences
      // em cada request — não é necessário recriar o provider após login.
      final auth    = ref.read(authServiceProvider);
      await auth.login(login, senha);
      final unidade = await auth.getNomeUnidade();
      final marca   = await auth.getNomeMarca();
      if (mounted) setState(() {
        _loginLoading = false;
        _loggedInAs   = login;
        _nomeUnidade  = unidade;
        _nomeMarca    = marca;
        _authLoaded   = true;   // impede _loadAuthState de sobrescrever no próximo build
        _loginCtrl.clear();
        _senhaCtrl.clear();
      });
    } catch (e) {
      if (mounted) {
        setState(() { _loginError = e.toString(); _loginLoading = false; });
      }
    }
  }

  Future<void> _doLogout(BuildContext context) async {
    await ref.read(authServiceProvider).logout();
    ref.invalidate(apiClientProvider);
    if (!mounted) return;
    // Volta para a tela de login
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    _loadApiKey();
    _loadAuthState();

    return Scaffold(
      backgroundColor: UTheme.bg,
      appBar: AppBar(
        backgroundColor: UTheme.surface,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: UTheme.textPrimary),
          onPressed: () => Navigator.pop(context),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'CONFIGURAÇÕES',
              style: TextStyle(
                color: UTheme.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w800,
                letterSpacing: 2.0,
              ),
            ),
            const Text(
              'autenticação e segurança',
              style: TextStyle(color: UTheme.textMuted, fontSize: 10),
            ),
          ],
        ),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: UTheme.divider),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (!kDebugMode) ...[
            _buildApiKeyCard(),
            const SizedBox(height: 14),
          ],
          _buildLoginCard(),
          const SizedBox(height: 14),
          _buildServerCard(),
          if (kDebugMode) ...[
            const SizedBox(height: 14),
            _buildBleDebugCard(),
          ],
        ],
      ),
    );
  }

  Widget _buildBleDebugCard() {
    return _Section(
      title: 'DEBUG BLE',
      icon: Icons.bluetooth_searching_rounded,
      subtitle: 'Mostra tudo que o scan BLE encontra (nome, UUIDs, dados do fabricante).',
      child: SizedBox(
        width: double.infinity,
        child: ElevatedButton.icon(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const BleDebugScreen()),
          ),
          icon: const Icon(Icons.bluetooth_searching_rounded, size: 18),
          label: const Text('ABRIR SCAN DE DEBUG'),
        ),
      ),
    );
  }

  Widget _buildApiKeyCard() {
    return _Section(
      title: 'API KEY',
      icon: Icons.vpn_key_rounded,
      subtitle: 'Chave de acesso à API — obtida no banco de dados.',
      child: Column(
        children: [
          TextField(
            controller: _apiKeyCtrl,
            obscureText: _apiKeyHidden,
            style: const TextStyle(
                color: UTheme.textPrimary, fontSize: 13, letterSpacing: 1.0),
            decoration: InputDecoration(
              hintText: 'Cole a API Key aqui',
              suffixIcon: IconButton(
                icon: Icon(
                  _apiKeyHidden
                      ? Icons.visibility_off_rounded
                      : Icons.visibility_rounded,
                  color: UTheme.textMuted,
                  size: 18,
                ),
                onPressed: () =>
                    setState(() => _apiKeyHidden = !_apiKeyHidden),
              ),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _saveApiKey,
              style: ElevatedButton.styleFrom(
                backgroundColor:
                    _apiKeySaved ? const Color(0xFF1B5E20) : UTheme.accent,
              ),
              child: Text(_apiKeySaved ? '✓  SALVO' : 'SALVAR API KEY'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLoginCard() {
    // ── Autenticado ──────────────────────────────────────────────────────────
    if (_loggedInAs != null) {
      return _Section(
        title: 'AUTENTICAÇÃO',
        icon: Icons.lock_rounded,
        borderColor: UTheme.live.withOpacity(0.35),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Linha: avatar + login + sessão ativa ───────────────────────
            Row(
              children: [
                Container(
                  width: 44, height: 44,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: UTheme.live.withOpacity(0.12),
                    border: Border.all(color: UTheme.live.withOpacity(0.4)),
                  ),
                  child: const Icon(Icons.person_rounded,
                      color: UTheme.live, size: 22),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _loggedInAs!,
                        style: const TextStyle(
                          color: UTheme.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Container(
                            width: 6, height: 6,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              color: UTheme.live,
                            ),
                          ),
                          const SizedBox(width: 5),
                          const Text(
                            'SESSÃO ATIVA',
                            style: TextStyle(
                              color: UTheme.live,
                              fontSize: 9,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 1.0,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),

            // ── Unidade + Marca ────────────────────────────────────────────
            if (_nomeMarca != null || _nomeUnidade != null) ...[
              const SizedBox(height: 16),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: UTheme.accent.withOpacity(0.06),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: UTheme.accent.withOpacity(0.18)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_nomeMarca != null) ...[
                      Row(
                        children: [
                          const Icon(Icons.business_rounded,
                              color: UTheme.accent, size: 13),
                          const SizedBox(width: 7),
                          Text(
                            _nomeMarca!,
                            style: const TextStyle(
                              color: UTheme.textPrimary,
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.3,
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (_nomeMarca != null && _nomeUnidade != null)
                      const SizedBox(height: 8),
                    if (_nomeUnidade != null) ...[
                      Row(
                        children: [
                          const Icon(Icons.location_on_rounded,
                              color: UTheme.textSecondary, size: 13),
                          const SizedBox(width: 7),
                          Text(
                            _nomeUnidade!,
                            style: const TextStyle(
                              color: UTheme.textSecondary,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ] else ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Icon(Icons.info_outline_rounded,
                      color: UTheme.textMuted, size: 13),
                  const SizedBox(width: 6),
                  const Text(
                    'Sem unidade associada a este usuário.',
                    style: TextStyle(color: UTheme.textMuted, fontSize: 11),
                  ),
                ],
              ),
            ],

            const SizedBox(height: 16),
            const Divider(color: UTheme.divider),
            const SizedBox(height: 12),

            // ── Botão logout ──────────────────────────────────────────────
            Builder(builder: (ctx) => SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => _doLogout(ctx),
                icon: const Icon(Icons.logout_rounded, size: 16),
                label: const Text('DESCONECTAR'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: UTheme.degraded,
                  side: BorderSide(color: UTheme.degraded.withOpacity(0.5)),
                  backgroundColor: UTheme.degraded.withOpacity(0.06),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(UTheme.radiusButton),
                  ),
                  textStyle: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                    letterSpacing: 1.5,
                  ),
                ),
              ),
            )),
          ],
        ),
      );
    }

    // ── Não autenticado ──────────────────────────────────────────────────────
    return _Section(
      title: 'AUTENTICAÇÃO',
      icon: Icons.lock_rounded,
      subtitle: 'Re-login automático ao expirar o token JWT.',
      child: Column(
        children: [
          TextField(
            controller: _loginCtrl,
            style: const TextStyle(color: UTheme.textPrimary, fontSize: 13),
            decoration: const InputDecoration(
              hintText: 'Login',
              prefixIcon: Icon(Icons.person_outline_rounded,
                  color: UTheme.textMuted, size: 18),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _senhaCtrl,
            obscureText: _senhaHidden,
            style: const TextStyle(color: UTheme.textPrimary, fontSize: 13),
            decoration: InputDecoration(
              hintText: 'Senha',
              prefixIcon: const Icon(Icons.lock_outline_rounded,
                  color: UTheme.textMuted, size: 18),
              suffixIcon: IconButton(
                icon: Icon(
                  _senhaHidden
                      ? Icons.visibility_off_rounded
                      : Icons.visibility_rounded,
                  color: UTheme.textMuted,
                  size: 18,
                ),
                onPressed: () =>
                    setState(() => _senhaHidden = !_senhaHidden),
              ),
            ),
          ),
          if (_loginError != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: UTheme.degraded.withOpacity(0.08),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: UTheme.degraded.withOpacity(0.3)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.error_outline_rounded,
                      color: UTheme.degraded, size: 14),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(_loginError!,
                        style: const TextStyle(
                            color: UTheme.degraded, fontSize: 12)),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: _loginLoading ? null : _doLogin,
              child: _loginLoading
                  ? const SizedBox(
                      height: 18, width: 18,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white),
                    )
                  : const Text('ENTRAR'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildServerCard() {
    return _Section(
      title: 'SERVIDOR',
      icon: Icons.cloud_rounded,
      subtitle: 'URL configurada em tempo de compilação.',
      child: Row(
        children: [
          const Icon(Icons.dns_rounded, color: UTheme.textMuted, size: 16),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              kApiBaseUrl,
              style: const TextStyle(
                  color: UTheme.textSecondary,
                  fontSize: 12,
                  fontFamily: 'monospace'),
            ),
          ),
          if (kDebugMode)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: UTheme.connecting.withOpacity(0.12),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                    color: UTheme.connecting.withOpacity(0.4)),
              ),
              child: const Text(
                'DEBUG',
                style: TextStyle(
                  color: UTheme.connecting,
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.0,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ── Section card ──────────────────────────────────────────────────────────────

class _Section extends StatelessWidget {
  final String title;
  final IconData icon;
  final String? subtitle;
  final Color? borderColor;
  final Widget child;

  const _Section({
    required this.title,
    required this.icon,
    required this.child,
    this.subtitle,
    this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: UTheme.surface,
        borderRadius: BorderRadius.circular(UTheme.radiusCard),
        border: Border.all(color: borderColor ?? UTheme.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
            child: Row(
              children: [
                Icon(icon, color: UTheme.accent, size: 16),
                const SizedBox(width: 8),
                Text(title,
                    style: const TextStyle(
                      color: UTheme.textPrimary,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.5,
                    )),
              ],
            ),
          ),
          if (subtitle != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Text(subtitle!,
                  style: const TextStyle(
                      color: UTheme.textMuted, fontSize: 11)),
            ),
          const SizedBox(height: 14),
          const Divider(height: 1, color: UTheme.divider),
          Padding(
            padding: const EdgeInsets.all(16),
            child: child,
          ),
        ],
      ),
    );
  }
}
