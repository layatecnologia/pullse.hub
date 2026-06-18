import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:unlimit_hub_flutter/data/providers.dart';
import 'package:unlimit_hub_flutter/domain/model/aluno.dart';
import 'package:unlimit_hub_flutter/domain/model/atleta_perfil.dart';
import 'package:unlimit_hub_flutter/domain/model/device_state.dart';
import 'package:unlimit_hub_flutter/domain/model/dispositivo.dart';
import 'package:unlimit_hub_flutter/presentation/hub/hub_viewmodel.dart';
import 'package:unlimit_hub_flutter/presentation/theme/app_theme.dart';

// ── Providers ─────────────────────────────────────────────────────────────────

final dispositivosProvider = FutureProvider<List<Dispositivo>>((ref) {
  return ref.watch(apiClientProvider).getDispositivos();
});

final alunosProvider = FutureProvider<List<Aluno>>((ref) {
  return ref.watch(apiClientProvider).getAlunos();
});

// ── Screen ────────────────────────────────────────────────────────────────────

class ConectarScreen extends ConsumerStatefulWidget {
  const ConectarScreen({super.key});

  @override
  ConsumerState<ConectarScreen> createState() => _ConectarScreenState();
}

class _ConectarScreenState extends ConsumerState<ConectarScreen> {
  Dispositivo? _selectedDevice;
  Aluno?       _selectedAluno;
  bool         _loading = false;
  String?      _error;

  Future<void> _connect() async {
    if (_selectedDevice == null) {
      setState(() => _error = 'Selecione uma pulseira');
      return;
    }
    if (_selectedAluno == null) {
      setState(() => _error = 'Selecione um aluno');
      return;
    }

    setState(() { _loading = true; _error = null; });

    try {
      final client   = ref.read(apiClientProvider);
      final idSessao = await client.criarSessao(
        idDispositivo: _selectedDevice!.id,
        idAluno:       _selectedAluno!.id,
        idHub:         1,
      );

      // Montar perfil biométrico se o aluno tiver dados completos
      final aluno = _selectedAluno!;
      final perfil = aluno.temPerfil
          ? AtletaPerfil(
              pesoKg: aluno.pesoKg!,
              idade:  aluno.idade!,
              sexo:   aluno.sexo!,
            )
          : null;

      await ref.read(hubViewModelProvider.notifier).addDevice(
        _selectedDevice!.mac,
        aluno.nome,
        isNus:        _selectedDevice!.isNus,
        idSessao:     idSessao,
        idAluno:      aluno.id,
        atletaPerfil: perfil,
      );

      setState(() {
        _selectedDevice = null;
        _selectedAluno  = null;
        _loading        = false;
      });
    } catch (e) {
      setState(() { _error = e.toString(); _loading = false; });
    }
  }

  Future<void> _disconnect(String mac) async {
    await ref.read(hubViewModelProvider.notifier).removeDevice(mac);
  }

