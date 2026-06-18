/// Perfil biométrico do atleta necessário para o cálculo calórico.
class AtletaPerfil {
  final double pesoKg;
  final int    idade;
  final String sexo; // "M" ou "F"

  const AtletaPerfil({
    required this.pesoKg,
    required this.idade,
    required this.sexo,
  });
}
