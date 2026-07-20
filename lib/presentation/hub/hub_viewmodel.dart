import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logger/logger.dart';
import 'package:unlimit_hub_flutter/ble/adapter/hub_manager.dart';
import 'package:unlimit_hub_flutter/ble/buffer/reading_buffer.dart';
import 'package:unlimit_hub_flutter/data/providers.dart';
import 'package:unlimit_hub_flutter/data/remote/api_client.dart';
import 'package:unlimit_hub_flutter/domain/model/atleta_perfil.dart';
import 'package:unlimit_hub_flutter/domain/model/dispositivo.dart';
import 'package:unlimit_hub_flutter/domain/model/device_event.dart';
import 'package:unlimit_hub_flutter/domain/model/device_state.dart';
import 'package:unlimit_hub_flutter/domain/model/hrv_reading.dart';
import 'package:unlimit_hub_flutter/data/remote/reading_sync_service.dart';
import 'package:unlimit_hub_flutter/domain/model/reading.dart';
import 'package:unlimit_hub_flutter/domain/repository/reading_repository.dart';
import 'package:unlimit_hub_flutter/domain/util/calorie_calculator.dart';

// ── State ──────────────────────────────────────────────────────────────────────

/// Estado de um device individual no dashboard.
class DeviceMetrics {
  final String mac;
  final String name;
  final DeviceState state;
  final bool isNus;

  final int? bpm;
  final int? battery;
  final int? spo2;
  final int? steps;
  final double? calories;

  /// HRV (RMSSD em ms) — apenas devices GATT com RRI no 0x2A37 (ex: H1).
  final int? hrv;

  final String? lastError;

  /// Histórico de BPM para gráfico (últimos 60s, ~1 ponto/s)
  final List<int> bpmHistory;

  /// Momento do último BPM recebido — usado para detectar device offline >5min.
  final DateTime? lastBpmAt;

  /// Taxa de leitura da última janela do ReadingBuffer (0.0–1.0).
  /// Abaixo de 0.8 indica perda de pacotes (< 80% de 1 BPM/s esperado).
  final double readingRate;

  /// ID do aluno associado (referência à tabela `aluno` na API).
  final int? idAluno;

  /// Calorias acumuladas na sessão (kcal), calculadas pela fórmula Keytel.
  /// Null se o atleta não tiver perfil biométrico cadastrado.
  final double? kcalSessao;

  /// FC máxima estimada do atleta (220 − idade). Null se idade não cadastrada.
  final int? fcMax;

  /// % FCmáx atual (bpm / fcMax * 100). Null se fcMax desconhecido.
  final int? pctFcMax;

  /// BPM máximo atingido na sessão corrente.
  final int? bpmMaxSessao;

  const DeviceMetrics({
    required this.mac,
    required this.name,
    required this.state,
    required this.isNus,
    this.idAluno,
    this.bpm,
    this.battery,
    this.spo2,
    this.steps,
    this.calories,
    this.hrv,
    this.lastError,
    this.bpmHistory = const [],
    this.lastBpmAt,
    this.readingRate = 1.0,
    this.kcalSessao,
    this.fcMax,
    this.pctFcMax,
    this.bpmMaxSessao,
  });

  DeviceMetrics copyWith({
    DeviceState? state,
    int? idAluno,
    int? fcMax,
    int? bpm,
    int? battery,
    int? spo2,
    int? steps,
    double? calories,
    int? hrv,
    String? lastError,
    List<int>? bpmHistory,
    DateTime? lastBpmAt,
    double? readingRate,
    double? kcalSessao,
    int? pctFcMax,
    int? bpmMaxSessao,
  }) =>
      DeviceMetrics(
        mac:          mac,
        name:         name,
        state:        state        ?? this.state,
        isNus:        isNus,
        idAluno:      idAluno      ?? this.idAluno,
        bpm:          bpm          ?? this.bpm,
        battery:      battery      ?? this.battery,
        spo2:         spo2         ?? this.spo2,
        steps:        steps        ?? this.steps,
        calories:     calories     ?? this.calories,
        hrv:          hrv          ?? this.hrv,
        lastError:    lastError    ?? this.lastError,
        bpmHistory:   bpmHistory   ?? this.bpmHistory,
        lastBpmAt:    lastBpmAt    ?? this.lastBpmAt,
        readingRate:  readingRate  ?? this.readingRate,
        kcalSessao:   kcalSessao   ?? this.kcalSessao,
        fcMax:        fcMax        ?? this.fcMax,
        pctFcMax:     pctFcMax     ?? this.pctFcMax,
        bpmMaxSessao: bpmMaxSessao ?? this.bpmMaxSessao,
      );

