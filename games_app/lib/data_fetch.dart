import 'dart:async';

import 'package:http/http.dart' as http;

/// جلب ملفات البيانات: المصدر الأول raw.githubusercontent.com، وإن حدّ GitHub الطلبات (429) أو فشل الاتصال
/// نجرّب نسخة jsDelivr الاحتياطية من المستودع نفسه (قد تتأخر حتى بضع ساعات عن آخر تعديل، وهذا أفضل من لا شيء).
/// يرجع null إن فشل المصدران، فيبقى التطبيق على آخر بيانات محفوظة على الجهاز.
class DataFetch {
  DataFetch._();

  static const _mirror = 'https://cdn.jsdelivr.net/gh/ayssourlonas-droid/khayal.data@main/';

  static Future<http.Response?> get(
    String url, {
    Duration timeout = const Duration(seconds: 15),
    bool bust = true,
  }) async {
    final name = Uri.parse(url).pathSegments.last;
    final primary = bust ? '$url?v=${DateTime.now().millisecondsSinceEpoch}' : url;
    try {
      final r = await http.get(Uri.parse(primary)).timeout(timeout);
      if (r.statusCode == 200) return r;
    } catch (_) {}
    try {
      final r = await http.get(Uri.parse('$_mirror$name')).timeout(timeout);
      if (r.statusCode == 200) return r;
    } catch (_) {}
    return null;
  }
}
