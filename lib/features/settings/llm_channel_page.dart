import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/liquid_glass.dart';
import '../../data/models/llm_channel.dart';
import '../../data/repositories/channel_repository.dart';
import '../../services/llm/llm_client.dart';

/// 「添加 / 编辑渠道」页 —— 液态玻璃版，支持自定义协议、Base URL、Key、请求头、模型
class LlmChannelPage extends StatefulWidget {
  final ChannelRepository repository;
  final LlmChannel? existing;
  const LlmChannelPage({super.key, required this.repository, this.existing});

  @override
  State<LlmChannelPage> createState() => _LlmChannelPageState();
}

class _HeaderRow {
  final TextEditingController key;
  final TextEditingController value;
  _HeaderRow([String k = '', String v = ''])
      : key = TextEditingController(text: k),
        value = TextEditingController(text: v);
  void dispose() {
    key.dispose();
    value.dispose();
  }
}

class _LlmChannelPageState extends State<LlmChannelPage> {
  late final TextEditingController _name;
  late final TextEditingController _baseUrl;
  late final TextEditingController _apiKey;
  final _manualModel = TextEditingController();

  late LlmProtocol _protocol;
  final List<_HeaderRow> _headers = [];
  bool _showHeaders = false;
  bool _obscure = true;

  List<String> _models = [];
  String? _selectedModel;
  String? _manualModelError;
  bool _loadingModels = false;
  String? _fetchError;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _name = TextEditingController(text: e?.name ?? '');
    _baseUrl = TextEditingController(text: e?.baseUrl ?? '');
    _apiKey = TextEditingController(text: e?.apiKey ?? '');
    _protocol = e?.protocol ?? LlmProtocol.openai;
    _models = List.of(e?.models ?? const []);
    _selectedModel = e?.selectedModel;
    if (e != null) {
      e.headers.forEach((k, v) => _headers.add(_HeaderRow(k, v)));
      _showHeaders = e.headers.isNotEmpty;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _baseUrl.dispose();
    _apiKey.dispose();
    _manualModel.dispose();
    for (final h in _headers) {
      h.dispose();
    }
    super.dispose();
  }

  LlmChannel _buildChannel() => LlmChannel(
        id: widget.existing?.id ??
            DateTime.now().microsecondsSinceEpoch.toString(),
        name: _name.text.trim(),
        protocol: _protocol,
        baseUrl: _baseUrl.text.trim(),
        apiKey: _apiKey.text.trim(),
        headers: {
          for (final h in _headers)
            if (h.key.text.trim().isNotEmpty) h.key.text.trim(): h.value.text
        },
        models: _models,
        selectedModel: _selectedModel ??
            (_models.isNotEmpty ? _models.first : null),
      );

  Future<void> _fetchModels() async {
    setState(() {
      _loadingModels = true;
      _fetchError = null;
    });
    try {
      final client = LlmClient(_buildChannel());
      final list = await client.fetchModels();
      setState(() {
        _models = list;
        _selectedModel ??= list.isNotEmpty ? list.first : null;
      });
    } catch (e) {
      setState(() => _fetchError = e.toString());
    } finally {
      setState(() => _loadingModels = false);
    }
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty || _baseUrl.text.trim().isEmpty) {
      setState(() => _fetchError = '名称与 Base URL 不能为空');
      return;
    }
    setState(() => _saving = true);
    await widget.repository.save(_buildChannel());
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return GlassBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Column(
            children: [
              _topBar(),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                  children: [
                    _sectionLabel('基本信息'),
                    _card([
                      _fieldLabel('名称'),
                      _field(_name, hint: '比如：我的网关'),
                      const SizedBox(height: 16),
                      _fieldLabel('兼容协议'),
                      const SizedBox(height: 8),
                      _protocolSelector(),
                    ]),
                    const SizedBox(height: 18),
                    _sectionLabel('连接'),
                    _card([
                      _fieldLabel('Base URL'),
                      _field(_baseUrl, hint: 'https://api.example.com/v1'),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          _fieldLabel('API Key'),
                          const Spacer(),
                          GestureDetector(
                            onTap: () async {
                              final data =
                                  await Clipboard.getData(Clipboard.kTextPlain);
                              if (data?.text != null) {
                                setState(() => _apiKey.text = data!.text!);
                              }
                            },
                            child: const Text('粘贴',
                                style: TextStyle(
                                    fontSize: 13, color: Color(0xFF0A84FF))),
                          ),
                        ],
                      ),
                      _field(_apiKey,
                          hint: 'sk-...',
                          obscure: _obscure,
                          suffix: IconButton(
                            icon: Icon(
                                _obscure
                                    ? Icons.visibility_off_rounded
                                    : Icons.visibility_rounded,
                                size: 18,
                                color: Colors.white54),
                            onPressed: () =>
                                setState(() => _obscure = !_obscure),
                          )),
                    ]),
                    const SizedBox(height: 14),
                    _headersSection(),
                    const SizedBox(height: 18),
                    _sectionLabel('模型'),
                    _card([
                      _fetchRow(),
                      if (_fetchError != null) ...[
                        const SizedBox(height: 10),
                        Text(_fetchError!,
                            style: const TextStyle(
                                fontSize: 12.5, color: Color(0xFFFF6B6B))),
                      ],
                      if (_models.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: _models
                              .map((m) => _modelChip(m))
                              .toList(growable: false),
                        ),
                      ],
                      const SizedBox(height: 10),
                      _manualAddRow(),
                    ]),
                    const SizedBox(height: 28),
                    _saveButton(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _topBar() => Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
        child: Row(
          children: [
            LiquidGlass(
              radius: 18,
              blur: 14,
              padding: const EdgeInsets.all(9),
              onTap: () => Navigator.of(context).pop(),
              child: const Icon(Icons.arrow_back_ios_new_rounded,
                  size: 16, color: Colors.white),
            ),
            const SizedBox(width: 14),
            Text(widget.existing == null ? '添加渠道' : '编辑渠道',
                style: const TextStyle(
                    fontSize: 26, fontWeight: FontWeight.w700,
                    color: Colors.white)),
          ],
        ),
      );

