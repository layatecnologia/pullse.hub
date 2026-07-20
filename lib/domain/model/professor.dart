/// Professor cadastrado na API — usado no dropdown "Professor" da tela
/// Nova Aula (GET /api/Professor/Listar).
class Professor {
  final int    idProfessor;
  final String nome;

  const Professor({required this.idProfessor, required this.nome});

  factory Professor.fromJson(Map<String, dynamic> j) => Professor(
        idProfessor: (j['id_professor'] as num).toInt(),
        nome:        j['nome'] as String,
      );

  // Igualdade por id — necessário pra edição de aula: a tela Nova Aula
  // monta um Professor "sintético" a partir do AulaAgenda (sem esperar a
  // lista da API carregar) e precisa que ele bata com o item correspondente
  // assim que a lista chegar.
  @override
  bool operator ==(Object other) => other is Professor && other.idProfessor == idProfessor;

  @override
  int get hashCode => idProfessor.hashCode;
}
