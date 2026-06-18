/// Aluno cadastrado na API.
/// Entidade global — não está vinculada a nenhuma unidade específica.
class Aluno {
  final int     id;
  final String  nome;
  final String? codigo;

  // Perfil biométrico — usado para cálculo de calorias (fórmula Keytel 2005)
  final double? pesoKg;   // kg
  final int?    idade;    // anos
  final String? sexo;     // "M" ou "F"

  const Aluno({
    required this.id,
    required this.nome,
    this.codigo,
    this.pesoKg,
    this.idade,
    this.sexo,
  });

  String get label => codigo != null ? '$codigo — $nome' : nome;

  /// True se o perfil está completo o suficiente para calcular calorias.
  bool get temPerfil =>
      pesoKg != null && pesoKg! > 0 &&
      idade  != null && idade!  > 0 &&
      sexo   != null && (sexo == 'M' || sexo == 'F');

  factory Aluno.fromJson(Map<String, dynamic> j) => Aluno(
        id:     j['id']       as int,
        nome:   j['nome']     as String,
        codigo: j['codigo']   as String?,
        pesoKg: (j['peso_kg'] as num?)?.toDouble(),
        idade:  j['idade']    as int?,
        sexo:   j['sexo']     as String?,
      );
}
