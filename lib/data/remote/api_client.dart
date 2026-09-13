import 'package:dio/dio.dart';
import 'package:logger/logger.dart';
import 'package:unlimit_hub_flutter/data/remote/auth_service.dart';
import 'package:unlimit_hub_flutter/domain/model/aluno.dart';
import 'package:unlimit_hub_flutter/domain/model/aula_agenda.dart';
import 'package:unlimit_hub_flutter/domain/model/dispositivo.dart';
import 'package:unlimit_hub_flutter/domain/model/leitura_item.dart';
import 'package:unlimit_hub_flutter/domain/model/participante_aula.dart';
import 'package:unlimit_hub_flutter/domain/model/professor.dart';
import 'package:unlimit_hub_flutter/domain/model/ranking_aluno.dart';
import 'package:unlimit_hub_flutter/domain/model/reading.dart';
import 'package:unlimit_hub_flutter/domain/model/sessao_resumo.dart';
import 'package:unlimit_hub_flutter/domain/model/zona.dart';

/// Cliente HTTP principal da API Pullse.
///
/// Responsabilidades:
/// - Injetar Bearer token em todas as requisições
/// - Re-login automático ao receber 401
/// - [login] — autentica o usuário
/// - [sendReadings] — envia leituras pendentes
/// - [encerrarSessao] — encerra sessão BLE ao desconectar
class ApiClient {
  final Dio        _dio;
  final AuthService _auth;
  final Logger      _log = Logger();

