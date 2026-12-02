import 'dart:convert';
import 'package:http/http.dart' as http;
import 'store.dart';

/// حالة البطاقة: ok سليم، warn اقتراب من الحد، bad تجاوز أو خطأ، off غير مضبوط.
enum LState { ok, warn, bad, off }

/// سطر واحد: مستهلَك من حد (إن وُجد) أو ملاحظة فقط.
class LRow {
  final String label;
  final double? used;
  final double? limit;
  final String unit;
  final String note;
  const LRow(this.label, {this.used, this.limit, this.unit = '', this.note = ''});

  double? get frac =>
      (used != null && limit != null && limit! > 0) ? (used! / limit!).clamp(0.0, 1.0).toDouble() : null;

  Map<String, dynamic> toJson() => {'l': label, 'u': used, 'm': limit, 'n': unit, 't': note};
  factory LRow.fromJson(Map j) => LRow('${j['l']}',
      used: (j['u'] as num?)?.toDouble(),
      limit: (j['m'] as num?)?.toDouble(),
      unit: '${j['n'] ?? ''}',
      note: '${j['t'] ?? ''}');
}

class LCard {
  final String id;
  final String title;
  final String summary;
  final String hint;
  final LState state;
  final List<LRow> rows;
  const LCard(this.id, this.title, this.state, {this.summary = '', this.hint = '', this.rows = const []});

  Map<String, dynamic> toJson() =>
      {'id': id, 't': title, 's': state.index, 'sm': summary, 'h': hint, 'r': [for (final r in rows) r.toJson()]};
  factory LCard.fromJson(Map j) => LCard('${j['id']}', '${j['t']}', LState.values[(j['s'] as num).toInt().clamp(0, 3)],
      summary: '${j['sm'] ?? ''}',
      hint: '${j['h'] ?? ''}',
      rows: [for (final r in (j['r'] as List? ?? [])) if (r is Map) LRow.fromJson(r)]);
}

/// يجمع أرقام الاستهلاك من المنصات (قراءة فقط). كل منصة مستقلة: فشل واحدة لا يُسقط الباقي.
class LimitsApi {
  LimitsApi._();
  static const _t = Duration(seconds: 30);
  static const _cacheKey = 'limits_cache_v1';

  // ── التخزين المؤقت ──
  static ({DateTime at, List<LCard> cards})? cached() {
    final s = Store.raw(_cacheKey);
    if (s == null || s.isEmpty) return null;
    try {
      final j = jsonDecode(s) as Map;
      return (
        at: DateTime.fromMillisecondsSinceEpoch((j['at'] as num).toInt()),
        cards: [for (final c in (j['cards'] as List)) LCard.fromJson(c as Map)],
      );
    } catch (_) {
      return null;
    }
  }

  static Future<void> _save(List<LCard> cards) => Store.putRaw(
      _cacheKey, jsonEncode({'at': DateTime.now().millisecondsSinceEpoch, 'cards': [for (final c in cards) c.toJson()]}));

  /// يجلب كل البطاقات بالتوازي ويحفظها.
  static Future<List<LCard>> loadAll() async {
    final cards = await Future.wait([_guard('gh', 'GitHub', github), _guard('cf', 'Cloudflare Pages', cloudflare), _guard('st', 'ملفات الموقع المنشور', site),
      _guard('cl', 'Cloudinary', cloudinary), _guard('rd', 'Render', render), _guard('cj', 'cron-job.org', cronJobs), _guard('rw', 'قراءة اللاعبين للبيانات', probes)]);
    final all = [...cards, ads()];
    await _save(all);
    return all;
  }

  static Future<LCard> _guard(String id, String title, Future<LCard> Function() f) async {
    try {
      return await f();
    } catch (e) {
      final m = '$e'.replaceFirst('Exception: ', '');
      return LCard(id, title, LState.bad, summary: m.length > 160 ? m.substring(0, 160) : m);
    }
  }

  // ── مساعدات ──
  static double _n(Object? v) => v is num ? v.toDouble() : (double.tryParse('$v') ?? 0);
  static double _mb(Object? bytes) => _n(bytes) / 1048576;

