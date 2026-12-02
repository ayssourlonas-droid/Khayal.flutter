import 'dart:async';
import 'package:flutter/material.dart';
import 'limits_api.dart';
import 'theme.dart';

/// كل حدود واستهلاك المنصات في مكان واحد (قراءة فقط). يُحدَّث عند الدخول وكل 5 دقائق ويدوياً بالسحب.
class LimitsScreen extends StatefulWidget {
  const LimitsScreen({super.key});
  @override
  State<LimitsScreen> createState() => _LimitsScreenState();
}

class _LimitsScreenState extends State<LimitsScreen> {
  List<LCard> _cards = [];
  DateTime? _at;
  bool _busy = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    final c = LimitsApi.cached();
    if (c != null) {
      _cards = c.cards;
      _at = c.at;
    }
    if (_at == null || DateTime.now().difference(_at!).inMinutes >= 5) _refresh();
    _timer = Timer.periodic(const Duration(minutes: 5), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final c = await LimitsApi.loadAll();
      if (!mounted) return;
      setState(() {
        _cards = c;
        _at = DateTime.now();
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _ago() {
    final a = _at;
    if (a == null) return 'لم يُحدَّث بعد';
    final m = DateTime.now().difference(a).inMinutes;
    return m < 1 ? 'حُدّث الآن' : 'آخر تحديث قبل $m د';
  }

  Color _c(LState s) => switch (s) {
        LState.ok => Pal.ok,
        LState.warn => Pal.warn,
        LState.bad => Pal.bad,
        LState.off => Colors.white38,
      };

  String _fmt(double v) {
    if (v >= 100) return v.round().toString();
    final s = v.toStringAsFixed(1);
    return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
  }

  Widget _row(LRow r, Color c) {
    final f = r.frac;
    final val = r.used == null
        ? ''
        : (r.limit != null ? '${_fmt(r.used!)} / ${_fmt(r.limit!)} ${r.unit}' : '${_fmt(r.used!)} ${r.unit}');
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(r.label, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600))),
          if (val.isNotEmpty) Text(val, style: TextStyle(fontSize: 13, color: c)),
        ]),
        if (f != null) ...[
          const SizedBox(height: 5),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
                value: f, minHeight: 7, backgroundColor: Colors.white12, valueColor: AlwaysStoppedAnimation(f >= 0.95 ? Pal.bad : (f >= 0.8 ? Pal.warn : Pal.ok))),
          ),
        ],
        if (r.note.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(r.note, style: const TextStyle(fontSize: 11.5, height: 1.4, color: Colors.white54)),
          ),
      ]),
    );
  }

  Widget _card(LCard k) {
    final c = _c(k.state);
    final label = switch (k.state) {
      LState.ok => 'سليم',
      LState.warn => 'اقتراب من الحد',
      LState.bad => 'تنبيه',
      LState.off => 'غير مفعّل',
    };
    return Card(
      color: Pal.surface,
      margin: const EdgeInsets.only(bottom: 12),
      shape: Pal.cardShape(c),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(k.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(
                  color: c.withOpacity(0.16), border: Border.all(color: c.withOpacity(0.55)), borderRadius: BorderRadius.circular(20)),
              child: Text(label, style: TextStyle(fontSize: 11, color: c, fontWeight: FontWeight.w600)),
            ),
          ]),
          if (k.summary.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(k.summary, style: const TextStyle(fontSize: 12.5, color: Colors.white70)),
            ),
          for (final r in k.rows) _row(r, c),
          if (k.hint.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(k.hint, style: const TextStyle(fontSize: 11.5, height: 1.5, color: Colors.white54)),
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('الحدود والاستهلاك'),
        actions: [
          IconButton(
            tooltip: 'تحديث',
            icon: _busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.refresh),
            onPressed: _busy ? null : _refresh,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text('${_ago()} · أرقام قراءة فقط وبعضها تقديري', style: const TextStyle(fontSize: 12, color: Colors.white54)),
            ),
            if (_cards.isEmpty && _busy) const Padding(padding: EdgeInsets.only(top: 60), child: Center(child: CircularProgressIndicator())),
            for (final k in _cards) _card(k),
          ],
        ),
      ),
    );
  }
}
