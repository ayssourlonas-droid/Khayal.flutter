import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'actions_api.dart';
import 'film_consts.dart';
import 'film_editor_screen.dart';
import 'film_provenance.dart';
import 'github.dart';
import 'image_field.dart';
import 'license_detect.dart';
import 'license_policy.dart';
import 'theme.dart';
import 'ui.dart';

/// صف مسار (صوت أو ترجمة): لغة + عنوان اختياري + رابط https.
class _TrackRow {
  String lang;
  final title = TextEditingController();
  final url = TextEditingController();
  _TrackRow(this.lang);
  void dispose() {
    title.dispose();
    url.dispose();
  }
}

/// حلقة من مسلسل: موسم + رقم + اسم + رابط + مدة + مساراتها المنفصلة.
class _EpRow {
  final season = TextEditingController(text: '1');
  final number = TextEditingController();
  final titleAr = TextEditingController();
  final video = TextEditingController();
  final minutes = TextEditingController();
  final List<_TrackRow> audios = [];
  final List<_TrackRow> subs = [];
  Map<String, dynamic> orig = {};
  void dispose() {
    for (final c in [season, number, titleAr, video, minutes]) {
      c.dispose();
    }
    for (final r in [...audios, ...subs]) {
      r.dispose();
    }
  }
}

/// إضافة/تعديل فيلم. الفيديو يُرفع مرة واحدة بلا صوت، والأصوات والترجمات مسارات منفصلة لتوفير المساحة.
class FilmFormScreen extends StatefulWidget {
  final Map<String, dynamic>? item;
  /// سجل أولي من البحث: يملأ النموذج لكنه يبقى «فيلماً جديداً».
  final Map<String, dynamic>? prefill;
  const FilmFormScreen({super.key, this.item, this.prefill});
  @override
  State<FilmFormScreen> createState() => _FilmFormScreenState();
}

class _FilmFormScreenState extends State<FilmFormScreen> {
  final id = TextEditingController();
  final titleAr = TextEditingController();
  final titleEn = TextEditingController();
  final year = TextEditingController();
  final rating = TextEditingController();
  final minutes = TextEditingController();
  final tags = TextEditingController();
  final desc = TextEditingController();
  final cover = TextEditingController();
  final bg = TextEditingController();
  final video = TextEditingController();
  final credit = TextEditingController();
  final source = TextEditingController();
  final licenseUrl = TextEditingController();
  final licProbe = TextEditingController();
  LicenseDetection? _det;
  String license = allowedFilmLicenses.first;
  final List<_TrackRow> _audios = [];
  final List<_TrackRow> _subs = [];
  ProvResult? _prov;
  bool _provBusy = false;
  bool _series = false;
  bool _fillBusy = false;
  final List<_EpRow> _eps = [];

  Map<String, dynamic> _orig = {};
  bool get _isNew => widget.item == null;
  bool _busy = false;
  String _status = '';

  Map _m(dynamic v) => v is Map ? v : {};

  @override
  void initState() {
    super.initState();
    if (widget.item != null) {
      _fill(widget.item!);
    } else {
      if (widget.prefill != null) _fill(widget.prefill!);
      _nextId();
    }
    // الرخصة والاعتماد تُجلب تلقائياً من archive.org حين يظهر رابطه في المصدر أو الفيديو
    source.addListener(_archSoon);
    video.addListener(_archSoon);
    if (widget.item != null && licenseUrl.text.trim().isEmpty) _archSoon();
  }

  Timer? _archT;
  String _archDone = '';
  bool _archBusy = false;

  /// معرّف المادة في archive.org من رابط المصدر أو الفيديو (أو فيديو أول حلقة).
  String? _archiveId() {
    for (final c in [source.text, video.text, for (final e in _eps) e.video.text]) {
      final m = RegExp(r'archive\.org/(?:details|download|embed|metadata)/([^/?#\s]+)').firstMatch(c);
      if (m != null) return Uri.decodeComponent(m.group(1)!);
    }
    return null;
  }

  void _archSoon() {
    _archT?.cancel();
    _archT = Timer(const Duration(milliseconds: 1200), () => _autoArchive());
  }