  Widget _sectionLabel(String s) => Padding(
        padding: const EdgeInsets.only(left: 6, bottom: 10),
        child: Text(s,
            style: TextStyle(
                fontSize: 13,
                color: Colors.white.withOpacity(0.55),
                fontWeight: FontWeight.w600)),
      );

  Widget _card(List<Widget> children) => LiquidGlass(
        radius: 24,
        padding: const EdgeInsets.all(18),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.start, children: children),
      );

  Widget _fieldLabel(String s) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(s,
            style: const TextStyle(fontSize: 14, color: Colors.white)),
      );

  Widget _field(TextEditingController c,
          {String? hint, bool obscure = false, Widget? suffix}) =>
      TextField(
        controller: c,
        obscureText: obscure,
        style: const TextStyle(color: Colors.white, fontSize: 14),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle:
              TextStyle(color: Colors.white.withOpacity(0.3), fontSize: 13),
          filled: true,
          fillColor: Colors.white.withOpacity(0.06),
          suffixIcon: suffix,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide.none,
          ),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        ),
      );

  Widget _protocolSelector() {
    return Row(
      children: LlmProtocol.values.map((p) {
        final active = _protocol == p;
        return Padding(
          padding: const EdgeInsets.only(right: 8),
          child: GestureDetector(
            onTap: () => setState(() => _protocol = p),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: active
                    ? Colors.white.withOpacity(0.22)
                    : Colors.white.withOpacity(0.05),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                    color: active
                        ? Colors.white.withOpacity(0.55)
                        : Colors.white.withOpacity(0.12)),
              ),
              child: Text(p.label,
                  style: TextStyle(
                      fontSize: 13.5,
                      color: active ? Colors.white : Colors.white60,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w400)),
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _headersSection() {
    return Column(
      children: [
        LiquidGlass(
          radius: 20,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
          onTap: () => setState(() => _showHeaders = !_showHeaders),
          child: Row(
            children: [
              const Text('请求头（可选）',
                  style: TextStyle(fontSize: 14.5, color: Colors.white)),
              const Spacer(),
              Icon(
                  _showHeaders
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  color: Colors.white54),
            ],
          ),
        ),
        if (_showHeaders) ...[
          const SizedBox(height: 10),
          LiquidGlass(
            radius: 20,
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                for (int i = 0; i < _headers.length; i++) ...[
                  Row(
                    children: [
                      Expanded(
                          child: _field(_headers[i].key, hint: 'Header')),
                      const SizedBox(width: 8),
                      Expanded(
                          child: _field(_headers[i].value, hint: 'Value')),
                      IconButton(
                        icon: const Icon(Icons.remove_circle_outline,
                            size: 18, color: Colors.white54),
                        onPressed: () => setState(() {
                          _headers.removeAt(i).dispose();
                        }),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
                Align(
                  alignment: Alignment.centerLeft,
                  child: GestureDetector(
                    onTap: () =>
                        setState(() => _headers.add(_HeaderRow())),
                    child: const Text('+ 添加一行',
                        style:
                            TextStyle(fontSize: 13, color: Color(0xFF0A84FF))),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _fetchRow() => Row(
        children: [
          GestureDetector(
            onTap: _loadingModels ? null : _fetchModels,
            child: Row(
              children: [
                _loadingModels
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white70))
                    : const Icon(Icons.download_rounded,
                        size: 20, color: Colors.white),
                const SizedBox(width: 10),
                Text(_loadingModels ? '获取中…' : '获取模型',
                    style: const TextStyle(fontSize: 15, color: Colors.white)),
              ],
            ),
          ),
        ],
      );

  Widget _modelChip(String m) {
    final active = _selectedModel == m;
    return GestureDetector(
      onTap: () => setState(() => _selectedModel = m),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: active
              ? const Color(0xFF0A84FF).withOpacity(0.30)
              : Colors.white.withOpacity(0.06),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
              color: active
                  ? const Color(0xFF0A84FF)
                  : Colors.white.withOpacity(0.12)),
        ),
        child: Text(m,
            style: TextStyle(
                fontSize: 12.5,
                color: active ? Colors.white : Colors.white70)),
      ),
    );
  }

  Widget _manualAddRow() => Row(
        children: [
          const Icon(Icons.add_rounded, size: 20, color: Colors.white70),
          const SizedBox(width: 8),
          Expanded(
            child: _field(_manualModel, hint: '手动添加模型名，如 gpt-4o-mini'),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: () {
              final m = _manualModel.text.trim();
              if (m.isEmpty) {
                setState(() => _manualModelError = '请输入模型名');
                return;
              }
              setState(() {
                if (!_models.contains(m)) _models.add(m);
                _selectedModel = m;
                _manualModel.clear();
                _manualModelError = null;
              });
            },
            child: const Text('添加',
                style: TextStyle(fontSize: 13, color: Color(0xFF0A84FF))),
          ),
        ],
      );

  Widget _saveButton() => SizedBox(
        width: double.infinity,
        child: LiquidGlass(
          radius: 18,
          tint: 0.30,
          blur: 16,
          padding: const EdgeInsets.symmetric(vertical: 16),
          onTap: _saving ? null : _save,
          child: Center(
            child: _saving
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white))
                : const Text('保存',
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: Colors.white)),
          ),
        ),
      );
}
