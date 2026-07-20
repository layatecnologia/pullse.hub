/// Um aluno matriculado numa aula — GET /api/Aula/ListarParticipantes.
class ParticipanteAula {
  final int     idAluno;
  final String  nome;
  final int?    idDispositivo;
  final String? numeracaoPulseira;

  const ParticipanteAula({
    required this.idAluno,
    required this.nome,
    this.idDispositivo,
    this.numeracaoPulseira,
  });

  /// Prefixo estilo matrícula exibido antes do nome (ex: "000001").
  String get matricula => idAluno.toString().padLeft(6, '0');

  factory ParticipanteAula.fromJson(Map<String, dynamic> j) => ParticipanteAula(
        idAluno:           (j['id_aluno'] as num).toInt(),
        nome:              j['nome'] as String,
        idDispositivo:     (j['id_dispositivo'] as num?)?.toInt(),
        numeracaoPulseira: j['numeracao'] as String?,
      );
}
