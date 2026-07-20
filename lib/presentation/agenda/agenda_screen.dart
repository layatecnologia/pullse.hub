import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:unlimit_hub_flutter/data/providers.dart';
import 'package:unlimit_hub_flutter/domain/model/aula_agenda.dart';
import 'package:unlimit_hub_flutter/domain/model/dispositivo.dart';
import 'package:unlimit_hub_flutter/domain/model/participante_aula.dart';
import 'package:unlimit_hub_flutter/presentation/aluno/cadastrar_aluno_dialog.dart';
import 'package:unlimit_hub_flutter/presentation/aula/nova_aula_screen.dart';
import 'package:unlimit_hub_flutter/presentation/hub/painel_screen.dart';
import 'package:unlimit_hub_flutter/presentation/hub/hub_viewmodel.dart';
import 'package:unlimit_hub_flutter/presentation/settings/settings_screen.dart';
import 'package:unlimit_hub_flutter/presentation/shell/pullse_shell.dart';

// _proximaAula / proximaAulaParticipantesProvider / dispositivoPorCodigo
// agora vivem em data/providers.dart (compartilhados com PainelScreen, sem
// import circular) — deviceMetricsPorMac vive em hub_viewmodel.dart.

class AgendaScreen extends ConsumerStatefulWidget {
  const AgendaScreen({super.key});

  @override
  ConsumerState<AgendaScreen> createState() => _AgendaScreenState();
}

class _AgendaScreenState extends ConsumerState<AgendaScreen> {
  @override
  void initState() {
    super.initState();
    // Sem isso o auto-connect do HubViewModel (ver hub_viewmodel.dart,
    // _autoConnectDispositivos) falha silenciosamente em Android — mesmo
    // bug de permissão já corrigido no Painel em 2026-07-01, só que a
    // Agenda é a tela inicial e monta o HubViewModel antes do Painel.
    _requestBlePermissions();
  }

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
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PullsePalette.pageBg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              const PullseTopBar(),
              const SizedBox(height: 16),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Align(
                      alignment: Alignment.center,
                      child: PullseSideNav(
                        current: PullseNavTarget.agenda,
                        onHome: () {},
                        onNovaAula: () => Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => const NovaAulaScreen()),
                        ),
                        onAlunos: () => showCadastrarAlunoDialog(context),
                        onSettings: () => Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => const SettingsScreen()),
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    const Expanded(flex: 6, child: _AgendaListCard()),
                    const SizedBox(width: 16),
                    // flex 5 (contra o 6 da lista à esquerda) — mais largo
                    // que o SizedBox(width: 320) fixo de antes, pra chegar
                    // mais perto da proporção do mockup.
                    //
                    // "Próxima aula" e "Nível de bateria" viviam em dois
                    // cards separados (com um SizedBox(height:16) entre
                    // eles) — o novo protótipo (2026-07-17) funde os dois
                    // num card único, então agora é um widget só.
                    const Expanded(
                      flex: 5,
                      child: _ProximaAulaEDispositivosCard(),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Lista de aulas ───────────────────────────────────────────────────────────

const _kMinAgendaSlots = 7;

/// Vaga vazia no fim da lista — puro preenchimento visual (ver
/// `_kMinAgendaSlots`), não representa nenhuma aula real. Contorno
/// pontilhado (pontos, não traços) bem fino e sutil, conforme o print —
/// tentativa anterior com borda sólida ficou errada, o print realmente
/// mostra pontilhado, só que muito mais fino que o traçado original.
class _AgendaEmptySlot extends StatelessWidget {
  const _AgendaEmptySlot();

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _DottedRRectPainter(
        radius: 14,
        color: PullsePalette.grey.withOpacity(0.6),
      ),
      child: Container(
        height: 64,
        width: double.infinity,
        decoration: BoxDecoration(
          color: PullsePalette.itemBg,
          borderRadius: BorderRadius.circular(14),
        ),
      ),
    );
  }
}

