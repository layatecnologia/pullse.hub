import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:unlimit_hub_flutter/data/providers.dart';
import 'package:unlimit_hub_flutter/domain/model/aluno.dart';
import 'package:unlimit_hub_flutter/domain/model/atleta_perfil.dart';
import 'package:unlimit_hub_flutter/domain/model/dispositivo.dart';
import 'package:unlimit_hub_flutter/domain/model/fc_zone.dart';
import 'package:unlimit_hub_flutter/domain/model/participante_aula.dart';
import 'package:unlimit_hub_flutter/domain/model/ranking_aluno.dart';
import 'package:unlimit_hub_flutter/presentation/hub/detail_screen.dart';
import 'package:unlimit_hub_flutter/presentation/hub/gamificacao_overlay.dart';
import 'package:unlimit_hub_flutter/presentation/hub/hub_viewmodel.dart';

/// Fundo do Painel — escuro (ver protótipo), diferente do
/// PullsePalette.pageBg claro usado nas demais telas "internas"
/// (Agenda/Nova Aula/Alunos).
const _kPainelBg = Color(0xFF0B0F0C);

/// Painel — grade com os alunos escalados na próxima aula (era "HubScreen";
/// renomeada para bater com a nomenclatura do resto do app: Agenda →
/// Painel → Nova Aula). Aberta a partir do botão "Iniciar aula" da tela
/// Agenda.
///
/// A escalação (aluno + pulseira) vem de `aula_aluno` via
/// [proximaAulaParticipantesProvider] — não da tabela legada
/// `dispositivo_aluno`, que não é usada em nenhum endpoint da API. Cada
/// card cruza a pulseira do aluno com a sessão BLE ao vivo (por mac) pra
/// mostrar BPM/calorias/%FCmáx quando ela já estiver conectada.
class PainelScreen extends ConsumerStatefulWidget {
  /// Aula ativa (vem do botão "Iniciar aula" da Agenda). Null quando o
  /// Painel é aberto sem uma aula específica — nesse caso a gamificação
  /// por zonas fica desligada (sem idAula não há onde gravar leituras).
  final int? idAula;

  const PainelScreen({super.key, this.idAula});

  @override
  ConsumerState<PainelScreen> createState() => _PainelScreenState();
}

class _PainelScreenState extends ConsumerState<PainelScreen> {
  Timer?    _ticker;
  Duration  _elapsed      = Duration.zero;
  DateTime? _sessionStart;
  String?   _nomeMarca;

  // ── Gamificação por zonas ────────────────────────────────────────────────
  Timer?              _gamificacaoRegistroTimer; // grava leituras (~15s)
  Timer?              _gamificacaoParcialTimer;  // ciclo Painel(50s)↔pódio(10s)
  List<RankingAluno>? _overlayRanking;           // null = overlay fechado
  bool                _overlayFinal = false;
  bool                _encerrando   = false;

