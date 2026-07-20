/// Uma linha do ranking de gamificação por zonas — GET /api/Aula/Ranking.
/// Parcial (aula em andamento) ou final (após "Encerrar aula", quando
/// [pctAderencia] e o bônus já estão computados no `pontosTotal`).
class RankingAluno {
  final int      idAluno;
  final String   nome;
  final String?  foto; // URL/caminho — null usa iniciais como fallback
  final int      pontosTotal;
  final double?  pctAderencia;
  final int      posicao;

  const RankingAluno({
    required this.idAluno,
    required this.nome,
    this.foto,
    required this.pontosTotal,
    this.pctAderencia,
    required this.posicao,
  });

  factory RankingAluno.fromJson(Map<String, dynamic> j) => RankingAluno(
        idAluno:      (j['idAluno'] as num).toInt(),
        nome:         j['nome'] as String,
        foto:         j['foto'] as String?,
        pontosTotal:  (j['pontosTotal'] as num?)?.toInt() ?? 0,
        pctAderencia: (j['pctAderencia'] as num?)?.toDouble(),
        posicao:      (j['posicao'] as num).toInt(),
      );

  /// Iniciais do nome para o avatar do pódio (ex: "João Silva" → "JS").
  String get iniciais {
    final partes = nome.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (partes.isEmpty) return '?';
    if (partes.length == 1) return partes.first.substring(0, 1).toUpperCase();
    return (partes.first.substring(0, 1) + partes.last.substring(0, 1)).toUpperCase();
  }
}
