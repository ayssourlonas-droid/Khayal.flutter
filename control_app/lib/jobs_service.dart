import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'store.dart';

/// مهمة معالجة فيديو على Kaggle. تُحفظ على الهاتف، وحالتها الحيّة عند العامل: يسترجعها التطبيق بأمر «jobs»
/// فلا يلزم إبقاء الشاشة مفتوحة أثناء العمل.
class VideoJob {
  final String rid;
  String title;
  String target; // cpu | gpu
  String status; // sending | sent | queued | running | done | done_no_upload | error | lost
  String stage;
  List<String> log;
  List<Map<String, dynamic>> files;
  List<String> warnings;
  String error;
  String finalUrl;
  int created;
  int updated;

  VideoJob({
    required this.rid,
    this.title = '',
    this.target = 'cpu',
    this.status = 'sending',
    this.stage = '',
    List<String>? log,
    List<Map<String, dynamic>>? files,
    List<String>? warnings,
    this.error = '',
    this.finalUrl = '',
    int? created,
    int? updated,
  })  : log = log ?? [],
        files = files ?? [],
        warnings = warnings ?? [],
        created = created ?? DateTime.now().millisecondsSinceEpoch,
        updated = updated ?? DateTime.now().millisecondsSinceEpoch;

  bool get finished => const {'done', 'done_no_upload', 'error', 'lost'}.contains(status);
  bool get active => !finished;

  Map<String, dynamic> toJson() => {
        'rid': rid,
        'title': title,
        'target': target,
        'status': status,
        'stage': stage,
        'log': log,
        'files': files,
        'warnings': warnings,
        'error': error,
        'finalUrl': finalUrl,
        'created': created,
        'updated': updated,
      };

  factory VideoJob.fromJson(Map<String, dynamic> j) => VideoJob(
        rid: '${j['rid']}',
        title: '${j['title'] ?? ''}',
        target: '${j['target'] ?? 'cpu'}',
        status: '${j['status'] ?? 'sent'}',
        stage: '${j['stage'] ?? ''}',
        log: [for (final e in (j['log'] is List ? j['log'] as List : [])) '$e'],
        files: [for (final e in (j['files'] is List ? j['files'] as List : [])) if (e is Map) Map<String, dynamic>.from(e)],
        warnings: [for (final e in (j['warnings'] is List ? j['warnings'] as List : [])) '$e'],
        error: '${j['error'] ?? ''}',
        finalUrl: '${j['finalUrl'] ?? ''}',
        created: (j['created'] as num?)?.toInt(),
        updated: (j['updated'] as num?)?.toInt(),
      );
}

/// خدمة واحدة للتطبيق كله: تفتح اتصال Render وترسل الأوامر وتتابع حالة المهام وتسترجعها عند العودة.
class VideoJobs extends ChangeNotifier {
  VideoJobs._() {
    _load();
  }
  static final VideoJobs i = VideoJobs._();

  static const _key = 'video_jobs_v1';
  final List<VideoJob> jobs = [];
  WebSocket? _ws;
  bool connected = false;
  final Map<String, DateTime> workersSeen = {}; // kind → آخر رد من العامل
  final Map<String, Completer<bool>> _acks = {};
  Timer? _poll;

  String _url() {
    var b = Store.renderUrl.trim();
    if (b.endsWith('/')) b = b.substring(0, b.length - 1);
    if (b.startsWith('https://')) b = 'wss://${b.substring(8)}';
    if (b.startsWith('http://')) b = 'ws://${b.substring(7)}';
    return '$b/ws/godot';
  }

  void _load() {
    try {
      final raw = Store.raw(_key);
      if (raw == null || raw.isEmpty) return;
      final l = jsonDecode(raw);
      if (l is List) {
        for (final e in l) {
          if (e is Map) jobs.add(VideoJob.fromJson(Map<String, dynamic>.from(e)));
        }
      }
      for (final j in jobs) {
        if (j.status == 'sending') {
          j.status = 'lost'; // أُغلق التطبيق أثناء الاتصال: لم يُرسل الأمر
          j.stage = 'لم يُرسل';
        }
      }
    } catch (_) {}
  }

