import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:unlimit_hub_flutter/data/providers.dart';
import 'package:unlimit_hub_flutter/domain/model/aula_agenda.dart';
import 'package:unlimit_hub_flutter/domain/model/dispositivo.dart';
import 'package:unlimit_hub_flutter/domain/model/participante_aula.dart';
import 'package:unlimit_hub_flutter/domain/model/professor.dart';
import 'package:unlimit_hub_flutter/domain/model/zona.dart';
import 'package:unlimit_hub_flutter/presentation/aluno/cadastrar_aluno_dialog.dart';
import 'package:unlimit_hub_flutter/presentation/settings/settings_screen.dart';
import 'package:unlimit_hub_flutter/presentation/shell/pullse_shell.dart';

/// Professores ativos — autocomplete "Professor".
final professoresProvider = FutureProvider.autoDispose<List<Professor>>((ref) {
  return ref.watch(apiClientProvider).getProfessores();
});

/// Zonas de FC — dropdown "Selecione o objetivo da aula".
final zonasProvider = FutureProvider.autoDispose<List<Zona>>((ref) {
  return ref.watch(apiClientProvider).getZonas();
});

const _kDanger      = Color(0xFFD32F2F);
// Badge "Pulseira NNN" do card de participantes — cinza médio (nem o
// chumbo escuro original, nem o PullsePalette.grey claro demais que ficou
// sem contraste suficiente contra a linha do participante).
const _kBadgeGray   = Color(0xFF6B6A63);
// Borda sutil dos campos "habilitados" — contraste contra o card branco,
// sem chamar tanta atenção quanto a borda de foco (accent).
const _kFieldBorder = Color(0xFFE0DECF);

/// Remove tudo que não for dígito — usado para tirar a pontuação da
/// máscara de CPF antes de enviar o valor pra API (a API só aceita
/// número puro).
String _somenteDigitos(String s) => s.replaceAll(RegExp(r'[^0-9]'), '');

/// Valida CPF pelos dígitos verificadores (algoritmo oficial) — não é só
/// checar 11 dígitos, um CPF com formato certo mas dígitos verificadores
/// errados (ou sequências como "111.111.111-11") é rejeitado aqui.
/// Espera `cpf` já só com dígitos (ver `_somenteDigitos`).
bool _cpfValido(String cpf) {
  if (cpf.length != 11) return false;
  // Sequências de dígito repetido (ex: 00000000000) têm dígitos
  // verificadores "válidos" pelo cálculo, mas nunca são CPFs reais.
  if (RegExp(r'^(\d)\1*$').hasMatch(cpf)) return false;

  int calcularDigito(String base) {
    var soma = 0;
    var peso = base.length + 1;
    for (var i = 0; i < base.length; i++) {
      soma += int.parse(base[i]) * peso;
      peso--;
    }
    final resto = soma % 11;
    return resto < 2 ? 0 : 11 - resto;
  }

  final digito1 = calcularDigito(cpf.substring(0, 9));
  final digito2 = calcularDigito(cpf.substring(0, 9) + digito1.toString());
  return cpf[9] == digito1.toString() && cpf[10] == digito2.toString();
}

/// Aplica a máscara de CPF (000.000.000-00) a um CPF já sem pontuação —
/// usado ao carregar o CPF de um aluno já cadastrado no campo (mesma
/// máscara que `_CpfInputFormatter` aplica enquanto o usuário digita).
String _formatCpf(String cpfDigitos) {
  final digits = _somenteDigitos(cpfDigitos);
  final limited = digits.length > 11 ? digits.substring(0, 11) : digits;

  final buffer = StringBuffer();
  for (var i = 0; i < limited.length; i++) {
    buffer.write(limited[i]);
    final isLast = i == limited.length - 1;
    if (!isLast && (i == 2 || i == 5)) {
      buffer.write('.');
    } else if (!isLast && i == 8) {
      buffer.write('-');
    }
  }
  return buffer.toString();
}

/// Envolve um campo de formulário e garante que ele suba na tela (rolando
/// pra fora da área que o teclado cobre) sempre que ganhar foco.
///
/// Sem isso, campos mais abaixo no formulário (Peso, Altura, Professor,
/// etc.) ficavam escondidos atrás do teclado do tablet em alguns momentos —
/// só existir um `SingleChildScrollView` (ver build(), envolvendo toda a
/// página) não é suficiente sozinho: sem chamar `Scrollable.ensureVisible`
/// explicitamente ao ganhar foco, nada dispara esse scroll sozinho.
class _EnsureVisibleOnFocus extends StatefulWidget {
  final Widget child;
  const _EnsureVisibleOnFocus({required this.child});

  @override
  State<_EnsureVisibleOnFocus> createState() => _EnsureVisibleOnFocusState();
}

class _EnsureVisibleOnFocusState extends State<_EnsureVisibleOnFocus> {
  @override
  Widget build(BuildContext context) {
    return Focus(
      // `Focus.onFocusChange` dispara quando ESTE nó (ou qualquer
      // descendente dele — aqui, o TextField/Autocomplete envolvido) ganha
      // ou perde o foco primário, mesmo sem gerenciar o FocusNode do campo
      // diretamente.
      onFocusChange: (hasFocus) {
        if (!hasFocus) return;
        // Um único post-frame não bastava: 1 frame depois do foco mudar,
        // o teclado ainda está NO MEIO da animação de subida (a
        // MediaQuery.viewInsets.bottom ainda não chegou no valor final),
        // então o cálculo de "área visível" usava uma viewport maior do
        // que a real e o campo acabava posicionado perto demais da borda
        // do teclado (ou atrás dele) quando a animação terminava —
        // relatado pelo usuário 2026-07-17 ("label do CPF fica abaixo do
        // teclado"). Espera a animação do teclado (Android: ~250-300ms)
        // terminar antes de rolar, aí sim com a viewport já no tamanho
        // definitivo.
        WidgetsBinding.instance.addPostFrameCallback((_) async {
          if (!mounted) return;
          await Future.delayed(const Duration(milliseconds: 260));
          if (!mounted) return;
          Scrollable.ensureVisible(
            context,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
            alignment: 0.2,
          );
        });
      },
      child: widget.child,
    );
  }
}

