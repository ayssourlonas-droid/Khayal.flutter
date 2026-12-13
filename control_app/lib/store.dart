import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'consts.dart';

/// إعدادات محلية على الجهاز فقط. لا تُرفع المفاتيح إلى أي مستودع.
class Store {
  Store._();
  static late SharedPreferences _p;
  static Future<void> init() async => _p = await SharedPreferences.getInstance();

  static String _s(String k, [String d = '']) => _p.getString(k) ?? d;

  static String get ghToken => _s('gh_token');
  static String get ghOwner => _s('gh_owner', defaultOwner);
  static String get ghRepo => _s('gh_repo', defaultRepo);
  static String get ghBranch => _s('gh_branch', defaultBranch);
  // مستودع المشاريع الذي فيه workflows (Actions)
  static String get acOwner => _s('ac_owner', ghOwner);
  static String get acRepo => _s('ac_repo', defaultRepo);
  static String get acBranch => _s('ac_branch', 'main');
  static String get statsUrl => _s('stats_url');
  static String get statsToken => _s('stats_token');
  // معالجة الفيديو: خادم Render (WebSocket) ومفاتيح Streamtape للرفع
  static String get renderUrl => _s('render_url', 'wss://render-khayal.onrender.com');
  static String get stLogin => _s('st_login');
  static String get stKey => _s('st_key');
  // حساب Kaggle (لقراءة حالة العامل فقط: لمبتا التشغيل)
  static String get kgUser => _s('kg_user');
  static String get kgKey => _s('kg_key');
  // مفتاح TMDB المجاني (اختياري) لفحص مصدر الأفلام
  static String get tmdbKey => _s('tmdb_key');
  static String get aiKey => _s('ai_key');
  static String get aiEndpoint => _s('ai_endpoint');
  static String get aiModel => _s('ai_model');
  static String get clCloud => _s('cl_cloud');
  static String get clKey => _s('cl_key');
  static String get clSecret => _s('cl_secret');
  // شاشة الحدود: Cloudflare Pages وRender (للقراءة فقط)
  static String get cfAccount => _s('cf_account');
  static String get cfToken => _s('cf_token');
  static String get cfProject => _s('cf_project');
  static String get rdKey => _s('rd_key');
  static String get rdService => _s('rd_service');
  static String get cjKey => _s('cj_key');
  static String? raw(String k) => _p.getString(k);
  static Future<void> putRaw(String k, String v) => _p.setString(k, v);
  // الترجمة إلى العربية (تُرسل مع كل استيراد): off | meta (الاسم والوصف والتصنيفات) | full (+ نصوص داخل اللعبة)
  static String get translateMode => const {'off', 'meta', 'full'}.contains(_s('translate_mode')) ? _s('translate_mode') : 'meta';
  // محرّك الترجمة (مكتبات بلا ذكاء اصطناعي): google (يحتاج اتصالاً) | offline (نموذج محلي)
  static String get translateEngine => _s('translate_engine') == 'offline' ? 'offline' : 'google';

  static Future<void> setAll(Map<String, String> v) async {
    for (final e in v.entries) {
      await _p.setString(e.key, e.value.trim());
    }
  }

  static bool get hasGithub => ghToken.isNotEmpty && ghOwner.isNotEmpty && ghRepo.isNotEmpty;
  static bool get hasCloudinary => clCloud.isNotEmpty && clKey.isNotEmpty && clSecret.isNotEmpty;

  // ── مسودة لعبة جديدة (حفظ تلقائي) ──
  static Map<String, dynamic>? get draft {
    final s = _p.getString('draft_new');
    if (s == null || s.isEmpty) return null;
    try {
      final d = jsonDecode(s);
      return d is Map ? Map<String, dynamic>.from(d) : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveDraft(Map<String, dynamic> d) =>
      _p.setString('draft_new', jsonEncode(d));
  static Future<void> clearDraft() => _p.remove('draft_new');
}
