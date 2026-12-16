import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'film_consts.dart';
import 'github.dart';
import 'store.dart';
import 'theme.dart';
import 'ui.dart';

/// وضع «نشر HLS على R2»: يقطّع الفيلم لمقاطع .ts بجودات متعددة ويرفعه إلى Cloudflare R2 عبر خادم Render
/// (رابط الخادم والرمز هما نفس «رابط الإحصاء» و«STATS_TOKEN» في الإعدادات؛ مفاتيح R2 في Render فقط).
///
/// معالجة الفيديو على Kaggle: يرسل أمراً إلى عامل `video_processor_worker.py` عبر وسيط Render (WebSocket)
/// ويعرض التقدّم والنتيجة. وضعان: «فصل المسارات» (فيديو بلا صوت + ملف لكل لغة صوت وترجمة)
/// و«تعديل الفيديو» (قص، دقة، fps، صيغة، فيد، تحسين).
/// إزالة العلامة المائية غير معروضة هنا عمداً (تُرسل فقط من أمر يحمل الرخصة، انظر دليل الفيديو 18.6).
/// وضع HLS/R2 مؤجَّل (فكرة بعيدة): الكود جاهز لكنه مخفي حتى يُفعَّل بتغيير هذا الثابت إلى true.
const bool _kShowHls = false;

class FilmToolsScreen extends StatefulWidget {
  final String sourceUrl;
  /// عمليات جاهزة من محرر الفيديو (قص، طمس…). مع autoSend يُرسل الأمر فور فتح الشاشة.
  final List<Map<String, dynamic>> extraOps;
  final bool autoSend;
  const FilmToolsScreen({super.key, this.sourceUrl = '', this.extraOps = const [], this.autoSend = false});
  @override
  State<FilmToolsScreen> createState() => _FilmToolsScreenState();
}

class _FilmToolsScreenState extends State<FilmToolsScreen> {
  final _src = TextEditingController();
  final _start = TextEditingController();
  final _end = TextEditingController();

  String _mode = 'split'; // split | edit | hls
  String _target = 'cpu'; // أي عامل ينفّذ الأمر: cpu | gpu
  final _filmId = TextEditingController();
  final _qualities = TextEditingController(text: '1080,480,240');
  String _r2Info = '';
  String _masterUrl = '';
  String _res = 'بدون تغيير';
  String _fps = 'بدون تغيير';
  String _fmt = 'mp4';
  bool _fade = false;
  bool _enhance = false;

  WebSocket? _ws;
  String _rid = '';
  bool _busy = false;
  String _stage = '';
  final List<String> _log = [];
  List<Map<String, dynamic>> _files = [];
  List<String> _warnings = [];

  @override
  void initState() {
    super.initState();
    _src.text = widget.sourceUrl;
    if (widget.extraOps.isNotEmpty) _mode = 'edit';
    if (widget.autoSend) WidgetsBinding.instance.addPostFrameCallback((_) => _send());
  }

  @override
  void dispose() {
    _ws?.close();
    for (final c in [_src, _start, _end, _filmId, _qualities]) {
      c.dispose();
    }
    super.dispose();
  }

  Map<String, dynamic> _command() {
    final ops = <Map<String, dynamic>>[];
    final s = double.tryParse(_start.text.trim());
    final e = double.tryParse(_end.text.trim());
    if (s != null && e != null && e > s) {
      ops.add({'id': 'trim', 'label': 'قص', 'value': {'start': s, 'end': e}});
    }
    if (_fade) ops.add({'id': 'fade', 'label': 'فيد', 'value': null});
    if (_mode == 'edit') ops.addAll(widget.extraOps.where((o) => !ops.any((x) => x['id'] == o['id'])));
    if (_mode == 'hls') {
      return {
        'channel': 'video',
        'target': _target,
        'command': 'hls_publish',
        'request_id': _rid,
        'source_url': _src.text.trim(),
        'film_id': _filmId.text.trim(),
        'qualities': _qualities.text.split(RegExp(r'[,\s]+')).where((e) => int.tryParse(e) != null).map(int.parse).toList(),
        'r2_api': Store.statsUrl.trim(),
        'r2_token': Store.statsToken.trim(),
      };
    }
    return {
      'channel': 'video',
      'target': _target,
      'command': _mode == 'split' ? 'split_tracks' : 'process_video',
      'request_id': _rid,
      'source_url': _src.text.trim(),
      'operations': ops,
      'format': _fmt,
      'resolution': _res,
      'fps': _fps,
      'enhance': _enhance,
      'enhance_method': 'تحسين بسيط',
      'normalize_fps': false,
      'audio_source': '',
      'streamtape_login': Store.stLogin,
      'streamtape_key': Store.stKey,
    };
  }