/// Máscara de CPF (000.000.000-00) aplicada enquanto o usuário digita.
/// Só dígitos são considerados — a pontuação é reconstruída a cada
/// alteração e nunca é enviada à API (ver `_somenteDigitos`).
class _CpfInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = _somenteDigitos(newValue.text);
    final limited = digits.length > 11 ? digits.substring(0, 11) : digits;

    final buffer = StringBuffer();
    for (var i = 0; i < limited.length; i++) {
      buffer.write(limited[i]);
      final isLast = i == limited.length - 1;
      if (!isLast && (i == 2 || i == 5)) {
        buffer.write('.');
      } else if (!isLast && i == 8) {
        buffer.write('-');
      }
    }

    final text = buffer.toString();
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

/// Máscara de peso (vírgula, sempre duas casas decimais) aplicada enquanto
/// o usuário digita — mesmo padrão de "campo de valor monetário": cada
/// dígito novo entra pela direita, empurrando os anteriores. Digitar
/// "7050" mostra "70,50"; digitar só "5" mostra "0,05". Só dígitos são
/// considerados — a vírgula é reconstruída a cada alteração, nunca
/// digitada pelo usuário (ver `_somenteDigitos`).
class _PesoInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = formatarDigitos(_somenteDigitos(newValue.text));
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  /// Formata dígitos puros (ex.: "7050") em "70,50" — as duas últimas
  /// casas viram a parte decimal, o resto vira a parte inteira (sem zero
  /// à esquerda, exceto quando a parte inteira é zero: "5" -> "0,05").
  /// Compartilhado com `_formatPeso`, usado ao carregar um peso já
  /// cadastrado (busca por CPF/participante) no mesmo formato.
  static String formatarDigitos(String rawDigits) {
    final semZerosEsquerda = rawDigits.replaceFirst(RegExp(r'^0+'), '');
    if (semZerosEsquerda.isEmpty) return rawDigits.isEmpty ? '' : '0,00';
    final padded = semZerosEsquerda.padLeft(3, '0');
    final inteiro = padded.substring(0, padded.length - 2);
    final decimal = padded.substring(padded.length - 2);
    return '$inteiro,$decimal';
  }
}

/// Aplica a máscara de peso (ver `_PesoInputFormatter`) a um peso já
/// cadastrado na API (ex.: 70.5) — usado ao autopreencher o formulário a
/// partir de uma busca por CPF ou de um participante já matriculado.
String _formatPeso(double pesoKg) {
  final centavos = (pesoKg * 100).round().toString();
  return _PesoInputFormatter.formatarDigitos(centavos);
}

class NovaAulaScreen extends ConsumerStatefulWidget {
  /// Quando informada, a tela abre em modo edição: formulário pré-
  /// preenchido com os dados dessa aula e "Inserir" atualiza em vez de
  /// criar (via `SalvarAula`, que já faz upsert por IdAula).
  final AulaAgenda? aulaParaEditar;

  const NovaAulaScreen({super.key, this.aulaParaEditar});

  @override
  ConsumerState<NovaAulaScreen> createState() => _NovaAulaScreenState();
}

class _NovaAulaScreenState extends ConsumerState<NovaAulaScreen> {
  // ── Formulário da aula ───────────────────────────────────────────────────
  DateTime _data = DateTime.now();
  TimeOfDay _hora = TimeOfDay.now();
  final _duracaoCtrl = TextEditingController();
  Professor? _professor;
  // Referência ao controller interno do Autocomplete — usada só para ler o
  // texto digitado no momento do "Inserir" (o próprio Autocomplete cuida
  // do ciclo de vida/dispose desse controller, não é nosso).
  TextEditingController? _professorFieldCtrl;
  // Largura do campo, capturada via LayoutBuilder em _professorAutocomplete —
  // usada pra a lista de opções abrir com o mesmo tamanho do campo (o
  // Autocomplete não faz isso sozinho, o overlay usa largura intrínseca).
  double? _professorFieldWidth;
  Zona? _zona;

  /// Criada de forma preguiçosa: só existe de verdade na API depois do
  /// primeiro "Inserir" — não há botão separado de "salvar aula" no
  /// mockup, então a aula nasce junto com a matrícula do 1º aluno.
  int? _idAula;

  // ── Formulário "Adicionar Alunos" ────────────────────────────────────────
  final _cpfCtrl    = TextEditingController();
  final _nomeCtrl   = TextEditingController();
  final _emailCtrl  = TextEditingController();
  final _alturaCtrl = TextEditingController();
  final _pesoCtrl   = TextEditingController();
  final _idadeCtrl  = TextEditingController();
  final _cpfFocus   = FocusNode();
  // Debounce da verificação de CPF "ao digitar" — evita 1 request por
  // tecla; dispara ~500ms após a última tecla, além do trigger já
  // existente no blur do campo.
  Timer? _cpfDebounce;
  String? _sexo;
  Dispositivo? _pulseira;
  bool _inserindoAluno = false;
  String? _erroAluno;

  // Validação de campo obrigatório: sem mensagem de texto — só a borda do
  // campo em vermelho (ver `_fieldDecoration`). Todos os campos do aluno
  // são obrigatórios — em especial Idade, sem a qual a gamificação por
  // zonas nunca calcula %FCmáx e fica travada em 0 pontos pra sempre (ver
  // 034_alter_aluno_add_idade.sql).
  bool _cpfInvalido = false;
  bool _nomeInvalido = false;
  bool _professorInvalido = false;
  bool _emailInvalido = false;
  bool _sexoInvalido = false;
  bool _alturaInvalido = false;
  bool _pesoInvalido = false;
  bool _idadeInvalido = false;

  List<ParticipanteAula> _participantes = [];
  bool _carregandoParticipantes = false;

  // Participante clicado na lista "Alunos Participantes" — carrega os
  // dados dele no formulário "Adicionar Alunos" (ver _selecionarParticipante)
  // e fica com destaque na lista (mesmo padrão discreto da tela inicial).
  int? _idAlunoSelecionado;

  bool get _cpfPreenchido => _cpfCtrl.text.trim().isNotEmpty;
  bool get _editando => widget.aulaParaEditar != null;

