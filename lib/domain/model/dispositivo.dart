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

  factory Dispositivo.fromJson(Map<String, dynamic> j) => Dispositivo(
        id:        j['id']        as int,
        mac:       j['mac']       as String,
        codigo:    j['codigo']    as String,
        modelo:    j['modelo']    as String,
        protocolo: j['protocolo'] as String,
      );
}
