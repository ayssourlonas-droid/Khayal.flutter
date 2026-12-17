import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'actions_api.dart';
import 'bg_status.dart';
import 'jobs_service.dart';
import 'store.dart';
import 'theme.dart';
import 'ui.dart';

/// رابط WebSocket لخادم Render من الإعدادات.
String kaggleWsUrl() {
  var b = Store.renderUrl.trim();
  if (b.endsWith('/')) b = b.substring(0, b.length - 1);
  if (b.startsWith('https://')) b = 'wss://${b.substring(8)}';
  if (b.startsWith('http://')) b = 'ws://${b.substring(7)}';
  return '$b/ws/godot';
}

/// محتوى نافذة Kaggle: لمبتا العاملين (تشغيل/إيقاف) ثم مهام المعالجة وتقدّمها ونتائجها.
/// المهام تُحفظ على الهاتف وتُسترجع حالتها من العامل، فلا يلزم إبقاء الشاشة مفتوحة.
class KaggleWindow extends StatefulWidget {
  const KaggleWindow({super.key});
  @override
  State<KaggleWindow> createState() => _KaggleWindowState();
}

class _KaggleWindowState extends State<KaggleWindow> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    VideoJobs.i.onForeground();
    BgStatus.i.refresh();
  }

  Future<void> _start(String kind) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ActionsApi.dispatch('kaggle-worker.yml', {'kind': kind});
      if (mounted) toast(context, 'طُلب تشغيل ${kind.toUpperCase()} — ينتظر GitHub ثم Kaggle (دقيقة أو دقيقتان)');
      Future.delayed(const Duration(seconds: 30), BgStatus.i.refresh);
    } catch (e) {
      if (mounted) toast(context, '$e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _stop(String kind) async {
    if (_busy) return;
    if (VideoJobs.i.jobs.any((j) => j.active && j.target == kind) &&
        !await confirm(context, 'إيقاف ${kind.toUpperCase()}', 'توجد مهمة جارية على هذا العامل وستضيع إن أُوقف. المتابعة؟')) {
      return;
    }
    setState(() => _busy = true);
    try {
      final ws = await WebSocket.connect(kaggleWsUrl()).timeout(const Duration(seconds: 75));
      ws.add(jsonEncode({
        'channel': 'video',
        'command': 'shutdown',
        'target': kind,
        'request_id': DateTime.now().millisecondsSinceEpoch.toString(),
      }));
      await Future.delayed(const Duration(seconds: 2));
      await ws.close();
      if (mounted) toast(context, 'أُرسل أمر الإيقاف إلى ${kind.toUpperCase()}');
      Future.delayed(const Duration(seconds: 20), BgStatus.i.refresh);
    } catch (e) {
      if (mounted) toast(context, 'تعذّر إرسال الإيقاف: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static Color lampColor(Lamp l) => switch (l) {
        Lamp.on => Pal.ok,
        Lamp.queued => Pal.warn,
        Lamp.error => Pal.bad,
        Lamp.off => Colors.white24,
        Lamp.unknown => Colors.white24,
      };

  Widget _row(String kind, String label) {
    final l = BgStatus.i.lamps[kind] ?? Lamp.unknown;
    final c = lampColor(l);
    final active = l == Lamp.on || l == Lamp.queued;
    return Row(children: [
      Container(
        width: 18,
        height: 18,
        decoration: BoxDecoration(
          color: c,
          shape: BoxShape.circle,
          boxShadow: [if (active) BoxShadow(color: c.withOpacity(0.7), blurRadius: 10, spreadRadius: 2)],
        ),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Text('$label — ${BgStatus.i.notes[kind] ?? 'غير معروف'}', style: const TextStyle(fontSize: 14), overflow: TextOverflow.ellipsis),
      ),
      if (!active)
        FilledButton.tonal(onPressed: _busy ? null : () => _start(kind), child: const Text('تشغيل'))
      else
        OutlinedButton(onPressed: _busy ? null : () => _stop(kind), child: const Text('إيقاف')),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([BgStatus.i, VideoJobs.i]),
      builder: (context, _) {
        final jobs = VideoJobs.i.jobs;
        return RefreshIndicator(
          onRefresh: () async {
            await BgStatus.i.refresh();
            await VideoJobs.i.sync();
          },
          child: ListView(padding: const EdgeInsets.fromLTRB(14, 8, 14, 30), children: [
            sectionHeader('عامل Kaggle', Icons.memory, Pal.teal),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(children: [
                  _row('cpu', 'CPU (قص وتحويل)'),
                  const SizedBox(height: 10),
                  _row('gpu', 'GPU (ذكاء اصطناعي وتحسين ثقيل)'),
                  const SizedBox(height: 6),
                  const Text(
                    'أخضر = يعمل، برتقالي = ينتظر، رمادي = متوقف. يغلق العامل نفسه بعد 15 دقيقة بلا أوامر (40 دقيقة بعد آخر مهمة ليتمكن التطبيق من استرجاع النتائج).',
                    style: TextStyle(fontSize: 12, color: Colors.white54),
                  ),
                ]),
              ),
            ),
            Row(children: [
              Expanded(child: sectionHeader('المهام', Icons.movie_filter, Pal.purple)),
              if (jobs.any((j) => j.finished))
                TextButton(onPressed: VideoJobs.i.clearFinished, child: const Text('مسح المنتهية')),
              IconButton(onPressed: VideoJobs.i.sync, icon: const Icon(Icons.sync), tooltip: 'استرجاع الحالة من العامل'),
            ]),
            const Padding(
              padding: EdgeInsets.only(bottom: 6),
              child: Text('بعد ظهور «استلمها العامل» يمكنك إغلاق الهاتف أو الخروج: العمل يكمل على Kaggle. عد وافتح هذه النافذة لترى النتيجة.',
                  style: TextStyle(fontSize: 12, color: Colors.white54)),
            ),
            if (jobs.isEmpty)
              const Padding(
                padding: EdgeInsets.all(20),
                child: Center(child: Text('لا مهام بعد. ابدأ من «محرر الفيديو» في شاشة تعديل الفيلم.', style: TextStyle(color: Colors.white38))),
              ),
            for (final j in jobs) _JobCard(job: j),
          ]),
        );
      },
    );
  }
}

String ago(int ms) {
  final s = (DateTime.now().millisecondsSinceEpoch - ms) ~/ 1000;
  if (s < 60) return 'قبل لحظات';
  if (s < 3600) return 'قبل ${s ~/ 60} د';
  if (s < 86400) return 'قبل ${s ~/ 3600} س';
  return 'قبل ${s ~/ 86400} يوم';
}

class _JobCard extends StatelessWidget {
  final VideoJob job;
  const _JobCard({required this.job});

  (String, Color, IconData) get _look => switch (job.status) {
        'done' => ('اكتمل', Pal.ok, Icons.check_circle),
        'done_no_upload' => ('اكتمل بلا رفع', Pal.warn, Icons.check_circle_outline),
        'error' => ('فشل', Pal.bad, Icons.error),
        'lost' => ('انقطع', Pal.bad, Icons.link_off),
        'running' => ('يعمل', Pal.teal, Icons.autorenew),
        'queued' => ('في الطابور', Pal.warn, Icons.hourglass_top),
        _ => ('يُرسل', Pal.info, Icons.send),
      };

  @override
  Widget build(BuildContext context) {
    final (label, color, icon) = _look;
    final urls = [for (final f in job.files) if ('${f['url'] ?? ''}'.isNotEmpty) '${f['url']}'];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(icon, color: color, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(job.title.isEmpty ? 'معالجة فيديو' : job.title,
                  style: const TextStyle(fontWeight: FontWeight.bold), overflow: TextOverflow.ellipsis),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: color.withOpacity(0.18), borderRadius: BorderRadius.circular(10)),
              child: Text('${job.target.toUpperCase()} · $label', style: TextStyle(fontSize: 11, color: color)),
            ),
          ]),
          const SizedBox(height: 6),
          if (job.active) const LinearProgressIndicator(minHeight: 3),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('${job.stage} · ${ago(job.updated)}', style: const TextStyle(fontSize: 12, color: Colors.white70)),
          ),
          if (job.log.length > 1)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(job.log.reversed.skip(1).take(3).map((e) => '✓ $e').join('\n'),
                  style: const TextStyle(fontSize: 11, color: Colors.white38)),
            ),
          if (job.error.isNotEmpty)
            Padding(padding: const EdgeInsets.only(top: 6), child: SelectableText(job.error, style: const TextStyle(fontSize: 12, color: Pal.bad))),
          for (final w in job.warnings)
            Padding(padding: const EdgeInsets.only(top: 6), child: Text('⚠️ $w', style: const TextStyle(fontSize: 12, color: Pal.warn))),
          for (final f in job.files)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text('${f['name']} — ${f['kind']}', style: const TextStyle(fontSize: 13)),
              subtitle: Text('${((f['size'] ?? 0) as num) ~/ 1024} ك.ب\n${(f['url'] ?? '').toString().isEmpty ? 'لم يُرفع' : f['url']}',
                  style: const TextStyle(fontSize: 11), maxLines: 2, overflow: TextOverflow.ellipsis),
              isThreeLine: true,
              trailing: (f['url'] ?? '').toString().isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.copy, size: 20),
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: '${f['url']}'));
                        toast(context, 'نُسخ الرابط');
                      }),
            ),
          Row(children: [
            if (urls.length > 1)
              TextButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: urls.join('\n')));
                    toast(context, 'نُسخت ${urls.length} روابط');
                  },
                  icon: const Icon(Icons.copy_all, size: 18),
                  label: const Text('نسخ الكل')),
            const Spacer(),
            if (job.finished)
              IconButton(onPressed: () => VideoJobs.i.remove(job), icon: const Icon(Icons.delete_outline, size: 20, color: Colors.white38)),
          ]),
        ]),
      ),
    );
  }
}
