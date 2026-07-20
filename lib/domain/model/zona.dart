/// Zona de frequência cardíaca — usada no dropdown "Selecione o objetivo
/// da aula" da tela Nova Aula (GET /api/Zona/Listar).
class Zona {
  final int    idZona;
  final String nome;
  final int    ordem;

  const Zona({required this.idZona, required this.nome, required this.ordem});

  factory Zona.fromJson(Map<String, dynamic> j) => Zona(
        idZona: (j['id_zona'] as num).toInt(),
        nome:   j['nome'] as String,
        ordem:  (j['ordem'] as num).toInt(),
      );

  // Igualdade por id — necessário pra edição de aula: o dropdown de
  // "Objetivo" exige que `value` seja `==` a um dos `items` carregados da
  // API. A tela Nova Aula monta uma Zona "sintética" a partir do
  // AulaAgenda antes da lista terminar de carregar; sem isso o
  // DropdownButtonFormField não reconhece a seleção.
  @override
  bool operator ==(Object other) => other is Zona && other.idZona == idZona;

  @override
  int get hashCode => idZona.hashCode;
}
