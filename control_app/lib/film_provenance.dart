import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'store.dart';

/// فحص «المصدر الأصلي» للفيلم من جهتين (الجهة الأولى: الرخصة المكتوبة على المصدر، تفحصها LicenseDetector):
///  • مؤشرات نصية محلية (مسلسل/حلقة/قناة تلفزيونية/نسخة مسجّلة) — بلا إنترنت.
///  • Wikidata (بلا مفتاح): شركة الإنتاج/الشبكة/الموزّع وحالة حقوق النشر إن وُجدت.
///  • TMDB (اختياري بمفتاح من الإعدادات): شركات الإنتاج والشبكات.
/// الناتج أخضر/أصفر/أحمر. ليس شهادة قانونية: يلتقط الأخطاء الفادحة فقط (مثل مسلسل تجاري موسوم CC0).
enum ProvLevel { green, yellow, red }

class ProvMatch {
  final String source; // wikidata | tmdb
  final String title;
  final String year;
  final List<String> companies;
  final String status; // حالة حقوق النشر كما في Wikidata إن وُجدت
  final String url;
  const ProvMatch({required this.source, required this.title, required this.year, required this.companies, this.status = '', this.url = ''});
}

class ProvResult {
  final ProvLevel level;
  final List<String> reasons;
  final List<ProvMatch> matches;
  const ProvResult(this.level, this.reasons, this.matches);
}

class Provenance {
  Provenance._();
  static const _ua = 'KhayalControl/1.0 (film license check)';
  static const _timeout = Duration(seconds: 15);

  /// جهات إنتاج معروفة بأنها حرة/عامة. عدّل القائمة حسب الحاجة.
  static const freeProducers = [
    'blender foundation', 'blender institute', 'blender studio', 'nasa', 'national aeronautics',
    'library of congress', 'national archives', 'wikimedia',
  ];

  static const _declaredStrong = {'CC0-1.0', 'CC0', 'PUBLIC-DOMAIN'};

  static final List<MapEntry<String, RegExp>> _flagRules = [
    MapEntry('مسلسل/حلقة تلفزيونية',
        RegExp(r'\btv series\b|\bepisode\b|\bseason \d|\bs\d{1,2}e\d{1,2}\b|\bsitcom\b|حلقة|مسلسل', caseSensitive: false)),
    MapEntry(
        'شبكة أو استوديو تجاري',
        RegExp(
            r'disney|nickelodeon|cartoon network|\bhbo\b|netflix|\bpbs\b|\bbbc\b|\bnbc\b|\bcbs\b|\bmtv\b|warner bros|universal pictures|paramount|20th century|sony pictures|pixar|dreamworks|marvel',
            caseSensitive: false)),
    MapEntry('تسجيل/نسخة منزوعة من مصدر تجاري',
        RegExp(r'\brip\b|webrip|web-dl|bluray|blu-ray|dvdrip|hdtv|recorded (off|from)|off[- ]air|vhs|\brare\b|\bmock\b|full movie', caseSensitive: false)),
  ];

  /// مؤشرات محلية فورية من نص العنوان والوصف.
  static List<String> localFlags(String text) {
    final out = <String>[];
    for (final r in _flagRules) {
      if (r.value.hasMatch(text)) out.add(r.key);
    }
    return out;
  }