/// Contorno pontilhado (pontinhos, não travessões) de um retângulo
/// arredondado — desenhado à mão percorrendo o path do `RRect`, já que o
/// Flutter não tem suporte nativo a isso. Pontos pequenos e bem espaçados
/// pra ficar fino/discreto, diferente do traçado grosso usado antes.
class _DottedRRectPainter extends CustomPainter {
  final double radius;
  final Color color;
  final double dotRadius;
  final double gap;

  const _DottedRRectPainter({
    required this.radius,
    required this.color,
    this.dotRadius = 0.8,
    this.gap = 5,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    );
    final paint = Paint()..color = color;

    for (final metric in (Path()..addRRect(rrect)).computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final tangent = metric.getTangentForOffset(distance);
        if (tangent != null) {
          canvas.drawCircle(tangent.position, dotRadius, paint);
        }
        distance += gap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DottedRRectPainter old) =>
      old.color != color || old.radius != radius;
}

class _AgendaListCard extends ConsumerWidget {
  const _AgendaListCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final agendaAsync = ref.watch(agendaDoDiaProvider);
    final selecionadaId = ref.watch(selectedAulaIdProvider);

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: PullsePalette.card,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _formatDateHeader(DateTime.now()),
            style: const TextStyle(
              color: PullsePalette.textMuted,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'AGENDA | AULAS',
            style: TextStyle(
              color: PullsePalette.text,
              fontSize: 22,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 20),
          Expanded(
            child: agendaAsync.when(
              data: (list) {
                if (list.isEmpty) return const _AgendaListSkeleton(animate: false);
                // Sem seleção manual ainda, o destaque cai no mesmo item que
                // já está sendo mostrado nos cards de Aula/Nível de bateria
                // (aulaEmDestaque) — assim o primeiro item da lista já
                // aparece marcado ao abrir a tela, em vez de nenhum.
                final destaqueId = aulaEmDestaque(list, selecionadaId)?.idAula;
                return ListView.separated(
                  // Preenche até um mínimo de 7 "vagas" com placeholders
                  // vazios quando há poucas aulas no dia — evita o card
                  // parecer incompleto/cortado, só efeito visual.
                  itemCount: list.length < _kMinAgendaSlots ? _kMinAgendaSlots : list.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (context, i) => i < list.length
                      ? _AulaCard(aula: list[i], selecionada: list[i].idAula == destaqueId)
                      : const _AgendaEmptySlot(),
                );
              },
              // Enquanto carrega, sem aulas ou com falha na API, mostramos o
              // mesmo skeleton — nunca texto de erro (tablet fica montado na
              // recepção, sem alguém pra tratar mensagem de erro). Só pulsa
              // durante o loading real; depois que a API respondeu, para.
              loading: () => const _AgendaListSkeleton(),
              error: (_, __) => const _AgendaListSkeleton(animate: false),
            ),
          ),
        ],
      ),
    );
  }
}

// Tom mais saturado que PullsePalette.itemBg — só pra linha da aula, que
// precisa se destacar claramente do branco do card (itemBg sozinho fica
// perto demais do branco e a lista parecia "lavada" comparada ao mockup).
const _kAulaRowBg = Color(0xFFE8E6D9);