  bool get isStreaming => state == DeviceState.streaming;
  bool get isDegraded  => state == DeviceState.degraded;

  bool get bpmAlert     => bpm != null && (bpm! < 40 || bpm! > 180);
  bool get batteryAlert => battery != null && battery! < 20;
  bool get spo2Alert    => spo2 != null && spo2! < 94;

  /// Alerta de device offline: teve dados mas não recebe BPM há mais de 5 minutos.
  bool get offlineAlert =>
      lastBpmAt != null &&
      DateTime.now().difference(lastBpmAt!).inMinutes >= 5;

  /// Alerta de taxa baixa: recebeu < 80% dos BPMs esperados na última janela de 15s.
  /// Só ativo quando streaming (evita falsos positivos durante reconexão).
  bool get lowRateAlert => isStreaming && readingRate < 0.8;

  bool get hasAlert =>
      bpmAlert || batteryAlert || spo2Alert || offlineAlert || lowRateAlert;
}

/// Encontra as métricas ao vivo (sessão BLE) do device com esse mac —
/// usado para cruzar o roster de uma aula (aula_aluno, por numeração de
/// pulseira) com a sessão de fato conectada no hub.
DeviceMetrics? deviceMetricsPorMac(List<DeviceMetrics> list, String mac) {
  for (final d in list) {
    if (d.mac == mac) return d;
  }
  return null;
}

/// Estado global do HubViewModel.
class HubState {
  final Map<String, DeviceMetrics> devices;
  final bool scanning;

  const HubState({
    this.devices = const {},
    this.scanning = false,
  });

  HubState copyWith({
    Map<String, DeviceMetrics>? devices,
    bool? scanning,
  }) =>
      HubState(
        devices: devices ?? this.devices,
        scanning: scanning ?? this.scanning,
      );

  List<DeviceMetrics> get deviceList =>
      devices.values.toList()
        ..sort((a, b) => a.name.compareTo(b.name));

  int get streamingCount =>
      devices.values.where((d) => d.isStreaming).length;

  int get alertCount =>
      devices.values.where((d) => d.hasAlert).length;

  /// IDs de alunos já associados a alguma pulseira ativa (exclui desconectadas).
  Set<int> get activeAlunoIds =>
      devices.values
          .where((d) => d.state != DeviceState.disconnected)
          .map((d) => d.idAluno)
          .whereType<int>()
          .toSet();

  /// MACs das pulseiras com conexão BLE ativa (exclui desconectadas).
  Set<String> get activeMacs =>
      devices.entries
          .where((e) => e.value.state != DeviceState.disconnected)
          .map((e) => e.key)
          .toSet();
}

// ── Providers ──────────────────────────────────────────────────────────────────

/// Singleton HubManager compartilhado pela app.
final hubManagerProvider = Provider<HubManager>((ref) {
  final hub = HubManager(hubId: 'unlimit-hub-01', logger: Logger());
  ref.onDispose(hub.releaseAll);
  return hub;
});

/// ViewModel principal do dashboard.
final hubViewModelProvider =
    NotifierProvider<HubViewModel, HubState>(HubViewModel.new);

// ── ViewModel ──────────────────────────────────────────────────────────────────

class HubViewModel extends Notifier<HubState> {
  static const _maxBpmHistory = 60; // ~60s a ~1 BPM/s

  final _log = Logger();

  // ── Subscriptions ─────────────────────────────────────────────────────────

