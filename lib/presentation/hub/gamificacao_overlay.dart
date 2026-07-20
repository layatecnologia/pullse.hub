import 'package:flutter/material.dart';
import 'package:unlimit_hub_flutter/domain/model/ranking_aluno.dart';
import 'package:unlimit_hub_flutter/presentation/shell/pullse_shell.dart';

/// Ranking da gamificação por zonas — pódio (1º/2º/3º, com foto do aluno ou
/// iniciais como fallback) num painel escuro à esquerda, lista completa
/// colorida por terço do ranking à direita, num card claro (Recommended:
/// 1º terço verde, 2º terço vermelho, 3º terço vermelho escuro).
///
/// Ocupa a mesma área de conteúdo do grid de alunos no Painel — o cabeçalho
/// (pull.se + duração + calorias) continua vindo de fora, do PainelScreen,
/// só a breadcrumb acima muda de "Painel" pra "Ranking" enquanto isso está
/// visível (ver painel_screen.dart).
class GamificacaoOverlay extends StatelessWidget {
  final List<RankingAluno> ranking;
  final bool                isFinal;

  // `onClose`/botão (X) removidos (pedido do usuário 2026-07-17) — o
  // overlay já some sozinho depois de _kGamificacaoDuracao (ver
  // painel_screen.dart), então o fechamento manual era redundante.
  const GamificacaoOverlay({
    super.key,
    required this.ranking,
    required this.isFinal,
  });

  // Faixas de posição FIXAS (4-6 verde, 7-10 vermelho, 11+ vinho) — antes
  // dividia a lista em terços proporcionais ao total de alunos, então a cor
  // de cada linha mudava conforme o tamanho da turma (numa turma de 6, a
  // posição 5 podia cair no "2º terço" vermelho; numa de 12, a mesma
  // posição 5 caía no "1º terço" verde). O protótipo pede posição absoluta,
  // sempre a mesma cor pro mesmo lugar no ranking, independente de quantos
  // alunos tem na aula (pedido do usuário 2026-07-17).
  static Color corPorPosicao(int posicao) {
    if (posicao <= 6)  return const Color(0xFF1FCE7A); // 4º–6º — verde
    if (posicao <= 10) return const Color(0xFFE8342A); // 7º–10º — vermelho
    return const Color(0xFF3D0B08);                     // 11º+ — vinho
  }