  @override
  void initState() {
    super.initState();
    // Painel em tela cheia — some com a barra de status (hora, rede,
    // bateria do tablet) e a barra de navegação (menu de apps) do Android,
    // que não fazem sentido durante a aula (pedido do usuário 2026-07-17).
    // "immersiveSticky": as barras voltam com um swipe da borda, mas se
    // escondem de novo sozinhas — sem isso o professor perderia acesso a
    // elas de vez. Restaurado em dispose() ao sair do Painel.
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _loadMarca();
    _requestBlePermissions();
    // Cronômetro da aula é independente das pulseiras — antes só começava a
    // contar quando `hubState.streamingCount > 0` (primeira pulseira
    // conectada/streaming), então se as pulseiras demorassem a conectar o
    // relógio ficava parado em 00:00:00 mesmo com a aula já rolando (bug
    // reportado 2026-07-17). Agora `_sessionStart` é fixado aqui, na
    // abertura do Painel, e o ticker só faz a conta — nunca espera pulseira
    // nenhuma.
    _sessionStart = DateTime.now();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _elapsed = DateTime.now().difference(_sessionStart!));
    });

    if (widget.idAula != null) {
      ref.read(apiClientProvider).iniciarAula(widget.idAula!).catchError((_) {
        // Idempotente no servidor — falha aqui não impede a aula de
        // acontecer, só o carimbo de dt_inicio (best-effort).
      });
      // Vincula na hora (sem esperar o primeiro tick do timer de 15s) —
      // senão o card fica sem %FCmáx/calorias por até 15s ao abrir o Painel.
      _vincularParticipantesAsPulseiras();
      _gamificacaoRegistroTimer = Timer.periodic(const Duration(seconds: 15), (_) {
        _vincularParticipantesAsPulseiras();
        _registrarLeiturasGamificacao();
      });
      // Ciclo alternado Painel ↔ pódio parcial (pedido do usuário
      // 2026-07-17): grid do Painel fica visível por _kPainelEntreParciais
      // (50s), depois o pódio aparece por _kGamificacaoDuracao (10s) e o
      // ciclo se reagenda sozinho — timer de disparo ÚNICO (não mais
      // Timer.periodic rodando em paralelo à exibição do pódio), cada
      // etapa dispara a próxima explicitamente (ver
      // _agendarProximoParcial/_mostrarGamificacaoParcial). Ex.: aos 50s de
      // aula mostra o ranking até 1min, aos 1min50s mostra de novo até 2min,
      // e assim por diante — cada ciclo de 50s+10s = 1min.
      _agendarProximoParcial();
    }
  }

  /// Quanto tempo o grid do Painel fica visível entre uma exibição do pódio
  /// parcial e a próxima — 50s (pedido do usuário 2026-07-17).
  static const _kPainelEntreParciais = Duration(seconds: 50);

  void _agendarProximoParcial() {
    _gamificacaoParcialTimer = Timer(_kPainelEntreParciais, _mostrarGamificacaoParcial);
  }

  /// Vincula cada participante da aula à pulseira que auto-conectou sozinha
  /// (ver HubViewModel._autoConnectDispositivos) — sem isso o device fica
  /// "anônimo": mostra BPM, mas não tem idAluno nem perfil biométrico
  /// associado, então %FCmáx e calorias no card ficam sempre "--"
  /// (dependem de fcMax/atletaPerfil, calculados só a partir da idade e do
  /// peso do aluno). Idempotente — chamar de novo só atualiza o vínculo,
  /// não reconecta (ver addDevice em hub_viewmodel.dart).
  Future<void> _vincularParticipantesAsPulseiras() async {
    final idAula = widget.idAula;
    if (idAula == null || !mounted) return;

    final participantes = ref
        .read(proximaAulaParticipantesProvider)
        .maybeWhen(data: (l) => l, orElse: () => const <ParticipanteAula>[]);
    final dispositivos = ref
        .read(dispositivosProvider)
        .maybeWhen(data: (l) => l, orElse: () => const <Dispositivo>[]);
    List<Aluno> alunos;
    try {
      alunos = await ref.read(alunosProvider.future);
    } catch (_) {
      return; // tenta de novo no próximo ciclo de 15s
    }
    if (!mounted) return;

    final notifier = ref.read(hubViewModelProvider.notifier);
    for (final p in participantes) {
      final disp = dispositivoPorCodigo(dispositivos, p.numeracaoPulseira);
      if (disp == null) continue;

      Aluno? aluno;
      for (final a in alunos) {
        if (a.id == p.idAluno) { aluno = a; break; }
      }
      final perfil = (aluno != null && aluno.temPerfil)
          ? AtletaPerfil(pesoKg: aluno.pesoKg!, idade: aluno.idade!, sexo: aluno.sexo!)
          : null;

      try {
        await notifier.addDevice(
          disp.mac,
          p.nome,
          isNus: disp.isNus,
          idAluno: p.idAluno,
          atletaPerfil: perfil,
        );
      } catch (_) {
        // Fora de alcance/limite atingido — próximo ciclo tenta de novo.
      }
    }
  }

  /// A cada snapshot (~15s), envia o %FCmáx atual de cada aluno com
  /// pulseira conectada para a API pontuar (aula_aluno_leitura) — mesma
  /// cadência do ReadingBuffer, sem depender dele diretamente.
  Future<void> _registrarLeiturasGamificacao() async {
    final idAula = widget.idAula;
    if (idAula == null || !mounted) return;

    final participantes = ref
        .read(proximaAulaParticipantesProvider)
        .maybeWhen(data: (l) => l, orElse: () => const <ParticipanteAula>[]);
    final dispositivos = ref
        .read(dispositivosProvider)
        .maybeWhen(data: (l) => l, orElse: () => const <Dispositivo>[]);
    final hubState = ref.read(hubViewModelProvider);
    final api = ref.read(apiClientProvider);
    final agora = DateTime.now();

    for (final p in participantes) {
      final disp = dispositivoPorCodigo(dispositivos, p.numeracaoPulseira);
      if (disp == null) continue;
      final live = deviceMetricsPorMac(hubState.deviceList, disp.mac);
      if (live?.bpm == null || live?.pctFcMax == null) continue;

      api.registrarLeituraGamificacao(
        idAula: idAula,
        idAluno: p.idAluno,
        bpm: live!.bpm!,
        pctFcMax: live.pctFcMax!,
        timestamp: agora,
      );
    }
  }

  /// Quanto tempo a gamificação (parcial ou final) fica na tela antes de
  /// voltar sozinha para o Painel — 10s (pedido do usuário 2026-07-17).
  static const _kGamificacaoDuracao = Duration(seconds: 10);

  /// Mostra a parcial da gamificação — fica _kGamificacaoDuracao (10s) na
  /// tela e volta pro Painel sozinha, que por sua vez fica
  /// _kPainelEntreParciais (50s) visível antes do próximo pódio parcial
  /// aparecer (ver _agendarProximoParcial). Ciclo Painel(50s) → pódio(10s)
  /// → Painel(50s) → ... enquanto a aula estiver rolando — cada volta
  /// completa dura 1min.
  Future<void> _mostrarGamificacaoParcial() async {
    final idAula = widget.idAula;
    if (idAula == null || !mounted) return;
    try {
      final ranking = await ref.read(apiClientProvider).getRanking(idAula);
      if (!mounted) return;
      setState(() {
        _overlayRanking = ranking;
        _overlayFinal   = false;
      });
      Future.delayed(_kGamificacaoDuracao, () {
        // _overlayFinal true = aula foi encerrada nesse meio-tempo (ver
        // _encerrarAula) — o resultado final já tomou conta do overlay,
        // não tem próximo ciclo parcial pra agendar.
        if (!mounted || _overlayFinal) return;
        setState(() => _overlayRanking = null);
        _agendarProximoParcial();
      });
    } catch (_) {
      // Falha ao buscar ranking não deve travar a aula — tenta de novo no
      // próximo ciclo, senão o timer de disparo único (não mais periódico)
      // simplesmente morre aqui e o pódio parcial nunca mais aparece.
      if (mounted) _agendarProximoParcial();
    }
  }

  /// Botão "Encerrar aula" do header — pede confirmação, conclui a aula na
  /// API (calcula o bônus de aderência final) e mostra o resultado final
  /// por 10s, voltando pro Painel sozinho em seguida (a aula já está
  /// concluída na API nesse ponto — o Painel continua aberto só pra o
  /// professor terminar de desconectar as pulseiras, se precisar).
  Future<void> _encerrarAula() async {
    final idAula = widget.idAula;
    if (idAula == null || _encerrando) return;

    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1A1D24),
        title: const Text('Encerrar aula', style: TextStyle(color: Colors.white)),
        content: const Text(
          'Isso finaliza a aula e calcula o resultado final da gamificação. Confirma?',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Encerrar')),
        ],
      ),
    );
    if (confirmar != true || !mounted) return;

    setState(() => _encerrando = true);
    try {
      final api = ref.read(apiClientProvider);
      await api.concluirAula(idAula);
      // A API já grava status='C'/dt_fim na tabela aula (AulaRepository.
      // Concluir) — mas sem invalidar esse provider aqui, a Agenda
      // continuava mostrando a aula como se ainda estivesse ativa até o
      // app reabrir. Invalida pra recarregar a lista já com o status novo
      // assim que o professor voltar pra Agenda.
      ref.invalidate(agendaDoDiaProvider);
      final ranking = await api.getRanking(idAula);

      _gamificacaoRegistroTimer?.cancel();
      _gamificacaoParcialTimer?.cancel();

      if (!mounted) return;
      setState(() {
        _overlayRanking = ranking;
        _overlayFinal   = true;
        _encerrando     = false;
      });
      // Antes só escondia o overlay e ficava no Painel — a volta pra tela
      // inicial dependia do botão de engrenagem (removido). Agora, depois
      // do professor ver o ranking final, o próprio "Encerrar aula" já
      // leva de volta pra Agenda (pedido do usuário 2026-07-17).
      Future.delayed(_kGamificacaoDuracao, () {
        if (!mounted || !_overlayFinal) return;
        Navigator.of(context).popUntil((r) => r.isFirst);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _encerrando = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Não foi possível encerrar a aula: $e')),
      );
    }
  }

  Future<void> _loadMarca() async {
    final m = await ref.read(authServiceProvider).getNomeMarca();
    if (mounted) setState(() => _nomeMarca = m);
  }

  /// Solicita permissões de BLE/localização necessárias para scan e conexão.
  ///
  /// Sem isso, o scan (FlutterBluePlus.startScan) falha silenciosamente em
  /// Android e as pulseiras nunca são encontradas — bug identificado em
  /// 2026-07-01 (só as telas de teste pediam essas permissões).
  Future<void> _requestBlePermissions() async {
    final statuses = await [
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      Permission.locationWhenInUse,
    ].request();

    final granted = statuses.values.every((s) => s == PermissionStatus.granted);
    if (!granted && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Permissões de Bluetooth/Localização negadas — as pulseiras não serão encontradas.',
          ),
          duration: Duration(seconds: 6),
        ),
      );
    }
  }

  @override
  void dispose() {
    // Restaura as barras do sistema ao sair do Painel — senão o resto do
    // app (Agenda, Nova Aula) ficaria em tela cheia também, o que não foi
    // pedido.
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _ticker?.cancel();
    _gamificacaoRegistroTimer?.cancel();
    _gamificacaoParcialTimer?.cancel();
    super.dispose();
  }

  String get _durationLabel {
    final h = _elapsed.inHours.toString().padLeft(2, '0');
    final m = _elapsed.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = _elapsed.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final hubState  = ref.watch(hubViewModelProvider);
    final totalKcal = hubState.deviceList.fold<double>(0, (s, d) => s + (d.kcalSessao ?? 0));

    final participantesAsync = ref.watch(proximaAulaParticipantesProvider);
    final dispositivosAsync  = ref.watch(dispositivosProvider);
    final dispositivos = dispositivosAsync.maybeWhen(data: (l) => l, orElse: () => const <Dispositivo>[]);

    return Scaffold(
      // Fundo escuro (ver protótipo) — só o Painel usa esse tom; as demais
      // telas "internas" (Agenda, Nova Aula) continuam com PullsePalette.
      // pageBg claro, então não mexemos na paleta compartilhada.
      backgroundColor: _kPainelBg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              // Breadcrumb "Painel"/"Ranking" removido (pedido do usuário
              // 2026-07-17) — o cabeçalho (pull.se/duração/calorias) já
              // deixa claro onde o professor está, sem precisar do label
              // acima dele.
              _buildHeader(context, totalKcal),
              const SizedBox(height: 16),
              Expanded(
                child: _overlayRanking != null
                    // Sem botão de fechar manual (removido — ver
                    // gamificacao_overlay.dart) — o overlay some sozinho
                    // depois de _kGamificacaoDuracao.
                    ? GamificacaoOverlay(
                        ranking: _overlayRanking!,
                        isFinal: _overlayFinal,
                      )
                    // Mesma lógica do resto do app: loading/vazio/erro nunca
                    // viram spinner ou texto de erro cru — o roster só aparece
                    // quando há dado de verdade.
                    : participantesAsync.when(
                        data: (list) => list.isEmpty
                            ? _buildEmpty(context)
                            : _buildGrid(context, list, dispositivos, hubState),
                        loading: () => _buildEmpty(context),
                        error: (_, __) => _buildEmpty(context),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Header ───────────────────────────────────────────────────────────────────

  Widget _buildHeader(BuildContext context, double totalKcal) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
      decoration: BoxDecoration(
        color: const Color(0xFF1A1D24),
        borderRadius: BorderRadius.circular(28),
      ),
      // Montserrat (Medium/Bold) no header inteiro — pedido do usuário
      // 2026-07-17 (a Gotham pedida antes é fonte comercial licenciada,
      // sem acesso pra baixar). Arquivos enviados pelo usuário, registrados
      // em pubspec.yaml. Via DefaultTextStyle pra pegar timer, calorias e o
      // fallback de texto da logo de uma vez, sem editar cada TextStyle.
      child: DefaultTextStyle.merge(
        style: const TextStyle(fontFamily: 'Montserrat'),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // ── Logo (esquerda) ───────────────────────────────────────────
            //
            // `logo_dark.png` é uma versão pré-recolorida de assets/images/
            // logo.png gerada por script (não um ColorFilter em runtime):
            // o texto "pull.se" (verde bem escuro no original, pensado pra
            // fundo claro) vira branco, mas o ponto laranja da marca
            // (~213,95,0) é preservado — antes o ColorFiltered branco
            // (srcIn) recolorá também o ponto, perdendo o laranja (pedido
            // do usuário 2026-07-17: "o ponto da logo pull.se deve ser
            // laranja"). O "· NOME_MARCA" à direita da logo foi removido
            // (mesmo pedido).
            Image.asset(
              'assets/images/logo_dark.png',
              // Aumentada (22 → 26) a pedido do usuário 2026-07-20.
              height: 26,
              fit: BoxFit.contain,
              errorBuilder: (context, error, stackTrace) => const Text(
                'pull.se',
                style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800),
              ),
            ),

            // ── Duração + calorias da turma (centro) ───────────────────────
            Expanded(
              child: Center(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Aumentado mais uma vez (20/18 → 24/22) a pedido do
                    // usuário 2026-07-17.
                    const Icon(Icons.schedule_rounded, color: Color(0xFFFF7043), size: 24),
                    const SizedBox(width: 8),
                    Text(
                      _durationLabel,
                      style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(width: 26),
                    const Icon(Icons.local_fire_department_rounded, color: Color(0xFFFF7043), size: 24),
                    const SizedBox(width: 8),
                    Text(
                      totalKcal.round().toString(),
                      style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              ),
            ),

            // ── Encerrar aula (direita) ─────────────────────────────────────
            //
            // "Encerrar aula" só aparece quando o Painel tem uma aula ativa
            // (widget.idAula) — dispara o cálculo final da gamificação,
            // grava dt_fim (AulaRepository.Concluir) e agora também volta
            // sozinho pra tela inicial (ver _encerrarAula) — o botão de
            // engrenagem que só voltava pra Agenda foi removido (pedido do
            // usuário 2026-07-17), essa era a única função dele.
            // Só ícone agora, sem o label "Encerrar aula" (pedido do
            // usuário 2026-07-17) — stop_circle_rounded (parar/encerrar) em
            // vez do logout_rounded anterior, mais direto pra representar o
            // fim da sessão. Tooltip mantém a ação identificável sem o
            // texto.
            if (widget.idAula != null)
              Tooltip(
                message: 'Encerrar aula',
                child: InkWell(
                  onTap: _encerrando ? null : _encerrarAula,
                  borderRadius: BorderRadius.circular(20),
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: _encerrando
                        ? const SizedBox(
                            width: 20, height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFFFF7043)),
                          )
                        : const Icon(Icons.stop_circle_rounded, size: 26, color: Color(0xFFFF7043)),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  // ── Grid de alunos da próxima aula ────────────────────────────────────────────

  static const _kGridCrossAxisCount = 4;
  static const _kGridSpacing        = 10.0;
  // Turma "cheia" de referência — 4×4 (16 slots; era 4×3/12) — tamanho de
  // card FIXO, sem esticar. Turmas menores preenchem os slots que sobram
  // com esqueleto em vez de esticar os cards reais pra ocupar a tela toda
  // (mesma regra do ajuste original de 12 cards, pedido do usuário
  // 2026-07-17).
  static const _kGridTotalSlots = 16;

  Widget _buildGrid(
    BuildContext context,
    List<ParticipanteAula> participantes,
    List<Dispositivo> dispositivos,
    HubState hubState,
  ) {
    // Nunca corta aluno de verdade: se a turma tiver mais de 16, mostra
    // todos (mais linhas), só não estica os cards abaixo de 16.
    final totalSlots = participantes.length > _kGridTotalSlots
        ? participantes.length
        : _kGridTotalSlots;

    return GridView.builder(
      padding: EdgeInsets.zero,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: _kGridCrossAxisCount,
        crossAxisSpacing: _kGridSpacing,
        mainAxisSpacing: _kGridSpacing,
        childAspectRatio: 1.85,
      ),
      itemCount: totalSlots,
      itemBuilder: (context, i) {
        if (i >= participantes.length) return const _SkeletonAlunoCard();

        final p = participantes[i];
        final disp = dispositivoPorCodigo(dispositivos, p.numeracaoPulseira);
        final live = disp == null ? null : deviceMetricsPorMac(hubState.deviceList, disp.mac);

        return _AlunoZoneCard(
          participante: p,
          live: live,
          onTap: live == null
              ? null
              : () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => DetailScreen(mac: live.mac)),
                  ),
        );
      },
    );
  }

  // ── Empty state ───────────────────────────────────────────────────────────────

  Widget _buildEmpty(BuildContext context) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withOpacity(0.06),
                border: Border.all(color: Colors.white24, width: 1.5),
              ),
              child: const Icon(Icons.groups_outlined, color: Colors.white38, size: 36),
            ),
            const SizedBox(height: 20),
            const Text('NENHUM ALUNO NA PRÓXIMA AULA',
                style: TextStyle(
                    color: Colors.white54,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 2.0)),
            const SizedBox(height: 6),
            const Text('Adicione alunos pela tela Nova Aula',
                style: TextStyle(color: Colors.white38, fontSize: 11)),
          ],
        ),
      );
}