  StreamSubscription? _statusSub;
  StreamSubscription? _eventSub;
  StreamSubscription? _hrvSub;

  // ── Persistência local ────────────────────────────────────────────────────

  /// Um ReadingBuffer por device MAC — flush a cada 15s.
  final _buffers    = <String, ReadingBuffer>{};
  final _bufferSubs = <String, StreamSubscription>{};

  /// Rastreia mac → idSessao para encerrar sessão ao desconectar.
  final _sessaoIds  = <String, int>{};

  /// Rastreia mac → idAluno para expor na listagem e filtrar duplicatas.
  final _alunoIds   = <String, int>{};

  /// Rastreia mac → perfil do atleta para cálculo de calorias (Keytel).
  final _atletaPerfis = <String, AtletaPerfil>{};

  /// Rastreia mac → FCmáx estimada (220 − idade) para cálculo de % FCmáx.
  final _fcMaxMap = <String, int>{};

  /// MACs explicitamente adicionados pelo usuário — permanecem no dashboard
  /// mesmo após desconexão BLE, até removeDevice() ser chamado.
  final _managedMacs = <String>{};

  late ReadingRepository   _repository;
  late ReadingSyncService  _syncService;
  late ApiClient           _apiClient;

  // ─────────────────────────────────────────────────────────────────────────

  @override
  HubState build() {
    _repository  = ref.read(readingRepositoryProvider);
    _syncService = ref.read(readingSyncServiceProvider);
    _apiClient   = ref.read(apiClientProvider);
    final hub = ref.read(hubManagerProvider);
    _listenHub(hub);
    ref.onDispose(_dispose);
    _autoConnectDispositivos();
    return const HubState();
  }

  /// Conecta automaticamente todas as pulseiras cadastradas na unidade, sem
  /// precisar passar pela tela Conectar nem vincular a um aluno — só pra
  /// aparecerem "ativas" com bateria de verdade no grid da tela inicial
  /// assim que forem ligadas (antes disso, o app não sabe que existem e
  /// não tenta conectar em nada sozinho).
  ///
  /// [addDevice] aceita idAluno/idSessao/atletaPerfil como opcionais — aqui
  /// eles ficam de fora de propósito: o vínculo com um aluno (e a "sessão"
  /// de fato) continua acontecendo só na tela Conectar ou ao montar uma
  /// aula, sem duplicar conexão (HubManager.connectByMac já ignora um mac
  /// que já está gerenciado).
  ///
  /// Atenção: conectar aqui já liga o streaming completo do adapter (BPM
  /// a cada ~1s, não só bateria) — a SDK não tem um modo "só bateria".
  /// Pulseiras ligadas o dia inteiro sem estarem numa aula vão continuar
  /// transmitindo e gastando bateria normalmente enquanto dentro do
  /// alcance do tablet.
  Future<void> _autoConnectDispositivos() async {
    List<Dispositivo> dispositivos;
    try {
      dispositivos = await ref.read(dispositivosProvider.future);
    } catch (e) {
      _log.w('autoConnectDispositivos: falha ao buscar lista da API: $e');
      return;
    }

    // Dispara as conexões em paralelo (cada addDevice/connect é independente
    // por mac), escalonando só o INÍCIO de cada uma — conectar todas no
    // mesmíssimo instante sobrecarrega o rádio BLE do Android: cada
    // connect() dispara um registerApp() próprio no BluetoothGatt nativo, e
    // vários registerApp()/connect() quase simultâneos fazem alguns
    // devices estourarem GATT_CONNECTION_TIMEOUT(147) já na 1ª tentativa
    // (confirmado em log real 2026-07-17 — mesmo depois de já termos
    // removido o scan de 10s do _doConnect, que era a fatia maior do
    // atraso). O backoff (_scheduleReconnect) já recupera isso sozinho em
    // ~2s, então o efeito é só mais 1 retry por device, não uma falha
    // permanente — mas dar mais espaço (1500ms) entre o INÍCIO de cada
    // connect() reduz quantos desses timeouts de 1ª tentativa acontecem,
    // sem voltar a ser sequencial (que levava 10s+ por device antes da
    // remoção do scan).
    final futures = <Future<void>>[];
    var atraso = Duration.zero;
    for (final d in dispositivos) {
      if (_managedMacs.contains(d.mac)) continue;
      final delay = atraso;
      atraso += const Duration(milliseconds: 1500);
      futures.add(Future.delayed(delay, () => _autoConnectUm(d)));
    }
    await Future.wait(futures);
  }

