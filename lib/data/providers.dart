import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'local/app_database.dart';
import 'remote/api_client.dart';
import 'remote/auth_service.dart';
import 'remote/reading_sync_service.dart';
import 'repository/drift_reading_repository.dart';
import '../domain/model/aluno.dart';
import '../domain/model/aula_agenda.dart';
import '../domain/model/dispositivo.dart';
import '../domain/model/participante_aula.dart';
import '../domain/repository/reading_repository.dart';

final sharedPrefsProvider = FutureProvider<SharedPreferences>(
    (_) => SharedPreferences.getInstance());

/// URL base da API compilada no app (read-only).
///
/// Debug   → http://localhost:5296 (uso local via `adb reverse`)
/// Release → https://pullse.saudealius.com.br (producao — ver
/// docs/k3s/manifest/pullse-stack.yaml, Ingress pullse.saudealius.com.br)
///
/// Mesmo padrão do pullse.setup (ver lib/data/providers.dart de lá).
const kApiBaseUrl = 'https://pullse.saudealius.com.br';

/// Chave estatica enviada no header X-Api-Key, exigido pelo
/// ApiKeyMiddleware da API em qualquer ambiente != Development (ver
/// pullse.api.device/Middlewares/ApiKeyMiddleware.cs). Mesma chave bruta
/// registrada em scripts-sql/010_seed_api_key.sql ("Hub tablet
/// principal") — o banco guarda so o hash SHA-256, essa e a unica cópia
/// da chave em texto plano, então qualquer rotação precisa atualizar as
/// duas pontas (banco + esta constante) juntas.
const kApiKey = 'b10e575b-7ea3-40b7-a257-fcb829fcfe8b';

/// Base URL da API — fixa em tempo de compilação (ver [kApiBaseUrl]).
final apiBaseUrlProvider = Provider<String>((_) => kApiBaseUrl);

/// API Key para o header X-Api-Key — lida do SharedPreferences.
final apiKeyProvider = FutureProvider<String>((ref) async {
  final prefs = await ref.watch(sharedPrefsProvider.future);
  return prefs.getString('api_key') ?? '';
});

/// Persiste a API Key no SharedPreferences.
Future<void> saveApiKey(String key) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString('api_key', key);
}

/// ID da sessão BLE ativa no hub (null = sem sessão).
final currentSessionIdProvider = StateProvider<int?>((ref) => null);

final _authDioProvider = Provider<Dio>((ref) {
  final baseUrl = ref.read(apiBaseUrlProvider);
  final dio = Dio(BaseOptions(
    baseUrl: baseUrl,
    connectTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(seconds: 10),
    // Sem isso o login cai em 401 "API Key ausente" assim que o
    // ApiKeyMiddleware da API valida a chave (ver kApiKey) — esse Dio
    // separado (só para login, ver authServiceProvider) não passava pelo
    // header configurado no ApiClient "principal".
    headers: {'X-Api-Key': kApiKey},
  ));
  dio.interceptors.add(LogInterceptor(
    requestBody:  true,
    responseBody: true,
    logPrint: (o) => print('[AUTH-HTTP] $o'),
  ));
  return dio;
});

final authServiceProvider = Provider<AuthService>((ref) {
  final dio = ref.read(_authDioProvider);
  return AuthService(dio);
});

final appDatabaseProvider = Provider<AppDatabase>((_) => AppDatabase());

final readingRepositoryProvider = Provider<ReadingRepository>((ref) =>
    DriftReadingRepository(ref.read(appDatabaseProvider)));

final apiClientProvider = Provider<ApiClient>((ref) {
  final baseUrl = ref.read(apiBaseUrlProvider);
  final auth    = ref.read(authServiceProvider);
  return ApiClient(baseUrl: baseUrl, auth: auth, apiKey: kApiKey);
});

final readingSyncServiceProvider = Provider<ReadingSyncService>((ref) {
  final api  = ref.read(apiClientProvider);
  final repo = ref.read(readingRepositoryProvider);
  return ReadingSyncService(api: api, repo: repo);
});