  void _save() {
    jobs.sort((a, b) => b.created.compareTo(a.created));
    if (jobs.length > 30) jobs.removeRange(30, jobs.length);
    Store.putRaw(_key, jsonEncode([for (final j in jobs) j.toJson()]));
  }

  void _changed() {
    _save();
    notifyListeners();
  }

  VideoJob? byId(String rid) {
    for (final j in jobs) {
      if (j.rid == rid) return j;
    }
    return null;
  }

  int get activeCount => jobs.where((j) => j.active).length;

  void remove(VideoJob j) {
    jobs.remove(j);
    _changed();
  }

  void clearFinished() {
    jobs.removeWhere((j) => j.finished);
    _changed();
  }

  Future<WebSocket> _ensure() async {
    final cur = _ws;
    if (cur != null && cur.readyState == WebSocket.open) return cur;
    // Render المجاني قد ينام: مهلة طويلة للاتصال الأول
    final ws = await WebSocket.connect(_url()).timeout(const Duration(seconds: 75));
    ws.pingInterval = const Duration(seconds: 20);
    _ws = ws;
    connected = true;
    ws.listen(_onMsg, onDone: () {
      if (identical(_ws, ws)) {
        _ws = null;
        connected = false;
        notifyListeners();
      }
    }, onError: (_) {
      if (identical(_ws, ws)) {
        _ws = null;
        connected = false;
        notifyListeners();
      }
    });
    notifyListeners();
    return ws;
  }

  /// يرسل أمراً ويبقى حتى يؤكد العامل الاستلام (بضع ثوانٍ). بعدها يمكن الخروج من التطبيق.
  /// يعيد null عند التأكيد، أو نص المشكلة.
  Future<String?> submit(Map<String, dynamic> cmd, {required String title}) async {
    final rid = '${cmd['request_id']}';
    final job = VideoJob(rid: rid, title: title, target: '${cmd['target'] ?? 'cpu'}', stage: 'اتصال بـ Render…');
    jobs.insert(0, job);
    _changed();
    try {
      final ws = await _ensure();
      final ack = Completer<bool>();
      _acks[rid] = ack;
      cmd['title'] = title;
      ws.add(jsonEncode(cmd));
      job.status = 'sent';
      job.stage = 'أُرسل — بانتظار تأكيد عامل Kaggle';
      job.updated = DateTime.now().millisecondsSinceEpoch;
      _changed();
      final ok = await ack.future.timeout(const Duration(seconds: 90), onTimeout: () => false);
      _acks.remove(rid);
      if (!ok) {
        job.status = 'lost';
        job.stage = 'لم يؤكد العامل الاستلام';
        job.error = 'لم يصل رد من عامل ${job.target.toUpperCase()}. تأكد أن لمبته خضراء في نافذة Kaggle ثم أعد الإرسال.';
        _changed();
        return job.error;
      }
      _startPoll();
      return null;
    } catch (e) {
      job.status = 'lost';
      job.stage = 'تعذّر الاتصال';
      job.error = '$e';
      _changed();
      return '$e';
    }
  }

  /// يطلب من العاملين قائمة مهامهم (يسترجع ما حدث أثناء غياب التطبيق).
  Future<void> sync() async {
    try {
      final ws = await _ensure();
      ws.add(jsonEncode({'channel': 'video', 'command': 'jobs'}));
    } catch (_) {
      connected = false;
      notifyListeners();
    }
  }