  Future<void> _autoConnectUm(Dispositivo d) async {
    if (_managedMacs.contains(d.mac)) return;
    try {
      await addDevice(d.mac, d.label, isNus: d.isNus);
    } catch (e) {
      // Fora de alcance, limite de devices atingido, etc — não trava as
      // demais pulseiras da lista, só não aparece até uma nova tentativa.
      _log.w('autoConnectDispositivos ${d.mac}: $e');
    }
  }

  // ── Internals ─────────────────────────────────────────────────────────────

  void _listenHub(HubManager hub) {
    _statusSub = hub.statusStream.listen((statusMap) {
      final updated = Map<String, DeviceMetrics>.from(state.devices);

      for (final entry in statusMap.entries) {
        final mac = entry.key;
        final s   = entry.value;
        final existing = updated[mac];
        if (existing == null) {
          // Só adiciona devices explicitamente gerenciados pelo usuário.
          // Evita re-adicionar um device que acabou de ser removido mas
          // cuja desconexão BLE ainda não completou.
          if (!_managedMacs.contains(mac)) continue;
          updated[mac] = DeviceMetrics(
            mac:     mac,
            name:    s.name,
            state:   s.state,
            isNus:   _isNus(s.adapter),
            idAluno: _alunoIds[mac],
            fcMax:   _fcMaxMap[mac],
          );
          // Inicializar ReadingBuffer para o novo device
          // idSessao será injetado via addDevice — aqui só inicializa sem sessão
          _startBuffer(mac, hub.hubId);
        } else {
          updated[mac] = existing.copyWith(state: s.state);
        }
      }

      // Devices que desapareceram do statusMap:
      // - Se foram adicionados pelo usuário (_managedMacs): mantém no dashboard
      //   como DeviceState.disconnected (visível com indicadores zerados).
      // - Se não foram gerenciados explicitamente: remove normalmente.
      final absentMacs = state.devices.keys
          .where((mac) => !statusMap.containsKey(mac))
          .toList();
      for (final mac in absentMacs) {
        if (_managedMacs.contains(mac)) {
          // Manter visível como desconectado — zera métricas dinâmicas
          updated[mac] = DeviceMetrics(
            mac:     mac,
            name:    updated[mac]!.name,
            state:   DeviceState.disconnected,
            isNus:   updated[mac]!.isNus,
            idAluno: updated[mac]!.idAluno,
            fcMax:   updated[mac]!.fcMax,
            // Mantém bpmMaxSessao para referência histórica
            bpmMaxSessao: updated[mac]!.bpmMaxSessao,
          );
          _stopBuffer(mac);
        } else {
          updated.remove(mac);
        }
      }

      state = state.copyWith(devices: updated);
    });

    _eventSub = hub.events.listen(_onEvent);
    _hrvSub   = hub.hrvStream.listen(_onHrv);
  }

  /// Cria e inicia um ReadingBuffer para o [mac] se ainda não existir.
  void _startBuffer(String mac, String hubId, {int? idSessao}) {
    if (_buffers.containsKey(mac)) return;

    final buf = ReadingBuffer(mac: mac, hubId: hubId, idSessao: idSessao);
    buf.start();
    _buffers[mac] = buf;
    _bufferSubs[mac] = buf.readings.listen(_persistReading);

    if (idSessao != null) _sessaoIds[mac] = idSessao;
    _log.d('[$mac] ReadingBuffer iniciado (flush 15s, sessao=$idSessao)');
  }

