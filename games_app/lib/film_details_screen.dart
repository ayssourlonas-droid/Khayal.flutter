import 'dart:math' as math;
import 'dart:typed_data';

import 'ui_icons.dart';
import 'rating_service.dart';
import 'rate_popup.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'l10n.dart';
import 'alert_popup.dart';
import 'app_state.dart';
import 'colors.dart';
import 'data_repository.dart' show ImageStore;
import 'design.dart';
import 'details_parts.dart';
import 'favorites.dart';
import 'film_data.dart';
import 'film_player_screen.dart'; // [مشغل]
import 'ads_manager.dart';
import 'nav.dart';
import 'glow_button.dart';
import 'sound_fx.dart';

Map<String, dynamic> _m(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List _l(dynamic v) => v is List ? v : const [];

const _reportReasons = [
  'الفيلم لا يعمل',
  'شاشة سوداء أو لا صوت',
  'تقطّع أو بطء شديد',
  'الترجمة أو الصوت غير صحيح',
  'محتوى غير مناسب',
  'مخالفة حقوق / رخصة',
  'مشكلة أخرى',
];

/// صفحة تفاصيل الفيلم — نسخة من DetailsScreen (التي تقابل DetailsScreen.gd/.tscn) بنفس الرسم والأبعاد.
/// الفروق: بيانات من FilmState، مفاتيح الحفظ بادئتها «film_»، سطر الاعتماد والرخصة للفيلم،
/// والبلاغ بأسباب الأفلام. أجزاء الكاروسيل (المعرض/الوصف/الطاقم) والتقييمات تُستعمل كما هي من details_parts.dart.
class FilmDetailsScreen extends StatefulWidget {
  /// خطّاف التشغيل: يُضبط حين يجهز مشغّل الأفلام (يستلم بيانات الفيلم).
  /// ما دام null تظهر رسالة «المشغّل قيد الإعداد» عند الضغط على زر التشغيل.
  static void Function(Map<String, dynamic> film)? onPlay;

  const FilmDetailsScreen({super.key});

  @override
  State<FilmDetailsScreen> createState() => _FilmDetailsScreenState();
}

class _FilmDetailsScreenState extends State<FilmDetailsScreen> with SingleTickerProviderStateMixin {
  late final Map<String, dynamic> film = FilmState.currentFilm;
  late final Map<String, dynamic> main = _m(film['main_scene']);
  late final Map<String, dynamic> details = _m(film['details_scene']);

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

  // إعجاب / تقييمي الشخصي: يُحفظان على هذا الجهاز فقط. المفضلة تشترك مع قائمة «المفضلة» في الرئيسية.
  bool _liked = false;
  int _myRate = 0;
  String get _fid => FilmConfig.key(film);
  void _onRatings() {
    if (mounted) setState(() {});
  }
  bool get _fav => Favorites.instance.isFav(_fid);

  late final List<Map<String, dynamic>> _special;
  late final List<Map<String, dynamic>> _cast;
  late final String _description;
  late final String _credit; // سطر الإنتاج والرخصة: يُعرض منفصلاً بلون مختلف تحت الوصف

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((d) => _t.value = d.inMicroseconds / 1e6)..start();

    Favorites.instance.ensureLoaded();
    _loadFlags();
    RatingService.instance.rev.addListener(_onRatings);
    RatingService.instance.load();
    _posterBytes = FilmState.currentPoster;
    _bgBytes = FilmState.currentBackground;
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
    _credit = FilmLibrary.creditLine(film).trim();
    _cast = _l(details['cast']).map(_m).toList();

    var special = _l(details['special_items']).map(_m).toList();
    if (special.isEmpty) {
      final u1 = (details['extra_image_1'] ?? '').toString().trim();
      final u2 = (details['extra_image_2'] ?? '').toString().trim();
      if (u1.startsWith('http') || u2.startsWith('http')) {
        special = [
          {
            'item_name': main['title_ar'] ?? '',
            'main_photo_url': u1,
            'sub_photo_url': u2,
          }
        ];
      }
    }
    _special = special;

    FilmState.currentVideoUrl = (details['video_url'] ?? '').toString();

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
        _liked = sp.getBool('like_$_fid') ?? false;
      });
      final mine = await RatingService.instance.mine(_fid);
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
    _saveFlag('like_$_fid', _liked);
  }

  void _toggleFav() {
    SoundFx.instance.play(Sfx.tap);
    Favorites.instance.toggle(_fid);
  }

  Future<void> _rate() async {
    SoundFx.instance.play(Sfx.open);
    final item = _fid;
    if (!RatingService.valid(item)) {
      await showAlertPopup(context, title: 'التقييم', message: 'التقييم غير متاح لهذا العمل حالياً.');
      return;
    }
    var name = (main['title_ar'] ?? '').toString().trim();
    if (name.isEmpty) name = (main['title_en'] ?? '').toString().trim();
    final r = await showRatePopup(context, item: item, name: name, film: true, mine: _myRate);
    if (r != null && mounted) setState(() => _myRate = r);
  }

  @override
  void dispose() {
    RatingService.instance.rev.removeListener(_onRatings);
    _ticker.dispose();
    _t.dispose();
    super.dispose();
  }

  // ───── المسلسلات: اختيار الحلقة ─────
  Future<FilmEpisode?> _pickEpisode() async {
    final eps = film.episodes;
    if (eps.isEmpty) return null;
    String last = '';
    try {
      final sp = await SharedPreferences.getInstance();
      last = sp.getString('film_last_ep_${FilmConfig.key(film)}') ?? '';
    } catch (_) {}
    final seasons = {for (final e in eps) e.season}.toList()..sort();
    var season = eps.firstWhere((e) => e.key == last, orElse: () => eps.first).season;
    if (!mounted) return null;
    return showModalBottomSheet<FilmEpisode>(
      context: context,
      backgroundColor: const Color(0xFF14142B),
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setS) {
        final list = eps.where((e) => e.season == season).toList();
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.75),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const SizedBox(height: 12),
              if (seasons.length > 1)
                SizedBox(
                  height: 44,
                  child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
                    for (final s in seasons)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text('الموسم $s'),
                          selected: s == season,
                          onSelected: (_) => setS(() => season = s),
                        ),
                      ),
                  ]),
                ),
              Flexible(
                child: ListView(shrinkWrap: true, children: [
                  for (final e in list)
                    ListTile(
                      leading: Icon(e.key == last ? Icons.history : Icons.play_circle_outline, color: Colors.white70),
                      title: Text(e.label),
                      subtitle: e.minutes > 0 ? Text('${e.minutes} د') : null,
                      onTap: () => Navigator.pop(ctx, e),
                    ),
                ]),
              ),
              const SizedBox(height: 8),
            ]),
          ),
        );
      }),
    );
  }

  // ───── التشغيل ─────
  Future<void> _play() async {
    // فيلم بلا رابط فيديو https لا يُشغَّل
    if (FilmLibrary.validate(film).isNotEmpty) {
      SoundFx.instance.play(Sfx.error);
      return;
    }
    final hook = FilmDetailsScreen.onPlay;
    if (hook != null) {
      hook(film);
      return;
    }
    SoundFx.instance.play(Sfx.confirm);
    if (film.isSeries) {
      final ep = await _pickEpisode();
      if (ep == null || !mounted) return;
      FilmState.currentEpisode = ep.raw;
      FilmState.currentVideoUrl = ep.url;
    } else {
      FilmState.currentEpisode = null;
      FilmState.currentVideoUrl = ((details['video_url']) ?? '').toString().trim();
    }
    FilmState.lastWatched = film;
    // إعلان بيني ثم المشغّل (نفس مسار تشغيل الألعاب)
    AdsManager.instance.showInterstitialThen(() => Nav.push(const FilmPlayerScreen()));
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
    final tags = _l(film['category_tags']).map((e) => e.toString()).toList();
    final primary = tags.isNotEmpty ? tags.first : (details['category'] ?? '').toString();
    final minutes = int.tryParse((details['duration_min'] ?? '').toString());
    final secondary = [
      if (tags.length > 1) tags.skip(1).join(' • '),
      if (minutes != null && minutes > 0) '$minutes د',
    ].join('  |  ');
    final year = (film['release_year'] ?? '').toString();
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
            child: ListenableBuilder(listenable: Favorites.instance, builder: (_, __) => _actionBar()),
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
                        child: OutlinedText(year, size: 45, outline: 10, outlineColor: AppColors.purpleOutline),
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
                  ratingRow(yellow, 'assets/images/a1q.webp', const Color.fromRGBO(251, 0, 255, 0.392), 'IMDB'),
                  const SizedBox(height: 10),
                  ratingRow(top, 'assets/images/a1r.webp',
                      const Color.fromRGBO(178, 0, 173, 0.392), 'الأعلى'),
                  const SizedBox(height: 10),
                  ratingRow((RatingService.instance.info(_fid)?.score ?? 0) * 20, 'assets/images/a1s.webp',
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
          Positioned(right: 25, top: h / 2 + 100, width: 200, child: _langBadges()),
          Positioned(
            right: 25,
            top: h / 2 - 10,
            child: GlowButton(
              sound: null, // _play يختار التأكيد أو الخطأ
              onTap: _play,
              child: SizedBox(width: 200, height: 100, child: KIcon(KIcons.kLogo, 100)), // شعار K: الدخول لمشاهدة الفيلم
            ),
          ),
        ],
      ),
    );
  }

  // ───── الدبلجات والترجمات المتوفرة (مؤشران تحت زر المشاهدة) ─────
  List<FilmTrack> get _dubs {
    final l = film.audioTracks;
    if (l.isNotEmpty) return l;
    return (film.isSeries && film.episodes.isNotEmpty) ? film.episodes.first.audio : const <FilmTrack>[];
  }

  List<FilmTrack> get _subTracks {
    final l = film.subtitleTracks;
    if (l.isNotEmpty) return l;
    return (film.isSeries && film.episodes.isNotEmpty) ? film.episodes.first.subs : const <FilmTrack>[];
  }

  String _trackLabel(FilmTrack t) => t.title.isNotEmpty ? t.title : (L10n.options[t.lang] ?? (t.lang.isNotEmpty ? t.lang : '—'));

  Widget _langBadges() {
    Widget badge(String asset, List<FilmTrack> tracks, String title) => GlowButton(
          onTap: () => showAlertPopup(context,
              title: title, message: tracks.map(_trackLabel).join('، '), buttons: const [PopupBtn(' موافق ', 2)]),
          child: SizedBox(
            width: 96,
            height: 100,
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              KIcon(asset, 64),
              Text('${tracks.length}', style: const TextStyle(fontSize: 30, color: Colors.white, fontWeight: FontWeight.w700)),
            ]),
          ),
        );
    final dubs = _dubs, subs = _subTracks;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      textDirection: TextDirection.rtl,
      children: [
        if (dubs.length > 1) badge(KIcons.voiceVideo, dubs, 'الدبلجات المتوفرة'),
        if (subs.isNotEmpty) badge(KIcons.translate, subs, 'الترجمات المتوفرة'),
      ],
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
    final fav = _fav;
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
          btn(fav ? KIcons.hearts : KIcons.heart, 'مفضلة', fav,
              const Color(0xFF7CC4FF), _toggleFav),
        ],
      ),
    );
  }

  // ───── شريط التبديل السفلي ─────
  static const _tabs = [
    (0, Icons.photo_library_rounded, 'معرض'),
    (1, Icons.notes_rounded, 'القصة'),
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
  List<(IconData, String, VoidCallback)> get _tools => [
        (Icons.flag_rounded, 'إبلاغ', _report),
        (Icons.ios_share_rounded, 'مشاركة', _shareApp),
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
                          errorBuilder: (_, __, ___) => const Icon(Icons.apps_rounded, size: 64, color: Colors.white),
                        ),
                      ),
                      AnimatedOpacity(
                        opacity: _toolsOpen ? 1 : 0,
                        duration: const Duration(milliseconds: 250),
                        child: Image.asset(
                          'assets/images/a1z.webp',
                          fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) => const Icon(Icons.apps_rounded, size: 64, color: Colors.white),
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
                                child: Icon(t.$1, size: 60, color: Colors.white),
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

  /// إبلاغ عن مشكلة في الفيلم: يختار المشاهد السبب فيُجهَّز نص البلاغ ويُفتح بريد/واتساب الدعم.
  /// (لا خادم لدينا: النص يُنسخ أيضاً إلى الحافظة.)
  Future<void> _report() async {
    setState(() => _toolsOpen = false);
    final reason = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF14091F),
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('ما المشكلة في هذا الفيلم؟',
                    style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
              ),
              for (final r in _reportReasons)
                ListTile(title: Text(r, style: const TextStyle(color: Colors.white)), onTap: () => Navigator.pop(c, r)),
              ListTile(
                  title: const Text('إلغاء', style: TextStyle(color: Colors.white54)),
                  onTap: () => Navigator.pop(c)),
            ],
          ),
        ),
      ),
    );
    if (reason == null || !mounted) return;

    String version = '';
    try {
      version = (await PackageInfo.fromPlatform()).version;
    } catch (_) {}
    final title = (main['title_ar'] ?? '').toString();
    final subject = 'بلاغ عن فيلم: $title';
    final body = 'الفيلم: $title (#${film['id'] ?? ''})\n'
        'المشكلة: $reason\n'
        'المصدر: ${details['source_url'] ?? ''}\n'
        'إصدار التطبيق: $version';
    await Clipboard.setData(ClipboardData(text: '$subject\n$body'));

    String? target;
    if (AppState.supportEmail.isNotEmpty) {
      target = 'mailto:${AppState.supportEmail}?subject=${Uri.encodeComponent(subject)}&body=${Uri.encodeComponent(body)}';
    } else if (AppState.supportWhatsappUrl.isNotEmpty) {
      target = AppState.supportWhatsappUrl;
    }
    if (target != null) {
      try {
        await launchUrl(Uri.parse(target), mode: LaunchMode.externalApplication);
      } catch (_) {}
    }
    if (!mounted) return;
    await showAlertPopup(context,
        title: 'شكراً لك ✅',
        message: target == null
            ? 'وسيلة التواصل غير متوفرة الآن، لكن نُسخ نص البلاغ؛ أرسله لنا لاحقاً.'
            : 'جُهّز البلاغ وفُتح تطبيق الإرسال. إن لم يظهر فقد نُسخ النص إلى الحافظة.',
        buttons: const [PopupBtn(' موافق ', 2)]);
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
          return detailsPage('القصة', descriptionBox(_description, _credit));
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