  String _wsUrl() {
    var b = Store.renderUrl.trim();
    if (b.endsWith('/')) b = b.substring(0, b.length - 1);
    if (b.startsWith('https://')) b = 'wss://${b.substring(8)}';
    if (b.startsWith('http://')) b = 'ws://${b.substring(7)}';
    return '$b/ws/godot';
  }

  Future<void> _send() async {
    final src = _src.text.trim();
    if (!src.startsWith('https://')) {
      toast(context, 'أدخل رابط مصدر يبدأ بـ https', error: true);
      return;
    }
    if (Store.renderUrl.trim().isEmpty) {
      toast(context, 'أدخل رابط خادم Render في الإعدادات ← معالجة الفيديو', error: true);
      return;
    }
    if (_mode == 'hls') {
      if (!RegExp(r'^[A-Za-z0-9_-]{1,40}$').hasMatch(_filmId.text.trim())) {
        toast(context, 'أدخل رقم الفيلم (أحرف وأرقام وشرطات فقط)', error: true);
        return;
      }
      if (Store.statsUrl.trim().isEmpty || Store.statsToken.isEmpty) {
        toast(context, 'أدخل رابط الإحصاء والرمز في الإعدادات أولاً (هما خادم Render)', error: true);
        return;
      }
    }
    setState(() {
      _busy = true;
      _stage = 'اتصال بـ Render…';
      _log.clear();
      _files = [];
      _warnings = [];
      _masterUrl = '';
      _rid = DateTime.now().millisecondsSinceEpoch.toString();
    });
    try {
      // Render المجاني قد ينام: مهلة طويلة للاتصال الأول
      final ws = await WebSocket.connect(_wsUrl()).timeout(const Duration(seconds: 75));
      _ws = ws;
      ws.listen(_onMsg, onDone: () {
        if (mounted && _busy) setState(() {
          _busy = false;
          _stage = 'انقطع الاتصال بالخادم';
        });
      }, onError: (e) {
        if (mounted) setState(() {
          _busy = false;
          _stage = 'خطأ اتصال: $e';
        });
      });
      ws.add(jsonEncode(_command()));
      setState(() => _stage = 'أُرسل الأمر — بانتظار عامل Kaggle (يجب أن تكون خليته تعمل)');
    } catch (e) {
      if (mounted) setState(() {
        _busy = false;
        _stage = 'تعذّر الاتصال: $e';
      });
    }
  }

  void _onMsg(dynamic raw) {
    if (!mounted) return;
    Map<String, dynamic> d;
    try {
      final j = jsonDecode(raw as String);
      if (j is! Map) return;
      d = Map<String, dynamic>.from(j);
    } catch (_) {
      return;
    }
    if (d['channel'] != 'video' || d['request_id'] != _rid) return; // يتجاهل ما يعيده Render من أمر سابق
    final st = '${d['status'] ?? ''}';
    setState(() {
      if (st == 'running') {
        _stage = '${d['stage'] ?? 'جارٍ التنفيذ'}';
        if (_log.isEmpty || _log.last != _stage) _log.add(_stage);
      } else if (st == 'done' || st == 'done_no_upload') {
        _busy = false;
        _stage = st == 'done' ? 'اكتمل ورُفع' : 'اكتمل (بلا رفع — أدخل مفاتيح Streamtape)';
        _files = [
          for (final f in (d['files'] is List ? d['files'] as List : []))
            if (f is Map) Map<String, dynamic>.from(f)
        ];
        _warnings = [for (final w in (d['warnings'] is List ? d['warnings'] as List : [])) '$w'];
        if (_mode == 'hls') {
          _masterUrl = '${d['final_video_url'] ?? ''}';
          _stage = _masterUrl.isEmpty
              ? 'اكتمل الرفع لكن R2_PUBLIC_BASE غير مضبوط في Render فلا رابط عام'
              : 'اكتمل: ${d['files_count']} ملفاً، الجودات ${d['qualities']}، الأصوات ${d['audio']}';
        }
        _ws?.close();
      } else if (st == 'error') {
        _busy = false;
        _stage = 'فشل: ${d['error'] ?? ''}';
        _ws?.close();
      }
    });
  }