  /// Para e descarta o buffer de [mac].
  void _stopBuffer(String mac) {
    _bufferSubs.remove(mac)?.cancel();
    _buffers.remove(mac)?.dispose();
    _sessaoIds.remove(mac);
  }

  bool _isNus(dynamic adapter) =>
      adapter.runtimeType.toString().contains('Nus');

  void _onEvent(DeviceEvent event) {
    final mac = _macOf(event);
    if (mac == null) return;
    // Ignorar eventos de devices que já foram removidos pelo usuário
    if (!_managedMacs.contains(mac)) return;

    // Alimentar buffer de persistência
    _buffers[mac]?.push(event);

    final existing = state.devices[mac];
    if (existing == null) return;

    DeviceMetrics updated;

    switch (event) {
      case BpmEvent(:final bpm):
        final history = [...existing.bpmHistory, bpm];
        final trimmed = history.length > _maxBpmHistory
            ? history.sublist(history.length - _maxBpmHistory)
            : history;

        // Calorias (Keytel)
        double? kcal = existing.kcalSessao;
        final perfil = _atletaPerfis[mac];
        if (perfil != null) {
          final delta = CalorieCalculator.kcalPerSecond(bpm: bpm, perfil: perfil) ?? 0.0;
          kcal = (kcal ?? 0.0) + delta;
        }

        // % FCmáx e BPM máximo da sessão
        final fcMax = existing.fcMax;
        final pct   = fcMax != null && fcMax > 0
            ? ((bpm / fcMax) * 100).round().clamp(0, 100)
            : null;
        final bpmMax = existing.bpmMaxSessao == null || bpm > existing.bpmMaxSessao!
            ? bpm
            : existing.bpmMaxSessao;

        updated = existing.copyWith(
          bpm:          bpm,
          bpmHistory:   trimmed,
          lastBpmAt:    DateTime.now(),
          kcalSessao:   kcal,
          pctFcMax:     pct,
          bpmMaxSessao: bpmMax,
        );

      case BatteryEvent(:final percent):
        updated = existing.copyWith(battery: percent);

      case SpO2Event(:final spo2Percent):
        updated = existing.copyWith(spo2: spo2Percent);

      case StepsEvent(:final steps, :final calories):
        updated = existing.copyWith(steps: steps, calories: calories);

      case ErrorEvent(:final errorCode):
        updated = existing.copyWith(lastError: errorCode);

      default:
        return;
    }

    state = state.copyWith(
      devices: {...state.devices, mac: updated},
    );
  }

  void _onHrv(HrvReading hrv) {
    final mac = hrv.mac.toUpperCase();
    if (!_managedMacs.contains(mac)) return;

    // Alimentar buffer de persistência com o último RMSSD
    _buffers[mac]?.updateHrv(hrv.rmssd);

    final existing = state.devices[mac];
    if (existing == null) return;

    _log.d('[$mac] HRV RMSSD=${hrv.rmssd}ms');
    state = state.copyWith(
      devices: {
        ...state.devices,
        mac: existing.copyWith(hrv: hrv.rmssd),
      },
    );
  }

  /// Persiste um snapshot de leitura no banco local e dispara sync imediato.
  ///
  /// Ordem garantida: save local → sync API.
  /// Se a API falhar, o dado fica com synced=false e é reenviado no próximo flush.
  Future<void> _persistReading(Reading reading) async {
    try {
      await _repository.save(reading);
      _log.i(
        '[${reading.deviceMac}] persisted: '
        'bpm=${reading.bpm} spo2=${reading.spo2Percentual} '
        'hrv=${reading.rmssdMs}ms',
      );
    } catch (e, st) {
      _log.e('[${reading.deviceMac}] persist error: $e', error: e, stackTrace: st);
      return; // Não tentar sync se persist falhou
    }

    // Sync imediato após persist — falha silenciosa via ReadingSyncService
    _syncService.syncPending();

    // Propagar taxa de leitura para o estado do device
    final mac = reading.deviceMac;
    final rate = _buffers[mac]?.readingRate ?? 1.0;
    final existingMetrics = state.devices[mac];
    if (existingMetrics != null) {
      state = state.copyWith(
        devices: {
          ...state.devices,
          mac: existingMetrics.copyWith(readingRate: rate),
        },
      );
    }
  }