class _AulaCard extends ConsumerWidget {
  final AulaAgenda aula;
  // Se este item é a "aula em destaque" atual (ver aulaEmDestaque em
  // data/providers.dart) — calculado uma vez em _AgendaListCard a partir da
  // mesma lista, pra que o primeiro item já venha marcado ao abrir a tela
  // (antes de qualquer clique), e não só depois de uma seleção manual.
  final bool selecionada;
  const _AulaCard({required this.aula, required this.selecionada});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Clicar na aula a torna a "aula em destaque" nos cards de Próxima
    // aula/Nível de bateria (ver aulaEmDestaque em data/providers.dart) —
    // os dois recarregam sozinhos por já observarem selectedAulaIdProvider.
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => ref.read(selectedAulaIdProvider.notifier).state = aula.idAula,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: _kAulaRowBg,
          borderRadius: BorderRadius.circular(14),
          // Seleção "evidente mas discreta": só uma borda fina na cor de
          // destaque do app, sem preencher o fundo nem mudar o tamanho do
          // card — não compete visualmente com o resto da lista.
          border: selecionada
              ? Border.all(color: PullsePalette.accent, width: 1.8)
              : null,
        ),
        child: Row(
          children: [
            _ZonaBadge(aula: aula),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${_formatHora(aula.dtAgendamento)} | PROF. ${aula.nomeProfessor.toUpperCase()}',
                    style: const TextStyle(
                      color: PullsePalette.text,
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'OBJETIVO: ${aula.objetivoLabel} | QTD ALUNOS: ${aula.qtdAlunos}',
                    style: const TextStyle(
                      color: PullsePalette.text,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            // O "toque" (ripple/splash) do botão "..." usava o cinza
            // padrão do Theme global — troca pra laranja (mesma cor da
            // borda/ícone) só nesse botão, sem afetar o resto do app
            // (pedido do usuário 2026-07-17).
            Theme(
              data: Theme.of(context).copyWith(
                splashColor: PullsePalette.accent.withOpacity(0.25),
                highlightColor: PullsePalette.accent.withOpacity(0.15),
              ),
              child: PopupMenuButton<String>(
                tooltip: '',
                offset: const Offset(0, 36),
                // Fundo laranja (mesmo tom do botão "..." que abre o menu) +
                // texto/ícone branco — revertido de cinza pra laranja a
                // pedido do usuário 2026-07-17.
                color: PullsePalette.accent,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                itemBuilder: (context) => const [
                  PopupMenuItem(
                    value: 'editar',
                    child: Row(
                      children: [
                        Icon(Icons.edit_outlined, color: Colors.white, size: 18),
                        SizedBox(width: 10),
                        Text('Editar', style: TextStyle(color: Colors.white)),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: 'remover',
                    child: Row(
                      children: [
                        Icon(Icons.delete_outline, color: Colors.white, size: 18),
                        SizedBox(width: 10),
                        Text('Remover', style: TextStyle(color: Colors.white)),
                      ],
                    ),
                  ),
                ],
                onSelected: (value) {
                  if (value == 'editar') {
                    Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => NovaAulaScreen(aulaParaEditar: aula)),
                    );
                  } else if (value == 'remover') {
                    _confirmarRemocao(context, ref);
                  }
                },
                child: Container(
                  width: 32,
                  height: 32,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    // Botão "..." laranja (pedido do usuário 2026-07-17) — o
                    // menu que ele abre continua cinza (ver PopupMenuButton.
                    // color acima).
                    border: Border.fromBorderSide(
                      BorderSide(color: PullsePalette.accent, width: 2.2),
                    ),
                  ),
                  child: const Icon(Icons.more_horiz, color: PullsePalette.accent, size: 22),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Confirma antes de apagar — a aula some junto com todas as matrículas
  /// (aula_aluno) em cascata no banco, sem volta.
  Future<void> _confirmarRemocao(BuildContext context, WidgetRef ref) async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remover aula?'),
        content: Text(
          'A aula das ${_formatHora(aula.dtAgendamento)} e todos os alunos '
          'matriculados nela serão removidos. Essa ação não pode ser desfeita.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Remover', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (confirmar != true) return;

    try {
      await ref.read(apiClientProvider).removerAula(aula.idAula);
      // Se a aula removida era a selecionada manualmente, volta pro
      // comportamento automático (próxima aula) — senão os cards de resumo
      // ficariam tentando mostrar uma aula que não existe mais.
      if (ref.read(selectedAulaIdProvider) == aula.idAula) {
        ref.read(selectedAulaIdProvider.notifier).state = null;
      }
      ref.invalidate(agendaDoDiaProvider);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Não foi possível remover a aula.')),
        );
      }
    }
  }
}

class _ZonaBadge extends StatelessWidget {
  final AulaAgenda aula;
  const _ZonaBadge({required this.aula});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40, height: 40,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        color: PullsePalette.card,
        shape: BoxShape.circle,
      ),
      // Mesmo padrão do círculo do PRÓXIMA AULA — sempre número, sem o
      // ícone de fogo condicional, pra ficar consistente nos dois lugares.
      child: Text(
        aula.ordemZona?.toString() ?? '–',
        style: const TextStyle(
          color: PullsePalette.accent,
          fontSize: 16,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}

// ── Próxima aula + Nível de bateria (card único) ────────────────────────────
//
// Um card só (protótipo 2026-07-17) — antes eram dois cards empilhados
// (_ProximaAulaCard + _DispositivosAulaCard, com um SizedBox(height:16)
// entre eles). A parte de cima (aula) tem altura fixa de conteúdo; só o
// grid de dispositivos, no final, é Expanded pra ocupar o resto do card.

const _kDispositivoSlots = 16;

class _ProximaAulaEDispositivosCard extends ConsumerWidget {
  const _ProximaAulaEDispositivosCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final agendaAsync        = ref.watch(agendaDoDiaProvider);
    final selecionadaId      = ref.watch(selectedAulaIdProvider);
    final dispositivosAsync  = ref.watch(dispositivosProvider);
    final participantesAsync = ref.watch(proximaAulaParticipantesProvider);
    final hubState           = ref.watch(hubViewModelProvider);

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: PullsePalette.card,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          agendaAsync.when(
            data: (list) {
              final aula = aulaEmDestaque(list, selecionadaId);
              return aula == null
                  ? const _ProximaAulaSkeleton(animate: false)
                  : _ProximaAulaConteudo(aula: aula);
            },
            // Mesma lógica da lista: loading/erro tratados como "sem
            // próxima aula ainda" — mostra skeleton em vez de spinner ou
            // erro. Só pulsa durante o loading real.
            loading: () => const _ProximaAulaSkeleton(),
            error: (_, __) => const _ProximaAulaSkeleton(animate: false),
          ),
          // Espaço reduzido (pedido do usuário 2026-07-17) — era 20, ficava
          // grande demais entre "ALUNOS NA AULA" e a contagem de
          // dispositivos logo abaixo.
          const SizedBox(height: 8),
          // Label "NÍVEL DE BATERIA" removido (pedido do usuário
          // 2026-07-17) — só a contagem "N DISPOSITIVOS" abaixo continua.
          Text(
            dispositivosAsync.maybeWhen(
              data: (list) => '${list.length} DISPOSITIVOS',
              orElse: () => '– DISPOSITIVOS',
            ),
            style: const TextStyle(
              color: PullsePalette.text,
              fontSize: 20,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 16),
          Expanded(
            // Mesma lógica das outras áreas da tela: loading/vazio/erro
            // viram skeleton, nunca spinner ou texto de erro cru. Só pulsa
            // durante o loading real.
            child: dispositivosAsync.when(
              data: (dispositivos) => dispositivos.isEmpty
                  ? const _BateriaSkeleton(animate: false)
                  : _DispositivosGrid(
                      dispositivos: dispositivos,
                      participantes: participantesAsync.maybeWhen(
                        data: (l) => l,
                        orElse: () => const <ParticipanteAula>[],
                      ),
                      hubState: hubState,
                    ),
              loading: () => const _BateriaSkeleton(),
              error: (_, __) => const _BateriaSkeleton(animate: false),
            ),
          ),
        ],
      ),
    );
  }
}

/// Conteúdo da "próxima aula" propriamente dito — extraído do antigo
/// _ProximaAulaCard pra ser só a parte de cima do card único acima.
/// "Objetivo" e "Alunos na aula" viraram duas linhas separadas (antes
/// era uma linha só "OBJETIVO: X | QTD ALUNOS: Y"), batendo com o
/// protótipo: objetivo acima do botão, alunos na aula abaixo dele.
class _ProximaAulaConteudo extends StatelessWidget {
  final AulaAgenda aula;
  const _ProximaAulaConteudo({required this.aula});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'PRÓXIMA AULA',
          style: TextStyle(
            color: PullsePalette.textMuted,
            fontSize: 12,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.5,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '${_formatHora(aula.dtAgendamento)} | PROF. ${aula.nomeProfessor.toUpperCase()}',
          style: const TextStyle(
            color: PullsePalette.text,
            fontSize: 20,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 16),
        // Caixa retangular (não mais círculo) ocupando a largura do
        // card, com um círculo branco centralizado mostrando sempre
        // o número da zona — o ícone de fogo saiu daqui (segue só no
        // _ZonaBadge da lista de aulas).
        Container(
          width: double.infinity,
          height: 108,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: PullsePalette.itemBg,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Container(
            width: 88, height: 88,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: PullsePalette.card,
              shape: BoxShape.circle,
            ),
            child: Text(
              aula.ordemZona?.toString() ?? '–',
              style: const TextStyle(
                color: PullsePalette.accent,
                fontSize: 36,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'OBJETIVO: ${aula.objetivoLabel}',
          style: const TextStyle(
            color: PullsePalette.text,
            fontSize: 13,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          height: 56,
          child: ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: PullsePalette.accent,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
              ),
            ),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => PainelScreen(idAula: aula.idAula)),
            ),
            child: const Text(
              'Iniciar aula',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'ALUNOS NA AULA: ${aula.qtdAlunos}',
          style: const TextStyle(
            color: PullsePalette.textMuted,
            fontSize: 12,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.3,
          ),
        ),
      ],
    );
  }
}