  /// [apiKey] vai no header X-Api-Key, exigido pelo ApiKeyMiddleware da API
  /// em qualquer ambiente != Development (ver kApiKey em data/providers.dart
  /// — mesma chave bruta cadastrada em scripts-sql/010_seed_api_key.sql).
  /// Sem isso, toda chamada cai em 401 "API Key ausente" em produção.
  ApiClient({required String baseUrl, required AuthService auth, required String apiKey})
      : _auth = auth,
        _dio  = Dio(BaseOptions(
          baseUrl: baseUrl,
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 10),
          headers: {
            'Content-Type': 'application/json',
            'X-Api-Key': apiKey,
          },
        )) {
    _dio.interceptors.add(LogInterceptor(
      requestBody:  true,
      responseBody: true,
      logPrint: (o) => print('[HTTP] $o'),
    ));
    _dio.interceptors.add(InterceptorsWrapper(
      onRequest: (opts, handler) async {
        final token = await _auth.getToken();
        if (token != null && token.isNotEmpty) {
          opts.headers['Authorization'] = 'Bearer $token';
        }
        handler.next(opts);
      },
      onError: (err, handler) async {
        if (err.response?.statusCode == 401) {
          final newToken = await _auth.tryRelogin();
          if (newToken != null) {
            final opts = err.requestOptions;
            opts.headers['Authorization'] = 'Bearer $newToken';
            try {
              final resp = await _dio.fetch(opts);
              return handler.resolve(resp);
            } catch (_) {}
          }
        }
        handler.next(err);
      },
    ));
  }

  // ── Auth ──────────────────────────────────────────────────────────────────

  /// Faz login e armazena o token. Lança Exception em caso de falha.
  Future<void> login(String login, String senha) =>
      _auth.login(login, senha);

  // ── Leituras ──────────────────────────────────────────────────────────────

  /// Envia um batch de leituras para a API, agrupadas por sessão.
  ///
  /// Leituras sem idSessao são ignoradas.
  Future<void> sendReadings(List<Reading> readings) async {
    final bySession = <int, List<Reading>>{};
    for (final r in readings) {
      if (r.idSessao != null) {
        bySession.putIfAbsent(r.idSessao!, () => []).add(r);
      }
    }

    for (final entry in bySession.entries) {
      final payload = {
        'idSessao': entry.key,
        'leituras': entry.value.map((r) => {
          'chaveSync':          r.chaveSync,
          'deviceMac':          r.deviceMac,
          'hubId':              r.hubId,
          'bpm':                r.bpm,
          'spo2Percentual':     r.spo2Percentual,
          'calorias':           r.calorias,
          'bateriaPercentual':  r.bateriaPercentual,
          'rmssdMs':            r.rmssdMs,
          'timestamp':          r.timestamp.toUtc().toIso8601String(),
        }).toList(),
      };
      try {
        await _dio.post('/api/Leitura/SalvarLeituras', data: payload);
        _log.d('[ApiClient] ${entry.value.length} leituras enviadas (sessao=${entry.key})');
      } catch (e) {
        _log.w('[ApiClient] sendReadings sessao=${entry.key}: $e');
        rethrow;
      }
    }
  }

  // ── Sessão ────────────────────────────────────────────────────────────────

  /// Encerra a sessão BLE na API (chamado ao desconectar o device).
  Future<void> encerrarSessao(int idSessao) async {
    try {
      await _dio.post('/api/Sessao/Encerrar', data: {'idSessao': idSessao});
      _log.i('[ApiClient] sessão $idSessao encerrada');
    } catch (e) {
      _log.w('[ApiClient] encerrarSessao $idSessao: $e');
    }
  }

  // ── Dispositivos ──────────────────────────────────────────────────────────

  /// Retorna todos os dispositivos BLE cadastrados.
  Future<List<Dispositivo>> getDispositivos() async {
    final resp = await _dio.get<List<dynamic>>('/api/Dispositivo/Listar');
    return (resp.data ?? [])
        .cast<Map<String, dynamic>>()
        .map(Dispositivo.fromJson)
        .toList();
  }

  // ── Agenda ────────────────────────────────────────────────────────────────

  /// Lista as aulas agendadas para [data] (padrão: hoje), com professor e
  /// zona já resolvidos pela API.
  Future<List<AulaAgenda>> getAgendaDoDia({DateTime? data}) async {
    final dia = data ?? DateTime.now();
    final resp = await _dio.get<List<dynamic>>(
      '/api/Aula/ListarAgendaDoDia',
      queryParameters: {
        'data':
            '${dia.year.toString().padLeft(4, '0')}-${dia.month.toString().padLeft(2, '0')}-${dia.day.toString().padLeft(2, '0')}',
      },
    );
    return (resp.data ?? [])
        .cast<Map<String, dynamic>>()
        .map(AulaAgenda.fromJson)
        .toList();
  }

  // ── Alunos ────────────────────────────────────────────────────────────────

  /// Retorna todos os alunos cadastrados.
  Future<List<Aluno>> getAlunos() async {
    final resp = await _dio.get<List<dynamic>>('/api/Aluno/Listar');
    return (resp.data ?? [])
        .cast<Map<String, dynamic>>()
        .map(Aluno.fromJson)
        .toList();
  }

  /// Busca um aluno pelo CPF — usado pelo autopreenchimento do formulário
  /// "Adicionar Alunos". Retorna null se o CPF não estiver cadastrado
  /// (a API responde 204 nesse caso).
  Future<Aluno?> buscarAlunoPorCpf(String cpf) async {
    final resp = await _dio.get<Map<String, dynamic>>(
      '/api/Aluno/BuscarPorCpf',
      queryParameters: {'cpf': cpf},
    );
    if (resp.statusCode == 204 || resp.data == null) return null;
    return Aluno.fromJson(resp.data!);
  }

  /// Busca um aluno pelo id — usado ao clicar num participante já
  /// matriculado na lista "Alunos Participantes" da tela Nova Aula, pra
  /// carregar os dados dele no formulário "Adicionar Alunos".
  Future<Aluno?> buscarAlunoPorId(int id) async {
    final resp = await _dio.get<Map<String, dynamic>>(
      '/api/Aluno/BuscarPorId',
      queryParameters: {'id': id},
    );
    if (resp.statusCode == 204 || resp.data == null) return null;
    return Aluno.fromJson(resp.data!);
  }

  /// Cria ou atualiza um aluno (upsert por CPF) — usado pelo modal "Novo
  /// Aluno" (ícone "adicionar aluno" do menu lateral). Diferente de
  /// [salvarAula], não vincula o aluno a nenhuma aula/pulseira. Retorna o
  /// id do aluno (novo ou existente).
  Future<int> salvarAluno({
    required String cpf,
    required String nome,
    required String email,
    required String sexo,
    required int alturaCm,
    required double pesoKg,
    required int idade,
  }) async {
    final resp = await _dio.post<Map<String, dynamic>>(
      '/api/Aluno/Salvar',
      data: {
        'cpf':      cpf,
        'nome':     nome,
        'email':    email,
        'sexo':     sexo,
        'alturaCm': alturaCm,
        'pesoKg':   pesoKg,
        'idade':    idade,
      },
    );
    return (resp.data!['id'] as num).toInt();
  }

  // ── Professores / Zonas ──────────────────────────────────────────────────

  /// Lista professores ativos (autocomplete "Professor" da tela Nova Aula).
  Future<List<Professor>> getProfessores() async {
    final resp = await _dio.get<List<dynamic>>('/api/Professor/Listar');
    return (resp.data ?? [])
        .cast<Map<String, dynamic>>()
        .map(Professor.fromJson)
        .toList();
  }

  /// Cria um professor a partir do nome digitado no autocomplete, quando o
  /// usuário não seleciona um item já existente da lista.
  Future<Professor> criarProfessor(String nome) async {
    final resp = await _dio.post<Map<String, dynamic>>(
      '/api/Professor/Criar',
      data: {'nome': nome},
    );
    return Professor(
      idProfessor: (resp.data!['idProfessor'] as num).toInt(),
      nome: resp.data!['nome'] as String,
    );
  }

  /// Lista as zonas de FC, em ordem de intensidade (dropdown "Selecione o
  /// objetivo da aula").
  Future<List<Zona>> getZonas() async {
    final resp = await _dio.get<List<dynamic>>('/api/Zona/Listar');
    return (resp.data ?? [])
        .cast<Map<String, dynamic>>()
        .map(Zona.fromJson)
        .toList();
  }

  // ── Nova Aula ─────────────────────────────────────────────────────────────

  /// Salva a aula (cria se [idAula] for null, atualiza se já existir) e
  /// matricula o aluno informado (upsert por CPF + pulseira selecionada)
  /// — uma chamada só para o botão "Inserir" da tela Nova Aula.
  ///
  /// [dtAgendamento] é enviado como horário local (sem conversão UTC) —
  /// diferente das leituras BLE, o horário de uma aula é o horário de
  /// parede combinado na unidade, não um timestamp de evento.
  ///
  /// Retorna o idAula (novo ou o mesmo recebido).
  Future<int> salvarAula({
    int? idAula,
    required int idProfessor,
    required DateTime dtAgendamento,
    required int duracaoMin,
    int? idZona,
    required String cpf,
    required String nome,
    required String email,
    required String sexo,
    required int alturaCm,
    required double pesoKg,
    required int idade,
    int? idDispositivo,
  }) async {
    final resp = await _dio.post<Map<String, dynamic>>(
      '/api/Aula/SalvarAula',
      data: {
        'idAula':        idAula,
        'idProfessor':   idProfessor,
        'dtAgendamento': dtAgendamento.toIso8601String(),
        'duracaoMin':    duracaoMin,
        'idZona':        idZona,
        'cpf':           cpf,
        'nome':          nome,
        'email':         email,
        'sexo':          sexo,
        'alturaCm':      alturaCm,
        'pesoKg':        pesoKg,
        'idade':         idade,
        'idDispositivo': idDispositivo,
      },
    );
    return (resp.data!['idAula'] as num).toInt();
  }

  /// Lista os alunos matriculados numa aula.
  Future<List<ParticipanteAula>> listarParticipantes(int idAula) async {
    final resp = await _dio.get<List<dynamic>>(
      '/api/Aula/ListarParticipantes',
      queryParameters: {'idAula': idAula},
    );
    return (resp.data ?? [])
        .cast<Map<String, dynamic>>()
        .map(ParticipanteAula.fromJson)
        .toList();
  }

  /// Remove a matrícula de um aluno numa aula.
  Future<void> removerAlunoDaAula(int idAula, int idAluno) async {
    await _dio.post(
      '/api/Aula/RemoverAluno',
      queryParameters: {'idAula': idAula, 'idAluno': idAluno},
    );
  }

  /// Remove a aula (menu "..." > "Remover aula" da Agenda). As matrículas
  /// em aula_aluno são removidas junto, em cascata pela FK no banco.
  Future<void> removerAula(int idAula) async {
    await _dio.post(
      '/api/Aula/RemoverAula',
      queryParameters: {'idAula': idAula},
    );
  }

  // ── Gamificação por zonas ─────────────────────────────────────────────────

  /// Inicia a aula (botão "Iniciar aula" da Agenda) — marca status='I' e
  /// começa a janela de gravação de leituras de gamificação.
  Future<void> iniciarAula(int idAula) async {
    await _dio.post('/api/Aula/Iniciar', queryParameters: {'idAula': idAula});
  }

  /// Encerra a aula (botão "Encerrar aula" do Painel) — marca status='C'
  /// e a API calcula o bônus de aderência final de cada aluno.
  Future<void> concluirAula(int idAula) async {
    await _dio.post('/api/Aula/Concluir', queryParameters: {'idAula': idAula});
  }

  /// Envia um snapshot de %FCmáx de um aluno durante a aula em andamento —
  /// mesma cadência do flush do ReadingBuffer (~15s). A API calcula a zona
  /// observada e os pontos ganhos (matriz zona_pontuacao).
  Future<void> registrarLeituraGamificacao({
    required int idAula,
    required int idAluno,
    required int bpm,
    required int pctFcMax,
    required DateTime timestamp,
  }) async {
    try {
      await _dio.post('/api/Aula/RegistrarLeituraGamificacao', data: {
        'idAula':    idAula,
        'idAluno':   idAluno,
        'bpm':       bpm,
        'pctFcMax':  pctFcMax,
        'timestamp': timestamp.toUtc().toIso8601String(),
      });
    } catch (e) {
      // Falha silenciosa — mesmo padrão do sync de leituras (reading_sync_service):
      // não bloquear o hub por causa de uma falha pontual de rede na gamificação.
      _log.w('[ApiClient] registrarLeituraGamificacao idAula=$idAula idAluno=$idAluno: $e');
    }
  }

  /// Ranking (parcial ou final) da gamificação por zonas de uma aula.
  Future<List<RankingAluno>> getRanking(int idAula) async {
    final resp = await _dio.get<List<dynamic>>(
      '/api/Aula/Ranking',
      queryParameters: {'idAula': idAula},
    );
    return (resp.data ?? [])
        .cast<Map<String, dynamic>>()
        .map(RankingAluno.fromJson)
        .toList();
  }

  // ── Histórico ─────────────────────────────────────────────────────────────

  /// Lista sessões com dados agregados para a tela de histórico.
  Future<List<SessaoResumo>> getSessoes({int idHub = 1, int limit = 100}) async {
    final resp = await _dio.get<List<dynamic>>(
      '/api/Sessao/Listar',
      queryParameters: {'idHub': idHub, 'limit': limit},
    );
    return (resp.data ?? [])
        .cast<Map<String, dynamic>>()
        .map(SessaoResumo.fromJson)
        .toList();
  }

  /// Lista leituras de uma sessão para o gráfico de detalhe.
  Future<List<LeituraItem>> getLeiturasPorSessao(
      int idSessao, {int limit = 200}) async {
    final resp = await _dio.get<List<dynamic>>(
      '/api/Leitura/ListarPorSessao',
      queryParameters: {'idSessao': idSessao, 'limit': limit},
    );
    return (resp.data ?? [])
        .cast<Map<String, dynamic>>()
        .map(LeituraItem.fromJson)
        .toList();
  }
}