  String? _macOf(DeviceEvent event) => switch (event) {
        BpmEvent(:final mac)          => mac.toUpperCase(),
        BatteryEvent(:final mac)      => mac.toUpperCase(),
        SpO2Event(:final mac)         => mac.toUpperCase(),
        StepsEvent(:final mac)        => mac.toUpperCase(),
        ErrorEvent(:final mac)        => mac.toUpperCase(),
        StateChangedEvent(:final mac) => mac.toUpperCase(),
        _                             => null,
      };

  void _dispose() {
    _statusSub?.cancel();
    _eventSub?.cancel();
    _hrvSub?.cancel();
    for (final sub in _bufferSubs.values) sub.cancel();
    for (final buf in _buffers.values) buf.dispose();
    _buffers.clear();
    _bufferSubs.clear();
    _sessaoIds.clear();
  }

  // ── Public API ────────────────────────────────────────────────────────────

  Future<void> addDevice(
    String mac,
    String name, {
    bool isNus         = false,
    int? idSessao,
    int? idAluno,
    AtletaPerfil? atletaPerfil,
  }) async {
    // Já gerenciado (ex: auto-conectado sem aluno pelo
    // _autoConnectDispositivos) — connectByMac vai só no-op (nenhum evento
    // novo chega via statusStream), então o vínculo de aluno/sessão
    // precisa ser aplicado aqui na mão, tanto no estado quanto no buffer
    // já em andamento (senão o aluno nunca aparece e as leituras
    // continuam sendo salvas com idSessao antigo/nulo).
    final jaGerenciado = _managedMacs.contains(mac);

    if (idAluno      != null) _alunoIds[mac]     = idAluno;
    if (atletaPerfil != null) {
      _atletaPerfis[mac] = atletaPerfil;
      _fcMaxMap[mac]     = (220 - atletaPerfil.idade).clamp(140, 220);
    }
    _managedMacs.add(mac);

    if (jaGerenciado) {
      if (idSessao != null) {
        _sessaoIds[mac] = idSessao;
        _buffers[mac]?.updateIdSessao(idSessao);
      }
      final existing = state.devices[mac];
      if (existing != null) {
        state = state.copyWith(devices: {
          ...state.devices,
          mac: existing.copyWith(idAluno: _alunoIds[mac], fcMax: _fcMaxMap[mac]),
        });
      }
      return;
    }

    final hub = ref.read(hubManagerProvider);
    try {
      _startBuffer(mac, hub.hubId, idSessao: idSessao);
      await hub.connectByMac(mac, name: name, isNus: isNus);
    } catch (e) {
      _alunoIds.remove(mac);
      _atletaPerfis.remove(mac);
      _fcMaxMap.remove(mac);
      _managedMacs.remove(mac);
      _log.e('addDevice $mac: $e');
      rethrow;
    }
  }

  Future<void> removeDevice(String mac) async {
    // Remove do dashboard imediatamente (não espera a desconexão BLE)
    _managedMacs.remove(mac);
    _alunoIds.remove(mac);
    _atletaPerfis.remove(mac);
    _fcMaxMap.remove(mac);
    _stopBuffer(mac);

    state = state.copyWith(
      devices: Map.from(state.devices)..remove(mac),
    );

    // Encerrar sessão na API (falha silenciosa)
    final idSessao = _sessaoIds.remove(mac);
    if (idSessao != null) {
      try {
        await _apiClient.encerrarSessao(idSessao);
        _log.i('[$mac] sessão $idSessao encerrada na API');
      } catch (e) {
        _log.w('[$mac] falha ao encerrar sessão $idSessao: $e');
      }
    }

    final hub = ref.read(hubManagerProvider);
    await hub.disconnect(mac);
  }

  Future<void> resetDevice(String mac) async {
    final hub = ref.read(hubManagerProvider);
    await hub.resetAndReconnect(mac);
  }
}