  /// يجلب من Internet Archive رابط الرخصة وصانع العمل وصفحة المصدر، ويكشف الرخصة ويضبطها.
  /// تلقائياً مرة واحدة لكل مادة، وإن كان رابط الرخصة فارغاً؛ ويدوياً بالزر في أي وقت.
  Future<bool> _autoArchive({bool manual = false}) async {
    final id = _archiveId();
    if (id == null) {
      if (manual && mounted) toast(context, 'لا يوجد رابط من archive.org في المصدر أو الفيديو', error: true);
      return false;
    }
    if (!manual && (id == _archDone || licenseUrl.text.trim().isNotEmpty)) return false;
    if (_archBusy) return false;
    _archBusy = true;
    try {
      final r = await http
          .get(Uri.https('archive.org', '/metadata/$id'), headers: const {'User-Agent': 'khayal-control/1.0 (film license)'})
          .timeout(const Duration(seconds: 30));
      if (r.statusCode != 200) throw Exception('Internet Archive ${r.statusCode}');
      final j = jsonDecode(utf8.decode(r.bodyBytes));
      final m = j is Map && j['metadata'] is Map ? Map<String, dynamic>.from(j['metadata'] as Map) : <String, dynamic>{};
      String one(dynamic v) => v is List ? (v.isEmpty ? '' : '${v.first}') : '${v ?? ''}';
      final lic = one(m['licenseurl']).trim();
      final creator = one(m['creator']).trim();
      if (!mounted) return false;
      _archDone = id;
      setState(() {
        if (source.text.trim().isEmpty) source.text = 'https://archive.org/details/$id';
        if (credit.text.trim().isEmpty && creator.isNotEmpty) credit.text = creator;
        if (lic.isNotEmpty) {
          licenseUrl.text = lic;
          final d = LicenseDetector.detect(lic);
          _det = d;
          if (d.allowed && d.id != null) license = d.id!;
        }
      });
      if (lic.isEmpty) {
        if (mounted) toast(context, 'الأرشيف لا يذكر رخصة لهذه المادة: راجعها يدوياً', error: true);
        return false;
      }
      if (mounted) toast(context, 'جُلبت الرخصة من الأرشيف، وجارٍ التحقق منها من مصادر أخرى...');
      _checkProv();
      return true;
    } catch (e) {
      if (manual && mounted) toast(context, 'تعذّر جلب الرخصة: $e', error: true);
      return false;
    } finally {
      _archBusy = false;
    }
  }

  @override
  void dispose() {
    _archT?.cancel();
    for (final r in [..._audios, ..._subs]) {
      r.dispose();
    }
    for (final e in _eps) {
      e.dispose();
    }
    super.dispose();
  }

  void _fillTracks(List<_TrackRow> out, dynamic src) {
    if (src is! List) return;
    for (final t in src) {
      final m = _m(t);
      final lang = '${m['lang'] ?? ''}';
      final r = _TrackRow(filmLangs.containsKey(lang) ? lang : filmLangs.keys.first);
      r.title.text = '${m['title'] ?? ''}';
      r.url.text = '${m['url'] ?? ''}';
      out.add(r);
    }
  }

  void _fill(Map<String, dynamic> it) {
    _orig = Map<String, dynamic>.from(it);
    final main = _m(it['main_scene']);
    final d = _m(it['details_scene']);
    id.text = '${it['id'] ?? ''}';
    titleAr.text = '${main['title_ar'] ?? ''}';
    titleEn.text = '${main['title_en'] ?? ''}';
    year.text = '${it['release_year'] ?? ''}';
    final r = main['ext_rating'];
    rating.text = (r == null || r == 0 || r == 0.0) ? '' : '$r';
    minutes.text = '${d['duration_min'] ?? ''}';
    final t = it['category_tags'];
    tags.text = t is List ? t.join(', ') : '';
    desc.text = '${d['description'] ?? ''}';
    cover.text = '${main['poster_url'] ?? ''}';
    bg.text = '${d['background_url'] ?? ''}';
    video.text = '${d['video_url'] ?? ''}';
    credit.text = '${d['credit'] ?? ''}';
    source.text = '${d['source_url'] ?? ''}';
    licenseUrl.text = '${d['license_url'] ?? ''}';
    final lic = '${d['license'] ?? ''}';
    if (allowedFilmLicenses.contains(lic)) license = lic;
    _series = it['type'] == 'series';
    final epsSrc = it['episodes'];
    if (epsSrc is List) {
      for (final x in epsSrc) {
        final m = _m(x);
        final r = _EpRow();
        r.orig = Map<String, dynamic>.from(m);
        r.season.text = '${m['season'] ?? 1}';
        r.number.text = '${m['episode'] ?? ''}';
        r.titleAr.text = '${m['title_ar'] ?? ''}';
        r.video.text = '${m['video_url'] ?? ''}';
        r.minutes.text = '${m['duration_min'] ?? ''}';
        _fillTracks(r.audios, m['audio_tracks']);
        _fillTracks(r.subs, m['subtitle_tracks']);
        _eps.add(r);
      }
    }
    _fillTracks(_audios, d['audio_tracks']);
    // الترجمة القديمة subtitle_url تُعرض كمسار واحد
    _fillTracks(_subs, d['subtitle_tracks']);
    final old = '${d['subtitle_url'] ?? ''}'.trim();
    if (_subs.isEmpty && old.startsWith('https://')) {
      final r = _TrackRow(filmLangs.keys.first);
      r.url.text = old;
      _subs.add(r);
    }
  }