  static String _norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9؀-ۿ]'), '');

  static bool _similar(String a, String b) {
    final x = _norm(a), y = _norm(b);
    if (x.length < 3 || y.length < 3) return false;
    return x == y || x.contains(y) || y.contains(x);
  }

  /// صيغ بحث من العنوان: كامل منظَّف + ما قبل « on » / « - ».
  static List<String> searchQueries(String title) => _queries(title);

  static bool similar(String a, String b) => _similar(a, b);

  static Future<Map<String, dynamic>> getJson(Uri u) => _getJson(u);

  static List<String> _queries(String title) {
    var t = title.replaceAll(RegExp(r'\(.*?\)'), ' ').replaceAll(RegExp(r'\[.*?\]'), ' ');
    t = t.replaceAll(RegExp(r'\btv series\b', caseSensitive: false), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    final out = <String>[];
    void add(String s) {
      s = s.trim();
      if (s.length >= 3 && !out.contains(s)) out.add(s);
    }

    add(t);
    for (final sep in [' - ', ' on ']) {
      final i = t.toLowerCase().indexOf(sep);
      if (i > 2) add(t.substring(0, i));
    }
    return out.take(3).toList();
  }

  static int? _year(String s) {
    final m = RegExp(r'(\d{4})').firstMatch(s);
    return m == null ? null : int.tryParse(m.group(1)!);
  }

  static Future<Map<String, dynamic>> _getJson(Uri u) async {
    final r = await http.get(u, headers: {'User-Agent': _ua, 'Accept': 'application/json'}).timeout(_timeout);
    if (r.statusCode != 200) throw 'HTTP ${r.statusCode}';
    final j = jsonDecode(utf8.decode(r.bodyBytes));
    return j is Map<String, dynamic> ? j : <String, dynamic>{};
  }

  // ───────────── Wikidata ─────────────
  static Future<List<ProvMatch>> _wikidata(String title, String year) async {
    final wantYear = _year(year);
    final ids = <String>[];
    for (final q in _queries(title)) {
      final j = await _getJson(Uri.https('www.wikidata.org', '/w/api.php', {
        'action': 'wbsearchentities', 'search': q, 'language': 'en', 'uselang': 'en', 'type': 'item', 'limit': '8', 'format': 'json',
      }));
      for (final e in (j['search'] is List ? j['search'] as List : [])) {
        final id = e is Map ? '${e['id']}' : '';
        if (id.startsWith('Q') && !ids.contains(id)) ids.add(id);
      }
    }
    if (ids.isEmpty) return [];
    final ents = await _getJson(Uri.https('www.wikidata.org', '/w/api.php', {
      'action': 'wbgetentities', 'ids': ids.take(20).join('|'), 'props': 'claims|labels', 'languages': 'en', 'format': 'json',
    }));
    final entities = ents['entities'] is Map ? ents['entities'] as Map : {};

    List<String> qids(Map claims, String prop) {
      final out = <String>[];
      final l = claims[prop];
      if (l is List) {
        for (final c in l) {
          try {
            final v = c['mainsnak']['datavalue']['value'];
            if (v is Map && v['id'] != null) out.add('${v['id']}');
          } catch (_) {}
        }
      }
      return out;
    }

    String? firstTime(Map claims, String prop) {
      final l = claims[prop];
      if (l is List && l.isNotEmpty) {
        try {
          return '${l.first['mainsnak']['datavalue']['value']['time']}';
        } catch (_) {}
      }
      return null;
    }

    final rows = <Map<String, dynamic>>[];
    final needLabels = <String>{};
    for (final id in ids) {
      final e = entities[id];
      if (e is! Map) continue;
      final claims = e['claims'] is Map ? e['claims'] as Map : {};
      final label = (e['labels'] is Map && e['labels']['en'] is Map) ? '${e['labels']['en']['value']}' : '';
      if (label.isEmpty || !_queries(title).any((q) => _similar(label, q))) continue;
      final companies = [...qids(claims, 'P272'), ...qids(claims, 'P449'), ...qids(claims, 'P750')];
      final statuses = qids(claims, 'P6216');
      final licenses = qids(claims, 'P275');
      final isWork = claims.containsKey('P345') || companies.isNotEmpty || statuses.isNotEmpty; // P345 = IMDb ID
      if (!isWork) continue;
      final t = firstTime(claims, 'P577') ?? firstTime(claims, 'P580');
      final y = t == null ? null : _year(t);
      if (wantYear != null && y != null && (wantYear - y).abs() > 2) continue;
      rows.add({'id': id, 'label': label, 'year': y, 'companies': companies, 'statuses': statuses, 'licenses': licenses});
      needLabels..addAll(companies)..addAll(statuses)..addAll(licenses);
    }
    if (rows.isEmpty) return [];
    final labels = <String, String>{};
    if (needLabels.isNotEmpty) {
      final l = await _getJson(Uri.https('www.wikidata.org', '/w/api.php', {
        'action': 'wbgetentities', 'ids': needLabels.take(45).join('|'), 'props': 'labels', 'languages': 'en', 'format': 'json',
      }));
      final le = l['entities'] is Map ? l['entities'] as Map : {};
      le.forEach((k, v) {
        try {
          labels['$k'] = '${v['labels']['en']['value']}';
        } catch (_) {}
      });
    }
    String lb(String id) => labels[id] ?? id;
    return [
      for (final r in rows.take(3))
        ProvMatch(
          source: 'wikidata',
          title: r['label'] as String,
          year: r['year'] == null ? '' : '${r['year']}',
          companies: [for (final c in (r['companies'] as List<String>)) lb(c)],
          status: [for (final s in (r['statuses'] as List<String>)) lb(s), for (final s in (r['licenses'] as List<String>)) lb(s)].join('، '),
          url: 'https://www.wikidata.org/wiki/${r['id']}',
        )
    ];
  }

  // ───────────── TMDB (اختياري) ─────────────
  static Future<List<ProvMatch>> _tmdb(String title, String year, String key) async {
    final wantYear = _year(year);
    final out = <ProvMatch>[];
    final seen = <String>{};
    for (final q in _queries(title)) {
      final j = await _getJson(Uri.https('api.themoviedb.org', '/3/search/multi', {'api_key': key, 'query': q, 'include_adult': 'false'}));
      for (final r in (j['results'] is List ? j['results'] as List : [])) {
        if (r is! Map) continue;
        final type = '${r['media_type']}';
        if (type != 'movie' && type != 'tv') continue;
        final name = '${r['title'] ?? r['name'] ?? ''}';
        if (!_queries(title).any((x) => _similar(name, x))) continue;
        final y = _year('${r['release_date'] ?? r['first_air_date'] ?? ''}');
        if (wantYear != null && y != null && (wantYear - y).abs() > 2) continue;
        final id = '$type/${r['id']}';
        if (!seen.add(id) || out.length >= 3) continue;
        final d = await _getJson(Uri.https('api.themoviedb.org', '/3/$id', {'api_key': key}));
        final cos = <String>[
          for (final c in (d['production_companies'] is List ? d['production_companies'] as List : [])) if (c is Map) '${c['name']}',
          for (final c in (d['networks'] is List ? d['networks'] as List : [])) if (c is Map) '${c['name']}',
        ];
        out.add(ProvMatch(
          source: 'tmdb',
          title: name,
          year: y == null ? '' : '$y',
          companies: cos,
          url: 'https://www.themoviedb.org/$id',
        ));
      }
      if (out.isNotEmpty) break;
    }
    return out;
  }

  static bool _isFree(String company) => freeProducers.any((f) => company.toLowerCase().contains(f));

  /// الحكم (دالة نقية). declared = الرخصة المصرَّح بها (id).
  static ProvResult judge({required String declared, required String year, required String text, required List<ProvMatch> matches}) {
    final reasons = <String>[];
    final flags = localFlags(text);
    final y = _year(year);
    final companies = {for (final m in matches) ...m.companies}.toList();
    final commercial = companies.where((c) => !_isFree(c)).toList();
    final freeFound = companies.any(_isFree);
    final statusText = matches.map((m) => m.status.toLowerCase()).join(' ');
    final pdStatus = statusText.contains('public domain');
    final copyrighted = statusText.contains('copyrighted');
    final strong = _declaredStrong.contains(declared.toUpperCase());

    if (flags.isNotEmpty) reasons.add('مؤشرات نصية: ${flags.join('، ')}');
    if (companies.isNotEmpty) reasons.add('الإنتاج/البث: ${companies.take(5).join('، ')}');
    if (statusText.trim().isNotEmpty) reasons.add('حالة الحقوق في Wikidata: ${matches.map((m) => m.status).where((s) => s.isNotEmpty).join('؛ ')}');

    ProvLevel level = ProvLevel.yellow;
    if (freeFound && commercial.isEmpty) {
      level = ProvLevel.green;
      reasons.add('✓ المنتج جهة حرة معروفة.');
    } else if (pdStatus && !copyrighted) {
      level = ProvLevel.green;
      reasons.add('✓ Wikidata تذكر أن العمل ملكية عامة.');
    } else if (strong && !pdStatus && (commercial.isNotEmpty || copyrighted)) {
      level = ProvLevel.red;
      reasons.add('✗ مصرَّح بـ $declared لكن العمل من إنتاج/بث جهة تجارية أو محمي بحقوق النشر؛ لا يملك التنازل عنه إلا المالك.');
    } else if (strong && flags.isNotEmpty && (y == null || y > 1930)) {
      level = ProvLevel.red;
      reasons.add('✗ مصرَّح بـ $declared بينما النص يدل على بث/مسلسل/نسخة تجارية لعمل بعد 1930.');
    } else if (matches.isEmpty) {
      reasons.add('لم أجد العمل في Wikidata${Store.tmdbKey.isEmpty ? ' (وTMDB غير مفعّل)' : ' أو TMDB'}: راجع المصدر يدوياً.');
      if (strong && y != null && y > 1930) reasons.add('⚠️ ملكية عامة/CC0 لعمل بعد 1930 تحتاج دليلاً (نشر حكومي أو تنازل صريح من المالك).');
    } else if (!strong && commercial.isNotEmpty) {
      reasons.add('⚠️ جهة تجارية: تأكد أن المالك نفسه هو من نشره برخصة CC من موقعه الرسمي.');
    } else {
      reasons.add('لا دليل قاطع: راجع صفحة المصدر.');
    }
    if (strong && y != null && y <= 1930 && level != ProvLevel.red) {
      reasons.add('ℹ️ نُشر قبل 1931: يُعتبر ملكية عامة في أمريكا فقط (القاعدة تختلف بين الدول).');
    }
    return ProvResult(level, reasons, matches);
  }

  static String _norm(String t) => t.toLowerCase().replaceAll(RegExp(r'[^a-z0-9\u0600-\u06ff]+'), ' ').trim();

  /// تراخيص حرة مقبولة كما تكتبها ويكيميديا كومنز.
  static final _freeCommons = RegExp(r'^(cc0|public domain|pd|cc by(-sa)? \d|cc-by(-sa)?-\d|cc-zero)', caseSensitive: false);

  /// مصدر مستقل 1: ويكيميديا كومنز (يراجعها متطوعون ويوثّقون الرخصة). يرجع (رخصة، رابط) إن تطابق العنوان.
  static Future<MapEntry<String, String>?> _commons(String title) async {
    final q = Uri.https('commons.wikimedia.org', '/w/api.php', {
      'action': 'query', 'generator': 'search', 'gsrsearch': '$title filetype:video', 'gsrnamespace': '6',
      'gsrlimit': '5', 'prop': 'imageinfo', 'iiprop': 'extmetadata', 'format': 'json', 'origin': '*',
    });
    final r = await http.get(q, headers: const {'User-Agent': _ua}).timeout(_timeout);
    if (r.statusCode != 200) throw Exception('Commons ${r.statusCode}');
    final j = jsonDecode(utf8.decode(r.bodyBytes));
    final pages = (j is Map && j['query'] is Map) ? (j['query']['pages'] as Map?) : null;
    if (pages == null) return null;
    final nt = _norm(title);
    if (nt.length < 4) return null;
    for (final p in pages.values) {
      if (p is! Map) continue;
      final pt = _norm('${p['title'] ?? ''}'.replaceFirst(RegExp(r'^File:'), '').replaceAll(RegExp(r'\.\w{2,4}$'), ''));
      if (!(pt == nt || pt.startsWith(nt) || nt.startsWith(pt))) continue;
      final ii = p['imageinfo'];
      if (ii is List && ii.isNotEmpty && ii.first is Map) {
        final em = (ii.first as Map)['extmetadata'];
        final lic = em is Map && em['LicenseShortName'] is Map ? '${em['LicenseShortName']['value'] ?? ''}' : '';
        if (lic.isNotEmpty) return MapEntry(lic, 'https://commons.wikimedia.org/wiki/${Uri.encodeComponent('${p['title']}')}');
      }
    }
    return null;
  }

  /// مصدر 2: بيانات archive.org نفسها (المجموعة، الرافع، الإخفاء). رخصتها يصرّح بها الرافع، لذا لا تُعدّ دليلاً مستقلاً
  /// إلا في مجموعات يديرها الأرشيف أو جهات رسمية معروفة.
  static Future<Map<String, dynamic>?> _archive(String id) async {
    final r = await http.get(Uri.https('archive.org', '/metadata/$id'), headers: const {'User-Agent': _ua}).timeout(_timeout);
    if (r.statusCode != 200) throw Exception('archive.org ${r.statusCode}');
    final j = jsonDecode(utf8.decode(r.bodyBytes));
    if (j is! Map) return null;
    return {...?(j['metadata'] as Map?)?.cast<String, dynamic>(), '_dark': j['is_dark'] == true};
  }

  static List<String> _list(dynamic v) => v is List ? [for (final e in v) '$e'] : (v == null ? [] : ['$v']);

  static Future<ProvResult> check({required String title, required String year, required String declared, String extraText = '', String archiveId = ''}) async {
    final matches = <ProvMatch>[];
    final notes = <String>[];
    final extra = <String>[];
    var forceRed = false;
    var independent = false; // دليل مستقل عن رافع المادة

    final futures = <Future<void>>[];
    futures.add(() async {
      try {
        matches.addAll(await _wikidata(title, year));
      } catch (e) {
        notes.add('تعذّر Wikidata: $e');
      }
    }());
    final key = Store.tmdbKey.trim();
    if (key.isNotEmpty) {
      futures.add(() async {
        try {
          matches.addAll(await _tmdb(title, year, key));
        } catch (e) {
          notes.add('تعذّر TMDB: $e');
        }
      }());
    }
    futures.add(() async {
      try {
        final c = await _commons(title);
        if (c == null) {
          extra.add('ويكيميديا كومنز: لا مادة بنفس العنوان.');
        } else if (_freeCommons.hasMatch(c.key.trim())) {
          independent = true;
          extra.add('✓ ويكيميديا كومنز توثّق الرخصة «${c.key}» لمادة بنفس العنوان: ${c.value}');
        } else {
          extra.add('⚠️ ويكيميديا كومنز تذكر الرخصة «${c.key}» (ليست حرة): ${c.value}');
        }
      } catch (e) {
        notes.add('تعذّر Commons: $e');
      }
    }());
    if (archiveId.isNotEmpty) {
      futures.add(() async {
        try {
          final m = await _archive(archiveId);
          if (m == null) return;
          if (m['_dark'] == true) {
            forceRed = true;
            extra.add('✗ المادة مُخفاة (dark) في archive.org: سُحبت غالباً لشكوى حقوق أو مخالفة.');
          }
          final cols = _list(m['collection']).map((e) => e.toLowerCase()).toList();
          final uploader = _list(m['uploader']).join(' ');
          final trusted = cols.any((c) => RegExp(r'prelinger|nasa|library_of_congress|nationalarchives|us_government|usgovernment|feature_films|silent_films|publicdomainmovies|classic_cartoons|classic_tv').hasMatch(c));
          final community = cols.any((c) => c == 'opensource_movies' || c == 'community' || c.startsWith('opensource'));
          final lic = _list(m['licenseurl']).join(' ');
          if (trusted) {
            independent = true;
            extra.add('✓ المجموعة في الأرشيف منتقاة: ${cols.take(3).join('، ')}');
          } else if (community) {
            extra.add('⚠️ المادة من رفع مجتمعي (${uploader.isEmpty ? 'مجهول' : uploader}) والرخصة المكتوبة هي ما صرّح به الرافع، ولم يراجعها الأرشيف.');
          }
          if (lic.isEmpty) extra.add('⚠️ الأرشيف لا يذكر رخصة لهذه المادة.');
          final possible = _list(m['possible-copyright-status']).join(' ');
          if (possible.isNotEmpty) extra.add('حالة الحقوق المسجّلة في الأرشيف: $possible');
          extra.add('آخر تحديث للمادة في الأرشيف: ${_list(m['updatedate']).isNotEmpty ? _list(m['updatedate']).first : (_list(m['publicdate']).isNotEmpty ? _list(m['publicdate']).first : 'غير معروف')}');
        } catch (e) {
          notes.add('تعذّر فحص archive.org: $e');
        }
      }());
    }
    await Future.wait(futures);

    final r = judge(declared: declared, year: year, text: '$title $extraText', matches: matches);
    var level = r.level;
    final reasons = [...r.reasons, ...extra];
    if (forceRed) level = ProvLevel.red;
    final strong = _declaredStrong.contains(declared.toUpperCase());
    if (level == ProvLevel.green && !independent && strong && !r.reasons.any((s) => s.startsWith('✓'))) level = ProvLevel.yellow;
    if (level == ProvLevel.yellow && independent && declared.isNotEmpty && r.matches.every((m) => m.companies.every(_isFree))) {
      level = ProvLevel.green;
      reasons.add('✓ دليل مستقل يؤكد الرخصة ولا جهة تجارية.');
    }
    reasons.add('فُحص: ${DateTime.now().toIso8601String().substring(0, 10)} (Wikidata، TMDB، Commons، archive.org). القرار القانوني يظل لك.');
    return ProvResult(level, [...reasons, ...notes], r.matches);
  }
}