  static LState _worst(List<LRow> rows) {
    var w = 0.0;
    for (final r in rows) {
      final f = r.frac;
      if (f != null && f > w) w = f;
    }
    return w >= 0.95 ? LState.bad : (w >= 0.8 ? LState.warn : LState.ok);
  }

  static LCard _off(String id, String title, String hint) =>
      LCard(id, title, LState.off, summary: 'غير مضبوط', hint: hint);

  static DateTime get _monthStart {
    final n = DateTime.now().toUtc();
    return DateTime.utc(n.year, n.month, 1);
  }

  static Map<String, String> _gh() {
    final t = Store.ghToken;
    return {
      if (t.isNotEmpty) 'Authorization': t.startsWith('ghp_') ? 'token $t' : 'Bearer $t',
      'Accept': 'application/vnd.github+json',
      'X-GitHub-Api-Version': '2022-11-28',
      'User-Agent': 'gamehub-control',
    };
  }

  static dynamic _json(http.Response r, String who) {
    if (r.statusCode < 200 || r.statusCode >= 300) {
      String m = '';
      try {
        final j = jsonDecode(r.body);
        if (j is Map && j['message'] != null) m = ': ${j['message']}';
        if (j is Map && j['errors'] is List && (j['errors'] as List).isNotEmpty) m = ': ${(j['errors'] as List).first}';
      } catch (_) {}
      throw Exception('$who ${r.statusCode}$m');
    }
    return jsonDecode(utf8.decode(r.bodyBytes));
  }

  // ── GitHub ──
  static Future<LCard> github() async {
    if (!Store.hasGithub) return _off('gh', 'GitHub', 'أدخل التوكن في الإعدادات.');
    final rows = <LRow>[];
    final rl = _json(await http.get(Uri.https('api.github.com', '/rate_limit'), headers: _gh()).timeout(_t), 'GitHub');
    final core = (rl is Map && rl['resources'] is Map) ? (rl['resources']['core'] as Map?) : null;
    if (core != null) {
      final lim = _n(core['limit']);
      rows.add(LRow('طلبات API هذه الساعة', used: lim - _n(core['remaining']), limit: lim, note: 'تتجدد كل ساعة'));
    }
    final repos = <String>{'${Store.ghOwner}/${Store.ghRepo}', '${Store.acOwner}/${Store.acRepo}'};
    var actionsPrivate = false;
    for (final full in repos) {
      final j = _json(await http.get(Uri.https('api.github.com', '/repos/$full'), headers: _gh()).timeout(_t), full);
      final isPrivate = j is Map && j['private'] == true;
      if (full == '${Store.acOwner}/${Store.acRepo}') actionsPrivate = isPrivate;
      final kb = j is Map ? _n(j['size']) : 0;
      rows.add(LRow('حجم $full', used: kb / 1024, limit: 1000, unit: 'MB',
          note: isPrivate ? 'خاص' : 'عام · الموصى به أقل من 1 غيغابايت'));
    }
    // تشغيلات Actions هذا الشهر (تقدير: الزمن الفعلي، والفوترة الحقيقية تقرّب كل مهمة لدقيقة)
    final since = _monthStart.toIso8601String().substring(0, 10);
    var runs = 0, total = 0;
    double mins = 0;
    for (var page = 1; page <= 3; page++) {
      final r = await http
          .get(Uri.https('api.github.com', '/repos/${Store.acOwner}/${Store.acRepo}/actions/runs',
              {'created': '>=$since', 'per_page': '100', 'page': '$page'}), headers: _gh())
          .timeout(_t);
      final j = _json(r, 'Actions');
      final list = (j is Map && j['workflow_runs'] is List) ? j['workflow_runs'] as List : [];
      total = (j is Map) ? _n(j['total_count']).toInt() : 0;
      for (final e in list) {
        if (e is! Map) continue;
        final a = DateTime.tryParse('${e['run_started_at']}');
        final b = DateTime.tryParse('${e['updated_at']}');
        if (a != null && b != null && e['status'] == 'completed') mins += b.difference(a).inSeconds / 60;
        runs++;
      }
      if (list.length < 100) break;
    }
    rows.add(LRow('دقائق Actions هذا الشهر', used: mins, limit: actionsPrivate ? 2000 : null, unit: 'دقيقة',
        note: actionsPrivate
            ? 'تقدير · $runs تشغيل${total > runs ? ' (أول $runs من $total)' : ''}'
            : 'تقدير · $runs تشغيل · المستودع العام بلا حد دقائق'));
    return LCard('gh', 'GitHub', _worst(rows), rows: rows);
  }