  void _startPoll() {
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 15), (t) {
      if (activeCount == 0) {
        t.cancel();
        return;
      }
      sync();
    });
  }

  /// تُستدعى عند فتح نافذة Kaggle أو عودة التطبيق للواجهة.
  void onForeground() {
    sync();
    if (activeCount > 0) _startPoll();
  }

  void _onMsg(dynamic raw) {
    Map<String, dynamic> d;
    try {
      final j = jsonDecode(raw as String);
      if (j is! Map) return;
      d = Map<String, dynamic>.from(j);
    } catch (_) {
      return;
    }
    if (d['channel'] != 'video') return;
    final st = '${d['status'] ?? ''}';
    final now = DateTime.now().millisecondsSinceEpoch;
    if (st == 'jobs') {
      _mergeJobs(d);
      return;
    }
    if (st == 'shutdown') {
      final kind = '${d['kind'] ?? ''}';
      for (final j in jobs) {
        if (j.active && j.target == kind) {
          j.status = 'lost';
          j.stage = 'العامل أُغلق';
          j.updated = now;
        }
      }
      workersSeen.remove(kind);
      _changed();
      return;
    }
    final rid = '${d['request_id'] ?? ''}';
    final j = byId(rid);
    if (j == null) return; // يتجاهل ما لا يخص هذا الهاتف
    if (d['kind'] != null) workersSeen['${d['kind']}'] = DateTime.now();
    switch (st) {
      case 'accepted':
        j.status = 'queued';
        j.stage = 'استلمها العامل — في الطابور';
        _ack(rid);
        break;
      case 'running':
        j.status = 'running';
        j.stage = '${d['stage'] ?? 'جارٍ التنفيذ'}';
        if (j.log.isEmpty || j.log.last != j.stage) j.log.add(j.stage);
        _ack(rid);
        break;
      case 'done':
      case 'done_no_upload':
        _applyDone(j, d);
        j.status = st;
        j.stage = st == 'done' ? 'اكتمل ورُفع' : 'اكتمل (بلا رفع — أدخل مفاتيح Streamtape)';
        _ack(rid);
        break;
      case 'error':
        j.status = 'error';
        j.stage = 'فشل';
        j.error = '${d['error'] ?? ''}';
        _ack(rid);
        break;
      default:
        return;
    }
    j.updated = now;
    _changed();
  }

  void _ack(String rid) {
    final c = _acks[rid];
    if (c != null && !c.isCompleted) c.complete(true);
  }

  void _applyDone(VideoJob j, Map<String, dynamic> d) {
    j.files = [for (final f in (d['files'] is List ? d['files'] as List : [])) if (f is Map) Map<String, dynamic>.from(f)];
    j.warnings = [for (final w in (d['warnings'] is List ? d['warnings'] as List : [])) '$w'];
    j.finalUrl = '${d['final_video_url'] ?? ''}';
  }

  void _mergeJobs(Map<String, dynamic> d) {
    final kind = '${d['kind'] ?? ''}';
    if (kind.isNotEmpty) workersSeen[kind] = DateTime.now();
    final list = d['jobs'] is List ? d['jobs'] as List : [];
    final seen = <String>{};
    for (final e in list) {
      if (e is! Map) continue;
      final m = Map<String, dynamic>.from(e);
      final rid = '${m['request_id'] ?? ''}';
      if (rid.isEmpty) continue;
      seen.add(rid);
      var j = byId(rid);
      if (j == null) {
        // مهمة أُرسلت من جهاز آخر: تُضاف للعرض
        j = VideoJob(
            rid: rid,
            title: '${m['title'] ?? ''}'.isEmpty ? 'مهمة من جهاز آخر' : '${m['title']}',
            target: kind.isEmpty ? 'cpu' : kind,
            created: ((m['created'] as num?) ?? 0) > 0 ? ((m['created'] as num) * 1000).toInt() : null);
        jobs.add(j);
      }
      final st = '${m['status'] ?? ''}';
      j.status = (st == 'accepted' || st == 'queued') ? 'queued' : st;
      j.stage = '${m['stage'] ?? j.stage}';
      if (m['log'] is List) j.log = [for (final x in m['log'] as List) '$x'];
      if (j.status == 'done' || j.status == 'done_no_upload') _applyDone(j, m);
      if (j.status == 'error') j.error = '${m['error'] ?? ''}';
      j.updated = DateTime.now().millisecondsSinceEpoch;
      _ack(rid);
    }
    // مهمة غير منتهية عندي ولا يعرفها العامل الذي ردّ = العامل أُعيد تشغيله أو أُغلق قبل أن أعود
    final cutoff = DateTime.now().millisecondsSinceEpoch - 2 * 60 * 1000;
    for (final j in jobs) {
      if (j.active && j.target == kind && !seen.contains(j.rid) && j.created < cutoff && j.status != 'sending') {
        j.status = 'lost';
        j.stage = 'العامل لم يعد يحتفظ بالمهمة';
        j.error = 'أُغلق العامل (خمول أو إيقاف) قبل استرجاع النتيجة. إن كانت اكتملت فالملفات على Streamtape.';
      }
    }
    _changed();
  }
}
