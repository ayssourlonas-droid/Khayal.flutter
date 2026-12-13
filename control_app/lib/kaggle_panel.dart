import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'actions_api.dart';
import 'store.dart';
import 'theme.dart';
import 'ui.dart';

/// لوحة تشغيل/إيقاف عامل Kaggle من التطبيق بلا فتح Kaggle: لمبة لكل عامل (CPU وGPU).
/// - التشغيل: workflow «kaggle-worker.yml» في مستودع المشاريع يدفع الدفتر عبر Kaggle API (kaggle kernels push).
/// - الإيقاف: أمر shutdown عبر Render إلى العامل فيغلق نفسه (والعامل يغلق نفسه أيضاً بعد خمول).
/// - اللمبة: حالة الدفتر من Kaggle API نفسه (اسم المستخدم والمفتاح من الإعدادات ← معالجة الفيديو).
class KagglePanel extends StatefulWidget {
  final String Function() wsUrl;
  const KagglePanel({super.key, required this.wsUrl});
  @override
  State<KagglePanel> createState() => _KagglePanelState();
}

enum _Lamp { off, queued, on, error, unknown }

class _KagglePanelState extends State<KagglePanel> {
  final _lamps = <String, _Lamp>{'cpu': _Lamp.unknown, 'gpu': _Lamp.unknown};
  final _notes = <String, String>{};
  Timer? _timer;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 25), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _slug(String kind) => 'khayal-video-$kind';

  Future<void> _refresh() async {
    final u = Store.kgUser.trim(), k = Store.kgKey.trim();
    if (u.isEmpty || k.isEmpty) {
      if (mounted) setState(() => _notes['cpu'] = _notes['gpu'] = 'أدخل اسم مستخدم Kaggle ومفتاحه في الإعدادات');
      return;
    }
    for (final kind in ['cpu', 'gpu']) {
      try {
        final r = await http.get(
          Uri.https('www.kaggle.com', '/api/v1/kernels/status', {'userName': u, 'kernelSlug': _slug(kind)}),
          headers: {'Authorization': 'Basic ${base64Encode(utf8.encode('$u:$k'))}', 'Accept': 'application/json'},
        ).timeout(const Duration(seconds: 20));
        if (!mounted) return;
        if (r.statusCode == 404) {
          setState(() {
            _lamps[kind] = _Lamp.off;
            _notes[kind] = 'لم يُشغَّل بعد';
          });
          continue;
        }
        if (r.statusCode != 200) {
          setState(() {
            _lamps[kind] = _Lamp.unknown;
            _notes[kind] = 'Kaggle ردّ ${r.statusCode}';
          });
          continue;
        }
        final j = jsonDecode(utf8.decode(r.bodyBytes));
        final st = '${j is Map ? j['status'] ?? '' : ''}'.toLowerCase();
        setState(() {
          if (st.contains('running')) {
            _lamps[kind] = _Lamp.on;
            _notes[kind] = 'يعمل';
          } else if (st.contains('queued')) {
            _lamps[kind] = _Lamp.queued;
            _notes[kind] = 'في الانتظار';
          } else if (st.contains('error') || st.contains('fail')) {
            _lamps[kind] = _Lamp.error;
            final m = j is Map ? '${j['failureMessage'] ?? ''}' : '';
            _notes[kind] = m.isEmpty ? 'توقف بخطأ' : m;
          } else {
            _lamps[kind] = _Lamp.off;
            _notes[kind] = 'متوقف';
          }
        });
      } catch (e) {
        if (mounted) {
          setState(() {
            _lamps[kind] = _Lamp.unknown;
            _notes[kind] = 'تعذّر قراءة الحالة';
          });
        }
      }
    }
  }

  Future<void> _start(String kind) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ActionsApi.dispatch('kaggle-worker.yml', {'kind': kind});
      if (mounted) toast(context, 'طُلب تشغيل ${kind.toUpperCase()} — ينتظر GitHub ثم Kaggle (دقيقة أو دقيقتان)');
      Future.delayed(const Duration(seconds: 45), _refresh);
    } catch (e) {
      if (mounted) toast(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stop(String kind) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final ws = await WebSocket.connect(widget.wsUrl()).timeout(const Duration(seconds: 75));
      ws.add(jsonEncode({
        'channel': 'video',
        'command': 'shutdown',
        'target': kind,
        'request_id': DateTime.now().millisecondsSinceEpoch.toString(),
      }));
      await Future.delayed(const Duration(seconds: 2));
      await ws.close();
      if (mounted) toast(context, 'أُرسل أمر الإيقاف إلى ${kind.toUpperCase()}');
      Future.delayed(const Duration(seconds: 20), _refresh);
    } catch (e) {
      if (mounted) toast(context, 'تعذّر إرسال الإيقاف: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Color _color(_Lamp l) => switch (l) {
        _Lamp.on => Pal.ok,
        _Lamp.queued => Pal.warn,
        _Lamp.error => Pal.bad,
        _Lamp.off => Colors.white24,
        _Lamp.unknown => Colors.white24,
      };

  Widget _row(String kind, String label) {
    final l = _lamps[kind] ?? _Lamp.unknown;
    final c = _color(l);
    final active = l == _Lamp.on || l == _Lamp.queued;
    return Row(children: [
      Container(
        width: 18,
        height: 18,
        decoration: BoxDecoration(
          color: c,
          shape: BoxShape.circle,
          boxShadow: [if (l == _Lamp.on || l == _Lamp.queued) BoxShadow(color: c.withOpacity(0.7), blurRadius: 10, spreadRadius: 2)],
        ),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Text('$label — ${_notes[kind] ?? 'غير معروف'}', style: const TextStyle(fontSize: 14), overflow: TextOverflow.ellipsis),
      ),
      if (!active)
        FilledButton.tonal(onPressed: _busy ? null : () => _start(kind), child: const Text('تشغيل'))
      else
        OutlinedButton(onPressed: _busy ? null : () => _stop(kind), child: const Text('إيقاف')),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      sectionHeader('عامل Kaggle', Icons.memory, Pal.teal),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(children: [
            _row('cpu', 'CPU (قص وتحويل)'),
            const SizedBox(height: 10),
            _row('gpu', 'GPU (تحسين ثقيل)'),
            const SizedBox(height: 6),
            const Text(
              'يغلق العامل نفسه بعد 15 دقيقة بلا أوامر لحماية الحصة. اللمبة خضراء = يعمل، برتقالية = ينتظر، رمادية = متوقف.',
              style: TextStyle(fontSize: 12, color: Colors.white54),
            ),
          ]),
        ),
      ),
    ]);
  }
}