  // ── Cloudflare Pages ──
  static Future<LCard> cloudflare() async {
    if (Store.cfToken.isEmpty || Store.cfAccount.isEmpty || Store.cfProject.isEmpty) {
      return _off('cf', 'Cloudflare Pages',
          'أدخل Account ID وتوكناً بصلاحية «Cloudflare Pages: Read» واسم المشروع في الإعدادات.');
    }
    final start = _monthStart;
    var count = 0;
    String last = '';
    for (var page = 1; page <= 6; page++) {
      final r = await http.get(
          Uri.https('api.cloudflare.com',
              '/client/v4/accounts/${Store.cfAccount}/pages/projects/${Store.cfProject}/deployments',
              {'page': '$page', 'per_page': '25'}),
          headers: {'Authorization': 'Bearer ${Store.cfToken}'}).timeout(_t);
      final j = _json(r, 'Cloudflare');
      final res = (j is Map && j['result'] is List) ? j['result'] as List : [];
      if (res.isEmpty) break;
      var anyNew = false;
      for (final e in res) {
        if (e is! Map) continue;
        final c = DateTime.tryParse('${e['created_on']}');
        if (page == 1 && last.isEmpty) {
          final st = (e['latest_stage'] is Map) ? '${e['latest_stage']['status']}' : '';
          last = st;
        }
        if (c != null && !c.isBefore(start)) {
          count++;
          anyNew = true;
        }
      }
      if (!anyNew || res.length < 25) break;
    }
    final rows = [
      LRow('نشرات هذا الشهر', used: count.toDouble(), limit: 500,
          note: 'حد 500 يخص البناء عبر Git؛ الرفع المباشر لا يُحسب عادةً'),
      LRow('آخر نشر', note: last.isEmpty ? 'غير معروف' : last),
    ];
    return LCard('cf', 'Cloudflare Pages', _worst(rows), rows: rows,
        hint: 'عدد الملفات وأحجامها في بطاقة «ملفات الموقع المنشور».');
  }


  // ── ملفات الموقع الفعلية: شجرة مستودع الاستضافة (ما يبنيه Pages منه) ──
  static Future<LCard> site() async {
    if (Store.ghToken.isEmpty || Store.acRepo.isEmpty) return _off('st', 'ملفات الموقع المنشور', 'أدخل التوكن ومستودع الاستضافة في الإعدادات.');
    final r = await http
        .get(Uri.https('api.github.com', '/repos/${Store.acOwner}/${Store.acRepo}/git/trees/${Store.acBranch}', {'recursive': '1'}),
            headers: _gh())
        .timeout(const Duration(seconds: 60));
    final j = _json(r, 'GitHub');
    final tree = (j is Map && j['tree'] is List) ? j['tree'] as List : [];
    var files = 0;
    double bytes = 0, biggest = 0;
    var biggestName = '';
    final per = <String, int>{};
    for (final e in tree) {
      if (e is! Map || e['type'] != 'blob') continue;
      files++;
      final sz = _n(e['size']);
      bytes += sz;
      final path = '${e['path']}';
      if (sz > biggest) {
        biggest = sz;
        biggestName = path;
      }
      final m = RegExp(r'^games/([^/]+)/').firstMatch(path);
      if (m != null) per[m.group(1)!] = (per[m.group(1)!] ?? 0) + 1;
    }
    final truncated = j is Map && j['truncated'] == true;
    final top = per.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final rows = <LRow>[
      LRow('عدد الملفات', used: files.toDouble(), limit: 20000,
          note: truncated ? 'الرقم ناقص: الشجرة كبيرة جداً فاقتطعها GitHub' : 'من ${Store.acOwner}/${Store.acRepo} وهو ما يبني منه Pages'),
      LRow('الحجم الكلي', used: bytes / 1048576, unit: 'MB'),
      LRow('أكبر ملف', used: biggest / 1048576, limit: 25, unit: 'MB', note: biggestName),
      for (final e in top.take(3)) LRow('أكثر الألعاب ملفات: ${e.key}', used: e.value.toDouble(), unit: 'ملف'),
    ];
    return LCard('st', 'ملفات الموقع المنشور', truncated ? LState.warn : _worst(rows), rows: rows,
        hint: 'يُعدّ كل ملف في المستودع بما فيه مجلدات الأدوات، لأن Pages ينشر المستودع كما هو.');
  }