/// بيانات مقترحة للفيلم من TMDB (بمفتاح) أو Wikidata (أسماء فقط). كلها مقترحات يراجعها المستخدم.
class FilmMeta {
  final String titleAr, titleEn, year, overviewAr, source;
  final int minutes;
  final List<String> tags; // من التصنيفات الخمسة: drama, comedy, scifi, animation, documentary
  final bool isTv;
  const FilmMeta({this.titleAr = '', this.titleEn = '', this.year = '', this.overviewAr = '', this.source = '', this.minutes = 0, this.tags = const [], this.isTv = false});
  bool get isEmpty => titleAr.isEmpty && titleEn.isEmpty && overviewAr.isEmpty && minutes == 0 && tags.isEmpty;
}

class FilmMetaLookup {
  FilmMetaLookup._();
  static const _genreTag = {18: 'drama', 35: 'comedy', 878: 'scifi', 10765: 'scifi', 16: 'animation', 99: 'documentary'};

  /// يبحث ويرجع أول نتيجة مطابقة، أو null. TMDB أولاً (إن وُجد المفتاح) ثم Wikidata للأسماء.
  static Future<FilmMeta?> lookup({required String title, required String year}) async {
    final key = Store.tmdbKey.trim();
    final wantYear = int.tryParse(RegExp(r'\d{4}').firstMatch(year)?.group(0) ?? '');
    final qs = Provenance.searchQueries(title);
    if (key.isNotEmpty) {
      for (final q in qs) {
        final j = await Provenance.getJson(Uri.https('api.themoviedb.org', '/3/search/multi',
            {'api_key': key, 'query': q, 'include_adult': 'false', 'language': 'en-US'}));
        for (final r in (j['results'] is List ? j['results'] as List : [])) {
          if (r is! Map) continue;
          final type = '${r['media_type']}';
          if (type != 'movie' && type != 'tv') continue;
          final name = '${r['title'] ?? r['name'] ?? ''}';
          if (!qs.any((x) => Provenance.similar(name, x))) continue;
          final yy = int.tryParse(RegExp(r'\d{4}').firstMatch('${r['release_date'] ?? r['first_air_date'] ?? ''}')?.group(0) ?? '');
          if (wantYear != null && yy != null && (wantYear - yy).abs() > 2) continue;
          final d = await Provenance.getJson(Uri.https('api.themoviedb.org', '/3/$type/${r['id']}', {'api_key': key, 'language': 'ar'}));
          var minutes = int.tryParse('${d['runtime'] ?? 0}') ?? 0;
          if (minutes == 0 && d['episode_run_time'] is List && (d['episode_run_time'] as List).isNotEmpty) {
            minutes = int.tryParse('${(d['episode_run_time'] as List).first}') ?? 0;
          }
          final tags = <String>{};
          for (final g in (r['genre_ids'] is List ? r['genre_ids'] as List : [])) {
            final tag = _genreTag[int.tryParse('$g')];
            if (tag != null) tags.add(tag);
          }
          final ar = '${d['title'] ?? d['name'] ?? ''}';
          return FilmMeta(
            titleAr: ar == name ? '' : ar,
            titleEn: name,
            year: yy == null ? '' : '$yy',
            overviewAr: '${d['overview'] ?? ''}'.trim(),
            minutes: minutes,
            tags: tags.toList(),
            source: 'TMDB',
            isTv: type == 'tv',
          );
        }
      }
    }
    // Wikidata: أسماء فقط
    for (final q in qs) {
      final s = await Provenance.getJson(Uri.https('www.wikidata.org', '/w/api.php',
          {'action': 'wbsearchentities', 'search': q, 'language': 'en', 'uselang': 'en', 'type': 'item', 'limit': '6', 'format': 'json'}));
      final ids = [for (final e in (s['search'] is List ? s['search'] as List : [])) if (e is Map && '${e['id']}'.startsWith('Q')) '${e['id']}'];
      if (ids.isEmpty) continue;
      final ents = await Provenance.getJson(Uri.https('www.wikidata.org', '/w/api.php',
          {'action': 'wbgetentities', 'ids': ids.join('|'), 'props': 'labels|claims', 'languages': 'ar|en', 'format': 'json'}));
      final em = ents['entities'] is Map ? ents['entities'] as Map : {};
      for (final id in ids) {
        final e = em[id];
        if (e is! Map) continue;
        final claims = e['claims'] is Map ? e['claims'] as Map : {};
        if (!(claims.containsKey('P345') || claims.containsKey('P272') || claims.containsKey('P449') || claims.containsKey('P577'))) continue;
        final labels = e['labels'] is Map ? e['labels'] as Map : {};
        final en = labels['en'] is Map ? '${labels['en']['value']}' : '';
        final ar = labels['ar'] is Map ? '${labels['ar']['value']}' : '';
        if (en.isEmpty || !qs.any((x) => Provenance.similar(en, x))) continue;
        return FilmMeta(titleAr: ar, titleEn: en, source: 'Wikidata');
      }
    }
    return null;
  }
}

