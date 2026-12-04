import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'config.dart';
import 'device_ping.dart';

/// نتيجة عنصر (لعبة أو فيلم) كما يحسبها الخادم.
/// [score] النتيجة المتوازنة من 5 (تمنع أن يقفز عمل بصوت واحد إلى القمة)، [n] عدد الأصوات، [avg] المتوسط الخام.
class RateInfo {
  final double score;
  final int n;
  final double avg;
  const RateInfo(this.score, this.n, this.avg);
}

enum RateOutcome { ok, already, failed }

class RateResult {
  final RateOutcome outcome;
  final int mine; // تقييمي المسجَّل عند الخادم (1..5)
  const RateResult(this.outcome, [this.mine = 0]);
}

/// تقييم لاعبي خيال: يقرأ نتائج كل الأعمال من الخادم (مع نسخة محفوظة تعمل دون إنترنت)،
/// ويرسل تقييم هذا الجهاز مرة واحدة لكل عمل. الحساب كله عند الخادم.
class RatingService {
  RatingService._();
  static final RatingService instance = RatingService._();

  static const _kCache = 'ratings_cache_v1';
  static final _valid = RegExp(r'^(g\d{1,9}|film_\d{1,9})$');

  /// يزداد عند أي تغيير في النتائج، لتحدّث الشاشات شريطها.
  final ValueNotifier<int> rev = ValueNotifier<int>(0);

  final Map<String, RateInfo> _items = {};
  DateTime _at = DateTime.fromMillisecondsSinceEpoch(0);
  bool _busy = false;
  bool _cacheRead = false;

  /// مفتاح لعبة على الخادم: g<رقمها>. فارغ إن لم يكن لها رقم.
  static String gameKey(Object? id) {
    final s = '${id ?? ''}'.trim();
    return RegExp(r'^\d{1,9}$').hasMatch(s) ? 'g$s' : '';
  }

  /// مفتاح فيلم: هو نفسه FilmConfig.key (film_<رقم>).
  static bool valid(String item) => _valid.hasMatch(item);

  String get _base {
    var b = Config.statsUrl.trim();
    if (b.endsWith('/')) b = b.substring(0, b.length - 1);
    return b;
  }

  RateInfo? info(String item) => _items[item];

  /// تقييمي المحفوظ على هذا الجهاز (0 = لم أقيّم).
  Future<int> mine(String item) async {
    try {
      final sp = await SharedPreferences.getInstance();
      return sp.getInt('rate2_$item') ?? 0;
    } catch (_) {
      return 0;
    }
  }

  Future<void> load({bool force = false}) async {
    if (!_cacheRead) {
      _cacheRead = true;
      try {
        final sp = await SharedPreferences.getInstance();
        final raw = sp.getString(_kCache);
        if (raw != null) {
          _parse(jsonDecode(raw));
          rev.value++;
        }
      } catch (_) {}
    }
    if (_busy || _base.isEmpty) return;
    if (!force && DateTime.now().difference(_at).inMinutes < 5) return;
    _busy = true;
    try {
      final res = await http.get(Uri.parse('$_base/ratings')).timeout(const Duration(seconds: 40));
      if (res.statusCode == 200) {
        final j = jsonDecode(utf8.decode(res.bodyBytes));
        _parse(j);
        _at = DateTime.now();
        rev.value++;
        try {
          final sp = await SharedPreferences.getInstance();
          await sp.setString(_kCache, jsonEncode(j));
        } catch (_) {}
      }
    } catch (_) {
      // الخادم نائم أو لا إنترنت: نبقي آخر نسخة محفوظة
    } finally {
      _busy = false;
    }
  }

  void _parse(dynamic j) {
    if (j is! Map || j['items'] is! Map) return;
    _items.clear();
    (j['items'] as Map).forEach((k, v) {
      if (v is List && v.length >= 3) {
        _items['$k'] = RateInfo((v[0] as num).toDouble(), (v[1] as num).toInt(), (v[2] as num).toDouble());
      }
    });
  }

  /// يرسل تقييم هذا الجهاز. المنع من التكرار عند الخادم، فإن سبق التقييم يرجع [RateOutcome.already] مع القيمة القديمة.
  Future<RateResult> submit(String item, int r) async {
    if (!valid(item) || r < 1 || r > 5 || _base.isEmpty) return const RateResult(RateOutcome.failed);
    try {
      final id = await DevicePing.id();
      Future<http.Response> post() => http
          .post(Uri.parse('$_base/rate'),
              headers: {'Content-Type': 'application/json'}, body: jsonEncode({'id': id, 'item': item, 'r': r}))
          .timeout(const Duration(seconds: 40)); // الخادم المجاني قد يحتاج نصف دقيقة ليستيقظ
      var res = await post();
      if (res.statusCode == 403 && await DevicePing.registerNow()) res = await post();
      if (res.statusCode != 200) return const RateResult(RateOutcome.failed);
      final j = jsonDecode(utf8.decode(res.bodyBytes));
      if (j is! Map) return const RateResult(RateOutcome.failed);
      final mine = (j['mine'] as num).toInt();
      _items[item] = RateInfo((j['score'] as num).toDouble(), (j['n'] as num).toInt(), (j['avg'] as num).toDouble());
      try {
        final sp = await SharedPreferences.getInstance();
        await sp.setInt('rate2_$item', mine);
      } catch (_) {}
      rev.value++;
      return RateResult(j['already'] == true ? RateOutcome.already : RateOutcome.ok, mine);
    } catch (_) {
      return const RateResult(RateOutcome.failed);
    }
  }
}