// ── Sub-widgets ───────────────────────────────────────────────────────────────

/// Slot vago (turma menor que 12) — sem aluno correspondente ainda, então
/// não tem nome/BPM/% pra mostrar, só um placeholder discreto sobre o
/// fundo escuro do Painel. Diferente do card "sem dados" (_kOfflineBg,
/// bege) — esse é pra aluno real sem pulseira conectada; este aqui é pra
/// slot sem aluno nenhum.
class _SkeletonAlunoCard extends StatelessWidget {
  const _SkeletonAlunoCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.04),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withOpacity(0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 70,
            height: 10,
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.10),
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          const SizedBox(height: 10),
          Container(
            width: 40,
            height: 8,
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.08),
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Card de aluno + zona de FC ─────────────────────────────────────────────────
//
// Paleta própria do Painel (protótipo) — não usa FcZone.color (essa
// continua servindo DeviceCard/DetailScreen, que não foram tocados aqui).
// "Descanso" (<50% FCmáx) e "sem pulseira conectada" dividem o mesmo bege
// neutro — visualmente o aluno só "acende" cor quando de fato está em
// esforço. Das zonas com dado ao vivo, quanto mais intensa a zona, mais
// quente/escura a cor (ciano → verde → laranja → vermelho → vermelho escuro).