// ── Nível de bateria ──────────────────────────────────────────────────────────
//
// Uma célula por pulseira cadastrada na unidade (não só as já escaladas na
// próxima aula) — sempre mostra no mínimo `_kDispositivoSlots` (16) devices,
// completando com placeholders cinza se a unidade tiver menos. Se a
// pulseira já estiver conectada via BLE, cruza com a sessão ao vivo
// (hubState) pra mostrar a bateria de verdade; senão fica cinza com "00%".
// Quando a pulseira já está escalada num aluno da próxima aula (via
// aula_aluno), o primeiro nome do aluno aparece numa segunda linha.

/// Grade de pulseiras da unidade — sempre no mínimo [_kDispositivoSlots]
/// células (completa com placeholders cinza se a unidade tiver menos
/// dispositivos cadastrados; nunca esconde se tiver mais).
class _DispositivosGrid extends StatelessWidget {
  final List<Dispositivo> dispositivos;
  final List<ParticipanteAula> participantes;
  final HubState hubState;

  const _DispositivosGrid({
    required this.dispositivos,
    required this.participantes,
    required this.hubState,
  });

  @override
  Widget build(BuildContext context) {
    // Numeração da pulseira -> primeiro nome do aluno já escalado nela na
    // próxima aula (se houver matrícula com essa pulseira).
    final nomePorNumeracao = <String, String>{
      for (final p in participantes)
        if (p.numeracaoPulseira != null) p.numeracaoPulseira!: p.nome,
    };

    final ordenados = [...dispositivos]
      ..sort((a, b) =>
          (int.tryParse(a.codigo) ?? 0).compareTo(int.tryParse(b.codigo) ?? 0));

    final total =
        ordenados.length < _kDispositivoSlots ? _kDispositivoSlots : ordenados.length;

    const crossAxisCount = 4;
    const spacing = 8.0;
    final rows = (total / crossAxisCount).ceil();

    // childAspectRatio fixo (1.5) fazia as células ficarem mais altas do
    // que o espaço realmente disponível no card (que compete com a altura
    // do _ProximaAulaCard acima) — resultado: a 3ª linha (últimos 4 slots,
    // completando os 12 de _kDispositivoSlots) era cortada silenciosamente
    // pelo Expanded, sem overflow visível (só 8 dos 12 dispositivos
    // apareciam no tablet real). Calculando o aspect ratio a partir do
    // espaço disponível garante que todas as `rows` linhas sempre cabem.
    //
    // Sem clamp no ratio: em telas mais baixas/tablets específicos, a
    // proporção necessária pra caber todas as linhas passava de 2.2 (limite
    // que existia aqui antes) — o clamp forçava células mais altas que o
    // espaço disponível, cortando a última linha de novo (o mesmo bug que
    // esse cálculo dinâmico deveria evitar). Preferível ter células mais
    // "achatadas" do que conteúdo cortado.
    return LayoutBuilder(
      builder: (context, constraints) {
        final cellWidth =
            (constraints.maxWidth - spacing * (crossAxisCount - 1)) / crossAxisCount;
        final availableHeight = constraints.maxHeight - spacing * (rows - 1);
        final cellHeight = availableHeight / rows;
        final aspectRatio = cellHeight > 0 ? cellWidth / cellHeight : 1.5;

        return GridView.builder(
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            mainAxisSpacing: spacing,
            crossAxisSpacing: spacing,
            childAspectRatio: aspectRatio,
          ),
          itemCount: total,
          itemBuilder: (context, i) {
            // Posição além do inventário real — placeholder vazio, sem
            // dispositivo cadastrado ali.
            if (i >= ordenados.length) {
              return _DispositivoChip(
                rotulo: 'P${(i + 1).toString().padLeft(2, '0')}',
                percentual: '00',
                cor: PullsePalette.grey,
              );
            }

            final d = ordenados[i];
            final live = deviceMetricsPorMac(hubState.deviceList, d.mac);
            // "Conectado" exige bateria já recebida (não só state !=
            // disconnected) — com o auto-connect (hub_viewmodel.dart), toda
            // pulseira cadastrada tenta conectar o tempo todo, então uma
            // pulseira desligada fica em DeviceState.connecting (tentando,
            // sem sucesso) em vez de disconnected — sem essa checagem ela
            // aparecia verde com 00%, como se estivesse ok e sem carga.
            final conectado = live?.battery != null;
            final pct = conectado ? live!.battery!.toString().padLeft(2, '0') : '00';
            final numeracao = int.tryParse(d.codigo)?.toString().padLeft(2, '0') ?? d.codigo;
            // Abaixo de 15%: vermelho. Entre 15% e 30%: amarelo. Acima de
            // 30%: verde (pedido do usuário 2026-07-17).
            final bateria = live?.battery;
            final cor = !conectado
                ? PullsePalette.grey
                : bateria! < 15
                    ? PullsePalette.danger
                    : bateria <= 30
                        ? PullsePalette.warning
                        : PullsePalette.green;

            return _DispositivoChip(
              rotulo: 'P$numeracao',
              percentual: pct,
              nomeAluno: nomePorNumeracao[d.codigo]?.trim().split(RegExp(r'\s+')).first,
              cor: cor,
            );
          },
        );
      },
    );
  }
}

