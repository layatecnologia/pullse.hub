/// Dispositivo BLE cadastrado na API.
class Dispositivo {
  final int    id;
  final String mac;
  final String codigo;
  final String modelo;
  final String protocolo; // "NUS" | "GATT"

  const Dispositivo({
    required this.id,
    required this.mac,
    required this.codigo,
    required this.modelo,
    required this.protocolo,
  });

  bool get isNus => protocolo.toUpperCase() == 'NUS';

  String get label => '$codigo — $modelo';

  // Sem isso, DropdownButtonFormField<Dispositivo> (ver _pulseiraDropdown em
  // nova_aula_screen.dart) compara por identidade de objeto. O mesmo
  // dispositivo obtido em dois `read`/`watch` separados do dispositivosProvider
  // (ex: a lista usada pra montar os itens do dropdown vs. o objeto retornado
  // por dispositivoPorCodigo() em _selecionarParticipante) são instâncias
  // diferentes — o dropdown não encontra o valor selecionado entre os itens e
  // lança "Either zero or 2 or more [DropdownMenuItem]s were detected with the
  // same value" (bug reportado em 2026-07-17, tela de aluno participante).
  // Mesmo padrão já usado em Zona e Professor.
  @override
  bool operator ==(Object other) => other is Dispositivo && other.id == id;

  @override
  int get hashCode => id.hashCode;

  factory Dispositivo.fromJson(Map<String, dynamic> j) => Dispositivo(
        id:  (j['id'] as num).toInt(),
        mac: j['mac'] as String,
        // A API (/api/Dispositivo/Listar) retorna o campo como `numeracao`
        // (ex: "01"), não `codigo` — o cast antigo em `codigo` sempre
        // recebia null e explodia com "type 'Null' is not a subtype of
        // type 'String'" (bug identificado em 2026-07-01). Mantido o nome
        // `codigo` no lado Dart pra não mexer nas telas que já usam esse
        // campo (ex: dropdown de pulseira em nova_aula_screen.dart).
        codigo:    (j['numeracao'] as String?) ?? '',
        modelo:    j['modelo']    as String,
        protocolo: j['protocolo'] as String,
      );
}