  void _cancel() {
    _ws?.close();
    setState(() {
      _busy = false;
      _stage = 'أُلغي الانتظار (قد يكمل العامل ما بدأه)';
    });
  }

  Future<void> _checkR2() async {
    final base = Store.statsUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (base.isEmpty || Store.statsToken.isEmpty) {
      setState(() => _r2Info = 'أدخل رابط الإحصاء والرمز في الإعدادات أولاً');
      return;
    }
    setState(() => _r2Info = '…');
    try {
      final r = await http
          .get(Uri.parse('$base/r2/status'), headers: {'Authorization': 'Bearer ${Store.statsToken}'})
          .timeout(const Duration(seconds: 60));
      if (r.statusCode == 404) {
        setState(() => _r2Info = 'الخادم لا يدعم R2 بعد: ارفع r2.py وsigv4.py وmain.py إلى khayal.data/server');
      } else if (r.statusCode == 401) {
        setState(() => _r2Info = 'الرمز غير صحيح (401)');
      } else if (r.statusCode != 200) {
        setState(() => _r2Info = 'خطأ ${r.statusCode}');
      } else {
        final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map;
        final pub = '${j['public_base'] ?? ''}';
        final noPub = pub.isEmpty ? ' (لا رابط عام: اضبط R2_PUBLIC_BASE)' : '';
        setState(() => _r2Info =
            j['configured'] == true ? 'R2 جاهز ✓ الدلو: ${j['bucket']}$noPub' : 'R2 غير مضبوط: أضف متغيراتها في Render');
      }
    } catch (e) {
      setState(() => _r2Info = 'تعذّر الاتصال: $e');
    }
  }

  Future<void> _setAsFilmUrl() async {
    final id = _filmId.text.trim();
    if (!await confirm(context, 'تعيين رابط الفيلم', 'يُستبدل رابط الفيديو للفيلم $id برابط HLS الجديد. المتابعة؟')) return;
    try {
      final g = await Github.getJson(filmsFile);
      final list = Github.asList(g.data);
      final i = list.indexWhere((f) => '${f['id']}' == id);
      if (i < 0) {
        if (mounted) toast(context, 'لا يوجد فيلم برقم $id في $filmsFile', error: true);
        return;
      }
      final ds = Map<String, dynamic>.from(list[i]['details_scene'] is Map ? list[i]['details_scene'] as Map : {});
      ds['video_url'] = _masterUrl;
      list[i]['details_scene'] = ds;
      await Github.putJson(filmsFile, list, sha: g.sha, message: 'film $id: HLS على R2');
      if (mounted) toast(context, 'حُدِّث رابط الفيلم $id');
    } catch (e) {
      if (mounted) toast(context, '$e', error: true);
    }
  }