  // ── Cloudinary ──
  static Future<LCard> cloudinary() async {
    if (!Store.hasCloudinary) return _off('cl', 'Cloudinary', 'أدخل Cloud name والمفاتيح في الإعدادات.');
    final auth = base64Encode(utf8.encode('${Store.clKey}:${Store.clSecret}'));
    final r = await http
        .get(Uri.parse('https://api.cloudinary.com/v1_1/${Store.clCloud}/usage'), headers: {'Authorization': 'Basic $auth'})
        .timeout(_t);
    final j = _json(r, 'Cloudinary');
    if (j is! Map) throw Exception('Cloudinary: ردّ غير مفهوم');
    final rows = <LRow>[];
    final cr = j['credits'];
    if (cr is Map) {
      final usage = _n(cr['usage']);
      var limit = _n(cr['limit']);
      final pct = _n(cr['used_percent']);
      if (limit <= 0 && pct > 0) limit = usage * 100 / pct;
      rows.add(LRow('الكريديت', used: usage, limit: limit > 0 ? limit : null, unit: 'كريديت',
          note: pct > 0 ? '${pct.toStringAsFixed(1)}%' : ''));
    }
    Map? m(String k) => j[k] is Map ? j[k] as Map : null;
    final st = m('storage'), bw = m('bandwidth'), tr = m('transformations');
    if (st != null) rows.add(LRow('التخزين', used: _mb(st['usage']), unit: 'MB', note: _credit(st)));
    if (bw != null) rows.add(LRow('النطاق الترددي', used: _mb(bw['usage']), unit: 'MB', note: _credit(bw)));
    if (tr != null) rows.add(LRow('التحويلات', used: _n(tr['usage']), note: _credit(tr)));
    if (rows.isEmpty) throw Exception('Cloudinary: لا أرقام في الردّ');
    return LCard('cl', 'Cloudinary', _worst(rows),
        summary: j['plan'] != null ? 'الخطة: ${j['plan']}' : '', rows: rows,
        hint: 'الخط الحالي لا يحتاج Cloudinary في النشر؛ ما يظهر هنا هو الاستهلاك المتراكم فقط.');
  }

  static String _credit(Map m) => m['credits_usage'] != null ? '${_n(m['credits_usage']).toStringAsFixed(2)} كريديت' : '';

