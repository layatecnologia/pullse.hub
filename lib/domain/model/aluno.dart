/// Aluno cadastrado na API.
/// Entidade global — não está vinculada a nenhuma unidade específica.
class Aluno {
  final int     id;
  final String  nome;
  final String? cpf;
  final String? email;

  // Perfil biométrico — usado para cálculo de calorias (fórmula Keytel 2005)
  final double? pesoKg;    // kg
  final int?    alturaCm;  // cm
  final int?    idade;     // anos
  final String? sexo;      // "M" ou "F"
  final String? foto;      // URL/caminho — null usa iniciais como fallback

  const Aluno({
    required this.id,
    required this.nome,
    this.cpf,
    this.email,
    this.pesoKg,
    this.alturaCm,
    this.idade,
    this.sexo,
    this.foto,
  });

  String get label => nome;

  /// True se o perfil está completo o suficiente para calcular calorias.
  bool get temPerfil =>
      pesoKg != null && pesoKg! > 0 &&
      idade  != null && idade!  > 0 &&
      sexo   != null && (sexo == 'M' || sexo == 'F');

  factory Aluno.fromJson(Map<String, dynamic> j) => Aluno(
        id:       j['id']         as int,
        nome:     j['nome']       as String,
        cpf:      j['cpf']        as String?,
        email:    j['email']      as String?,
        pesoKg:   (j['peso_kg']   as num?)?.toDouble(),
        alturaCm: (j['altura_cm'] as num?)?.toInt(),
        idade:    j['idade']      as int?,
        sexo:     j['sexo']       as String?,
        foto:     j['foto']       as String?,
      );
}