/// Célula individual da grade de bateria: ícone + "P01: 33%", com o
/// primeiro nome do aluno numa segunda linha quando a pulseira já está
/// escalada na próxima aula.
class _DispositivoChip extends StatelessWidget {
  final String rotulo;
  final String percentual;
  final String? nomeAluno;
  final Color cor;

  const _DispositivoChip({
    required this.rotulo,
    required this.percentual,
    this.nomeAluno,
    required this.cor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: cor,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Ícone à esquerda, centralizado verticalmente em relação às
          // duas linhas de texto (rótulo + aluno) ao lado dele.
          const Icon(Icons.watch_rounded, color: Colors.white, size: 30),
          const SizedBox(width: 6),
          Flexible(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Text(
                  '$rotulo: $percentual%',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                // Segunda linha sempre presente (nome do aluno ou "..."
                // quando a pulseira ainda não tem ninguém escalado) — sem
                // isso, chips com e sem nome ficam com alturas de
                // conteúdo diferentes dentro da mesma célula e o rótulo
                // de cima (P0X: XX%) desalinha de linha pra linha na
                // grade.
                Text(
                  (nomeAluno != null && nomeAluno!.isNotEmpty) ? nomeAluno! : '...',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ── Skeleton loaders ─────────────────────────────────────────────────────────
//
// Usados sempre que uma área não tem dado pra mostrar ainda — loading,
// lista vazia ou falha na API são tratados igual: nunca aparece spinner
// nem texto de erro pro usuário, só o placeholder.
//
// O pulso só roda enquanto [animate] é true (chamada em loading, quando a
// requisição de fato ainda está em voo). Depois que a API respondeu — lista
// vazia ou erro — o skeleton fica parado, senão pareceria que a tela está
// eternamente carregando algo que já terminou.

/// Bloco cinza que pulsa suavemente — a "peça" básica de todo skeleton
/// desta tela.
class _Skeleton extends StatefulWidget {
  final double? width;
  final double? height;
  final BorderRadius borderRadius;
  final bool animate;

  const _Skeleton({
    this.width,
    this.height,
    this.borderRadius = const BorderRadius.all(Radius.circular(8)),
    this.animate = true,
  });

  @override
  State<_Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<_Skeleton> with SingleTickerProviderStateMixin {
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
  void didUpdateWidget(covariant _Skeleton old) {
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

/// Skeleton de um card de aula — mesmo formato de [_AulaCard].
class _AulaCardSkeleton extends StatelessWidget {
  final bool animate;
  const _AulaCardSkeleton({this.animate = true});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: PullsePalette.itemBg.withOpacity(0.5),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          _Skeleton(
            width: 40, height: 40,
            borderRadius: BorderRadius.circular(20),
            animate: animate,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Skeleton(width: 160, height: 12, animate: animate),
                const SizedBox(height: 8),
                _Skeleton(width: 220, height: 10, animate: animate),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Skeleton da lista inteira de agenda (5 linhas).
class _AgendaListSkeleton extends StatelessWidget {
  final bool animate;
  const _AgendaListSkeleton({this.animate = true});

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      itemCount: 5,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (_, __) => _AulaCardSkeleton(animate: animate),
    );
  }
}

/// Skeleton do card "Próxima aula" — mesmo formato do conteúdo real.
class _ProximaAulaSkeleton extends StatelessWidget {
  final bool animate;
  const _ProximaAulaSkeleton({this.animate = true});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Skeleton(width: 90, height: 10, animate: animate),
        const SizedBox(height: 10),
        _Skeleton(width: 180, height: 16, animate: animate),
        const SizedBox(height: 16),
        Center(
          child: _Skeleton(
            width: 140, height: 140,
            borderRadius: const BorderRadius.all(Radius.circular(70)),
            animate: animate,
          ),
        ),
        const SizedBox(height: 16),
        _Skeleton(width: double.infinity, height: 12, animate: animate),
        const SizedBox(height: 16),
        _Skeleton(
          width: double.infinity,
          height: 46,
          borderRadius: BorderRadius.circular(6),
          animate: animate,
        ),
      ],
    );
  }
}

/// Skeleton do grid de bateria (8 chips).
class _BateriaSkeleton extends StatelessWidget {
  final bool animate;
  const _BateriaSkeleton({this.animate = true});

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 4,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 1.5,
      ),
      itemCount: _kDispositivoSlots,
      itemBuilder: (_, __) => _Skeleton(animate: animate),
    );
  }
}

// ── Formatação de data/hora (sem depender de locale do intl) ────────────────

const _kMeses = [
  'JANEIRO', 'FEVEREIRO', 'MARÇO', 'ABRIL', 'MAIO', 'JUNHO',
  'JULHO', 'AGOSTO', 'SETEMBRO', 'OUTUBRO', 'NOVEMBRO', 'DEZEMBRO',
];

String _formatDateHeader(DateTime d) =>
    '${d.day} DE ${_kMeses[d.month - 1]} DE ${d.year}';

String _formatHora(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