  Future<void> _nextId() async {
    if (id.text.isNotEmpty) return;
    try {
      var max = 0;
      final g = await Github.getJson(filmsFile);
      for (final e in Github.asList(g.data)) {
        final v = int.tryParse('${e['id']}') ?? 0;
        if (v > max) max = v;
      }
      if (mounted && id.text.isEmpty) setState(() => id.text = '${max + 1}');
    } catch (_) {}
  }

  List<Map<String, String>> _tracksOut(List<_TrackRow> rows) => [
        for (final r in rows)
          if (r.url.text.trim().isNotEmpty)
            {'lang': r.lang, if (r.title.text.trim().isNotEmpty) 'title': r.title.text.trim(), 'url': r.url.text.trim()},
      ];

  Map<String, dynamic> _collect() {
    final tagList = tags.text.split(RegExp(r'[,،]')).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    final main = Map<String, dynamic>.from(_m(_orig['main_scene']));
    final d = Map<String, dynamic>.from(_m(_orig['details_scene']));
    main['title_ar'] = titleAr.text.trim();
    main['title_en'] = titleEn.text.trim();
    // التقييم الخارجي (من 10): يملؤه سكربت الجلب تلقائياً، وإن عدّلته هنا صار يدوياً (rating_manual) فلا يلمسه السكربت.
    // تفريغ الخانة يمسح التقييم ويعيده للجلب التلقائي.
    final rv = double.tryParse(rating.text.trim().replaceAll(',', '.'));
    if (rv != null && rv > 0) {
      final r10 = rv.clamp(0, 10).toDouble();
      final old = double.tryParse('${main['ext_rating'] ?? 0}') ?? 0;
      if (r10 != old) {
        final top = double.tryParse('${main['top_rating'] ?? 0}') ?? 0;
        main['ext_rating'] = r10;
        main['top_rating'] = r10 > top ? r10 : top;
        main['rating_manual'] = true;
      }
    } else {
      for (final k in ['ext_rating', 'top_rating', 'rating_src', 'rating_at', 'rating_manual']) {
        main.remove(k);
      }
    }
    main['poster_url'] = cover.text.trim();
    d['description'] = desc.text.trim();
    d['background_url'] = bg.text.trim();
    d['video_url'] = video.text.trim();
    d['duration_min'] = int.tryParse(minutes.text.trim()) ?? 0;
    d['credit'] = credit.text.trim();
    d['license'] = license;
    d['license_url'] = licenseUrl.text.trim();
    d['source_url'] = source.text.trim();
    d['category'] = tagList.isNotEmpty ? tagList.first : '';
    d['audio_tracks'] = _tracksOut(_audios);
    d['subtitle_tracks'] = _tracksOut(_subs);
    d.remove('subtitle_url'); // استُبدل بـ subtitle_tracks
    final out = <String, dynamic>{
      ..._orig,
      'id': int.tryParse(id.text.trim()) ?? 0,
      'release_year': year.text.trim(),
      'category_tags': tagList,
      'main_scene': main,
      'details_scene': d,
    };
    if (_series) {
      out['type'] = 'series';
      out['episodes'] = [
        for (final r in _eps)
          {
            ...r.orig,
            'season': int.tryParse(r.season.text.trim()) ?? 0,
            'episode': int.tryParse(r.number.text.trim()) ?? 0,
            'title_ar': r.titleAr.text.trim(),
            'video_url': r.video.text.trim(),
            'duration_min': int.tryParse(r.minutes.text.trim()) ?? 0,
            'audio_tracks': _tracksOut(r.audios),
            'subtitle_tracks': _tracksOut(r.subs),
          }
      ];
    } else {
      out.remove('type');
      out.remove('episodes');
    }
    return out;
  }

  // ───── المسلسلات ─────
  void _addEp() {
    final r = _EpRow();
    if (_eps.isEmpty) {
      r.number.text = '1';
    } else {
      r.season.text = _eps.last.season.text;
      r.number.text = '${(int.tryParse(_eps.last.number.text) ?? 0) + 1}';
    }
    setState(() => _eps.add(r));
  }