const _kOfflineBg        = Color(0xFFE3E1D9);
const _kOfflineText      = Color(0xFF57564F);
const _kOfflineTextMuted = Color(0xFF8A8980);

Color _zoneBg(FcZone? z) => switch (z) {
      null              => _kOfflineBg,
      FcZone.rest       => _kOfflineBg,
      FcZone.warmup     => const Color(0xFF29C4E8), // ciano
      FcZone.fatBurn    => const Color(0xFF1FCE7A), // verde
      FcZone.aerobic    => const Color(0xFFFF9416), // laranja
      FcZone.anaerobic  => const Color(0xFFE8342A), // vermelho
      FcZone.peak       => const Color(0xFF3D0B08), // vermelho escuro
    };

bool _zoneNeedsDarkText(FcZone? z) => z == null || z == FcZone.rest;

Color _textPrimary(FcZone? z) => _zoneNeedsDarkText(z) ? _kOfflineText : Colors.white;

Color _textSecondary(FcZone? z) => _zoneNeedsDarkText(z) ? _kOfflineTextMuted : Colors.white70;

class _AlunoZoneCard extends StatelessWidget {
  final ParticipanteAula participante;
  final DeviceMetrics?   live;
  final VoidCallback?    onTap;

  const _AlunoZoneCard({required this.participante, this.live, this.onTap});

