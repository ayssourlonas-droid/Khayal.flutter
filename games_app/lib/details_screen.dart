import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart' hide Text;
import 'ads_manager.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_state.dart';
import 'colors.dart';
import 'data_repository.dart';
import 'game_library.dart';
import 'config.dart';
import 'player_points.dart';
import 'design.dart';
import 'glow_button.dart';
import 'sound_fx.dart';
import 'ui_icons.dart';
import 'rating_service.dart';
import 'rate_popup.dart';
import 'alert_popup.dart';
import 'nav.dart';
import 'game_screen.dart';
import 'settings_screen.dart';
import 'details_parts.dart';
import 'tag_labels.dart';
import 'l10n.dart';

Map<String, dynamic> _m(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List _l(dynamic v) => v is List ? v : const [];

/// يقابل DetailsScreen.gd/.tscn — صفحة تفاصيل اللعبة.
class DetailsScreen extends StatefulWidget {
  const DetailsScreen({super.key});

  @override
  State<DetailsScreen> createState() => _DetailsScreenState();
}

class _DetailsScreenState extends State<DetailsScreen> with SingleTickerProviderStateMixin {
  late final Map<String, dynamic> game = AppState.currentGame;
  late final Map<String, dynamic> main = _m(game['main_scene']);
  late final Map<String, dynamic> details = _m(game['details_scene']);

  // أبعاد الكرت (غيّرها هنا إن أردت تجربة حجم آخر)
  static const double _posterLeft = 50;
  static const double _posterTop = 200;
  static const double _posterW = 470;
  static const double _posterH = 700;

  late final Ticker _ticker;
  final ValueNotifier<double> _t = ValueNotifier(0);

  // الصفحات: 0 معرض، 1 وصف، 2 طاقم — (يقابل Extra / Desc / Cast)
  late final List<bool> _active;
  int _selected = 1;
  bool _toolsOpen = false;
  Uint8List? _bgBytes;
  Uint8List? _posterBytes;

  // إعجاب / مفضلة / تقييمي الشخصي: تُحفظ على هذا الجهاز فقط (لا خادم بعد)
  bool _liked = false;
  bool _fav = false;
  int _myRate = 0;
  String get _gid => (game['id'] ?? game['title'] ?? '').toString();
  String get _item => RatingService.gameKey(game['id']); // مفتاح التقييم عند الخادم
  void _onRatings() {
    if (mounted) setState(() {});
  }

  late final List<Map<String, dynamic>> _special;
  late final List<Map<String, dynamic>> _cast;
  late final String _description;
  late final String _credit; // سطر المصدر والحقوق: يُعرض منفصلاً بلون مختلف تحت الوصف

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((d) => _t.value = d.inMicroseconds / 1e6)..start();

    _loadFlags();
    RatingService.instance.rev.addListener(_onRatings);
    RatingService.instance.load();
    _posterBytes = AppState.currentPoster;
    _bgBytes = AppState.currentBackground;
    final posterUrl = (main['poster_url'] ?? '').toString();
    if (_posterBytes == null) {
      ImageStore.get(posterUrl).then((b) {
        if (mounted && b != null) setState(() => _posterBytes = b);
      });
    }
    if (_bgBytes == null) {
      ImageStore.get((details['background_url'] ?? '').toString()).then((b) {
        if (mounted && b != null) setState(() => _bgBytes = b);
      });
    }

    _description = '${details['description'] ?? ''}'.trim();
    _credit = GameLibrary.creditLine(game).trim();
    _cast = _l(details['cast']).map(_m).toList();

    var special = _l(details['special_items']).map(_m).toList();
    if (special.isEmpty) {
      final u1 = (details['extra_image_1'] ?? '').toString().trim();
      final u2 = (details['extra_image_2'] ?? '').toString().trim();
      if (u1.startsWith('http') || u2.startsWith('http')) {
        special = [
          {
            'item_name': game['title'] ?? '',
            'main_photo_url': u1,
            'sub_photo_url': u2,
          }
        ];
      }
    }
    _special = special;

    AppState.currentGameUrl = (details['play_url'] ?? '').toString();

    _active = [
      _special.isNotEmpty,
      (_description.isNotEmpty || _credit.isNotEmpty),
      _cast.isNotEmpty,
    ];
    if (!_active[1]) _selected = _active.indexOf(true).clamp(0, 2).toInt();
  }

  Future<void> _loadFlags() async {
    try {
      final sp = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() {
        _liked = sp.getBool('like_$_gid') ?? false;
        _fav = sp.getBool('fav_$_gid') ?? false;
      });
      final mine = await RatingService.instance.mine(_item);
      if (mounted) setState(() => _myRate = mine);
    } catch (_) {}
  }

  Future<void> _saveFlag(String key, Object? v) async {
    try {
      final sp = await SharedPreferences.getInstance();
      if (v == null || v == false || v == 0) {
        await sp.remove(key);
      } else if (v is bool) {
        await sp.setBool(key, v);
      } else if (v is int) {
        await sp.setInt(key, v);
      }
    } catch (_) {}
  }

  void _toggleLike() {
    SoundFx.instance.play(Sfx.tap);
    setState(() => _liked = !_liked);
    _saveFlag('like_$_gid', _liked);
  }

  void _toggleFav() {
    SoundFx.instance.play(Sfx.tap);
    setState(() => _fav = !_fav);
    _saveFlag('fav_$_gid', _fav);
  }

  Future<void> _rate() async {
    SoundFx.instance.play(Sfx.open);
    final item = _item;
    if (!RatingService.valid(item)) {
      await showAlertPopup(context, title: 'التقييم', message: 'التقييم غير متاح لهذا العمل حالياً.');
      return;
    }
    final name = (main['title_ar'] ?? main['title_en'] ?? '').toString();
    final r = await showRatePopup(context, item: item, name: name, film: false, mine: _myRate);
    if (r != null && mounted) setState(() => _myRate = r);
  }

  @override
  void dispose() {
    RatingService.instance.rev.removeListener(_onRatings);
    _ticker.dispose();
    _t.dispose();
    super.dispose();
  }

  // ───── التشغيل ─────
  void _play() {
    // لا نخصم نقطة إن كانت اللعبة غير صالحة
    if (GameLibrary.validate(game).isNotEmpty) {
      SoundFx.instance.play(Sfx.error);
      return;
    }
    if (!Config.pointsEnabled || PlayerPoints.instance.usePoint()) {
      SoundFx.instance.play(Sfx.confirm);
      AdsManager.instance.showInterstitialThen(() => Nav.push(const GameScreen()));
    } else {
      SoundFx.instance.play(Sfx.error);
      Nav.push(const SettingsScreen()); // لا نقاط → الإعدادات
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: GodotGradientBox(
        loadingGradient,
        child: Design(builder: (context, h) => _body(h)),
      ),
    );
  }

  Widget _body(double h) {
    final title = (main['title_ar'] ?? '').toString();
    TagLabels.absorb(game);
    final tags = _l(game['category_tags']).map((e) => e.toString()).toList();
    final primary = tags.isNotEmpty ? TagLabels.of(tags.first) : TagLabels.of((details['category'] ?? '').toString());
    final secondary = tags.length > 1 ? tags.skip(1).map(TagLabels.of).join(' • ') : '';
    final year = (game['release_year'] ?? '').toString();
    // من ملف العمل نفسه (من 10): ext_rating الأصفر (IMDb للأفلام، GitHub للألعاب)، top_rating الأحمر (أعلى تقييم بلغه العمل في أي منصة).
    final yellow = (double.tryParse('${main['ext_rating'] ?? 0}') ?? 0) * 10;
    final top = (double.tryParse('${main['top_rating'] ?? 0}') ?? 0) * 10;

    return ClipRect(
      child: Stack(
        children: [
          // الخلفية المتحركة (top_page_movement: إزاحة دائرية 1% بسرعة 0.5)
          Positioned(
            left: (1080 - 1920) / 2,
            top: (h - 2000) / 2,
            width: 1920,
            height: 2000,
            child: AnimatedBuilder(
              animation: _t,
              builder: (_, child) => Transform.translate(
                offset: Offset(math.sin(_t.value * 0.5) * 0.01 * 1920, math.cos(_t.value * 0.5) * 0.01 * 2000),
                child: child,
              ),
              child: _bgBytes != null
                  ? Image.memory(_bgBytes!, fit: BoxFit.cover, gaplessPlayback: true)
                  : const SizedBox.shrink(),
            ),
          ),

          // البوستر كـ«كرت عائم»: ظل أسود ضبابي يظهر تحته ومن جانبه الأيسر
          Positioned(
            left: _posterLeft,
            top: _posterTop,
            width: _posterW,
            height: _posterH,
            child: DecoratedBox(
              decoration: BoxDecoration(
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.9),
                    blurRadius: 90,
                    spreadRadius: 4,
                    offset: const Offset(-14, 34),
                  ),
                ],
              ),
              child: ClipRect(
                child: _posterBytes != null
                    ? Image.memory(_posterBytes!,
                        width: _posterW, height: _posterH, fit: BoxFit.cover, gaplessPlayback: true)
                    : const ColoredBox(color: Color(0xFF14091F)),
              ),
            ),
          ),

          // شريط ظاهر دائماً تحت الكرت: إعجاب / تقييم / مفضلة
          Positioned(
            left: _posterLeft,
            top: _posterTop + _posterH + 40,
            width: _posterW,
            child: _actionBar(),
          ),

          // العنوان + الوسوم + السنة
          Positioned(
            right: 0,
            top: 230,
            width: 500,
            child: Column(
              children: [
                SizedBox(
                  height: 80,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: OutlinedText(title,
                        size: 45, color: AppColors.titleRed, outlineColor: const Color.fromRGBO(15, 0, 15, 1), outline: 20),
                  ),
                ),
                const SizedBox(height: 14),
                DecoratedBox(
                  decoration: BoxDecoration(
                    boxShadow: [BoxShadow(color: const Color.fromRGBO(51, 6, 46, 0.745), blurRadius: 20)],
                  ),
                  child: SizedBox(
                    width: 500,
                    child: Column(
                      children: [
                        Container(
                          height: 90,
                          alignment: Alignment.center,
                          child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: OutlinedText(primary, size: 45, outline: 10, outlineColor: AppColors.purpleOutline)),
                        ),
                        SizedBox(
                          height: 50,
                          child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: OutlinedText(secondary, size: 35, outline: 10, outlineColor: AppColors.purpleOutline)),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  height: 100,
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedText(year,
                            size: 45, outline: 10, outlineColor: AppColors.purpleOutline),
                      ),
                      SizedBox(
                        width: 300,
                        child: OutlinedText('سنة الصدور :',
                            size: 45, color: AppColors.titleRed, outlineColor: const Color.fromRGBO(15, 0, 15, 0.92), outline: 15),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // التقييمات
          Positioned(
            right: 15,
            top: 650,
            width: 485,
            child: DecoratedBox(
              decoration: BoxDecoration(
                boxShadow: [BoxShadow(color: const Color.fromRGBO(74, 2, 60, 0.745), blurRadius: 20)],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ratingRow(yellow, 'assets/images/a1q.webp', const Color.fromRGBO(251, 0, 255, 0.392), 'GitHub'),
                  const SizedBox(height: 10),
                  ratingRow(top, 'assets/images/a1r.webp',
                      const Color.fromRGBO(178, 0, 173, 0.392), 'الأعلى'),
                  const SizedBox(height: 10),
                  ratingRow((RatingService.instance.info(_item)?.score ?? 0) * 20, 'assets/images/a1s.webp',
                      const Color.fromRGBO(242, 0, 255, 0.392), 'الجمهور'),
                ],
              ),
            ),
          ),

          // صفحات الأسفل (معرض / وصف / طاقم) بالانزلاق
          Positioned(
            left: 0,
            right: 0,
            top: h - 690,
            height: 550,
            child: _carousel(),
          ),

          // شريط التبديل الظاهر دائماً: معرض / وصف / طاقم
          Positioned(
            top: h - 800,
            left: 0,
            right: 0,
            height: 100,
            child: Center(child: _tabsBar()),
          ),

          // رجوع (أعلى اليمين) و تشغيل
          Positioned(
            right: 25,
            top: 25,
            child: GlowButton(
              sound: Sfx.back,
              onTap: () => Navigator.of(context).maybePop(),
              child: SizedBox(width: 200, height: 100, child: Image.asset('assets/images/a1c.webp', fit: BoxFit.contain)),
            ),
          ),
          _toolsBar(),
          Positioned(
            right: 25,
            top: h / 2 - 10,
            child: GlowButton(
              sound: null, // _play يختار التأكيد أو الخطأ
              onTap: _play,
              child: SizedBox(width: 200, height: 100, child: Image.asset('assets/images/a1d.webp', fit: BoxFit.contain)),
            ),
          ),
        ],
      ),
    );
  }


  // ───── الشريط الدائم تحت الكرت ─────
  /// نجمة زر التقييم: مفرّغة قبل التقييم، وتمتلئ بالأزرق من الأسفل بنسبة نجوم اختياره (4 من 5 = 80%).
  Widget _ratingStar(int r) {
    const blue = Color(0xFF3380F2);
    return SizedBox(
      width: 46,
      height: 46,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Icon(Icons.star_border_rounded, size: 46, color: r > 0 ? blue : Colors.white70),
          if (r > 0)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: ClipRect(
                child: Align(
                  alignment: Alignment.bottomCenter,
                  heightFactor: (r.clamp(1, 5)) / 5,
                  child: const Icon(Icons.star_rounded, size: 46, color: blue),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _actionBar() {
    Widget btn(Object icon, String label, bool on, Color onColor, VoidCallback tap) => GlowButton(
          sound: null, // كل زر يشغّل صوته
          onTap: tap,
          child: SizedBox(
            width: 130,
            height: 90,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                icon is Widget ? icon : (icon is String ? KIcon(icon, 56) : Icon(icon as IconData, size: 46, color: on ? onColor : Colors.white70)),
                Text(label,
                    style: TextStyle(
                        fontSize: 22,
                        color: on ? Colors.white : Colors.white60,
                        decoration: TextDecoration.none)),
              ],
            ),
          ),
        );
    return Container(
      height: 110,
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.88),
        borderRadius: BorderRadius.circular(55),
        border: Border.all(color: AppColors.popupBorder, width: 4),
        boxShadow: const [BoxShadow(color: Color.fromRGBO(74, 2, 60, 0.745), blurRadius: 20)],
      ),
      child: Row(
        textDirection: TextDirection.ltr,
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          btn(_ratingStar(_myRate), _myRate > 0 ? 'تقييمي $_myRate' : 'تقييم', _myRate > 0, const Color(0xFF3380F2), _rate),
          btn(_fav ? KIcons.hearts : KIcons.heart, 'مفضلة', _fav,
              const Color(0xFF7CC4FF), _toggleFav),
        ],
      ),
    );
  }

  // ───── شريط التبديل السفلي ─────
  static const _tabs = [
    (0, Icons.photo_library_rounded, 'معرض'),
    (1, Icons.notes_rounded, 'وصف'),
    (2, Icons.groups_rounded, 'طاقم'),
  ];

  Widget _tabsBar() {
    final visible = [for (final t in _tabs) if (_active[t.$1]) t];
    if (visible.isEmpty) return const SizedBox.shrink();
    final sel = _active[_selected] ? _selected : visible.first.$1;
    return Container(
      height: 100,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.88),
        borderRadius: BorderRadius.circular(50),
        border: Border.all(color: AppColors.popupBorder, width: 4),
        boxShadow: const [BoxShadow(color: Color.fromRGBO(74, 2, 60, 0.745), blurRadius: 20)],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        textDirection: TextDirection.ltr,
        children: [
          for (final t in visible)
            GlowButton(
              onTap: () => setState(() => _selected = t.$1),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                width: 150,
                height: 80,
                margin: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(
                  color: sel == t.$1 ? AppColors.popupBorder.withOpacity(0.35) : Colors.transparent,
                  borderRadius: BorderRadius.circular(40),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(t.$2, size: 40, color: sel == t.$1 ? Colors.white : Colors.white60),
                    Text(
                      t.$3,
                      style: TextStyle(
                        fontSize: 24,
                        color: sel == t.$1 ? Colors.white : Colors.white60,
                        decoration: TextDecoration.none,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ───── شريط الأدوات (ينزلق من الزر أعلى اليسار) ─────

  List<(Object, String, VoidCallback)> get _tools => [
        (Icons.flag_rounded, 'إبلاغ', _report),
        (const KPair(KIcons.shareOutline, KIcons.share), 'مشاركة', _shareApp),
      ];

  Widget _toolsBar() {
    final tools = _tools;
    const btn = 110.0;
    return Positioned(
      left: 25,
      top: 25,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
        width: _toolsOpen ? 100.0 + tools.length * btn : 100.0,
        height: 100,
        clipBehavior: Clip.hardEdge,
        decoration: BoxDecoration(
          color: Colors.black.withOpacity(_toolsOpen ? 0.88 : 0.0),
          borderRadius: BorderRadius.circular(50),
          border: Border.all(color: _toolsOpen ? AppColors.popupBorder : Colors.transparent, width: 4),
        ),
        child: Row(
          textDirection: TextDirection.ltr,
          children: [
            GlowButton(
              sound: null, // صوت الفتح/الإغلاق يُشغَّل أدناه
              onTap: () {
                SoundFx.instance.play(_toolsOpen ? Sfx.close : Sfx.open);
                setState(() => _toolsOpen = !_toolsOpen);
              },
              child: SizedBox(
                width: 100,
                height: 100,
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  // مغلق: a2a (أربعة مربعات) — مفتوح: a1z (المعيّن المائل)، بتلاشي متبادل
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      AnimatedOpacity(
                        opacity: _toolsOpen ? 0 : 1,
                        duration: const Duration(milliseconds: 250),
                        child: Image.asset(
                          'assets/images/a2a.webp',
                          fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) =>
                              const Icon(Icons.apps_rounded, size: 64, color: Colors.white),
                        ),
                      ),
                      AnimatedOpacity(
                        opacity: _toolsOpen ? 1 : 0,
                        duration: const Duration(milliseconds: 250),
                        child: Image.asset(
                          'assets/images/a1z.webp',
                          fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) =>
                              const Icon(Icons.apps_rounded, size: 64, color: Colors.white),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: IgnorePointer(
                ignoring: !_toolsOpen,
                child: ClipRect(
                  child: OverflowBox(
                    alignment: Alignment.centerLeft,
                    minWidth: 0,
                    maxWidth: tools.length * btn,
                    child: AnimatedOpacity(
                      opacity: _toolsOpen ? 1 : 0,
                      duration: const Duration(milliseconds: 220),
                      child: Row(
                        textDirection: TextDirection.ltr,
                        children: [
                          for (final t in tools)
                            GlowButton(
                              onTap: t.$3,
                              child: SizedBox(
                                width: btn,
                                height: 100,
                                child: t.$1 is KPair
                                    ? KIconPress(t.$1 as KPair, 78)
                                    : (t.$1 is String ? KIcon(t.$1 as String, 78) : Icon(t.$1 as IconData, size: 60, color: Colors.white)),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _shareApp() async {
    setState(() => _toolsOpen = false);
    await shareAppLink(context);
  }


  /// إبلاغ عن مشكلة في اللعبة (المنطق في details_parts.dart).
  Future<void> _report() async {
    setState(() => _toolsOpen = false);
    await reportGame(context, game, main, details);
  }


  // ───── الكاروسيل السفلي ─────
  Widget _carousel() {
    final visible = [for (var i = 0; i < 3; i++) if (_active[i]) i];
    if (visible.isEmpty) return const SizedBox.shrink();
    var sel = visible.contains(_selected) ? _selected : visible.first;
    final pos = visible.indexOf(sel);

    Widget page(int i) {
      switch (i) {
        case 0:
          return detailsPage('معرض الصور', specialGallery(_special));
        case 1:
          return detailsPage('الوصف', descriptionBox(_description, _credit));
        default:
          return detailsPage('الطاقم', castList(_cast));
      }
    }

    return GestureDetector(
      onHorizontalDragEnd: (d) {
        final v = d.primaryVelocity ?? 0;
        // RTL: سحب لليسار = التالي
        final dir = v > 0 ? 1 : (v < 0 ? -1 : 0);
        final np = (pos + dir).clamp(0, visible.length - 1).toInt();
        setState(() => _selected = visible[np]);
      },
      child: ClipRect(
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: pos.toDouble()),
          duration: const Duration(milliseconds: 400),
          curve: Curves.easeOutSine,
          builder: (_, p, __) => Stack(
            children: [
              for (var k = 0; k < visible.length; k++)
                Positioned(
                  left: (p - k) * 1080,
                  top: 0,
                  width: 1080,
                  height: 550,
                  child: page(visible[k]),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
