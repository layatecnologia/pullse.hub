import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:unlimit_hub_flutter/data/providers.dart';
import 'package:unlimit_hub_flutter/presentation/hub/hub_screen.dart';
import 'package:unlimit_hub_flutter/presentation/theme/app_theme.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _loginCtrl = TextEditingController();
  final _senhaCtrl = TextEditingController();
  bool  _loading   = false;
  bool  _obscure   = true;
  String? _error;

  @override
  void dispose() {
    _loginCtrl.dispose();
    _senhaCtrl.dispose();
    super.dispose();
  }

  Future<void> _entrar() async {
    final login = _loginCtrl.text.trim();
    final senha = _senhaCtrl.text;
    if (login.isEmpty || senha.isEmpty) {
      setState(() => _error = 'Informe login e senha.');
      return;
    }

    setState(() { _loading = true; _error = null; });

    try {
      await ref.read(apiClientProvider).login(login, senha);
      ref.read(readingSyncServiceProvider).startRetryLoop();
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const HubScreen()),
      );
    } catch (e) {
      if (mounted) {
        setState(() { _error = 'Credenciais inválidas.'; _loading = false; });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: UTheme.bg,
      body: Stack(
        children: [
          // Background accent
          Positioned(
            top: -120, right: -80,
            child: Container(
              width: 400, height: 400,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: UTheme.accent.withOpacity(0.04),
              ),
            ),
          ),
          Positioned(
            bottom: -100, left: -60,
            child: Container(
              width: 300, height: 300,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: UTheme.accent.withOpacity(0.03),
              ),
            ),
          ),

          Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(32),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 380),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // ── Brand ─────────────────────────────────────────────
                    Container(
                      width: 72, height: 72,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: UTheme.accent.withOpacity(0.1),
                        border: Border.all(
                            color: UTheme.accent.withOpacity(0.3), width: 1.5),
                      ),
                      child: const Icon(Icons.monitor_heart_rounded,
                          color: UTheme.accent, size: 34),
                    ),
                    const SizedBox(height: 20),
                    RichText(
                      text: const TextSpan(
                        children: [
                          TextSpan(
                            text: 'UNLIMIT',
                            style: TextStyle(
                              color: UTheme.textPrimary,
                              fontSize: 26,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 4.0,
                            ),
                          ),
                          TextSpan(
                            text: ' HUB',
                            style: TextStyle(
                              color: UTheme.accent,
                              fontSize: 26,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 4.0,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'MONITORAMENTO BIOMÉTRICO EM TEMPO REAL',
                      style: TextStyle(
                        color: UTheme.textMuted,
                        fontSize: 9,
                        letterSpacing: 1.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),

                    const SizedBox(height: 48),

                    // ── Form ──────────────────────────────────────────────
                    Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: UTheme.surface,
                        borderRadius:
                            BorderRadius.circular(UTheme.radiusCard),
                        border: Border.all(color: UTheme.divider),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'ACESSO',
                            style: TextStyle(
                              color: UTheme.textSecondary,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 2.0,
                            ),
                          ),
                          const SizedBox(height: 16),
                          TextField(
                            controller: _loginCtrl,
                            style: const TextStyle(
                                color: UTheme.textPrimary, fontSize: 14),
                            textInputAction: TextInputAction.next,
                            decoration: const InputDecoration(
                              hintText: 'Login',
                              prefixIcon: Icon(Icons.person_outline_rounded,
                                  color: UTheme.textMuted, size: 18),
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _senhaCtrl,
                            obscureText: _obscure,
                            style: const TextStyle(
                                color: UTheme.textPrimary, fontSize: 14),
                            textInputAction: TextInputAction.done,
                            onSubmitted: (_) => _entrar(),
                            decoration: InputDecoration(
                              hintText: 'Senha',
                              prefixIcon: const Icon(Icons.lock_outline_rounded,
                                  color: UTheme.textMuted, size: 18),
                              suffixIcon: IconButton(
                                icon: Icon(
                                  _obscure
                                      ? Icons.visibility_off_rounded
                                      : Icons.visibility_rounded,
                                  color: UTheme.textMuted,
                                  size: 18,
                                ),
                                onPressed: () =>
                                    setState(() => _obscure = !_obscure),
                              ),
                            ),
                          ),
                          if (_error != null) ...[
                            const SizedBox(height: 12),
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: UTheme.degraded.withOpacity(0.08),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                    color:
                                        UTheme.degraded.withOpacity(0.3)),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.error_outline_rounded,
                                      color: UTheme.degraded, size: 14),
                                  const SizedBox(width: 8),
                                  Text(
                                    _error!,
                                    style: const TextStyle(
                                        color: UTheme.degraded,
                                        fontSize: 12),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 20),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton(
                              onPressed: _loading ? null : _entrar,
                              child: _loading
                                  ? const SizedBox(
                                      height: 18, width: 18,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white),
                                    )
                                  : const Text('ENTRAR'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