  bool get _semDados => live == null || live!.pctFcMax == null;
  FcZone? get _zona => _semDados ? null : FcZoneX.from(live!.pctFcMax!);

  @override
  Widget build(BuildContext context) {
    final zone = _zona;
    final bg = _zoneBg(zone);
    final tp = _textPrimary(zone);
    final ts = _textSecondary(zone);

    return GestureDetector(
      onTap: onTap,
      child: Container(
        // Padding vertical: 16 → 13 → 12 (18/14 → 20/16 → 20/13 → 20/12).
        // O aumento do nome pra 22px reabriu um overflow mínimo de 0.46px
        // ("BOTTOM OVERFLOWED BY 0.46 PIXELS", reportado 2026-07-17) —
        // tirando mais 2px de padding (1 em cima, 1 embaixo) cobre essa
        // sobra com folga, sem mexer em tamanho de fonte.
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(16),
        ),
        // Nome em cima, ocupando a largura toda. Antes o nome ficava no
        // mesmo Row que o %FCmáx (ver comentário abaixo) e o percentual
        // centralizava com base na altura do bloco inteiro (nome + batimento
        // + caloria) — ficando "alto demais" em relação a batimento/caloria.
        // Tirando o nome dessa conta, o %FCmáx passa a centralizar só em
        // relação ao bloco batimento+caloria, alinhando topo com o topo do
        // batimento e base com a base da caloria (pedido do usuário
        // 2026-07-17).
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            // Tipografia exata do Figma (painel de inspeção anexado pelo
            // usuário 2026-07-17): Outfit, weight 600, size 20,
            // letter-spacing -0.4. O spec dizia "line-height: normal"
            // (sem `height:` explícito), mas isso deixava o card
            // "BOTTOM OVERFLOWED" — a métrica de line-height nativa da
            // Outfit no Flutter é bem mais alta que o "normal" do
            // Figma/CSS. `height: 1.0` trava a caixa da linha no tamanho
            // exato da fonte, sem alterar tamanho/peso/espaçamento
            // (bug reportado 2026-07-17).
            // Fonte do nome ajustada pra 22 (20 → 23 → 22) a pedido do
            // usuário 2026-07-17 — maior que o size 20 do spec original do
            // Figma.
            Text(
              participante.nome,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: tp,
                fontFamily: 'Outfit',
                fontSize: 22,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.4,
                height: 1.0,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // ── Batimento + caloria, empilhados (esquerda) ──────────────
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Tipografia exata do Figma pra batimento/calorias
                      // (painel de inspeção anexado 2026-07-17): Outfit,
                      // weight 600, size 27.208, letter-spacing -0.544 —
                      // `height: 1.0` pelo mesmo motivo do nome acima (o
                      // "line-height: normal" do Figma virava uma caixa de
                      // linha bem mais alta no Flutter, causando o
                      // "BOTTOM OVERFLOWED BY 60 PIXELS" reportado
                      // 2026-07-17).
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.favorite, size: 28, color: ts),
                          const SizedBox(width: 8),
                          Text(
                            live?.bpm?.toString() ?? '--',
                            style: TextStyle(
                              color: tp,
                              fontFamily: 'Outfit',
                              fontSize: 27.208,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.544,
                              height: 1.0,
                            ),
                          ),
                        ],
                      ),
                      Transform.translate(
                        offset: const Offset(0, 2),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.local_fire_department_rounded, size: 28, color: ts),
                            const SizedBox(width: 8),
                            Text(
                              live?.kcalSessao != null ? live!.kcalSessao!.toStringAsFixed(0) : '--',
                              style: TextStyle(
                                color: tp,
                                fontFamily: 'Outfit',
                                fontSize: 27.208,
                                fontWeight: FontWeight.w600,
                                letterSpacing: -0.544,
                                height: 1.0,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                // ── %FCmáx (direita) — mesma altura de batimento+caloria ────
                // Tipografia exata do Figma (painel de inspeção anexado
                // 2026-07-17): o número usa Outfit 700/100px/-2px de
                // letter-spacing, e o símbolo "%" tem o PRÓPRIO estilo
                // (Outfit 700/24px/-0.24px) — bem menor que o número, por
                // isso separado num TextSpan em vez de um Text só.
                // `height: 1.0` nos dois — sem isso o "line-height: normal"
                // do Figma virava uma linha de ~120px de altura (line-height
                // nativo da Outfit p/ fonte de 100px), estourando o card em
                // 60px (bug reportado 2026-07-17: "BOTTOM OVERFLOWED").
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: zone == null ? '--' : '${live!.pctFcMax}',
                        style: TextStyle(
                          color: tp,
                          fontFamily: 'Outfit',
                          fontSize: 100,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -2,
                          height: 1.0,
                        ),
                      ),
                      TextSpan(
                        text: '%',
                        style: TextStyle(
                          color: tp,
                          fontFamily: 'Outfit',
                          fontSize: 24,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.24,
                          height: 1.0,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
