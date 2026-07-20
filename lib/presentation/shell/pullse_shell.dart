import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:unlimit_hub_flutter/data/providers.dart';
import 'package:unlimit_hub_flutter/presentation/auth/login_screen.dart';

/// Paleta clara compartilhada pelas telas "internas" do app (Agenda, Nova
/// Aula, etc) — branco + laranja, a mesma linguagem visual da tela de
/// login. Independente do tema dark do dashboard BLE (ver [UTheme] em
/// app_theme.dart).
abstract class PullsePalette {
  static const pageBg    = Color(0xFFECEBE3);
  static const card      = Color(0xFFFFFFFF);
  static const itemBg    = Color(0xFFF2F1E9);
  static const text      = Color(0xFF1C1C1C);
  static const textMuted = Color(0xFF80807A);
  static const accent    = Color(0xFFD2560E);
  static const green     = Color(0xFF6E9A3C);
  static const grey      = Color(0xFFB9B9AE);
  static const danger    = Color(0xFFD32F2F);
  static const warning   = Color(0xFFE0A32C);
}

/// Qual ícone da sidebar está ativo na tela atual.
enum PullseNavTarget { agenda, novaAula, alunos, settings }

/// Dados do usuário logado exibidos na topbar (nome, marca e unidade) —
/// buscados juntos pra não disparar 3 leituras separadas do
/// SharedPreferences a cada rebuild de [PullseTopBar].
final pullseUserInfoProvider =
    FutureProvider.autoDispose<({String? login, String? marca, String? unidade})>((ref) async {
  final auth = ref.watch(authServiceProvider);
  final login   = await auth.getLogin();
  final marca   = await auth.getNomeMarca();
  final unidade = await auth.getNomeUnidade();
  return (login: login, marca: marca, unidade: unidade);
});

// ── Topbar ───────────────────────────────────────────────────────────────────

class PullseTopBar extends ConsumerWidget {
  const PullseTopBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userInfoAsync = ref.watch(pullseUserInfoProvider);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
      decoration: BoxDecoration(
        color: PullsePalette.card,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Image.asset(
            'assets/images/logo.png',
            // Aumentada (26 → 30) a pedido do usuário 2026-07-20.
            height: 30,
            fit: BoxFit.contain,
            alignment: Alignment.centerLeft,
            errorBuilder: (context, error, stackTrace) => const Text(
              'pull.se',
              style: TextStyle(
                color: PullsePalette.text,
                fontSize: 20,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const Spacer(),
          userInfoAsync.when(
            data: (info) => _UserBadge(login: info.login, marca: info.marca, unidade: info.unidade),
            loading: () => const SizedBox(
              width: 20, height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            error: (_, __) => const _UserBadge(login: null, marca: null, unidade: null),
          ),
        ],
      ),
    );
  }
}

class _UserBadge extends ConsumerWidget {
  final String? login;
  final String? marca;
  final String? unidade;
  const _UserBadge({required this.login, required this.marca, required this.unidade});

  /// A API não expõe um "nome de exibição" separado do login — usamos o
  /// prefixo do email formatado como aproximação (ex: "abitah.rosas" →
  /// "Abitah Rosas").
  String get _nomeAproximado {
    if (login == null || login!.isEmpty) return 'Usuário';
    final prefixo = login!.split('@').first;
    final palavras = prefixo.split(RegExp(r'[._-]+')).where((w) => w.isNotEmpty);
    return palavras
        .map((w) => w[0].toUpperCase() + w.substring(1))
        .join(' ');
  }

  /// Marca + unidade numa linha só (ex: "Pullse (Unidade Centro)") — antes
  /// eram duas linhas separadas; junto com o nome do usuário acima, o
  /// badge fica sempre com só 2 linhas, não 3.
  String? get _linhaMarcaUnidade {
    final temMarca   = marca   != null && marca!.isNotEmpty;
    final temUnidade = unidade != null && unidade!.isNotEmpty;
    if (temMarca && temUnidade) return '${marca!} (${unidade!})';
    if (temMarca) return marca;
    if (temUnidade) return unidade;
    return null;
  }