  @override
  Widget build(BuildContext context) {
    final top3  = ranking.take(3).toList();
    final resto = ranking.length > 3 ? ranking.sublist(3) : const <RankingAluno>[];

    // Poppins aplicada em TODO texto desta tela (pódio, ranking, nomes,
    // pontos, iniciais do avatar) via DefaultTextStyle — mais simples e
    // menos propenso a esquecer algum Text do que editar cada TextStyle
    // (que já define cor/peso/tamanho próprios) individualmente. Como
    // nenhum desses TextStyle define fontFamily, o merge do
    // DefaultTextStyle preenche esse campo com 'Poppins' em todos eles,
    // sem precisar tocar no resto do estilo (pedido do usuário
    // 2026-07-17).
    return DefaultTextStyle.merge(
      style: const TextStyle(fontFamily: 'Poppins'),
      child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ── Pódio (esquerda) ───────────────────────────────────────────────
        Expanded(
          flex: 5,
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: const Color(0xFF0E1A14),
              borderRadius: BorderRadius.circular(20),
            ),
            // Label "PARCIAL DA AULA"/"RESULTADO FINAL" e o botão de fechar
            // (X) removidos (pedido do usuário 2026-07-17) — o overlay some
            // sozinho depois do tempo configurado em painel_screen.dart
            // (_kGamificacaoDuracao), então o X era redundante.
            child: Column(
              children: [
                Expanded(
                  child: ranking.isEmpty
                      ? const Center(
                          child: Text(
                            'AINDA SEM LEITURAS\nPARA PONTUAR',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Colors.white24, fontSize: 12, fontWeight: FontWeight.w700),
                          ),
                        )
                      : _Podio(top3: top3),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 16),
        // ── Lista completa (direita) ────────────────────────────────────────
        //
        // Turmas pequenas (ex.: 3 alunos, só o pódio) deixavam esse painel
        // inteiro em branco — preenchemos as posições que faltam com linhas
        // de esqueleto (placeholder cinza, sem dado nenhum) até ocupar toda
        // a altura disponível, em vez de um vazio branco chocando com o
        // protótipo.
        Expanded(
          flex: 4,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: PullsePalette.card,
              borderRadius: BorderRadius.circular(20),
            ),
            // Outfit na listagem de posições 4-16 inteira (número, nome,
            // pontos) — pedido do usuário 2026-07-17, spec tirada do
            // Figma (font Outfit, weight 700). O tamanho/espaçamento
            // exatos do painel (24px, -2% letter-spacing) só valem pro
            // nome especificamente (ver _RankingRow) — os outros textos
            // da linha só ganham a família, mantendo o tamanho atual.
            child: DefaultTextStyle.merge(
              style: const TextStyle(fontFamily: 'Outfit'),
              child: LayoutBuilder(
              builder: (context, constraints) {
                // Grid lateral fixo em 13 linhas — posições 4 a 16 (mesmo
                // limite de 16 dispositivos/alunos por turma usado no
                // Painel e na Agenda), sempre as mesmas 13, nunca mais nem
                // menos. Antes a quantidade de linhas variava com a altura
                // disponível (maxRows calculado a partir de uma rowHeight
                // fixa de 44px), o que podia deixar uma sobra de espaço
                // vazio embaixo se a altura não fosse múltiplo exato de
                // (rowHeight + separator). Agora é o inverso: o número de
                // linhas é fixo e a ALTURA de cada linha que se ajusta pra
                // ocupar 100% do espaço disponível, sem sobra (pedido do
                // usuário 2026-07-17).
                const totalItens = 13;
                const separator  = 8.0;
                final alturaOcupadaPelosGaps = separator * (totalItens - 1);
                final rowHeight = constraints.maxHeight <= alturaOcupadaPelosGaps
                    ? 0.0
                    : (constraints.maxHeight - alturaOcupadaPelosGaps) / totalItens;

                return ListView.builder(
                  itemCount: totalItens,
                  itemBuilder: (context, i) {
                    final linha = i < resto.length
                        ? _RankingRow(
                            ranking: resto[i],
                            // resto[0] é a 4ª colocação (ranking.sublist(3)),
                            // então a posição real é i + 4.
                            color: corPorPosicao(i + 4),
                          )
                        // Posição 4 em diante continua numerada mesmo sem
                        // aluno ainda (turma pequena) — só nome/pontos ficam
                        // em esqueleto, o "#N" e o fundo colorido aparecem
                        // iguais à linha real.
                        : _RankingSkeletonRow(posicao: i + 4, color: corPorPosicao(i + 4));

                    return Padding(
                      padding: EdgeInsets.only(bottom: i == totalItens - 1 ? 0 : separator),
                      child: SizedBox(height: rowHeight, child: linha),
                    );
                  },
                );
              },
            ),
            ),
          ),
        ),
      ],
      ),
    );
  }
}

// ── Avatar (foto ou iniciais) ────────────────────────────────────────────────

class _Avatar extends StatelessWidget {
  final RankingAluno ranking;
  final double        radius;
  final Color         corBorda;
  final Color         corIniciais;

  const _Avatar({
    required this.ranking,
    required this.radius,
    required this.corBorda,
    required this.corIniciais,
  });

  @override
  Widget build(BuildContext context) {
    final temFoto = ranking.foto != null && ranking.foto!.isNotEmpty;

    return Container(
      width: radius * 2,
      height: radius * 2,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white,
        // Borda um pouco mais grossa (3 → 4.5) a pedido do usuário
        // 2026-07-17.
        border: Border.all(color: corBorda, width: 4.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: temFoto
          ? Image.network(
              ranking.foto!,
              fit: BoxFit.cover,
              // Sem cadastro de upload de foto ainda — se a URL falhar
              // (404, sem rede, etc.) cai pras iniciais em vez de ícone
              // de erro quebrado.
              errorBuilder: (context, error, stackTrace) => _Iniciais(
                texto: ranking.iniciais,
                cor: corIniciais,
                fontSize: radius * 0.55,
              ),
            )
          : _Iniciais(texto: ranking.iniciais, cor: corIniciais, fontSize: radius * 0.55),
    );
  }
}

class _Iniciais extends StatelessWidget {
  final String texto;
  final Color  cor;
  final double fontSize;
  const _Iniciais({required this.texto, required this.cor, required this.fontSize});

  @override
  Widget build(BuildContext context) => Container(
        color: cor.withOpacity(0.15),
        alignment: Alignment.center,
        child: Text(
          texto,
          style: TextStyle(color: cor, fontSize: fontSize, fontWeight: FontWeight.w800),
        ),
      );
}

// ── Pódio ────────────────────────────────────────────────────────────────────

class _Podio extends StatelessWidget {
  final List<RankingAluno> top3;
  const _Podio({required this.top3});

  RankingAluno? _at(int i) => i < top3.length ? top3[i] : null;