  // ── Render ──
  static Future<LCard> render() async {
    final rows = <LRow>[];
    var state = LState.ok;
    var summary = '';
    var hint = '';
    // ساعات التشغيل الفعلية يقيسها الخادم نفسه (GET /usage)
    var hasMeasured = false;
    if (Store.statsUrl.trim().isNotEmpty && Store.statsToken.isNotEmpty) {
      try {
        final b = Store.statsUrl.trim().replaceAll(RegExp(r'/+$'), '');
        final r = await http
            .get(Uri.parse('$b/usage'), headers: {'Authorization': 'Bearer ${Store.statsToken}'})
            .timeout(const Duration(seconds: 70));
        if (r.statusCode == 200) {
          final j = jsonDecode(utf8.decode(r.bodyBytes));
          if (j is Map && j['hours'] != null) {
            hasMeasured = true;
            rows.add(LRow('ساعات هذه الخدمة هذا الشهر (فعلي)', used: _n(j['hours']), limit: _n(j['limit']) > 0 ? _n(j['limit']) : 750,
                unit: 'ساعة', note: 'قياس الخدمة نفسها · ${_n(j['starts']).toInt()} تشغيل · لا يشمل خدمات أخرى'));
          }
        }
      } catch (_) {}
    }
    if (Store.rdKey.isNotEmpty && Store.rdService.isNotEmpty) {
      final h = {'Authorization': 'Bearer ${Store.rdKey}', 'Accept': 'application/json'};
      final s = _json(await http.get(Uri.parse('https://api.render.com/v1/services/${Store.rdService}'), headers: h).timeout(_t), 'Render');
      final suspended = s is Map && '${s['suspended']}' == 'suspended';
      final plan = (s is Map && s['serviceDetails'] is Map) ? '${s['serviceDetails']['plan']}' : '';
      summary = '${s is Map ? s['name'] : ''}${plan.isNotEmpty && plan != 'null' ? ' · خطة $plan' : ''}${suspended ? ' · موقوفة' : ''}';
      if (suspended) state = LState.bad;
      try {
        final d = _json(await http.get(Uri.parse('https://api.render.com/v1/services/${Store.rdService}/deploys?limit=1'), headers: h).timeout(_t), 'Render');
        if (d is List && d.isNotEmpty && d.first is Map) {
          final dep = (d.first['deploy'] is Map) ? d.first['deploy'] as Map : d.first as Map;
          rows.add(LRow('آخر نشر', note: '${dep['status']} · ${'${dep['createdAt']}'.split('T').first}'));
        }
      } catch (_) {}
      // كم خدمة مجانية شغالة في الحساب (الـ750 ساعة مشتركة بينها)
      try {
        final l = _json(await http.get(Uri.parse('https://api.render.com/v1/services?limit=100'), headers: h).timeout(_t), 'Render');
        final running = <String>[];
        if (l is List) {
          for (final e in l) {
            final sv = (e is Map && e['service'] is Map) ? e['service'] as Map : (e is Map ? e : null);
            if (sv == null) continue;
            final det = sv['serviceDetails'] is Map ? sv['serviceDetails'] as Map : const {};
            final free = '${det['plan']}' == 'free';
            final type = '${sv['type']}';
            if (free && type != 'static_site' && '${sv['suspended']}' != 'suspended') running.add('${sv['name']}');
          }
        }
        rows.add(LRow('خدمات مجانية شغالة في حسابك', used: running.length.toDouble(), unit: 'خدمة',
            note: '${running.join('، ')}${running.length > 1 ? ' · الساعات مشتركة بينها فتُستهلك أسرع' : ''}'));
        if (running.length > 1 && state == LState.ok) state = LState.warn;
      } catch (_) {}
      if (!hasMeasured) {
        final hrs = DateTime.now().toUtc().difference(_monthStart).inMinutes / 60;
        rows.add(LRow('ساعات هذا الشهر (حد أعلى)', used: suspended ? 0 : (hrs > 744 ? 744 : hrs), limit: 750, unit: 'ساعة',
            note: 'تقدير فقط. حدّث السيرفر ليقيس ساعاته الفعلية'));
      }
    } else {
      hint = 'لعرض حالة الخدمة أدخل مفتاح Render ومعرّف الخدمة في الإعدادات. قياس الاستجابة أدناه يعمل بلا مفاتيح.';
    }
    final base = Store.statsUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (base.isNotEmpty) {
      final sw = Stopwatch()..start();
      try {
        final r = await http.get(Uri.parse(base)).timeout(const Duration(seconds: 70));
        final sec = sw.elapsedMilliseconds / 1000;
        final slept = sec > 8;
        if (slept && state == LState.ok) state = LState.warn;
        rows.add(LRow('استجابة خادم الإحصاء',
            note: 'HTTP ${r.statusCode} · ${sec.toStringAsFixed(1)} ث${slept ? ' · كان نائماً (إيقاظ بارد)' : ''}'));
      } catch (e) {
        state = LState.bad;
        rows.add(const LRow('استجابة خادم الإحصاء', note: 'لا يستجيب'));
      }
    } else if (rows.isEmpty) {
      return _off('rd', 'Render', 'أدخل رابط الإحصاء أو مفتاح Render في الإعدادات.');
    }
    return LCard('rd', 'Render', state == LState.ok ? _worst(rows) : state, summary: summary, hint: hint, rows: rows);
  }