  @override
  void initState() {
    super.initState();
    _cpfFocus.addListener(() {
      if (!_cpfFocus.hasFocus && _cpfCtrl.text.trim().isNotEmpty) {
        _buscarPorCpf();
      }
    });

    final aula = widget.aulaParaEditar;
    if (aula != null) {
      _idAula = aula.idAula;
      _data   = DateTime(aula.dtAgendamento.year, aula.dtAgendamento.month, aula.dtAgendamento.day);
      _hora   = TimeOfDay(hour: aula.dtAgendamento.hour, minute: aula.dtAgendamento.minute);
      _duracaoCtrl.text = aula.duracaoMin.toString();
      _professor = Professor(idProfessor: aula.idProfessor, nome: aula.nomeProfessor);
      if (aula.idZona != null && aula.nomeZona != null && aula.ordemZona != null) {
        _zona = Zona(idZona: aula.idZona!, nome: aula.nomeZona!, ordem: aula.ordemZona!);
      }
      // Carrega o roster já matriculado — sem isso o painel "Participantes
      // Alunos" ficaria vazio até o primeiro "Inserir", mesmo já havendo
      // gente matriculada na aula. Adiado pro pós-frame porque
      // `_carregarParticipantes` chama setState logo na 1ª linha, antes de
      // qualquer await — chamado direto do initState arrisca cair durante
      // o build inicial deste widget.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _carregarParticipantes();
      });
    }
  }

  @override
  void dispose() {
    _cpfDebounce?.cancel();
    _duracaoCtrl.dispose();
    _cpfCtrl.dispose();
    _nomeCtrl.dispose();
    _emailCtrl.dispose();
    _alturaCtrl.dispose();
    _pesoCtrl.dispose();
    _idadeCtrl.dispose();
    _cpfFocus.dispose();
    super.dispose();
  }

  // ── Ações ─────────────────────────────────────────────────────────────────

  /// Toda tecla digitada no CPF já habilita os campos dependentes —
  /// independente de o aluno ser encontrado ou não — e, com debounce,
  /// dispara a verificação no banco. `Aluno` é entidade global (sem
  /// `id_unidade`, ver `aluno.dart`/`012_remove_aluno_id_unidade.sql`),
  /// então a busca por CPF já cobre todas as unidades por definição —
  /// nenhum filtro extra é necessário aqui ou na API.
  void _onCpfChanged(String value) {
    // reavalia `_cpfPreenchido` -> habilita os campos já, e limpa a borda
    // vermelha assim que o usuário começa a corrigir o campo.
    setState(() => _cpfInvalido = false);
    _cpfDebounce?.cancel();
    _cpfDebounce = Timer(const Duration(milliseconds: 500), () {
      if (mounted && _cpfCtrl.text.trim() == value.trim()) _buscarPorCpf();
    });
  }

  /// CPF já cadastrado → autopreenche o resto do formulário com os dados
  /// existentes (para o professor conferir/editar antes de inserir).
  Future<void> _buscarPorCpf() async {
    // A API recebe CPF só com dígitos — a pontuação (000.000.000-00) é
    // puramente visual, aplicada pela `_CpfInputFormatter` no campo.
    final cpf = _somenteDigitos(_cpfCtrl.text);
    if (cpf.isEmpty) return;

    try {
      final aluno = await ref.read(apiClientProvider).buscarAlunoPorCpf(cpf);
      if (!mounted || aluno == null) return;
      setState(() {
        _nomeCtrl.text   = aluno.nome;
        _emailCtrl.text  = aluno.email ?? '';
        _alturaCtrl.text = aluno.alturaCm?.toString() ?? '';
        _pesoCtrl.text   = aluno.pesoKg != null ? _formatPeso(aluno.pesoKg!) : '';
        _idadeCtrl.text  = aluno.idade?.toString() ?? '';
        _sexo            = aluno.sexo;
      });
    } catch (_) {
      // Falha silenciosa — o professor pode digitar os dados manualmente.
    }
  }

  /// Clicar num participante já matriculado (lista "Alunos Participantes")
  /// carrega os dados completos dele no formulário "Adicionar Alunos" —
  /// igual ao autopreenchimento por CPF, mas disparado pelo clique em vez
  /// de digitação, e já inclui CPF e a pulseira escalada nessa aula.
  Future<void> _selecionarParticipante(ParticipanteAula p) async {
    // Zera _pulseira JUNTO com _idAlunoSelecionado, nesse mesmo setState.
    // Causa real do crash "Either zero or 2 or more [DropdownMenuItem]s were
    // detected with the same value" (2026-07-17): entre esse setState e o
    // próximo (que só roda depois de dois `await`), a tela é reconstruída com
    // _idAlunoSelecionado já apontando pro novo aluno mas _pulseira ainda com
    // o Dispositivo do aluno selecionado ANTES — _pulseirasDisponiveis() usa
    // _idAlunoSelecionado pra decidir quais pulseiras excluir (em uso por
    // outro aluno) e nessa reconstrução intermediária ela passa a excluir
    // exatamente a pulseira que está em _pulseira, que some da lista de itens
    // do dropdown ainda "selecionada" → assertion do Flutter. Zerando aqui,
    // o dropdown fica em branco nesse instante intermediário (sem crash) até
    // o setState de baixo preencher com o valor correto.
    setState(() {
      _idAlunoSelecionado = p.idAluno;
      _pulseira = null;
    });
    try {
      final aluno = await ref.read(apiClientProvider).buscarAlunoPorId(p.idAluno);
      final dispositivos = await ref.read(dispositivosProvider.future);
      if (!mounted || aluno == null) return;
      setState(() {
        _cpfCtrl.text    = _formatCpf(aluno.cpf ?? '');
        _nomeCtrl.text   = aluno.nome;
        _emailCtrl.text  = aluno.email ?? '';
        _alturaCtrl.text = aluno.alturaCm?.toString() ?? '';
        _pesoCtrl.text   = aluno.pesoKg != null ? _formatPeso(aluno.pesoKg!) : '';
        _idadeCtrl.text  = aluno.idade?.toString() ?? '';
        _sexo            = aluno.sexo;
        _pulseira        = dispositivoPorCodigo(dispositivos, p.numeracaoPulseira);
      });
    } catch (_) {
      // Falha silenciosa — o professor pode preencher manualmente.
    }
  }

  int get _duracaoMinutos {
    final minutos = int.tryParse(_duracaoCtrl.text.trim());
    return (minutos != null && minutos > 0) ? minutos : 50;
  }

  /// Preposições que ficam em caixa baixa no meio do nome (ex: "João da
  /// Silva e Souza"). Sempre capitalizada se for a primeira palavra.
  static const _preposicoesNome = {'de', 'da', 'do', 'das', 'dos', 'e'};

  /// Formata em Title Case, com preposições em caixa baixa — usado no nome
  /// do professor pra manter o cadastro consistente independente de como o
  /// usuário digitou (tudo maiúsculo, tudo minúsculo, etc.).
  String _capitalizarNome(String nome) {
    final palavras = nome.trim().split(RegExp(r'\s+'));
    return palavras.asMap().entries.map((entry) {
      final palavra = entry.value;
      if (palavra.isEmpty) return palavra;
      final lower = palavra.toLowerCase();
      if (entry.key > 0 && _preposicoesNome.contains(lower)) return lower;
      return lower[0].toUpperCase() + lower.substring(1);
    }).join(' ');
  }

  Future<void> _inserirAluno() async {
    // Só dígitos vão pra API — a pontuação da máscara é só visual.
    final cpf  = _somenteDigitos(_cpfCtrl.text);
    final nome = _nomeCtrl.text.trim();
    final email = _emailCtrl.text.trim();
    final professorTexto = _capitalizarNome((_professorFieldCtrl?.text ?? '').trim());
    final pesoTexto = _pesoCtrl.text.trim().replaceAll(',', '.');
    final alturaCm = int.tryParse(_alturaCtrl.text.trim());
    final pesoKg = double.tryParse(pesoTexto);
    final idade = int.tryParse(_idadeCtrl.text.trim());

    // Sem mensagem de texto — só a borda do campo em vermelho indica qual
    // campo obrigatório falta preencher (ver `_fieldDecoration`). CPF
    // também é rejeitado se os dígitos verificadores não baterem — mesmo
    // tratamento visual de "obrigatório não preenchido", já que nos dois
    // casos o valor não pode ser enviado à API. Todos os campos do aluno
    // são obrigatórios — em especial Idade, sem a qual a gamificação por
    // zonas nunca calcula %FCmáx (ver 034_alter_aluno_add_idade.sql).
    final cpfInvalido = cpf.isEmpty || !_cpfValido(cpf);
    final emailInvalido = email.isEmpty;
    final sexoInvalido = _sexo == null;
    final alturaInvalido = alturaCm == null || alturaCm <= 0;
    final pesoInvalido = pesoKg == null || pesoKg <= 0;
    final idadeInvalido = idade == null || idade <= 0;
    if (cpfInvalido || nome.isEmpty || professorTexto.isEmpty ||
        emailInvalido || sexoInvalido || alturaInvalido || pesoInvalido || idadeInvalido) {
      setState(() {
        _cpfInvalido = cpfInvalido;
        _nomeInvalido = nome.isEmpty;
        _professorInvalido = professorTexto.isEmpty;
        _emailInvalido = emailInvalido;
        _sexoInvalido = sexoInvalido;
        _alturaInvalido = alturaInvalido;
        _pesoInvalido = pesoInvalido;
        _idadeInvalido = idadeInvalido;
      });
      return;
    }
    setState(() {
      _cpfInvalido = false;
      _nomeInvalido = false;
      _professorInvalido = false;
      _emailInvalido = false;
      _sexoInvalido = false;
      _alturaInvalido = false;
      _pesoInvalido = false;
      _idadeInvalido = false;
    });

    setState(() { _inserindoAluno = true; _erroAluno = null; });

    final api = ref.read(apiClientProvider);
    try {
      // Só reaproveita o professor selecionado no autocomplete se o texto
      // do campo ainda for exatamente o nome dele — se o usuário digitou
      // um nome que não bate com nenhum item selecionado, cria o
      // professor na hora com esse nome.
      var professor = _professor;
      if (professor == null || professor.nome != professorTexto) {
        professor = await api.criarProfessor(professorTexto);
        _professor = professor;
        ref.invalidate(professoresProvider);
      }
      // Reflete o nome já capitalizado no campo, mesmo se o usuário tiver
      // digitado tudo em minúsculo/maiúsculo.
      _professorFieldCtrl?.text = professor.nome;

      // Uma chamada só: cria/atualiza a aula (idAula null na 1ª vez) e já
      // matricula o aluno com a pulseira selecionada.
      _idAula = await api.salvarAula(
        idAula: _idAula,
        idProfessor: professor.idProfessor,
        dtAgendamento: DateTime(
          _data.year, _data.month, _data.day, _hora.hour, _hora.minute,
        ),
        duracaoMin: _duracaoMinutos,
        idZona: _zona?.idZona,
        cpf: cpf,
        nome: nome,
        email: email,
        sexo: _sexo!,
        alturaCm: alturaCm!,
        pesoKg: pesoKg!,
        idade: idade!,
        idDispositivo: _pulseira?.id,
      );

      // A Agenda (tela inicial) fica viva no Navigator por baixo desta tela
      // — sem invalidar, ela continua mostrando a lista antiga (vazia) em
      // vez da aula recém-criada quando o usuário voltar.
      ref.invalidate(agendaDoDiaProvider);

      await _carregarParticipantes();
      _limparFormAluno();
    } catch (e) {
      setState(() => _erroAluno = 'Não foi possível adicionar o aluno.');
    } finally {
      if (mounted) setState(() => _inserindoAluno = false);
    }
  }

  Future<void> _carregarParticipantes() async {
    if (_idAula == null) return;
    setState(() => _carregandoParticipantes = true);
    try {
      final list = await ref.read(apiClientProvider).listarParticipantes(_idAula!);
      if (mounted) setState(() => _participantes = list);
    } finally {
      if (mounted) setState(() => _carregandoParticipantes = false);
    }
  }

  /// Pede confirmação antes de remover — mesmo padrão do "Remover aula" da
  /// Agenda (_confirmarRemocao em agenda_screen.dart): AlertDialog simples,
  /// ação destrutiva em vermelho, sem mensagem de erro se cancelar.
  Future<void> _removerParticipante(ParticipanteAula p) async {
    if (_idAula == null) return;

    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remover aluno?'),
        content: Text(
          '${p.nome} será removido desta aula. Essa ação não pode ser desfeita.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Remover', style: TextStyle(color: _kDanger)),
          ),
        ],
      ),
    );
    if (confirmar != true || !mounted) return;

    try {
      await ref.read(apiClientProvider).removerAlunoDaAula(_idAula!, p.idAluno);
      await _carregarParticipantes();
      // Remoção confirmada — limpa o formulário "Adicionar Alunos" (pedido do
      // usuário 2026-07-17). Evita, por exemplo, remover o aluno que estava
      // aberto no formulário e deixar os campos dele (e o botão em modo
      // "Salvar") preenchidos como se ainda estivesse matriculado.
      if (mounted) _limparFormAluno();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Não foi possível remover o aluno.')),
        );
      }
    }
  }

  void _limparFormAluno() {
    setState(() {
      _cpfCtrl.clear();
      _nomeCtrl.clear();
      _emailCtrl.clear();
      _alturaCtrl.clear();
      _pesoCtrl.clear();
      _idadeCtrl.clear();
      _sexo = null;
      _pulseira = null;
      _idAlunoSelecionado = null;
    });
  }

  // ── UI ────────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      // Fecha a lista de opções do Autocomplete (Professor) e o teclado
      // quando o usuário toca fora de qualquer campo — sem isso, o campo
      // mantém o foco indefinidamente e a lista de opções nunca fecha.
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusScope.of(context).unfocus(),
      child: Scaffold(
        backgroundColor: PullsePalette.pageBg,
        // Padrão (true): o Scaffold encolhe o body pela altura do teclado —
        // é isso que garante que o SingleChildScrollView da página (ver
        // build() abaixo) sabe exatamente quanto espaço sobra acima do
        // teclado, pra `Scrollable.ensureVisible` (ver
        // `_EnsureVisibleOnFocus`) rolar até o campo em foco numa posição
        // que realmente está visível, nunca atrás do teclado.
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                const PullseTopBar(),
                const SizedBox(height: 16),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Menu lateral flutuante: fica FORA do scroll abaixo,
                      // então não se move quando o conteúdo à direita rola
                      // (ex: pra revelar campo coberto pelo teclado) — mesma
                      // posição em todas as telas (Agenda, Nova Aula, etc.).
                      Align(
                        alignment: Alignment.center,
                        child: PullseSideNav(
                          current: PullseNavTarget.novaAula,
                          onHome: () => Navigator.of(context).popUntil((r) => r.isFirst),
                          onNovaAula: () {},
                          onAlunos: () => showCadastrarAlunoDialog(context),
                          onSettings: () => Navigator.of(context).push(
                            MaterialPageRoute(builder: (_) => const SettingsScreen()),
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      // Tentativas anteriores tentavam manter os dois cards
                      // ("Adicionar Alunos"/"Alunos Participantes") lado a
                      // lado ocupando exatamente a altura restante da tela
                      // (via Expanded, com uma altura "congelada" ou ao
                      // vivo). O problema de fundo é o mesmo nos dois
                      // casos: `_buildAulaFormCard()` (Data/Hora/Duração/
                      // Professor/Objetivo) tem altura FIXA e fica sempre
                      // visível acima dos cards — quando o teclado abre e
                      // consome boa parte da tela, sobra pouquíssima altura
                      // pros dois cards, e o cabeçalho fixo ("ALUNOS
                      // PARTICIPANTES" + Divider, que não tem como
                      // encolher) estourava mesmo assim ("BOTTOM
                      // OVERFLOWED" — relatado pelo usuário 2026-07-17), e
                      // o campo em foco em "Adicionar Alunos" acabava numa
                      // fatia tão pequena que ficava colado/atrás do
                      // teclado.
                      //
                      // Correção: a PÁGINA TODA (form da aula + os dois
                      // cards) agora é um scroll só — cada card mede sua
                      // própria altura de conteúdo (sem Expanded/altura
                      // fixa), então nada estoura; e como agora existe só
                      // um Scrollable ancestral, `Scrollable.ensureVisible`
                      // (ver `_EnsureVisibleOnFocus`) pode rolar a página
                      // inteira — inclusive tirando `_buildAulaFormCard()`
                      // de vista — pra garantir que o campo em foco sempre
                      // fique acima do teclado.
                      Expanded(
                        child: SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _buildAulaFormCard(),
                              const SizedBox(height: 16),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(child: _buildAdicionarAlunoCard()),
                                  const SizedBox(width: 16),
                                  Expanded(child: _buildParticipantesCard()),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ── Card: dados da aula ──────────────────────────────────────────────────

  Widget _buildAulaFormCard() {
    final professoresAsync = ref.watch(professoresProvider);
    final zonasAsync = ref.watch(zonasProvider);

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: PullsePalette.card,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _editando ? 'EDITAR AULA' : 'ADICIONAR AULA',
            style: const TextStyle(
              color: PullsePalette.text,
              fontSize: 22,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'INFORMAÇÕES DA AULA',
            style: TextStyle(
              color: PullsePalette.textMuted,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.5,
            ),
          ),
          const Divider(height: 24, color: PullsePalette.itemBg),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 1,
                child: _labeled('Data', _dateField()),
              ),
              const SizedBox(width: 16),
              Expanded(
                flex: 1,
                child: _labeled('Hora', _timeField()),
              ),
              const SizedBox(width: 16),
              Expanded(
                flex: 1,
                child: _labeled('Duração (minutos)', _textField(
                  controller: _duracaoCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  hintText: '00',
                )),
              ),
              const SizedBox(width: 16),
              Expanded(
                flex: 3,
                child: _labeled('Professor', professoresAsync.when(
                  data: (list) => _professorAutocomplete(list, invalido: _professorInvalido),
                  loading: () => _fieldPlaceholder('Carregando...'),
                  error: (_, __) => _fieldPlaceholder('Indisponível'),
                )),
              ),
              const SizedBox(width: 16),
              Expanded(
                flex: 2,
                child: _labeled('Objetivo', zonasAsync.when(
                  data: (list) => _zonaDropdown(list),
                  loading: () => _fieldPlaceholder('Carregando...'),
                  error: (_, __) => _fieldPlaceholder('Indisponível'),
                )),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _dateField() {
    return InkWell(
      onTap: () async {
        final picked = await showDatePicker(
          context: context,
          initialDate: _data,
          firstDate: DateTime.now().subtract(const Duration(days: 1)),
          lastDate: DateTime.now().add(const Duration(days: 365)),
        );
        if (picked != null) setState(() => _data = picked);
      },
      child: _fieldBox(
        text: '${_data.day.toString().padLeft(2, '0')}/'
            '${_data.month.toString().padLeft(2, '0')}/${_data.year}',
        icon: Icons.calendar_today_outlined,
      ),
    );
  }

  Widget _timeField() {
    return InkWell(
      onTap: () async {
        final picked = await showTimePicker(context: context, initialTime: _hora);
        if (picked != null) setState(() => _hora = picked);
      },
      child: _fieldBox(
        text: '${_hora.hour.toString().padLeft(2, '0')}:'
            '${_hora.minute.toString().padLeft(2, '0')}',
        icon: Icons.access_time_outlined,
      ),
    );
  }

  /// Campo autocompletar de professor: sugere nomes já cadastrados, mas
  /// aceita digitar um nome novo — se o texto final não corresponder a
  /// nenhum item selecionado da lista, `_inserirAluno()` cria o professor
  /// na hora (ver `ApiClient.criarProfessor`).
  Widget _professorAutocomplete(List<Professor> list, {bool invalido = false}) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // Captura a largura real do campo pra o overlay de opções (abaixo)
        // ficar do mesmo tamanho — o Autocomplete não faz isso sozinho, o
        // overlay usa o tamanho intrínseco do conteúdo por padrão.
        _professorFieldWidth = constraints.maxWidth;
        return Autocomplete<Professor>(
          displayStringForOption: (p) => p.nome,
          optionsBuilder: (TextEditingValue value) {
            final query = value.text.trim().toLowerCase();
            if (query.isEmpty) return list;
            return list.where((p) => p.nome.toLowerCase().contains(query));
          },
          onSelected: (p) => setState(() => _professor = p),
          fieldViewBuilder: (context, controller, focusNode, onFieldSubmitted) {
            _professorFieldCtrl = controller;
            if (_professor != null && controller.text.isEmpty) {
              controller.text = _professor!.nome;
            }
            return _EnsureVisibleOnFocus(
              child: TextField(
                controller: controller,
                focusNode: focusNode,
                keyboardAppearance: Brightness.light,
                onChanged: (_) {
                  if (_professorInvalido) setState(() => _professorInvalido = false);
                },
                style: const TextStyle(color: PullsePalette.text, fontSize: 14),
                decoration: _fieldDecoration(invalido: invalido).copyWith(
                  hintText: 'Selecione ou digite o nome do professor',
                  // Ícone de seta igual aos demais selects (Sexo/Objetivo/Pulseira)
                  // — reforça visualmente que a lista abaixo é clicável, mesmo
                  // sendo um TextField (Autocomplete) e não um DropdownButton de
                  // verdade (precisa aceitar texto livre pra criar professor novo).
                  // Clicável: alterna foco pra abrir/fechar a lista de opções —
                  // o overlay do Autocomplete só existe enquanto o campo tem foco.
                  suffixIcon: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      if (focusNode.hasFocus) {
                        focusNode.unfocus();
                      } else {
                        focusNode.requestFocus();
                      }
                    },
                    child: const Icon(Icons.keyboard_arrow_down_rounded, color: PullsePalette.textMuted),
                  ),
                ),
              ),
            );
          },
          optionsViewBuilder: (context, onSelected, options) {
            return Align(
              alignment: Alignment.topLeft,
              child: Material(
                elevation: 4,
                color: PullsePalette.card,
                borderRadius: BorderRadius.circular(8),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: 220,
                    minWidth: _professorFieldWidth ?? constraints.maxWidth,
                    maxWidth: _professorFieldWidth ?? constraints.maxWidth,
                  ),
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    shrinkWrap: true,
                    itemCount: options.length,
                    separatorBuilder: (_, __) => const Divider(height: 1, color: PullsePalette.itemBg),
                    itemBuilder: (context, i) {
                      final option = options.elementAt(i);
                      return InkWell(
                        onTap: () => onSelected(option),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          child: Text(
                            option.nome,
                            style: const TextStyle(
                              color: PullsePalette.text,
                              fontSize: 14,
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _zonaDropdown(List<Zona> list) {
    return DropdownButtonFormField<Zona>(
      value: _zona,
      isExpanded: true,
      decoration: _fieldDecoration(enabled: true),
      // Sem isso o menu abre com o canvasColor do tema global (escuro,
      // pensado pro dashboard BLE) — o dropdown some por trás de um
      // fundo preto em vez de branco.
      dropdownColor: PullsePalette.card,
      icon: const Icon(Icons.keyboard_arrow_down_rounded, color: PullsePalette.textMuted),
      hint: const Text('Selecione um Objetivo', style: TextStyle(color: PullsePalette.textMuted, fontSize: 13)),
      items: list
          .map((z) => DropdownMenuItem(
                value: z,
                child: Text(
                  z.nome,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: PullsePalette.text,
                    fontSize: 14,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ))
          .toList(),
      onChanged: (v) => setState(() => _zona = v),
    );
  }

  // ── Card: adicionar alunos ───────────────────────────────────────────────

  /// Pulseiras já escaladas para OUTRO aluno nesta aula não aparecem no
  /// select — evita escalar a mesma pulseira duas vezes na mesma aula. A
  /// pulseira do próprio participante em edição (`_idAlunoSelecionado`)
  /// continua disponível, senão ela sumiria do select ao reabrir os dados
  /// dele pra edição.
  List<Dispositivo> _pulseirasDisponiveis(List<Dispositivo> todas) {
    final emUso = _participantes
        .where((p) => p.idAluno != _idAlunoSelecionado)
        .map((p) => p.numeracaoPulseira)
        .whereType<String>()
        .toSet();
    return todas.where((d) => !emUso.contains(d.codigo)).toList();
  }

  Widget _buildAdicionarAlunoCard() {
    final dispositivosAsync = ref.watch(dispositivosProvider);
    final habilitado = _cpfPreenchido;

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: PullsePalette.card,
        borderRadius: BorderRadius.circular(16),
      ),
      // Sem SingleChildScrollView próprio aqui de propósito: o scroll que
      // resolve o teclado é o único, no nível da tela inteira (ver build())
      // — um scroll aninhado aqui "capturaria" o `Scrollable.ensureVisible`
      // dos campos (CPF, Nome, etc.) antes que ele suba a página toda.
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'ADICIONAR ALUNOS',
              style: TextStyle(
                color: PullsePalette.textMuted,
                fontSize: 12,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.5,
              ),
            ),
            const Divider(height: 24, color: PullsePalette.itemBg),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _labeled('CPF', _textField(
                    controller: _cpfCtrl,
                    focusNode: _cpfFocus,
                    // numberWithOptions(decimal: false, signed: false) —
                    // explícito pra não habilitar "," / "." (decimal) nem
                    // "-" (sinal) no teclado numérico do Android; a máscara
                    // do CPF (pontos e traço) é só visual, aplicada pelo
                    // _CpfInputFormatter, nunca digitada pelo usuário.
                    keyboardType: const TextInputType.numberWithOptions(decimal: false, signed: false),
                    onChanged: _onCpfChanged,
                    inputFormatters: [_CpfInputFormatter()],
                    hintText: '000.000.000-00',
                    invalido: _cpfInvalido,
                  )),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: _labeled('Selecionar Pulseira', dispositivosAsync.when(
                    data: (list) => _pulseiraDropdown(_pulseirasDisponiveis(list), habilitado),
                    loading: () => _fieldPlaceholder('Carregando...'),
                    error: (_, __) => _fieldPlaceholder('Indisponível'),
                  )),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _labeled('Nome', _textField(
                    controller: _nomeCtrl,
                    enabled: habilitado,
                    hintText: 'Nome completo do aluno',
                    invalido: _nomeInvalido,
                    onChanged: (_) {
                      if (_nomeInvalido) setState(() => _nomeInvalido = false);
                    },
                  )),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: _labeled('Email', _textField(
                    controller: _emailCtrl,
                    enabled: habilitado,
                    hintText: 'email@exemplo.com',
                    invalido: _emailInvalido,
                    onChanged: (_) {
                      if (_emailInvalido) setState(() => _emailInvalido = false);
                    },
                  )),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _labeled('Sexo', DropdownButtonFormField<String>(
                    value: _sexo,
                    isExpanded: true,
                    decoration: _fieldDecoration(enabled: habilitado, invalido: _sexoInvalido),
                    dropdownColor: PullsePalette.card,
                    icon: const Icon(Icons.keyboard_arrow_down_rounded, color: PullsePalette.textMuted),
                    hint: const Text('Selecione', style: TextStyle(color: PullsePalette.textMuted, fontSize: 13)),
                    items: const [
                      DropdownMenuItem(
                        value: 'M',
                        child: Text(
                          'Masculino',
                          style: TextStyle(
                            color: PullsePalette.text,
                            fontSize: 14,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ),
                      DropdownMenuItem(
                        value: 'F',
                        child: Text(
                          'Feminino',
                          style: TextStyle(
                            color: PullsePalette.text,
                            fontSize: 14,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ),
                    ],
                    onChanged: habilitado ? (v) => setState(() {
                      _sexo = v;
                      _sexoInvalido = false;
                    }) : null,
                  )),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: _labeled('Altura (cm)', _textField(
                    controller: _alturaCtrl,
                    enabled: habilitado,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    hintText: '00',
                    invalido: _alturaInvalido,
                    onChanged: (_) {
                      if (_alturaInvalido) setState(() => _alturaInvalido = false);
                    },
                  )),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: _labeled('Peso (kg)', _textField(
                    controller: _pesoCtrl,
                    enabled: habilitado,
                    // decimal: false, signed: false — mesmo tratamento do
                    // CPF: só dígitos habilitados no teclado do sistema,
                    // sem "," / "." nem "-". A vírgula com duas casas
                    // decimais é sempre inserida automaticamente pelo
                    // _PesoInputFormatter (mesmo padrão de campo de valor
                    // monetário), nunca digitada pelo usuário.
                    keyboardType: const TextInputType.numberWithOptions(decimal: false, signed: false),
                    inputFormatters: [_PesoInputFormatter()],
                    hintText: '0,00',
                    invalido: _pesoInvalido,
                    onChanged: (_) {
                      if (_pesoInvalido) setState(() => _pesoInvalido = false);
                    },
                  )),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: _labeled('Idade', _textField(
                    controller: _idadeCtrl,
                    enabled: habilitado,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    hintText: '00',
                    invalido: _idadeInvalido,
                    onChanged: (_) {
                      if (_idadeInvalido) setState(() => _idadeInvalido = false);
                    },
                  )),
                ),
              ],
            ),
            if (_erroAluno != null) ...[
              const SizedBox(height: 12),
              Text(_erroAluno!, style: const TextStyle(color: _kDanger, fontSize: 12.5)),
            ],
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 46,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: PullsePalette.accent,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                ),
                onPressed: _inserindoAluno ? null : _inserirAluno,
                child: _inserindoAluno
                    ? const SizedBox(
                        height: 18, width: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : Text(
                        _idAlunoSelecionado != null ? 'Salvar' : 'Inserir',
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                      ),
              ),
            ),
          ],
        ),
    );
  }

  Widget _pulseiraDropdown(List<Dispositivo> list, bool habilitado) {
    return DropdownButtonFormField<Dispositivo>(
      value: _pulseira,
      isExpanded: true,
      decoration: _fieldDecoration(enabled: habilitado),
      dropdownColor: PullsePalette.card,
      icon: const Icon(Icons.keyboard_arrow_down_rounded, color: PullsePalette.textMuted),
      hint: const Text('Selecione a pulseira', style: TextStyle(color: PullsePalette.textMuted, fontSize: 13)),
      items: list
          .map((d) => DropdownMenuItem(
                value: d,
                child: Text(
                  'Pulseira ${d.codigo}',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: PullsePalette.text,
                    fontSize: 14,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ))
          .toList(),
      // A pulseira pode ser escolhida mesmo antes do CPF, mas só faz
      // sentido "travar" junto com o resto do formulário do aluno.
      onChanged: habilitado ? (v) => setState(() => _pulseira = v) : null,
    );
  }

  // ── Card: participantes ──────────────────────────────────────────────────

  Widget _buildParticipantesCard() {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: PullsePalette.card,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'ALUNOS PARTICIPANTES',
            style: TextStyle(
              color: PullsePalette.textMuted,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.5,
            ),
          ),
          const Divider(height: 24, color: PullsePalette.itemBg),
          // Antes era Expanded (exigia altura BOUNDED vinda de fora) — a
          // página inteira agora rola (ver build()), então este card não
          // tem mais uma altura de fora pra repassar. Altura própria fixa
          // (com scroll interno se a lista passar disso) — sem isso o
          // ListView.separated, sem altura definida, quebraria (unbounded
          // height) ou o card cresceria sem limite junto com a lista.
          SizedBox(
            height: 340,
            child: _carregandoParticipantes
                ? ListView.separated(
                    itemCount: 3,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, i) => _participanteChipSkeleton(animate: true),
                  )
                : _participantes.isEmpty
                    ? Center(
                        child: Text(
                          _idAula == null
                              ? 'Adicione o primeiro aluno ao lado.'
                              : 'Nenhum aluno matriculado ainda.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: PullsePalette.textMuted, fontSize: 12.5),
                        ),
                      )
                    : ListView.separated(
                        itemCount: _participantes.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (context, i) => _participanteChip(_participantes[i]),
                      ),
          ),
        ],
      ),
    );
  }

  /// Placeholder no formato da linha de participante (mesmo fundo claro),
  /// exibido enquanto `_carregarParticipantes()` está em voo — nunca mostra
  /// erro cru, e para de piscar assim que a API responde.
  Widget _participanteChipSkeleton({required bool animate}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: PullsePalette.itemBg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Expanded(
            child: PullseSkeleton(
              height: 13,
              animate: animate,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          const SizedBox(width: 8),
          PullseSkeleton(
            width: 70,
            height: 22,
            animate: animate,
            borderRadius: BorderRadius.circular(6),
          ),
          const SizedBox(width: 8),
          PullseSkeleton(
            width: 26,
            height: 26,
            animate: animate,
            borderRadius: BorderRadius.circular(13),
          ),
        ],
      ),
    );
  }

  Widget _participanteChip(ParticipanteAula p) {
    final selecionado = p.idAluno == _idAlunoSelecionado;

    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => _selecionarParticipante(p),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: PullsePalette.itemBg,
          borderRadius: BorderRadius.circular(10),
          // Mesmo padrão "evidente mas discreto" da seleção de aula na tela
          // inicial: só uma borda fina na cor de destaque, sem preencher o
          // fundo nem mudar o tamanho da linha.
          border: selecionado
              ? Border.all(color: PullsePalette.accent, width: 1.8)
              : null,
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '${p.matricula}- ${p.nome}',
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: PullsePalette.text, fontSize: 13, fontWeight: FontWeight.w500),
              ),
            ),
            if (p.numeracaoPulseira != null) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: _kBadgeGray,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'Pulseira ${p.numeracaoPulseira}',
                  style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
                ),
              ),
            ],
            const SizedBox(width: 8),
            InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () => _removerParticipante(p),
              child: Container(
                width: 26, height: 26,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: _kDanger,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Icon(Icons.close, color: Colors.white, size: 16),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Helpers visuais ───────────────────────────────────────────────────────

  Widget _labeled(String label, Widget field) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(color: PullsePalette.textMuted, fontSize: 12, fontWeight: FontWeight.w500),
        ),
        const SizedBox(height: 6),
        field,
      ],
    );
  }

  /// Identidade visual do campo: **habilitado** = fundo branco (card) +
  /// borda sutil (`_kFieldBorder`), como um campo pronto pra receber
  /// input. **Desabilitado** = fundo bege chapado (`itemBg`) sem borda —
  /// a mesma aparência "achatada" que antes era usada para todos os
  /// campos, o que fazia até os sempre-habilitados (Data/Hora/Professor
  /// etc.) parecerem readonly.
  ///
  /// **Inválido** (campo obrigatório não preenchido): borda vermelha, sem
  /// nenhuma mensagem de texto — o próprio campo já indica o problema.
  InputDecoration _fieldDecoration({bool enabled = true, bool invalido = false}) {
    final corBorda = invalido ? _kDanger : _kFieldBorder;
    final borderSide = enabled || invalido
        ? BorderSide(color: corBorda, width: invalido ? 1.4 : 1)
        : BorderSide.none;
    return InputDecoration(
      filled: true,
      fillColor: enabled ? PullsePalette.card : PullsePalette.itemBg,
      isDense: true,
      // O tema global do app é escuro (dashboard BLE) — sem isso o
      // placeholder herda cor branca e some sobre o fundo claro do campo.
      hintStyle: const TextStyle(color: PullsePalette.textMuted, fontSize: 13),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: borderSide,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: borderSide,
      ),
      disabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: invalido ? BorderSide(color: corBorda, width: 1.4) : BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: BorderSide(color: invalido ? _kDanger : PullsePalette.accent, width: 1.4),
      ),
    );
  }

  Widget _textField({
    required TextEditingController controller,
    bool enabled = true,
    bool invalido = false,
    FocusNode? focusNode,
    TextInputType? keyboardType,
    ValueChanged<String>? onChanged,
    String? hintText,
    List<TextInputFormatter>? inputFormatters,
  }) {
    return _EnsureVisibleOnFocus(
      child: TextField(
        controller: controller,
        enabled: enabled,
        focusNode: focusNode,
        keyboardType: keyboardType,
        keyboardAppearance: Brightness.light,
        onChanged: onChanged,
        inputFormatters: inputFormatters,
        style: TextStyle(
          color: enabled ? PullsePalette.text : PullsePalette.textMuted,
          fontSize: 14,
        ),
        decoration: _fieldDecoration(enabled: enabled, invalido: invalido).copyWith(hintText: hintText),
      ),
    );
  }

  /// Usado só por Data/Hora — campos sempre habilitados (sem `TextField`
  /// por trás, então não passam pelo `_fieldDecoration`), por isso levam
  /// a mesma identidade "habilitado" (fundo branco + borda) direto.
  Widget _fieldBox({required String text, required IconData icon}) {
    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: PullsePalette.card,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: _kFieldBorder),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(text, style: const TextStyle(color: PullsePalette.text, fontSize: 14)),
          ),
          Icon(icon, size: 18, color: PullsePalette.textMuted),
        ],
      ),
    );
  }

  /// Placeholder de loading/erro do Professor/Objetivo — campos sempre
  /// habilitados, então também leva a identidade "habilitado".
  Widget _fieldPlaceholder(String text) {
    return Container(
      height: 48,
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: PullsePalette.card,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: _kFieldBorder),
      ),
      child: Text(text, style: const TextStyle(color: PullsePalette.textMuted, fontSize: 13)),
    );
  }
}