/// Todos os dispositivos (pulseiras) cadastrados na unidade — GET
/// /api/Dispositivo/Listar. Fica aqui (não numa tela específica) porque
/// HubViewModel também precisa (auto-connect ao ligar o app — ver
/// HubViewModel._autoConnectDispositivos) e telas que o usam já importam
/// hub_viewmodel.dart, então defini-lo numa delas criaria import circular.
final dispositivosProvider = FutureProvider<List<Dispositivo>>((ref) {
  return ref.watch(apiClientProvider).getDispositivos();
});

/// Todos os alunos cadastrados — GET /api/Aluno/Listar. Ver
/// [dispositivosProvider] para o motivo de estar aqui.
final alunosProvider = FutureProvider<List<Aluno>>((ref) {
  return ref.watch(apiClientProvider).getAlunos();
});

/// Agenda de aulas do dia — GET /api/Aula/ListarAgendaDoDia.
///
/// Fica aqui (não em agenda_screen.dart) para que NovaAulaScreen também
/// possa invalidá-lo após salvar uma aula, sem criar import circular entre
/// as duas telas (AgendaScreen já importa NovaAulaScreen para navegação).
final agendaDoDiaProvider = FutureProvider.autoDispose<List<AulaAgenda>>((ref) {
  return ref.watch(apiClientProvider).getAgendaDoDia();
});

/// A "próxima aula" — primeira aula não cancelada da listagem da agenda do
/// dia (já vem ordenada por horário pela API). Usada tanto na Agenda
/// (card de resumo + card de dispositivos) quanto no Painel — os três
/// precisam sempre apontar pra a mesma aula, por isso fica compartilhado
/// aqui em vez de duplicado em cada tela.
AulaAgenda? proximaAula(List<AulaAgenda> lista) {
  for (final a in lista) {
    if (!a.isCancelada) return a;
  }
  return null;
}

/// Aula clicada pelo usuário na lista da Agenda (tela inicial) — null
/// enquanto ele não escolheu nenhuma, caso em que os cards de "Próxima
/// aula"/"Nível de bateria" caem de volta pra [proximaAula] (comportamento
/// automático de antes). Fica em providers.dart (não em agenda_screen.dart)
/// pelo mesmo motivo de [proximaAula]: precisa ser lido tanto pelo card de
/// resumo quanto pelo de dispositivos, sem duplicar estado entre os dois.
final selectedAulaIdProvider = StateProvider<int?>((ref) => null);

/// Resolve qual aula deve aparecer nos cards "Próxima aula" e "Nível de
/// bateria": a que o usuário clicou na lista ([selecionadaId]), se ainda
/// estiver na agenda do dia e não tiver sido cancelada — senão cai para a
/// [proximaAula] automática.
AulaAgenda? aulaEmDestaque(List<AulaAgenda> lista, int? selecionadaId) {
  if (selecionadaId != null) {
    for (final a in lista) {
      if (a.idAula == selecionadaId && !a.isCancelada) return a;
    }
  }
  return proximaAula(lista);
}

/// Participantes (aluno + pulseira) da aula em destaque (selecionada pelo
/// usuário ou, na ausência de seleção, a próxima aula do dia) — GET
/// /api/Aula/ListarParticipantes, que já busca em `aula_aluno` (não em
/// `dispositivo_aluno`, que é uma tabela legada sem uso na API). Observa
/// [selectedAulaIdProvider] pra recarregar sozinho sempre que o usuário
/// clicar numa aula diferente da lista.
final proximaAulaParticipantesProvider =
    FutureProvider.autoDispose<List<ParticipanteAula>>((ref) async {
  final agenda = await ref.watch(agendaDoDiaProvider.future);
  final selecionadaId = ref.watch(selectedAulaIdProvider);
  final aula = aulaEmDestaque(agenda, selecionadaId);
  if (aula == null) return const [];
  return ref.watch(apiClientProvider).listarParticipantes(aula.idAula);
});

/// Encontra o [Dispositivo] cadastrado cuja numeração (`codigo`) bate com a
/// numeração de pulseira associada ao aluno na aula — usado para cruzar o
/// roster da aula (aula_aluno) com a sessão BLE ao vivo (por mac).
Dispositivo? dispositivoPorCodigo(List<Dispositivo> list, String? codigo) {
  if (codigo == null) return null;
  for (final d in list) {
    if (d.codigo == codigo) return d;
  }
  return null;
}
