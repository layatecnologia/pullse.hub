/// Sessão com dados agregados retornada por GET /api/Sessao/Listar.
class SessaoResumo {
  final int      id;
  final bool     ativo;
  final DateTime dtInicio;

  final String   alunoNome;
  final String?  alunoCodigo;

  final String   dispositivoModelo;
  final String   dispositivoMac;
  final String   dispositivoProtocolo;

  final int      totalLeituras;
  final double?  bpmMedio;
  final double?  spo2Medio;
  final double?  hrvMedio;
  final DateTime? ultimaLeitura;

  const SessaoResumo({
    required this.id,
    required this.ativo,
    required this.dtInicio,
    required this.alunoNome,
    this.alunoCodigo,
    required this.dispositivoModelo,
    required this.dispositivoMac,
    required this.dispositivoProtocolo,
    required this.totalLeituras,
    this.bpmMedio,
    this.spo2Medio,
    this.hrvMedio,
    this.ultimaLeitura,
  });

  /// Duração da sessão. Null se ainda ativa ou sem leituras.
  Duration? get duracao {
    if (ultimaLeitura == null) return null;
    return ultimaLeitura!.difference(dtInicio);
  }

  String get duracaoFormatada {
    final d = duracao;
    if (d == null) return ativo ? 'Em andamento' : '—';
    final m = d.inMinutes;
    if (m < 60) return '${m}min';
    return '${d.inHours}h${(m % 60).toString().padLeft(2, '0')}min';
  }

  String get label => alunoCodigo != null ? '$alunoCodigo — $alunoNome' : alunoNome;

  factory SessaoResumo.fromJson(Map<String, dynamic> j) => SessaoResumo(
        id:                    j['id']                   as int,
        // C# bool → JSON true/false; MySQL tinyint → JSON 0/1
        ativo:                 j['ativo'] == true || j['ativo'] == 1,
        dtInicio:              DateTime.parse(j['dtInicio'] as String),
        alunoNome:             j['alunoNome']            as String,
        alunoCodigo:           j['alunoCodigo']          as String?,
        dispositivoModelo:     j['dispositivoModelo']    as String,
        dispositivoMac:        j['dispositivoMac']       as String,
        dispositivoProtocolo:  j['dispositivoProtocolo'] as String,
        totalLeituras:         (j['totalLeituras'] as num).toInt(),
        bpmMedio:              (j['bpmMedio'] as num?)?.toDouble(),
        spo2Medio:             (j['spo2Medio'] as num?)?.toDouble(),
        hrvMedio:              (j['hrvMedio'] as num?)?.toDouble(),
        ultimaLeitura:         j['ultimaLeitura'] != null
            ? DateTime.parse(j['ultimaLeitura'] as String)
            : null,
      );
}