  @override
  Widget build(BuildContext context) {
    final dispositivosAsync = ref.watch(dispositivosProvider);
    final alunosAsync       = ref.watch(alunosProvider);
    final hubState          = ref.watch(hubViewModelProvider);
    final connectedMacs     = hubState.activeMacs;

    return Scaffold(
      backgroundColor: UTheme.bg,
      appBar: AppBar(
        backgroundColor: UTheme.surface,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: UTheme.textPrimary),
          onPressed: () => Navigator.pop(context),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'CONECTAR',
              style: TextStyle(
                color: UTheme.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w800,
                letterSpacing: 2.0,
              ),
            ),
            const Text(
              'vincular pulseira ao atleta',
              style: TextStyle(color: UTheme.textMuted, fontSize: 10),
            ),
          ],
        ),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: UTheme.divider),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: UTheme.textSecondary),
            onPressed: () {
              ref.invalidate(dispositivosProvider);
              ref.invalidate(alunosProvider);
            },
          ),
        ],
      ),
      body: dispositivosAsync.when(
        loading: () => const Center(
            child: CircularProgressIndicator(color: UTheme.accent)),
        error: (e, _) => _buildError(e, onRetry: () {
          ref.invalidate(dispositivosProvider);
          ref.invalidate(alunosProvider);
        }),
        data: (allDevices) => alunosAsync.when(
          loading: () => const Center(
              child: CircularProgressIndicator(color: UTheme.accent)),
          error: (e, _) =>
              _buildError(e, onRetry: () => ref.invalidate(alunosProvider)),
          data: (allAlunos) {
            final available = allDevices
                .where((d) => !connectedMacs.contains(d.mac))
                .toList();

            final usedAlunoIds = hubState.activeAlunoIds;
            final availableAlunos = allAlunos
                .where((a) => !usedAlunoIds.contains(a.id))
                .toList();

            // Limpar seleção se o item foi removido da lista disponível
            if (_selectedDevice != null &&
                !available.any((d) => d.mac == _selectedDevice!.mac)) {
              _selectedDevice = null;
            }
            if (_selectedAluno != null &&
                !availableAlunos.any((a) => a.id == _selectedAluno!.id)) {
              _selectedAluno = null;
            }

            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _buildForm(available, availableAlunos),
                const SizedBox(height: 32),
                if (hubState.deviceList.isNotEmpty) ...[
                  const Padding(
                    padding: EdgeInsets.only(bottom: 12),
                    child: Text('PULSEIRAS ATIVAS', style: UTheme.tsSectionLabel),
                  ),
                  ...hubState.deviceList.map((m) {
                    final entry =
                        allDevices.where((d) => d.mac == m.mac).firstOrNull;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _ActiveTile(
                        code:  entry?.codigo ?? '—',
                        name:  m.name,
                        mac:   m.mac,
                        model: entry?.modelo ??
                            (m.isNus ? 'NUS' : 'GATT'),
                        state: m.state,
                        onRemove: () => _disconnect(m.mac),
                      ),
                    );
                  }),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildConnectButton() {
    final ready = _selectedDevice != null && _selectedAluno != null && !_loading;

    if (_loading) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 12),
        alignment: Alignment.center,
        child: const SizedBox(
          height: 18, width: 18,
          child: CircularProgressIndicator(strokeWidth: 2, color: UTheme.accent),
        ),
      );
    }

    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        onPressed: ready ? _connect : null,
        icon: Icon(
          Icons.bluetooth_connected_rounded,
          size: 16,
          color: ready ? UTheme.accent : UTheme.textMuted.withOpacity(0.4),
        ),
        label: Text(
          'INICIAR MONITORAMENTO',
          style: TextStyle(
            color: ready ? UTheme.accent : UTheme.textMuted.withOpacity(0.4),
            fontWeight: FontWeight.w700,
            fontSize: 12,
            letterSpacing: 1.4,
          ),
        ),
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(vertical: 13),
          side: BorderSide(
            color: ready
                ? UTheme.accent.withOpacity(0.5)
                : UTheme.divider.withOpacity(0.4),
          ),
          backgroundColor: ready
              ? UTheme.accent.withOpacity(0.06)
              : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(UTheme.radiusButton),
          ),
          disabledBackgroundColor: Colors.transparent,
          disabledForegroundColor: UTheme.textMuted.withOpacity(0.4),
        ),
      ),
    );
  }

  Widget _buildError(Object error, {required VoidCallback onRetry}) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.cloud_off_rounded, color: UTheme.textMuted, size: 52),
          const SizedBox(height: 16),
          const Text('Erro ao carregar dados da API',
              style: TextStyle(color: UTheme.textSecondary, fontSize: 14)),
          const SizedBox(height: 6),
          Text(
            error.toString(),
            style: const TextStyle(color: UTheme.textMuted, fontSize: 11),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          ElevatedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Tentar novamente'),
          ),
        ],
      ),
    );
  }

  Widget _buildForm(List<Dispositivo> available, List<Aluno> alunos) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: UTheme.surface,
        borderRadius: BorderRadius.circular(UTheme.radiusCard),
        border: Border.all(color: UTheme.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.bluetooth_rounded,
                  color: UTheme.accent, size: 18),
              const SizedBox(width: 8),
              const Text(
                'NOVA CONEXÃO',
                style: TextStyle(
                  color: UTheme.textPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.5,
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),

          const Text('PULSEIRA', style: UTheme.tsSectionLabel),
          const SizedBox(height: 8),
          _DropdownField<Dispositivo>(
            hint: available.isEmpty
                ? 'Todas as pulseiras já conectadas'
                : 'Selecione a pulseira',
            value: _selectedDevice,
            items: available,
            itemLabel: (d) => d.label,
            itemSub:   (d) => '${d.mac}  ·  ${d.protocolo}',
            enabled:   available.isNotEmpty,
            onChanged: (d) => setState(() {
              _selectedDevice = d;
              _error = null;
            }),
          ),

          const SizedBox(height: 18),

          const Text('ATLETA', style: UTheme.tsSectionLabel),
          const SizedBox(height: 8),
          _DropdownField<Aluno>(
            hint: alunos.isEmpty
                ? 'Todos os atletas já associados'
                : 'Selecione o atleta',
            value: _selectedAluno,
            items: alunos,
            itemLabel: (a) => a.label,
            enabled:   alunos.isNotEmpty,
            onChanged: (a) => setState(() {
              _selectedAluno = a;
              _error = null;
            }),
          ),

          if (_error != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: UTheme.degraded.withOpacity(0.08),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: UTheme.degraded.withOpacity(0.3)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.error_outline_rounded,
                      color: UTheme.degraded, size: 14),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _error!,
                      style: const TextStyle(
                          color: UTheme.degraded, fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 20),
          _buildConnectButton(),
        ],
      ),
    );
  }
}

