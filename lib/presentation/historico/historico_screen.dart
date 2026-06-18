import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:unlimit_hub_flutter/data/providers.dart';
import 'package:unlimit_hub_flutter/domain/model/sessao_resumo.dart';
import 'package:unlimit_hub_flutter/presentation/historico/session_detail_screen.dart';
import 'package:unlimit_hub_flutter/presentation/theme/app_theme.dart';

final sessoesProvider = FutureProvider.autoDispose<List<SessaoResumo>>((ref) {
  return ref.watch(apiClientProvider).getSessoes(idHub: 1, limit: 100);
});

class HistoricoScreen extends ConsumerWidget {
  const HistoricoScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sessoes = ref.watch(sessoesProvider);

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
              'HISTÓRICO',
              style: TextStyle(
                color: UTheme.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w800,
                letterSpacing: 2.0,
              ),
            ),
            const Text(
              'sessões registradas',
              style: TextStyle(
                color: UTheme.textMuted,
                fontSize: 10,
              ),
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
            tooltip: 'Atualizar',
            onPressed: () => ref.invalidate(sessoesProvider),
          ),
        ],
      ),
      body: sessoes.when(
        loading: () => const Center(
          child: CircularProgressIndicator(color: UTheme.accent),
        ),
        error: (e, _) => _buildError(context, ref, e),
        data: (list) => list.isEmpty
            ? _buildEmpty()
            : ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: list.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (_, i) => _SessaoCard(sessao: list[i]),
              ),
      ),
    );
  }

  Widget _buildError(BuildContext context, WidgetRef ref, Object e) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.cloud_off_rounded, color: UTheme.textMuted, size: 52),
          const SizedBox(height: 16),
          const Text('Erro ao carregar histórico',
              style: TextStyle(
                  color: UTheme.textSecondary,
                  fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(
            e.toString(),
            style: const TextStyle(color: UTheme.textMuted, fontSize: 11),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          ElevatedButton.icon(
            onPressed: () => ref.invalidate(sessoesProvider),
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Tentar novamente'),
          ),
        ],
      ),
    );
  }

  Widget _buildEmpty() {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.history_rounded, color: UTheme.textMuted, size: 52),
          SizedBox(height: 16),
          Text(
            'NENHUMA SESSÃO',
            style: TextStyle(
              color: UTheme.textSecondary,
              fontSize: 13,
              fontWeight: FontWeight.w700,
              letterSpacing: 2.0,
            ),
          ),
          SizedBox(height: 6),
          Text(
            'As sessões aparecerão aqui após o monitoramento',
            style: TextStyle(color: UTheme.textMuted, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

// ── Session Card ──────────────────────────────────────────────────────────────

class _SessaoCard extends StatelessWidget {
  final SessaoResumo sessao;
  const _SessaoCard({required this.sessao});

  static final _dateFmt = DateFormat('dd/MM/yy  HH:mm');

  @override
  Widget build(BuildContext context) {
    final activeColor = sessao.ativo ? UTheme.live : UTheme.textMuted;

    return InkWell(
      borderRadius: BorderRadius.circular(UTheme.radiusCard),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => SessionDetailScreen(sessao: sessao)),
      ),
      child: Container(
        decoration: BoxDecoration(
          color: UTheme.surface,
          borderRadius: BorderRadius.circular(UTheme.radiusCard),
          border: Border.all(
            color: sessao.ativo
                ? UTheme.live.withOpacity(0.35)
                : UTheme.divider,
          ),
        ),
        child: Column(
          children: [
            // ── Header strip ────────────────────────────────────────────────
            if (sessao.ativo)
              Container(
                height: 3,
                decoration: BoxDecoration(
                  borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(UTheme.radiusCard)),
                  gradient: LinearGradient(
                    colors: [UTheme.live, UTheme.live.withOpacity(0.3)],
                  ),
                ),
              ),

            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ── Athlete info ──────────────────────────────────────────
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 18,
                        backgroundColor: activeColor.withOpacity(0.12),
                        child: Icon(Icons.person_rounded,
                            size: 18, color: activeColor),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              sessao.label,
                              style: const TextStyle(
                                color: UTheme.textPrimary,
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${sessao.dispositivoModelo}  ·  ${sessao.dispositivoProtocolo}',
                              style: const TextStyle(
                                  color: UTheme.textMuted, fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                      if (sessao.ativo)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: UTheme.live.withOpacity(0.12),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                                color: UTheme.live.withOpacity(0.4)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 6, height: 6,
                                decoration: const BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: UTheme.live,
                                ),
                              ),
                              const SizedBox(width: 5),
                              const Text(
                                'AO VIVO',
                                style: TextStyle(
                                  color: UTheme.live,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.8,
                                ),
                              ),
                            ],
                          ),
                        )
                      else
                        Text(
                          sessao.duracaoFormatada,
                          style: const TextStyle(
                              color: UTheme.textMuted, fontSize: 11),
                        ),
                    ],
                  ),

                  const SizedBox(height: 10),

                  // ── Date + readings ────────────────────────────────────────
                  Row(
                    children: [
                      const Icon(Icons.access_time_rounded,
                          color: UTheme.textMuted, size: 12),
                      const SizedBox(width: 4),
                      Text(
                        _dateFmt.format(sessao.dtInicio.toLocal()),
                        style: const TextStyle(
                            color: UTheme.textMuted, fontSize: 11),
                      ),
                      const SizedBox(width: 12),
                      const Icon(Icons.data_usage_rounded,
                          color: UTheme.textMuted, size: 12),
                      const SizedBox(width: 4),
                      Text(
                        '${sessao.totalLeituras} leituras',
                        style: const TextStyle(
                            color: UTheme.textMuted, fontSize: 11),
                      ),
                    ],
                  ),

                  // ── Metrics ───────────────────────────────────────────────
                  if (sessao.totalLeituras > 0) ...[
                    const SizedBox(height: 12),
                    const Divider(height: 1, color: UTheme.divider),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        if (sessao.bpmMedio != null)
                          Expanded(
                            child: _MetricCol(
                              label: 'BPM MÉDIO',
                              value: sessao.bpmMedio!.toStringAsFixed(0),
                              color: UTheme.heart,
                              icon: Icons.favorite_rounded,
                            ),
                          ),
                        if (sessao.spo2Medio != null)
                          Expanded(
                            child: _MetricCol(
                              label: 'SpO₂ MÉDIO',
                              value: '${sessao.spo2Medio!.toStringAsFixed(0)}%',
                              color: UTheme.spo2,
                              icon: Icons.water_drop_rounded,
                            ),
                          ),
                        if (sessao.hrvMedio != null)
                          Expanded(
                            child: _MetricCol(
                              label: 'HRV MÉDIO',
                              value: '${sessao.hrvMedio!.toStringAsFixed(0)}ms',
                              color: UTheme.hrv,
                              icon: Icons.monitor_heart_outlined,
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MetricCol extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  final IconData icon;

  const _MetricCol({
    required this.label,
    required this.value,
    required this.color,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: 12),
            const SizedBox(width: 4),
            Text(
              label,
              style: UTheme.tsSectionLabel,
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: TextStyle(
            color: color,
            fontSize: 22,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }
}