/// بطاقة نتيجة الفحص.
Widget provCard(ProvResult r) {
  final c = {ProvLevel.green: const Color(0xFF12482B), ProvLevel.yellow: const Color(0xFF5A4A10), ProvLevel.red: const Color(0xFF5A1717)}[r.level]!;
  final t = {ProvLevel.green: '🟢 فحص المصدر: سليم ظاهرياً', ProvLevel.yellow: '🟡 فحص المصدر: يحتاج مراجعة يدوية', ProvLevel.red: '🔴 فحص المصدر: خطر حقوق نشر'}[r.level]!;
  return Card(
    color: c,
    margin: const EdgeInsets.only(top: 8),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(t, style: const TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        for (final s in r.reasons) Padding(padding: const EdgeInsets.only(bottom: 3), child: Text(s, style: const TextStyle(fontSize: 13))),
        for (final m in r.matches)
          Text('• ${m.source}: ${m.title}${m.year.isEmpty ? '' : ' (${m.year})'}  ${m.url}',
              style: const TextStyle(fontSize: 11.5, color: Colors.white70)),
        const SizedBox(height: 4),
        const Text('ليس رأياً قانونياً: يلتقط الأخطاء الفادحة فقط.', style: TextStyle(fontSize: 11, color: Colors.white54)),
      ]),
    ),
  );
}