  @override
  Widget build(BuildContext context) {
    final primeiro = _at(0);
    final segundo  = _at(1);
    final terceiro = _at(2);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        // Alturas aumentadas em 2/3 (×5/3) a pedido do usuário 2026-07-17 —
        // eram 155/195/125 (já reajustadas antes pro print de referência),
        // mantendo a mesma proporção entre as três colunas.
        if (segundo != null) Expanded(child: _PodioColuna(ranking: segundo, altura: 258, ordem: 2)),
        if (primeiro != null) Expanded(child: _PodioColuna(ranking: primeiro, altura: 325, ordem: 1)),
        if (terceiro != null) Expanded(child: _PodioColuna(ranking: terceiro, altura: 208, ordem: 3)),
      ],
    );
  }
}

class _PodioColuna extends StatelessWidget {
  final RankingAluno ranking;
  final double        altura;
  final int           ordem;

  const _PodioColuna({required this.ranking, required this.altura, required this.ordem});

  static const _cores = {
    1: Color(0xFFFF9416), // laranja
    2: Color(0xFF29C4E8), // ciano
    3: Color(0xFF1FCE7A), // verde
  };

  @override
  Widget build(BuildContext context) {
    final cor = _cores[ordem]!;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Nome + pontos ANTES do avatar (ver protótipo) — só o avatar e a
          // barra colorida ficam abaixo, não o contrário como estava antes.
          // Pontos centralizado igual ao nome (pedido do usuário
          // 2026-07-17) — o alinhamento à esquerda de antes deixava "250
          // Pontos" (mais estreito) encostado na borda esquerda do bloco em
          // vez de centralizado sob o nome/avatar, já que o bloco todo
          // (Column com mainAxisSize.min) tem a largura do maior filho — o
          // nome — e fica centralizado pelo Column de fora.
          Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                ranking.nome,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 3),
              Text(
                '${ranking.pontosTotal} Pontos',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 14, fontWeight: FontWeight.w500),
              ),
            ],
          ),
          const SizedBox(height: 8),
          // Mesmo raio pros 3 (antes diferenciava por posição, 54/47/40) e
          // aumentado mais um pouco (→ 60) — pedido do usuário 2026-07-17.
          _Avatar(
            ranking: ranking,
            radius: 60,
            corBorda: cor,
            corIniciais: cor,
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            height: altura,
            alignment: Alignment.bottomCenter,
            padding: const EdgeInsets.only(bottom: 18),
            decoration: BoxDecoration(
              color: cor,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
            ),
            child: Text(
              // Numeração bem maior (30→64) e encostada na base da barra —
              // no print o "1°/2°/3°" é o elemento mais chamativo do pódio,
              // na fonte Poppins ExtraBold (identificada pelo usuário —
              // numeral 1 sem gancho no topo, 2 com base reta e curva
              // superior circular, 3 com duas formas circulares, símbolo de
              // grau circular). Arquivo enviado pelo usuário e registrado
              // em pubspec.yaml (família "Poppins", peso 800).
              '$ordem°',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 64,
                fontFamily: 'Poppins',
                fontWeight: FontWeight.w800,
                height: 1.0,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Linha da lista completa (posições 4+) ───────────────────────────────────

/// Linha placeholder pra posições ainda sem aluno correspondente (turma
/// pequena) — a POSIÇÃO ("#4", "#5"...) aparece igual à linha real, só o
/// nome e os pontos viram barra cinza (não tem dado nenhum ainda).
class _RankingSkeletonRow extends StatelessWidget {
  final int posicao;
  final Color color;
  const _RankingSkeletonRow({required this.posicao, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        // Fundo colorido pela mesma faixa de posição da linha real (verde
        // 4-6 / vermelho 7-10 / vinho 11+), em vez do cinza genérico de
        // antes — pedido do usuário 2026-07-17. As barras de nome/pontos
        // continuam em branco translúcido, pra ler bem nas três cores.
        color: color,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 30,
            child: Text(
              '#$posicao',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          Expanded(
            child: Container(
              height: 10,
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.3),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
          const SizedBox(width: 16),
          Container(
            width: 34,
            height: 10,
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.4),
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        ],
      ),
    );
  }
}

class _RankingRow extends StatelessWidget {
  final RankingAluno ranking;
  final Color         color;
  const _RankingRow({required this.ranking, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 30,
            child: Text(
              '#${ranking.posicao}',
              style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w800),
            ),
          ),
          Expanded(
            child: Text(
              ranking.nome,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              // Spec exata do Figma pro texto do nome nessa linha (painel
              // de inspeção anexado pelo usuário 2026-07-17): Outfit,
              // weight 700, size 24, line-height 100% (height: 1.0),
              // letter-spacing -2% de 24px = -0.48.
              style: const TextStyle(
                color: Colors.white,
                fontFamily: 'Outfit',
                fontSize: 24,
                fontWeight: FontWeight.w700,
                height: 1.0,
                letterSpacing: -0.48,
              ),
            ),
          ),
          Text(
            '${ranking.pontosTotal}pts',
            style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}