  // ── cron-job.org: هل مهمة إبقاء الخادم مستيقظاً تعمل؟ ──
  static Future<LCard> cronJobs() async {
    if (Store.cjKey.isEmpty) {
      return _off('cj', 'cron-job.org', 'أدخل مفتاح API من Console ← Settings في الإعدادات.');
    }
    final r = await http
        .get(Uri.parse('https://api.cron-job.org/jobs'), headers: {'Authorization': 'Bearer ${Store.cjKey}'})
        .timeout(_t);
    final j = _json(r, 'cron-job.org');
    final jobs = (j is Map && j['jobs'] is List) ? j['jobs'] as List : [];
    final host = Uri.tryParse(Store.statsUrl.trim())?.host ?? '';
    final rows = <LRow>[];
    var state = LState.ok;
    var matched = false;
    String ago(Object? unix) {
      final t = _n(unix).toInt();
      if (t <= 0) return '—';
      final d = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(t * 1000));
      return d.inMinutes < 60 ? 'قبل ${d.inMinutes} د' : (d.inHours < 48 ? 'قبل ${d.inHours} س' : 'قبل ${d.inDays} يوم');
    }
    for (final e in jobs) {
      if (e is! Map) continue;
      final url = '${e['url']}';
      final enabled = e['enabled'] == true;
      final st = _n(e['lastStatus']).toInt();
      final mine = host.isNotEmpty && url.contains(host);
      if (mine) matched = true;
      final ok = st == 1;
      if (enabled && st != 0 && !ok) state = LState.bad;
      if (!enabled && mine && state == LState.ok) state = LState.warn;
      final next = _n(e['nextExecution']).toInt();
      rows.add(LRow('${e['title'] ?? url}${mine ? ' (خادم الإحصاء)' : ''}',
          note: '${enabled ? (st == 0 ? 'لم تُنفَّذ بعد' : (ok ? 'تعمل' : 'فشل آخر تنفيذ (رمز $st)')) : 'متوقفة'}'
              ' · آخر تنفيذ ${ago(e['lastExecution'])}'
              '${enabled && next > 0 ? ' · التالي بعد ${((next * 1000 - DateTime.now().millisecondsSinceEpoch) / 60000).round().clamp(0, 99999)} د' : ''}'));
    }
    if (rows.isEmpty) {
      return const LCard('cj', 'cron-job.org', LState.warn, summary: 'لا توجد مهام في الحساب', hint: 'بلا مهمة تنبّه الخادم سينام بعد 15 دقيقة.');
    }
    if (host.isNotEmpty && !matched && state == LState.ok) state = LState.warn;
    return LCard('cj', 'cron-job.org', state,
        summary: host.isNotEmpty && !matched ? 'لا مهمة تشير إلى $host' : '',
        rows: rows,
        hint: 'رمز الحالة: 1 = نجاح. غيره يعني فشل الاتصال أو الاستجابة.');
  }

  // ── ما يراه اللاعبون ──
  static Future<LCard> probes() async {
    if (Store.ghOwner.isEmpty || Store.ghRepo.isEmpty) return _off('rw', 'قراءة اللاعبين للبيانات', 'أدخل مستودع البيانات في الإعدادات.');
    final u = Uri.https('raw.githubusercontent.com',
        '/${Store.ghOwner}/${Store.ghRepo}/refs/heads/${Store.ghBranch}/version.json');
    final sw = Stopwatch()..start();
    final r = await http.get(u).timeout(_t);
    final ms = sw.elapsedMilliseconds;
    final state = r.statusCode == 429 ? LState.bad : (r.statusCode >= 400 ? LState.warn : LState.ok);
    return LCard('rw', 'قراءة اللاعبين للبيانات', state,
        summary: r.statusCode == 429 ? 'GitHub يحدّ الطلبات الآن (429)' : '',
        rows: [LRow('raw.githubusercontent.com', note: 'HTTP ${r.statusCode} · $ms ms')],
        hint: 'هذا ما يقرأه تطبيق اللاعبين. فحصٌ من هاتفك فقط؛ حدّ المستخدمين المتشاركين في IP واحد لا يظهر هنا.');
  }

  // ── الإعلانات: غير متاحة هنا ──
  static LCard ads() => const LCard('ads', 'الإعلانات (AdMob / HilltopAds)', LState.off,
      summary: 'غير متاحة داخل التطبيق',
      hint: 'AdMob يحتاج تسجيل OAuth تتعذر إدارته من الهاتف وحده، وHilltopAds لم أجد له واجهة للناشرين. اعرضهما من لوحتيهما.');
}