// ── Widgets auxiliares ────────────────────────────────────────────────────────

class _DropdownField<T> extends StatelessWidget {
  final String hint;
  final T? value;
  final List<T> items;
  final String Function(T) itemLabel;
  final String Function(T)? itemSub;
  final bool enabled;
  final void Function(T?) onChanged;

  const _DropdownField({
    required this.hint,
    required this.value,
    required this.items,
    required this.itemLabel,
    required this.onChanged,
    this.itemSub,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: UTheme.surfaceHi,
        borderRadius: BorderRadius.circular(UTheme.radiusButton),
        border: Border.all(
          color: enabled ? UTheme.divider : UTheme.divider.withOpacity(0.4),
        ),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          isExpanded: true,
          value: value,
          dropdownColor: UTheme.surfaceHi,
          hint: Text(
            hint,
            style: TextStyle(
              color: enabled ? UTheme.textMuted : UTheme.textMuted.withOpacity(0.4),
              fontSize: 13,
            ),
          ),
          style: const TextStyle(color: UTheme.textPrimary, fontSize: 13),
          icon: Icon(
            Icons.keyboard_arrow_down_rounded,
            color: enabled ? UTheme.textSecondary : UTheme.textMuted,
            size: 20,
          ),
          onChanged: enabled ? onChanged : null,
          items: items.map((item) {
            final sub = itemSub?.call(item);
            return DropdownMenuItem<T>(
              value: item,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(itemLabel(item),
                        style: const TextStyle(
                            color: UTheme.textPrimary, fontSize: 13)),
                    if (sub != null)
                      Text(sub,
                          style: const TextStyle(
                              color: UTheme.textMuted, fontSize: 10)),
                  ],
                ),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }
}

class _ActiveTile extends StatelessWidget {
  final String code;
  final String name;
  final String mac;
  final String model;
  final DeviceState state;
  final VoidCallback onRemove;

  const _ActiveTile({
    required this.code,
    required this.name,
    required this.mac,
    required this.model,
    required this.state,
    required this.onRemove,
  });

  Color get _color => switch (state) {
        DeviceState.streaming  => UTheme.live,
        DeviceState.connecting => UTheme.connecting,
        DeviceState.degraded   => UTheme.degraded,
        _                      => UTheme.offline,
      };

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: UTheme.surface,
        borderRadius: BorderRadius.circular(UTheme.radiusCard),
        border: Border.all(color: _color.withOpacity(0.3)),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        leading: CircleAvatar(
          radius: 20,
          backgroundColor: _color.withOpacity(0.12),
          child: Text(
            code,
            style: TextStyle(
              color: _color,
              fontSize: 11,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        title: Text(
          name,
          style: const TextStyle(
            color: UTheme.textPrimary,
            fontWeight: FontWeight.w600,
            fontSize: 13,
          ),
        ),
        subtitle: Text(
          '$mac  ·  $model',
          style: const TextStyle(color: UTheme.textMuted, fontSize: 10),
        ),
        trailing: IconButton(
          icon: Icon(Icons.bluetooth_disabled_rounded,
              color: UTheme.degraded.withOpacity(0.7), size: 20),
          onPressed: onRemove,
          tooltip: 'Desconectar',
        ),
      ),
    );
  }
}