  Future<void> _bulkAdd() async {
    final urls = TextEditingController();
    final season = TextEditingController(text: _eps.isEmpty ? '1' : _eps.last.season.text);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('إضافة عدة حلقات'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: season, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'الموسم')),
            const SizedBox(height: 8),
            TextField(controller: urls, maxLines: 8, decoration: const InputDecoration(labelText: 'رابط لكل سطر (https)')),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('إضافة')),
        ],
      ),
    );
    final s = int.tryParse(season.text.trim()) ?? 1;
    final lines = urls.text.split('\n').map((e) => e.trim()).where((e) => e.startsWith('https://')).toList();
    urls.dispose();
    season.dispose();
    if (ok != true || lines.isEmpty) return;
    var n = 0;
    for (final e in _eps) {
      if ((int.tryParse(e.season.text) ?? 1) == s) {
        final v = int.tryParse(e.number.text) ?? 0;
        if (v > n) n = v;
      }
    }
    setState(() {
      for (final u in lines) {
        final r = _EpRow();
        r.season.text = '$s';
        r.number.text = '${++n}';
        r.video.text = u;
        _eps.add(r);
      }
    });
  }

  Widget _epCard(int i) {
    final r = _eps[i];
    return Card(
      color: Pal.surface,
      margin: const EdgeInsets.only(bottom: 8),
      child: ExpansionTile(
        title: Text('موسم ${r.season.text} • حلقة ${r.number.text}${r.titleAr.text.isEmpty ? '' : ' — ${r.titleAr.text}'}'),
        childrenPadding: const EdgeInsets.all(10),
        children: [
          Row(children: [
            Expanded(child: field(r.season, 'الموسم', type: TextInputType.number)),
            const SizedBox(width: 10),
            Expanded(child: field(r.number, 'الحلقة', type: TextInputType.number)),
            const SizedBox(width: 10),
            Expanded(child: field(r.minutes, 'دقيقة', type: TextInputType.number)),
          ]),
          field(r.titleAr, 'اسم الحلقة'),
          field(r.video, 'رابط الحلقة https://...', type: TextInputType.url),
          _tracksEditor('أصوات الحلقة', Icons.audiotrack, Pal.lime, r.audios, 'رابط الصوت https://...'),
          _tracksEditor('ترجمات الحلقة', Icons.closed_caption, Pal.warn, r.subs, 'رابط الترجمة https://...'),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: _busy ? null : () => _translateDialog(ep: r),
              icon: const Icon(Icons.translate),
              label: const Text('ترجمة آلية لهذه الحلقة'),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () => setState(() => _eps.removeAt(i).dispose()),
              icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
              label: const Text('حذف الحلقة'),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _episodesUi() => [
        sectionHeader('الحلقات (${_eps.length})', Icons.video_library, Pal.ok),
        for (var i = 0; i < _eps.length; i++) _epCard(i),
        Row(children: [
          Expanded(child: OutlinedButton.icon(onPressed: _addEp, icon: const Icon(Icons.add), label: const Text('حلقة'))),
          const SizedBox(width: 8),
          Expanded(child: OutlinedButton.icon(onPressed: _bulkAdd, icon: const Icon(Icons.playlist_add), label: const Text('عدة حلقات'))),
        ]),
        const Padding(
          padding: EdgeInsets.only(top: 6),
          child: Text('الترجمة الآلية لكل حلقة من بطاقتها (احفظ المسلسل أولاً). تُضاف إلى الحلقة المحددة.', style: TextStyle(fontSize: 12, color: Colors.white54)),
        ),
      ];

  // ───── ملء تلقائي من TMDB / Wikidata ─────
  Future<void> _autofill() async {
    final t = titleEn.text.trim().isNotEmpty ? titleEn.text.trim() : titleAr.text.trim();
    if (t.isEmpty) {
      toast(context, 'أدخل اسم العمل بالإنجليزية أولاً', error: true);
      return;
    }
    setState(() => _fillBusy = true);
    FilmMeta? m;
    try {
      m = await FilmMetaLookup.lookup(title: t, year: year.text).timeout(const Duration(seconds: 40));
    } catch (e) {
      if (mounted) toast(context, 'تعذّر البحث: $e', error: true);
    }
    if (!mounted) return;
    setState(() => _fillBusy = false);
    if (m == null || m.isEmpty) {
      toast(context, 'لم أجد نتيجة مطابقة (جرّب الاسم الإنجليزي الدقيق والسنة)');
      return;
    }
    final meta = m;
    final lines = [
      'المصدر: ${meta.source}${meta.isTv ? ' (مسلسل)' : ''}',
      if (meta.titleAr.isNotEmpty) 'الاسم العربي: ${meta.titleAr}',
      if (meta.titleEn.isNotEmpty) 'الاسم الإنجليزي: ${meta.titleEn}',
      if (meta.year.isNotEmpty) 'السنة: ${meta.year}',
      if (meta.minutes > 0) 'المدة: ${meta.minutes} د',
      if (meta.tags.isNotEmpty) 'التصنيفات: ${meta.tags.join(', ')}',
      if (meta.overviewAr.isNotEmpty) 'القصة: ${meta.overviewAr.length > 120 ? '${meta.overviewAr.substring(0, 120)}…' : meta.overviewAr}',
    ];
    final mode = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('بيانات مقترحة'),
        content: SingleChildScrollView(child: Text(lines.join('\n'))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(c, 'empty'), child: const Text('املأ الفارغ فقط')),
          FilledButton(onPressed: () => Navigator.pop(c, 'all'), child: const Text('استبدل الكل')),
        ],
      ),
    );
    if (mode == null || !mounted) return;
    void put(TextEditingController c, String v) {
      if (v.isEmpty) return;
      if (mode == 'all' || c.text.trim().isEmpty) c.text = v;
    }

    setState(() {
      put(titleAr, meta.titleAr);
      put(titleEn, meta.titleEn);
      put(year, meta.year);
      put(desc, meta.overviewAr);
      if (meta.minutes > 0) put(minutes, '${meta.minutes}');
      if (meta.tags.isNotEmpty) put(tags, meta.tags.join(', '));
    });
    if (meta.isTv && !_series) toast(context, 'العمل مسلسل: فعّل «مسلسل» وأضف الحلقات');
  }

  Future<ProvResult?> _runProv() async {
    final t = titleEn.text.trim().isNotEmpty ? titleEn.text.trim() : titleAr.text.trim();
    if (t.isEmpty) return null;
    try {
      return await Provenance.check(
        title: t,
        year: year.text,
        declared: license,
        extraText: '${desc.text} ${credit.text} ${source.text} ${titleAr.text}',
        archiveId: _archiveId() ?? '',
      ).timeout(const Duration(seconds: 45));
    } catch (_) {
      return null;
    }
  }

  Future<void> _checkProv() async {
    setState(() => _provBusy = true);
    final r = await _runProv();
    if (!mounted) return;
    setState(() {
      _prov = r;
      _provBusy = false;
    });
    if (r == null) toast(context, 'أدخل اسم الفيلم أولاً (أو تعذّر الفحص)', error: true);
  }

  Future<void> _save() async {
    // قبل الرفع: إن كان للمادة رابط في الأرشيف ولم تُجلب رخصتها بعد فاجلبها الآن
    if (licenseUrl.text.trim().isEmpty) await _autoArchive();
    final item = _collect();
    final err = validateFilm(item);
    if (err.isNotEmpty) {
      toast(context, '⚠️ $err', error: true);
      return;
    }
    if ((item['id'] as int) <= 0) {
      toast(context, 'رقم ID غير صالح', error: true);
      return;
    }
    // فحص المصدر قبل الرفع: الأحمر يحتاج تأكيداً صريحاً
    setState(() {
      _busy = true;
      _status = 'فحص المصدر...';
    });
    final pr = await _runProv();
    if (!mounted) return;
    _prov = pr;
    if (pr != null && pr.level == ProvLevel.red) {
      final go = await confirm(context, '🔴 فحص المصدر: خطر حقوق نشر', '${pr.reasons.join('\n')}\n\nنشره قد ينتهك حقوق نشر. هل ترفعه رغم ذلك؟', ok: 'ارفع رغم ذلك');
      if (!go) {
        if (mounted) setState(() => _busy = false);
        return;
      }
    }
    setState(() {
      _busy = true;
      _status = 'جارٍ الرفع إلى GitHub...';
    });
    try {
      final g = await Github.getJson(filmsFile);
      final list = Github.asList(g.data);
      final idx = list.indexWhere((e) => '${e['id']}' == '${item['id']}');
      if (idx >= 0) {
        if (_isNew && !await confirm(context, 'الرقم مستخدم', 'يوجد فيلم بنفس الرقم. استبداله؟', ok: 'استبدال')) {
          setState(() => _busy = false);
          return;
        }
        list[idx] = item;
      } else {
        list.add(item);
      }
      await Github.putJson(filmsFile, list, sha: g.sha, message: 'film ${item['id']}: ${item['main_scene']['title_ar']}');
      if (!mounted) return;
      toast(context, 'تم الرفع ✓');
      Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() => _status = '$e');
        toast(context, '$e', error: true);
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _delete() async {
    if (!await confirm(context, 'حذف الفيلم', 'سيُحذف "${titleAr.text}" من قائمة الأفلام (لا تُحذف ملفات الفيديو من مكان استضافتها).',
        ok: 'احذف')) return;
    setState(() => _busy = true);
    try {
      final g = await Github.getJson(filmsFile);
      final list = Github.asList(g.data);
      list.removeWhere((e) => '${e['id']}' == id.text.trim());
      await Github.putJson(filmsFile, list, sha: g.sha, message: 'delete film ${id.text.trim()}');
      if (!mounted) return;
      toast(context, 'تم الحذف ✓');
      Navigator.pop(context);
    } catch (e) {
      if (mounted) toast(context, '$e', error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  Widget _tracksEditor(String title, IconData icon, Color c, List<_TrackRow> rows, String urlHint) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      sectionHeader(title, icon, c),
      for (var i = 0; i < rows.length; i++)
        Card(
          color: Pal.surface,
          margin: const EdgeInsets.only(bottom: 8),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(children: [
              Row(children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: rows[i].lang,
                    decoration: const InputDecoration(labelText: 'اللغة'),
                    items: [for (final e in filmLangs.entries) DropdownMenuItem(value: e.key, child: Text('${e.value} (${e.key})'))],
                    onChanged: (v) => setState(() => rows[i].lang = v ?? rows[i].lang),
                  ),
                ),
                IconButton(
                  tooltip: 'حذف المسار',
                  icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                  onPressed: () => setState(() => rows.removeAt(i).dispose()),
                ),
              ]),
              const SizedBox(height: 8),
              field(rows[i].title, 'عنوان يظهر للاعب (اختياري)'),
              field(rows[i].url, urlHint, type: TextInputType.url),
            ]),
          ),
        ),
      Align(
        alignment: Alignment.centerRight,
        child: FilledButton.tonalIcon(
          onPressed: () => setState(() => rows.add(_TrackRow(rows.isEmpty ? 'ar' : 'en'))),
          icon: const Icon(Icons.add),
          label: const Text('إضافة مسار'),
        ),
      ),
      const SizedBox(height: 14),
    ]);
  }

  /// ترجمة آلية على GitHub (workflow: translate-subs.yml): المصدر ملف ترجمة أو صوت، واللغات الهدف تختارها.
  Future<void> _translateDialog({_EpRow? ep}) async {
    final id0 = id.text.trim();
    if (int.tryParse(id0) == null) {
      toast(context, 'احفظ الفيلم أولاً (يلزم رقم صالح)', error: true);
      return;
    }
    final sources = <MapEntry<String, String>>[
      for (final r in (ep?.subs ?? _subs))
        if (r.url.text.trim().startsWith('https://')) MapEntry('ترجمة: ${filmLangs[r.lang] ?? r.lang}', r.url.text.trim()),
      for (final r in (ep?.audios ?? _audios))
        if (r.url.text.trim().startsWith('https://')) MapEntry('صوت (تفريغ بـ Whisper): ${filmLangs[r.lang] ?? r.lang}', r.url.text.trim()),
      // فيديو الفيلم نفسه (الذي يشغّله المشغّل): احتياطي إن لم تُضَف أصوات، ويُفرَّغ صوته إن كان فيه صوت
      if ((ep?.video ?? video).text.trim().startsWith('https://'))
        MapEntry('فيديو الفيلم (استخراج الصوت)', (ep?.video ?? video).text.trim()),
    ];
    final custom = TextEditingController();
    var src = sources.isEmpty ? '' : sources.first.value;
    final targets = <String>{'ar'};
    var engine = 'nllb';
    var whisper = 'small';
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text(ep == null ? 'ترجمة آلية عبر GitHub' : 'ترجمة آلية — موسم ${ep.season.text} حلقة ${ep.number.text}'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(ep == null
                      ? 'احفظ الفيلم أولاً ليُعرف السجل. قد تستغرق العملية من دقائق إلى ساعات، وتعمل في الخلفية على GitHub.'
                      : 'احفظ المسلسل (مع هذه الحلقة) أولاً ليُعرف السجل. تُضاف الترجمة إلى هذه الحلقة وحدها، وقد تستغرق من دقائق إلى ساعات.',
                  style: TextStyle(fontSize: 12.5, color: Colors.white70)),
              const SizedBox(height: 10),
              if (sources.isNotEmpty)
                DropdownButtonFormField<String>(
                  value: sources.any((e) => e.value == src) ? src : null,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'المصدر'),
                  items: [for (final e in sources) DropdownMenuItem(value: e.value, child: Text(e.key, overflow: TextOverflow.ellipsis))],
                  onChanged: (v) => set(() => src = v ?? src),
                ),
              TextField(controller: custom, decoration: const InputDecoration(labelText: 'أو رابط آخر (srt / vtt / صوت)')),
              const SizedBox(height: 10),
              const Text('اللغات الهدف'),
              Wrap(spacing: 6, children: [
                for (final e in filmLangs.entries)
                  FilterChip(
                    label: Text(e.value),
                    selected: targets.contains(e.key),
                    onSelected: (v) => set(() => v ? targets.add(e.key) : targets.remove(e.key)),
                  ),
              ]),
              DropdownButtonFormField<String>(
                value: engine,
                decoration: const InputDecoration(labelText: 'المحرك'),
                items: const [
                  DropdownMenuItem(value: 'nllb', child: Text('NLLB-200 (محلي وقوي)')),
                  DropdownMenuItem(value: 'google', child: Text('Google (احتياط)')),
                ],
                onChanged: (v) => set(() => engine = v ?? engine),
              ),
              DropdownButtonFormField<String>(
                value: whisper,
                decoration: const InputDecoration(labelText: 'Whisper (للمصدر الصوتي)'),
                items: const [
                  DropdownMenuItem(value: 'tiny', child: Text('tiny — الأسرع')),
                  DropdownMenuItem(value: 'base', child: Text('base')),
                  DropdownMenuItem(value: 'small', child: Text('small — متوازن')),
                  DropdownMenuItem(value: 'medium', child: Text('medium — الأدق والأبطأ')),
                ],
                onChanged: (v) => set(() => whisper = v ?? whisper),
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('ابدأ الترجمة')),
          ],
        ),
      ),
    );
    final url = custom.text.trim().isNotEmpty ? custom.text.trim() : src;
    custom.dispose();
    if (go != true) return;
    if (!url.startsWith('https://')) {
      if (mounted) toast(context, 'اختر مصدراً برابط https', error: true);
      return;
    }
    if (targets.isEmpty) {
      if (mounted) toast(context, 'اختر لغة هدف واحدة على الأقل', error: true);
      return;
    }
    try {
      await ActionsApi.dispatch('translate-subs.yml', {
        'film_id': id0,
        'source_url': url,
        'targets': targets.join(','),
        'engine': engine,
        'whisper_model': whisper,
        if (ep != null) 'episode': '${int.tryParse(ep.season.text.trim()) ?? 1}-${int.tryParse(ep.number.text.trim()) ?? 0}',
      });
      if (mounted) toast(context, 'بدأت الترجمة على GitHub (Actions ← Translate subtitles). تُضاف المسارات إلى الفيلم تلقائياً عند الانتهاء؛ أعد فتح الفيلم بعدها.');
    } catch (e) {
      if (mounted) toast(context, '$e', error: true);
    }
  }

  /// ما يجوز تعديله وما يجب الالتزام به للرخصة المختارة.
  Widget _policyCard() {
    final p = FilmLicensePolicy.of(license);
    if (p == null) return const SizedBox.shrink();
    Widget chip(String t, bool ok) => Container(
          margin: const EdgeInsets.only(left: 4, top: 4),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: (ok ? Pal.ok : Pal.bad).withOpacity(0.16),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: (ok ? Pal.ok : Pal.bad).withOpacity(0.6)),
          ),
          child: Text('${ok ? '✓' : '✗'} $t', style: const TextStyle(fontSize: 12)),
        );
    return Card(
      color: Pal.surface,
      margin: const EdgeInsets.only(top: 10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(p.name, style: const TextStyle(fontWeight: FontWeight.bold)),
          Wrap(children: [for (final o in EditOp.values) chip(o.label, p.allows(o))]),
          const SizedBox(height: 6),
          for (final n in p.notes) Text('• $n', style: const TextStyle(fontSize: 12.5, color: Colors.white70)),
          const SizedBox(height: 6),
          FilledButton.tonalIcon(
            onPressed: () => setState(() => credit.text = FilmLicensePolicy.creditText(
                  title: titleEn.text.trim().isEmpty ? titleAr.text.trim() : titleEn.text.trim(),
                  creator: credit.text.trim(),
                  licenseId: license,
                  licenseUrl: licenseUrl.text.trim(),
                )),
            icon: const Icon(Icons.auto_fix_high),
            label: const Text('اكتب سطر الاعتماد تلقائياً'),
          ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isNew ? 'فيلم جديد' : 'تعديل: ${titleAr.text}'),
        actions: [
          if (!_isNew) IconButton(icon: const Icon(Icons.delete, color: Colors.redAccent), onPressed: _busy ? null : _delete),
        ],
      ),
      body: AbsorbPointer(
        absorbing: _busy,
        child: ListView(padding: const EdgeInsets.all(14), children: [
          if (_busy) const LinearProgressIndicator(),
          if (_status.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_status, style: const TextStyle(color: Pal.warn))),
          sectionHeader('بيانات الفيلم', Icons.movie, Pal.purple),
          Row(children: [
            SizedBox(
              width: 90,
              child: TextField(
                controller: id,
                readOnly: !_isNew,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'ID'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(child: field(titleAr, 'اسم الفيلم (عربي)')),
          ]),
          field(titleEn, 'الاسم بالإنجليزية'),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: _fillBusy ? null : _autofill,
              icon: _fillBusy
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.auto_fix_high),
              label: const Text('ملء تلقائي (TMDB / Wikidata)'),
            ),
          ),
          Row(children: [
            Expanded(child: field(year, 'سنة الإصدار', type: TextInputType.number)),
            const SizedBox(width: 10),
            Expanded(child: field(minutes, 'المدة (دقيقة)', type: TextInputType.number)),
            const SizedBox(width: 10),
            Expanded(child: field(rating, 'تقييم IMDb (0-10)', type: const TextInputType.numberWithOptions(decimal: true))),
          ]),
          field(tags, 'التصنيفات (drama, comedy, animation ...)'),
          field(desc, 'القصة', lines: 4),
          sectionHeader('الصور', Icons.photo_library, const Color(0xFF29B6F6)),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: ImageField(label: 'الغلاف *', controller: cover, onChanged: () {}, aspect: 470 / 700, accent: Pal.purple)),
            const SizedBox(width: 10),
            Expanded(child: ImageField(label: 'الخلفية', controller: bg, onChanged: () {}, aspect: 1080 / 1920, accent: const Color(0xFF26C6DA))),
          ]),
          const SizedBox(height: 14),
          SwitchListTile(
            value: _series,
            onChanged: (v) => setState(() => _series = v),
            title: const Text('مسلسل (حلقات متعددة)'),
            subtitle: const Text('كل حلقة برابطها ومساراتها'),
          ),
          if (!_series) ...[
          sectionHeader('الصورة (الفيديو بلا صوت)', Icons.play_circle, Pal.ok),
          field(video, 'رابط الفيديو المباشر https://... (mp4 / webm / mkv)', type: TextInputType.url),
          const SizedBox(height: 6),
          _tracksEditor('مسارات الصوت', Icons.audiotrack, Pal.lime, _audios, 'رابط الصوت https://... (m4a / opus)'),
          _tracksEditor('مسارات الترجمة', Icons.closed_caption, Pal.warn, _subs, 'رابط الترجمة https://... (srt / vtt)'),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.tonalIcon(
              style: FilledButton.styleFrom(foregroundColor: Pal.info),
              onPressed: _busy ? null : _translateDialog,
              icon: const Icon(Icons.translate),
              label: const Text('ترجمة آلية عبر GitHub'),
            ),
          ),
          ] else ..._episodesUi(),
          const SizedBox(height: 14),
          sectionHeader('معالجة الفيديو (Kaggle)', Icons.movie_filter, Pal.purple),
          const Padding(
            padding: EdgeInsets.only(bottom: 6),
            child: Text('تشغيل العامل ومتابعة المهام: المقبض على الحافة اليمنى للشاشة (اسحبه لليسار) ← Kaggle.',
                style: TextStyle(fontSize: 12, color: Colors.white54)),
          ),
          if (!_series)
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.tonalIcon(
                style: FilledButton.styleFrom(foregroundColor: Pal.purple),
                onPressed: () {
                  final u = video.text.trim();
                  if (!u.startsWith('https://')) {
                    toast(context, 'أدخل رابط الفيديو أولاً (https)', error: true);
                    return;
                  }
                  Navigator.push(context, MaterialPageRoute(builder: (_) => FilmEditorScreen(videoUrl: u)));
                },
                icon: const Icon(Icons.content_cut),
                label: const Text('محرر الفيديو (قص، طمس، تدوير…)'),
              ),
            ),
          const SizedBox(height: 14),
          sectionHeader('الرخصة والاعتماد', Icons.verified_user, Pal.lime),
          field(licProbe, 'ألصق رابط الرخصة أو نصها لكشفها تلقائياً', type: TextInputType.url),
          FilledButton.tonalIcon(
            onPressed: () {
              final d = LicenseDetector.detect('${licProbe.text} ${licenseUrl.text} ${source.text}');
              setState(() {
                _det = d;
                if (d.allowed && d.id != null) license = d.id!;
              });
            },
            icon: const Icon(Icons.manage_search),
            label: const Text('كشف الرخصة'),
          ),
          const SizedBox(height: 6),
          OutlinedButton.icon(
            onPressed: () => _autoArchive(manual: true),
            icon: const Icon(Icons.cloud_download),
            label: const Text('جلب الرخصة من archive.org الآن'),
          ),
          if (_det != null)
            Card(
              color: _det!.allowed ? const Color(0xFF12482B) : const Color(0xFF5A1717),
              margin: const EdgeInsets.only(top: 8),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(_det!.allowed
                    ? '✓ ${_det!.id} (ثقة ${(_det!.confidence * 100).round()}%)${_det!.reason.isEmpty ? '' : '\n${_det!.reason}'}'
                    : '✗ ${_det!.reason}'),
              ),
            ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            value: license,
            decoration: const InputDecoration(labelText: 'الرخصة'),
            items: [for (final l in allowedFilmLicenses) DropdownMenuItem(value: l, child: Text(l))],
            onChanged: (v) => setState(() => license = v ?? license),
          ),
          _policyCard(),
          const SizedBox(height: 6),
          FilledButton.tonalIcon(
            onPressed: _provBusy ? null : _checkProv,
            icon: _provBusy
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.travel_explore),
            label: const Text('فحص المصدر الأصلي (Wikidata + TMDB)'),
          ),
          if (_prov != null) provCard(_prov!),
          const SizedBox(height: 10),
          field(credit, 'سطر الاعتماد (المنتج/الصانع، مثل: Blender Foundation)'),
          field(source, 'رابط المصدر (صفحة الفيلم التي تثبت الرخصة)', type: TextInputType.url),
          field(licenseUrl, 'رابط نص الرخصة (اختياري)', type: TextInputType.url),
          const SizedBox(height: 10),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: Pal.magenta, foregroundColor: Colors.white),
            onPressed: _busy ? null : _save,
            icon: const Icon(Icons.cloud_upload),
            label: const Padding(padding: EdgeInsets.all(12), child: Text('رفع إلى GitHub')),
          ),
          const SizedBox(height: 30),
        ]),
      ),
    );
  }
}
