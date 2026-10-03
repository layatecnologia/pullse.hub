import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:unlimit_hub_flutter/data/providers.dart';
import 'package:unlimit_hub_flutter/presentation/shell/pullse_shell.dart';

const _kDanger = Color(0xFFD32F2F);
const _kFieldBorder = Color(0xFFE0DECF);

// ── Helpers de CPF/peso ──────────────────────────────────────────────────
//
// Mesma lógica (máscara, validação de dígitos verificadores, formatação de
// peso) já usada no formulário "Adicionar Alunos" da tela Nova Aula (ver
// nova_aula_screen.dart) — duplicada aqui de propósito em vez de exportada
// publicamente: são funções/classes privadas daquele arquivo, e essa tela
// já está validada em hardware/produção, então evitamos qualquer edição
// nela por conta deste modal (ver CLAUDE.md: Estabilidade > tudo).

String _somenteDigitos(String s) => s.replaceAll(RegExp(r'[^0-9]'), '');

bool _cpfValido(String cpf) {
  if (cpf.length != 11) return false;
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

class _PesoInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = _formatarDigitosPeso(_somenteDigitos(newValue.text));
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

String _formatarDigitosPeso(String rawDigits) {
  final semZerosEsquerda = rawDigits.replaceFirst(RegExp(r'^0+'), '');
  if (semZerosEsquerda.isEmpty) return rawDigits.isEmpty ? '' : '0,00';
  final padded = semZerosEsquerda.padLeft(3, '0');
  final inteiro = padded.substring(0, padded.length - 2);
  final decimal = padded.substring(padded.length - 2);
  return '$inteiro,$decimal';
}

String _formatPeso(double pesoKg) {
  final centavos = (pesoKg * 100).round().toString();
  return _formatarDigitosPeso(centavos);
}

/// Abre o modal "Novo Aluno" — cadastro/edição de aluno por CPF, sem
/// vínculo com aula/pulseira (ver ícone "adicionar aluno" no menu lateral,
/// `PullseSideNav.onAlunos`). Retorna `true` se o aluno foi salvo.
Future<bool?> showCadastrarAlunoDialog(BuildContext context) {
  return showDialog<bool>(
    context: context,
    builder: (_) => const CadastrarAlunoDialog(),
  );
}

class CadastrarAlunoDialog extends ConsumerStatefulWidget {
  const CadastrarAlunoDialog({super.key});

  @override
  ConsumerState<CadastrarAlunoDialog> createState() => _CadastrarAlunoDialogState();
}

class _CadastrarAlunoDialogState extends ConsumerState<CadastrarAlunoDialog> {
  final _cpfCtrl = TextEditingController();
  final _nomeCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _alturaCtrl = TextEditingController();
  final _pesoCtrl = TextEditingController();
  final _idadeCtrl = TextEditingController();
  final _cpfFocus = FocusNode();

  Timer? _cpfDebounce;
  String? _sexo;
  bool _salvando = false;
  String? _erro;

  // Todos os campos são obrigatórios — em especial Idade, sem a qual a
  // gamificação por zonas nunca calcula %FCmáx e fica travada em 0 pontos
  // pra sempre (ver 034_alter_aluno_add_idade.sql).
  bool _cpfInvalido = false;
  bool _nomeInvalido = false;
  bool _emailInvalido = false;
  bool _sexoInvalido = false;
  bool _alturaInvalido = false;
  bool _pesoInvalido = false;
  bool _idadeInvalido = false;

  // != null quando o CPF já está cadastrado — o Concluir atualiza em vez
  // de criar, e o cabeçalho troca "CRIAR" por "EDITAR".
  int? _idAlunoEncontrado;

  @override
  void initState() {
    super.initState();
    _cpfFocus.addListener(() {
      if (!_cpfFocus.hasFocus && _cpfCtrl.text.trim().isNotEmpty) _buscarPorCpf();
    });
  }

  @override
  void dispose() {
    _cpfDebounce?.cancel();
    _cpfCtrl.dispose();
    _nomeCtrl.dispose();
    _emailCtrl.dispose();
    _alturaCtrl.dispose();
    _pesoCtrl.dispose();
    _idadeCtrl.dispose();
    _cpfFocus.dispose();
    super.dispose();
  }

  void _onCpfChanged(String value) {
    setState(() {
      _cpfInvalido = false;
      // Enquanto o CPF ainda não bate com nenhum cadastro conhecido,
      // qualquer edição volta o modal para o modo "criar" — evita
      // atualizar por engano o aluno encontrado antes se o professor
      // trocar o CPF no meio do preenchimento.
      _idAlunoEncontrado = null;
    });
    _cpfDebounce?.cancel();
    _cpfDebounce = Timer(const Duration(milliseconds: 500), () {
      if (mounted && _cpfCtrl.text.trim() == value.trim()) _buscarPorCpf();
    });
  }

  /// CPF já cadastrado → autopreenche o formulário com os dados existentes
  /// para o professor conferir/editar antes de concluir — mesmo padrão do
  /// formulário "Adicionar Alunos" da tela Nova Aula.
  Future<void> _buscarPorCpf() async {
    final cpf = _somenteDigitos(_cpfCtrl.text);
    if (cpf.isEmpty) return;

    try {
      final aluno = await ref.read(apiClientProvider).buscarAlunoPorCpf(cpf);
      if (!mounted) return;
      setState(() {
        _idAlunoEncontrado = aluno?.id;
        if (aluno != null) {
          _nomeCtrl.text = aluno.nome;
          _emailCtrl.text = aluno.email ?? '';
          _alturaCtrl.text = aluno.alturaCm?.toString() ?? '';
          _pesoCtrl.text = aluno.pesoKg != null ? _formatPeso(aluno.pesoKg!) : '';
          _idadeCtrl.text = aluno.idade?.toString() ?? '';
          _sexo = aluno.sexo;
        }
      });
    } catch (_) {
      // Falha silenciosa — o professor pode preencher manualmente.
    }
  }

  Future<void> _concluir() async {
    final cpf = _somenteDigitos(_cpfCtrl.text);
    final nome = _nomeCtrl.text.trim();
    final email = _emailCtrl.text.trim();
    final pesoTexto = _pesoCtrl.text.trim().replaceAll(',', '.');
    final alturaCm = int.tryParse(_alturaCtrl.text.trim());
    final pesoKg = double.tryParse(pesoTexto);
    final idade = int.tryParse(_idadeCtrl.text.trim());

    // Todos os campos são obrigatórios (ver comentário nos flags acima) —
    // sem mensagem de texto, só a borda do campo em vermelho, mesmo
    // tratamento visual já usado pra CPF/Nome.
    final cpfInvalido = cpf.isEmpty || !_cpfValido(cpf);
    final emailInvalido = email.isEmpty;
    final sexoInvalido = _sexo == null;
    final alturaInvalido = alturaCm == null || alturaCm <= 0;
    final pesoInvalido = pesoKg == null || pesoKg <= 0;
    final idadeInvalido = idade == null || idade <= 0;
    if (cpfInvalido || nome.isEmpty || emailInvalido || sexoInvalido ||
        alturaInvalido || pesoInvalido || idadeInvalido) {
      setState(() {
        _cpfInvalido = cpfInvalido;
        _nomeInvalido = nome.isEmpty;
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
      _emailInvalido = false;
      _sexoInvalido = false;
      _alturaInvalido = false;
      _pesoInvalido = false;
      _idadeInvalido = false;
      _salvando = true;
      _erro = null;
    });

    try {
      await ref.read(apiClientProvider).salvarAluno(
            cpf: cpf,
            nome: nome,
            email: email,
            sexo: _sexo!,
            alturaCm: alturaCm!,
            pesoKg: pesoKg!,
            idade: idade!,
          );
      ref.invalidate(alunosProvider);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      setState(() => _erro = 'Não foi possível salvar o aluno.');
    } finally {
      if (mounted) setState(() => _salvando = false);
    }
  }

  // ── UI ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: PullsePalette.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _idAlunoEncontrado != null ? 'EDITAR' : 'CRIAR',
                  style: const TextStyle(
                    color: PullsePalette.textMuted,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(height: 2),
                const Text(
                  'NOVO ALUNO',
                  style: TextStyle(
                    color: PullsePalette.text,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _labeled('CPF', _textField(
                        controller: _cpfCtrl,
                        focusNode: _cpfFocus,
                        keyboardType: const TextInputType.numberWithOptions(decimal: false, signed: false),
                        onChanged: _onCpfChanged,
                        inputFormatters: [_CpfInputFormatter()],
                        hintText: '000.000.000-00',
                        invalido: _cpfInvalido,
                      )),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: _labeled('Nome', _textField(
                        controller: _nomeCtrl,
                        hintText: 'Nome completo do aluno',
                        invalido: _nomeInvalido,
                        onChanged: (_) {
                          if (_nomeInvalido) setState(() => _nomeInvalido = false);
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
                      child: _labeled('Email', _textField(
                        controller: _emailCtrl,
                        hintText: 'email@email.com',
                        invalido: _emailInvalido,
                        onChanged: (_) {
                          if (_emailInvalido) setState(() => _emailInvalido = false);
                        },
                      )),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: _labeled('Sexo', DropdownButtonFormField<String>(
                        value: _sexo,
                        isExpanded: true,
                        decoration: _fieldDecoration(invalido: _sexoInvalido),
                        dropdownColor: PullsePalette.card,
                        icon: const Icon(Icons.keyboard_arrow_down_rounded, color: PullsePalette.textMuted),
                        hint: const Text('Selecione', style: TextStyle(color: PullsePalette.textMuted, fontSize: 13)),
                        items: const [
                          DropdownMenuItem(
                            value: 'M',
                            child: Text('Masculino', style: TextStyle(color: PullsePalette.text, fontSize: 14)),
                          ),
                          DropdownMenuItem(
                            value: 'F',
                            child: Text('Feminino', style: TextStyle(color: PullsePalette.text, fontSize: 14)),
                          ),
                        ],
                        onChanged: (v) => setState(() {
                          _sexo = v;
                          _sexoInvalido = false;
                        }),
                      )),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _labeled('Altura (cm)', _textField(
                        controller: _alturaCtrl,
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
                if (_erro != null) ...[
                  const SizedBox(height: 12),
                  Text(_erro!, style: const TextStyle(color: _kDanger, fontSize: 12.5)),
                ],
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: PullsePalette.accent,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
                    ),
                    onPressed: _salvando ? null : _concluir,
                    child: _salvando
                        ? const SizedBox(
                            height: 18, width: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Text('Concluir', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _labeled(String label, Widget field) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: PullsePalette.textMuted, fontSize: 12, fontWeight: FontWeight.w500)),
        const SizedBox(height: 6),
        field,
      ],
    );
  }

  InputDecoration _fieldDecoration({bool invalido = false}) {
    final corBorda = invalido ? _kDanger : _kFieldBorder;
    return InputDecoration(
      filled: true,
      fillColor: PullsePalette.card,
      isDense: true,
      hintStyle: const TextStyle(color: PullsePalette.textMuted, fontSize: 13),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: BorderSide(color: corBorda, width: invalido ? 1.4 : 1),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: BorderSide(color: corBorda, width: invalido ? 1.4 : 1),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(6),
        borderSide: BorderSide(color: invalido ? _kDanger : PullsePalette.accent, width: 1.4),
      ),
    );
  }

  Widget _textField({
    required TextEditingController controller,
    bool invalido = false,
    FocusNode? focusNode,
    TextInputType? keyboardType,
    ValueChanged<String>? onChanged,
    String? hintText,
    List<TextInputFormatter>? inputFormatters,
  }) {
    return TextField(
      controller: controller,
      focusNode: focusNode,
      keyboardType: keyboardType,
      keyboardAppearance: Brightness.light,
      onChanged: onChanged,
      inputFormatters: inputFormatters,
      style: const TextStyle(color: PullsePalette.text, fontSize: 14),
      decoration: _fieldDecoration(invalido: invalido).copyWith(hintText: hintText),
    );
  }
}
