import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:unlimit_hub_flutter/data/providers.dart';
import 'package:unlimit_hub_flutter/presentation/agenda/agenda_screen.dart';

/// Paleta da tela de login — segue o layout da marca Pullse (painel
/// branco + foto em tela cheia), independente do tema dark usado no
/// dashboard (ver [UTheme] em app_theme.dart).
abstract class _LoginPalette {
  static const bg          = Color(0xFFFFFFFF);
  static const text        = Color(0xFF161616);
  static const textMuted   = Color(0xFF6B6B6B);
  static const fieldBg     = Color(0xFFF4F4F5);
  static const fieldBorder = Color(0xFFE3E3E6);
  static const accent      = Color(0xFFD2560E);
  static const error       = Color(0xFFD32F2F);
}

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _loginCtrl = TextEditingController();
  final _senhaCtrl = TextEditingController();
  bool  _loading      = false;
  bool  _obscure      = true;
  bool  _salvarDados  = false;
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
      setState(() => _error = 'Informe email e senha.');
      return;
    }

    setState(() { _loading = true; _error = null; });

    try {
      await ref.read(apiClientProvider).login(login, senha);
      ref.read(readingSyncServiceProvider).startRetryLoop();
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const AgendaScreen()),
      );
    } catch (e) {
      if (mounted) {
        setState(() { _error = 'Credenciais inválidas.'; _loading = false; });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final showImage = width >= 700;

    return Scaffold(
      backgroundColor: _LoginPalette.bg,
      // false: por padrão o Scaffold encolhe o body pela altura do teclado —
      // como o painel de imagem calcula a própria largura a partir da
      // altura disponível (ver AspectRatio abaixo), esse encolhimento
      // reduzia também a largura da foto sempre que o teclado abria
      // (relatado pelo usuário 2026-07-20: "a imagem ao lado está
      // reduzindo junto"). Com resizeToAvoidBottomInset:false o body (e a
      // foto) ficam com altura sempre fixa; quem precisa subir para não
      // ficar atrás do teclado é só o formulário — tratado manualmente em
      // _buildForm via MediaQuery.viewInsets.bottom.
      resizeToAvoidBottomInset: false,
      body: Row(
        // stretch: o painel de imagem usa a altura cheia como base
        // para calcular sua largura pela proporção da foto (ver
        // AspectRatio abaixo) — sem stretch a altura ficaria solta e
        // o cálculo não seria confiável.
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _buildForm(context),
          ),
          if (showImage)
            const AspectRatio(
              // Mesma proporção do arquivo login_photo.png (1200x1600).
              // Ao casar a proporção do painel com a da foto, o
              // BoxFit.cover não precisa cortar nem sobrar borda cinza
              // — a imagem preenche a caixa exatamente.
              aspectRatio: 1200 / 1600,
              child: _ImagePane(),
            ),
        ],
      ),
    );
  }

  Widget _buildForm(BuildContext context) {
    // Com resizeToAvoidBottomInset:false (ver build()) o Scaffold não
    // encolhe mais sozinho para abrir espaço pro teclado — soma-se aqui,
    // manualmente, o inset do teclado ao padding inferior do scroll, senão
    // os campos de baixo (Senha/Acessar) ficariam escondidos atrás dele.
    final teclado = MediaQuery.of(context).viewInsets.bottom;
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(64, 32, 64, 32 + teclado),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 340),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildLogo(),
              const SizedBox(height: 56),
              const Text(
                'Acesso',
                style: TextStyle(
                  color: _LoginPalette.text,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 24),

              _fieldLabel('Email'),
              const SizedBox(height: 6),
              _buildTextField(
                controller: _loginCtrl,
                hint: 'Seu email',
                obscure: false,
              ),
              const SizedBox(height: 20),

              _fieldLabel('Senha'),
              const SizedBox(height: 6),
              _buildTextField(
                controller: _senhaCtrl,
                hint: '',
                obscure: _obscure,
                onSubmitted: (_) => _entrar(),
                suffix: IconButton(
                  icon: Icon(
                    _obscure
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    color: _LoginPalette.textMuted,
                    size: 19,
                  ),
                  onPressed: () => setState(() => _obscure = !_obscure),
                ),
              ),

              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  InkWell(
                    onTap: () => setState(() => _salvarDados = !_salvarDados),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 18, height: 18,
                          child: Checkbox(
                            value: _salvarDados,
                            onChanged: (v) =>
                                setState(() => _salvarDados = v ?? false),
                            activeColor: _LoginPalette.accent,
                            side: const BorderSide(
                                color: _LoginPalette.fieldBorder, width: 1.2),
                            materialTapTargetSize:
                                MaterialTapTargetSize.shrinkWrap,
                          ),
                        ),
                        const SizedBox(width: 8),
                        const Text(
                          'Salvar meus dados',
                          style: TextStyle(
                            color: _LoginPalette.text,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  InkWell(
                    onTap: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                              'Fale com o administrador para redefinir sua senha.'),
                        ),
                      );
                    },
                    child: const Text(
                      'Esqueci minha senha',
                      style: TextStyle(
                        color: _LoginPalette.textMuted,
                        fontSize: 12.5,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ),
                ],
              ),

              if (_error != null) ...[
                const SizedBox(height: 16),
                Text(
                  _error!,
                  style:
                      const TextStyle(color: _LoginPalette.error, fontSize: 12.5),
                ),
              ],

              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  onPressed: _loading ? null : _entrar,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _LoginPalette.accent,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                  child: _loading
                      ? const SizedBox(
                          height: 18, width: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Text(
                          'Acessar',
                          style:
                              TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _fieldLabel(String text) => Text(
        text,
        style: const TextStyle(
          color: _LoginPalette.textMuted,
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
      );

  Widget _buildTextField({
    required TextEditingController controller,
    required String hint,
    required bool obscure,
    Widget? suffix,
    void Function(String)? onSubmitted,
  }) {
    // _EnsureVisibleOnFocus: com resizeToAvoidBottomInset:false (ver
    // build()) o Scaffold não empurra mais nada sozinho — sem isso, o
    // campo "Senha" (mais perto do teclado) ficaria escondido atrás dele
    // ao ganhar foco, já que só crescer o padding do scroll (ver
    // _buildForm) não rola a tela sozinho até o campo.
    return _EnsureVisibleOnFocus(
      child: TextField(
        controller: controller,
        obscureText: obscure,
        onSubmitted: onSubmitted,
        style: const TextStyle(color: _LoginPalette.text, fontSize: 14),
        decoration: InputDecoration(
          hintText: hint,
          filled: true,
          fillColor: _LoginPalette.fieldBg,
          suffixIcon: suffix,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(6),
            borderSide: const BorderSide(color: _LoginPalette.fieldBorder),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(6),
            borderSide: const BorderSide(color: _LoginPalette.fieldBorder),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(6),
            borderSide: const BorderSide(color: _LoginPalette.accent, width: 1.4),
          ),
        ),
      ),
    );
  }

  /// Logo "pull.se". Carrega `assets/images/logo.png` (PNG transparente,
  /// ~600x270px, proporção 2.2:1). Enquanto o arquivo não existir, cai
  /// para uma aproximação em texto + ícone.
  Widget _buildLogo() {
    return Image.asset(
      'assets/images/logo.png',
      height: 34,
      fit: BoxFit.contain,
      alignment: Alignment.centerLeft,
      errorBuilder: (context, error, stackTrace) => _buildLogoFallback(),
    );
  }

  Widget _buildLogoFallback() {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'pu',
          style: TextStyle(
            color: _LoginPalette.text,
            fontSize: 30,
            fontWeight: FontWeight.w800,
          ),
        ),
        SizedBox(
          width: 22,
          height: 30,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              const Align(
                alignment: Alignment.bottomCenter,
                child: Icon(Icons.show_chart_rounded,
                    color: _LoginPalette.text, size: 22),
              ),
              Positioned(
                top: 2, right: 2,
                child: Container(
                  width: 6, height: 6,
                  decoration: const BoxDecoration(
                    color: _LoginPalette.accent,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ],
          ),
        ),
        const Text(
          'l.se',
          style: TextStyle(
            color: _LoginPalette.text,
            fontSize: 30,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }
}

/// Envolve um campo e garante que ele suba na tela (rolando pra fora da
/// área que o teclado cobre) sempre que ganhar foco — mesmo padrão já
/// usado no formulário "Adicionar Alunos" da tela Nova Aula (ver
/// `_EnsureVisibleOnFocus` em nova_aula_screen.dart; duplicado aqui por
/// ser privado daquele arquivo).
class _EnsureVisibleOnFocus extends StatefulWidget {
  final Widget child;
  const _EnsureVisibleOnFocus({required this.child});

  @override
  State<_EnsureVisibleOnFocus> createState() => _EnsureVisibleOnFocusState();
}

class _EnsureVisibleOnFocusState extends State<_EnsureVisibleOnFocus> {
  @override
  Widget build(BuildContext context) {
    return Focus(
      onFocusChange: (hasFocus) {
        if (!hasFocus) return;
        // Espera a animação de subida do teclado terminar (~260ms) antes
        // de rolar, senão a viewport ainda não está no tamanho final e o
        // campo pode ficar posicionado perto demais da borda do teclado.
        WidgetsBinding.instance.addPostFrameCallback((_) async {
          if (!mounted) return;
          await Future.delayed(const Duration(milliseconds: 260));
          if (!mounted) return;
          Scrollable.ensureVisible(
            context,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
            alignment: 0.2,
          );
        });
      },
      child: widget.child,
    );
  }
}

/// Painel direito com a foto institucional em tela cheia.
///
/// O painel é dimensionado (via [AspectRatio] em [LoginScreen]) com a
/// mesma proporção do arquivo `login_photo.png`, então o `BoxFit.cover`
/// aqui não precisa cortar a pose nem sobrar borda cinza — a foto
/// preenche a caixa quase pixel a pixel.
///
/// A imagem precisa estar em `assets/images/login_photo.png`.
/// Enquanto o arquivo não existir, mostra um placeholder neutro em
/// vez de quebrar o build.
class _ImagePane extends StatelessWidget {
  const _ImagePane();

  static const _asset = 'assets/images/login_photo.png';

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      _asset,
      fit: BoxFit.cover,
      errorBuilder: (context, error, stackTrace) => Container(
        color: const Color(0xFFEDEDED),
        alignment: Alignment.center,
        child: const Icon(Icons.image_outlined,
            color: Color(0xFFBDBDBD), size: 48),
      ),
    );
  }
}
