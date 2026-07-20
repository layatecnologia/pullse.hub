/// Item da agenda de aulas do dia (GET /api/Aula/ListarAgendaDoDia).
///
/// A API retorna professor e zona já resolvidos via JOIN — não é
/// necessário buscá-los separadamente para montar a listagem.
class AulaAgenda {
  final int      idAula;
  final DateTime dtAgendamento;
  final String   status; // A = Agendada, I = Iniciada, C = Concluída, X = Cancelada
  final int      duracaoMin;
  final int      qtdAlunos;
  final int      idProfessor;
  final String   nomeProfessor;
  final int?     idZona;
  final String?  nomeZona;
  final int?     ordemZona;

  const AulaAgenda({
    required this.idAula,
    required this.dtAgendamento,
    required this.status,
    required this.duracaoMin,
    required this.qtdAlunos,
    required this.idProfessor,
    required this.nomeProfessor,
    this.idZona,
    this.nomeZona,
    this.ordemZona,
  });

  factory AulaAgenda.fromJson(Map<String, dynamic> j) => AulaAgenda(
        idAula:        (j['id_aula'] as num).toInt(),
        dtAgendamento: DateTime.parse(j['dt_agendamento'] as String),
        status:        j['status'] as String,
        duracaoMin:    (j['duracao_min'] as num?)?.toInt() ?? 50,
        qtdAlunos:     (j['qtd_alunos'] as num?)?.toInt() ?? 0,
        idProfessor:   (j['id_professor'] as num).toInt(),
        nomeProfessor: j['nome_professor'] as String? ?? '',
        idZona:        (j['id_zona'] as num?)?.toInt(),
        nomeZona:      j['nome_zona'] as String?,
        ordemZona:     (j['ordem_zona'] as num?)?.toInt(),
      );

  bool get isAgendada  => status == 'A';
  bool get isIniciada  => status == 'I';
  bool get isConcluida => status == 'C';
  bool get isCancelada => status == 'X';

  /// Rótulo do objetivo exibido no card, ex: "ZONA 2" ou o nome da zona
  /// mais alta ("Esforço máximo") quando aplicável.
  String get objetivoLabel => nomeZona?.toUpperCase() ?? 'SEM ZONA DEFINIDA';

  /// Zona 6 ("Esforço máximo") ganha destaque com ícone de fogo no lugar
  /// do número da zona.
  bool get isZonaMaxima => ordemZona != null && ordemZona! >= 6;
}