  /// Limpa a sessão (token + credenciais salvas) e volta pra tela de
  /// login, derrubando toda a pilha de navegação — mesmo padrão já usado
  /// no botão "Desconectar" da SettingsScreen.
  Future<void> _sair(BuildContext context, WidgetRef ref) async {
    await ref.read(authServiceProvider).logout();
    ref.invalidate(apiClientProvider);
    if (!context.mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PopupMenuButton<String>(
      tooltip: '',
      offset: const Offset(0, 44),
      // Sem isso o menu herda o canvasColor escuro do tema global do app
      // (dashboard BLE) e abre com fundo preto — mesmo problema já
      // corrigido nos dropdowns da tela Nova Aula.
      color: PullsePalette.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      itemBuilder: (context) => const [
        PopupMenuItem(
          value: 'sair',
          child: Row(
            children: [
              Icon(Icons.logout_rounded, color: PullsePalette.danger, size: 18),
              SizedBox(width: 10),
              Text(
                'Sair',
                style: TextStyle(
                  color: PullsePalette.danger,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ],
      onSelected: (value) {
        if (value == 'sair') _sair(context, ref);
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                _nomeAproximado,
                style: const TextStyle(
                  color: PullsePalette.text,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              // Marca + unidade numa linha só, discreta — fonte bem menor e
              // cor apagada, serve de contexto (de qual marca/unidade é a
              // sessão), sem competir com o nome do usuário em destaque
              // acima. Junto com o nome, o badge fica com só 2 linhas.
              if (_linhaMarcaUnidade != null)
                Text(
                  _linhaMarcaUnidade!,
                  style: const TextStyle(
                    color: PullsePalette.textMuted,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
            ],
          ),
          const SizedBox(width: 10),
          const CircleAvatar(
            radius: 18,
            backgroundColor: PullsePalette.itemBg,
            child: Icon(Icons.person, color: PullsePalette.textMuted, size: 20),
          ),
          const SizedBox(width: 4),
          const Icon(Icons.expand_more, color: PullsePalette.textMuted),
        ],
      ),
    );
  }
}

// ── Sidebar ──────────────────────────────────────────────────────────────────
//
// Cada callback fica a cargo da tela que instancia o widget — assim este
// arquivo não precisa importar AgendaScreen/NovaAulaScreen/etc (evita
// import circular, já que essas telas importam este arquivo).

class PullseSideNav extends StatelessWidget {
  final PullseNavTarget current;
  final VoidCallback onHome;
  final VoidCallback onNovaAula;
  final VoidCallback onAlunos;
  final VoidCallback onSettings;

  const PullseSideNav({
    super.key,
    required this.current,
    required this.onHome,
    required this.onNovaAula,
    required this.onAlunos,
    required this.onSettings,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 64,
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        color: PullsePalette.card,
        borderRadius: BorderRadius.circular(32),
      ),
      // mainAxisSize.min: o pill fica compacto (do tamanho dos 4 ícones),
      // flutuando no topo — não estica até a altura do card ao lado (ver
      // Align(topCenter) em quem usa este widget).
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _NavIcon(
            icon: Icons.home_rounded,
            active: current == PullseNavTarget.agenda,
            onTap: onHome,
          ),
          const SizedBox(height: 12),
          _NavIcon(
            icon: Icons.library_add_rounded,
            active: current == PullseNavTarget.novaAula,
            onTap: onNovaAula,
          ),
          const SizedBox(height: 12),
          _NavIcon(
            icon: Icons.person_add_rounded,
            active: current == PullseNavTarget.alunos,
            onTap: onAlunos,
          ),
          const SizedBox(height: 12),
          _NavIcon(
            icon: Icons.settings_outlined,
            active: current == PullseNavTarget.settings,
            onTap: onSettings,
          ),
        ],
      ),
    );
  }
}

class _NavIcon extends StatelessWidget {
  final IconData icon;
  final bool active;
  final VoidCallback? onTap;

  const _NavIcon({required this.icon, this.active = false, this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(24),
      onTap: onTap,
      child: Container(
        width: 44, height: 44,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? PullsePalette.accent : PullsePalette.itemBg,
          shape: BoxShape.circle,
        ),
        child: Icon(
          icon,
          color: active ? Colors.white : PullsePalette.textMuted,
          size: 22,
        ),
      ),
    );
  }
}

// ── Skeleton ─────────────────────────────────────────────────────────────────
//
// Peça básica de skeleton loader compartilhada entre as telas — usada
// sempre que uma área não tem dado pra mostrar ainda (loading, lista
// vazia ou falha na API tratados igual: nunca spinner nem erro pro
// usuário). O pulso só roda enquanto [animate] é true — chamar com
// animate:false quando a API já respondeu (dado vazio/erro), senão a
// tela parece estar eternamente carregando algo que já terminou.
class PullseSkeleton extends StatefulWidget {
  final double? width;
  final double? height;
  final BorderRadius borderRadius;
  final bool animate;

  const PullseSkeleton({
    super.key,
    this.width,
    this.height,
    this.borderRadius = const BorderRadius.all(Radius.circular(8)),
    this.animate = true,
  });

  @override
  State<PullseSkeleton> createState() => _PullseSkeletonState();
}

class _PullseSkeletonState extends State<PullseSkeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void initState() {
    super.initState();
    if (widget.animate) _ctrl.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant PullseSkeleton old) {
    super.didUpdateWidget(old);
    if (widget.animate && !old.animate) {
      _ctrl.repeat(reverse: true);
    } else if (!widget.animate && old.animate) {
      _ctrl.stop();
      _ctrl.value = 0;
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) => Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          color: Color.lerp(
            PullsePalette.itemBg,
            PullsePalette.grey,
            0.3 + 0.4 * _ctrl.value,
          ),
          borderRadius: widget.borderRadius,
        ),
      ),
    );
  }
}