  Widget _drop(String label, String value, List<String> items, ValueChanged<String> on) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: DropdownButtonFormField<String>(
          value: value,
          decoration: InputDecoration(labelText: label),
          items: [for (final i in items) DropdownMenuItem(value: i, child: Text(i))],
          onChanged: _busy ? null : (v) => on(v ?? value),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('معالجة الفيديو (Kaggle)')),
      body: ListView(padding: const EdgeInsets.fromLTRB(14, 12, 14, 40), children: [
        const Padding(
          padding: EdgeInsets.only(bottom: 6),
          child: Text('خادم Render ومفاتيح Streamtape في: الإعدادات ← معالجة الفيديو. تشغيل Kaggle وإيقافه من شاشة تعديل الفيلم.',
              style: TextStyle(fontSize: 12, color: Colors.white54)),
        ),
        _drop('العامل الذي ينفّذ الأمر', _target, const ['cpu', 'gpu'], (v) => setState(() => _target = v)),
        sectionHeader('المصدر', Icons.movie, Pal.purple),
        field(_src, 'رابط الفيديو (https)'),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'split', label: Text('فصل'), icon: Icon(Icons.call_split)),
            ButtonSegment(value: 'edit', label: Text('تعديل'), icon: Icon(Icons.tune)),
            if (_kShowHls) const ButtonSegment(value: 'hls', label: Text('HLS/R2'), icon: Icon(Icons.cloud_upload)),
          ],
          selected: {_mode},
          onSelectionChanged: _busy ? null : (s) => setState(() => _mode = s.first),
        ),
        const SizedBox(height: 12),
        if (_mode == 'hls') ...[
          const Card(
            child: Padding(
              padding: EdgeInsets.all(12),
              child: Text('يقطّع الفيلم إلى مقاطع .ts (4 ثوانٍ) بجودات تُختار من القائمة (لا تُكبَّر الدقة فوق المصدر) '
                  'مع أصوات مستقلة لكل لغة وترجمات .vtt، ثم يرفعها إلى R2 تحت films/<الرقم>/. الاتصال بـ R2 عبر خادم Render نفسه.'),
            ),
          ),
          const SizedBox(height: 10),
          field(_filmId, 'رقم الفيلم (id)'),
          field(_qualities, 'الجودات', hint: '1080,480,240'),
          Row(children: [
            OutlinedButton.icon(onPressed: _busy ? null : _checkR2, icon: const Icon(Icons.fact_check), label: const Text('فحص R2')),
            const SizedBox(width: 10),
            Expanded(child: Text(_r2Info, style: const TextStyle(fontSize: 12))),
          ]),
        ] else if (_mode == 'split')
          const Card(
            child: Padding(
              padding: EdgeInsets.all(12),
              child: Text('ينتج: video_only.mp4 (نسخ بلا إعادة ترميز) + ملف صوت لكل لغة + ملف ترجمة .vtt لكل لغة. '
                  'الترجمات الصورية (PGS/DVD) تُتخطّى.'),
            ),
          )
        else ...[
          Row(children: [
            Expanded(child: field(_start, 'بداية القص (ث)', type: TextInputType.number)),
            const SizedBox(width: 10),
            Expanded(child: field(_end, 'نهاية القص (ث)', type: TextInputType.number)),
          ]),
          _drop('الدقة', _res, const ['بدون تغيير', '1080p', '720p', '480p'], (v) => setState(() => _res = v)),
          _drop('fps', _fps, const ['بدون تغيير', '24', '30', '60'], (v) => setState(() => _fps = v)),
          _drop('الصيغة', _fmt, const ['mp4', 'mov', 'webm', 'mkv'], (v) => setState(() => _fmt = v)),
          SwitchListTile(
              value: _fade, onChanged: _busy ? null : (v) => setState(() => _fade = v), title: const Text('فيد دخول وخروج')),
          SwitchListTile(
              value: _enhance,
              onChanged: _busy ? null : (v) => setState(() => _enhance = v),
              title: const Text('تحسين بسيط للجودة')),
        ],
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: FilledButton.icon(
              onPressed: _busy ? null : _send,
              icon: const Icon(Icons.send),
              label: const Text('أرسل إلى Kaggle'),
            ),
          ),
          if (_busy) ...[
            const SizedBox(width: 10),
            OutlinedButton(onPressed: _cancel, child: const Text('إلغاء')),
          ],
        ]),
        if (_stage.isNotEmpty) ...[
          const SizedBox(height: 12),
          if (_busy) const LinearProgressIndicator(),
          Padding(padding: const EdgeInsets.only(top: 8), child: Text(_stage)),
        ],
        if (_masterUrl.isNotEmpty) ...[
          sectionHeader('رابط HLS', Icons.link, Pal.ok),
          SelectableText(_masterUrl),
          Row(children: [
            TextButton.icon(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: _masterUrl));
                  toast(context, 'نُسخ الرابط');
                },
                icon: const Icon(Icons.copy),
                label: const Text('نسخ')),
            TextButton.icon(onPressed: _setAsFilmUrl, icon: const Icon(Icons.check), label: const Text('اجعله رابط الفيلم')),
          ]),
        ],
        for (final w in _warnings)
          Padding(padding: const EdgeInsets.only(top: 6), child: Text('⚠️ $w', style: const TextStyle(color: Pal.warn))),
        if (_files.isNotEmpty) ...[
          sectionHeader('الملفات الناتجة', Icons.folder, Pal.ok),
          for (final f in _files)
            Card(
              child: ListTile(
                title: Text('${f['name']} — ${f['kind']}'),
                subtitle: Text('${((f['size'] ?? 0) as num) ~/ 1024} ك.ب\n${f['url'] ?? 'لم يُرفع (على Kaggle: ${f['local'] ?? ''})'}'),
                isThreeLine: true,
                trailing: (f['url'] ?? '').toString().isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.copy),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: '${f['url']}'));
                          toast(context, 'نُسخ الرابط');
                        }),
              ),
            ),
        ],
      ]),
    );
  }
}
