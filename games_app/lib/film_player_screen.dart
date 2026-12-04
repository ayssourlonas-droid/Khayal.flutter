import 'dart:async';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'l10n.dart';
import 'ads_manager.dart';
import 'error_reporter.dart';
import 'film_data.dart';
import 'film_player_widgets.dart';
import 'ui_icons.dart';

/// مشغّل الأفلام — يقابل VideoPlayer.gd + VideoUI.gd في جودوت، لكن بمحرك media_kit (libmpv/FFmpeg).
/// الميزات: روابط https مباشرة (MP4/MKV/WebM/HLS)، تحميل مسبق (buffering)، شريط تقديم بمنطقة آمنة،
/// نقر مزدوج للتقديم/الرجوع بمدة يختارها المستخدم، استئناف من آخر موضع، ترجمة خارجية أو مدمجة بمظهر قابل للتعديل،
/// مسارات صوت، سرعة التشغيل، وإبقاء الشاشة مضيئة. يُفتح بالعرض الأفقي ويعيد العمودي عند الخروج.
class FilmPlayerScreen extends StatefulWidget {
  const FilmPlayerScreen({super.key});

  @override
  State<FilmPlayerScreen> createState() => _FilmPlayerScreenState();
}

class _FilmPlayerScreenState extends State<FilmPlayerScreen> with WidgetsBindingObserver {
  late final Player _player = Player(configuration: const PlayerConfiguration(bufferSize: 64 * 1024 * 1024));
  late final VideoController _video = VideoController(_player);
  final List<StreamSubscription> _subs = [];

  late final Map<String, dynamic> _film = FilmState.currentFilm;
  late final FilmEpisode? _ep = FilmState.currentEpisode == null ? null : FilmEpisode.fromMap(FilmState.currentEpisode);
  late final String _id = FilmConfig.key(_film) + (_ep == null ? '' : '_${_ep!.key}');
  late final String _url = FilmState.currentVideoUrl;

  Duration _pos = Duration.zero, _dur = Duration.zero, _buf = Duration.zero;
  bool _playing = false, _buffering = true, _ready = false, _controls = true, _ended = false;
  String? _error;
  String _errDetail = ''; // نص خطأ المحرك (للتشخيص)
  bool _triedSoftware = false; // جرّبنا فك الترميز البرمجي بدل العتاد
  int _netRetries = 0; // إعادات المحاولة عند أخطاء الشبكة (دون تغيير طريقة فك الترميز)

  // تشخيص التقطيع: عدد مرات توقف التشغيل لانتظار البيانات (يشمل التوقف بعد التقديم)
  int _stalls = 0, _stallMs = 0;
  DateTime? _stallStart;
  bool _diagSent = false;
  Timer? _diagTimer;

  // التقديم
  bool _dragging = false;
  double _dragRatio = 0;
  int _skip = 10;
  double _vol = 100, _volBefore = 100; // مستوى الصوت 0..100 (الأيقونة تتبدل حسب المستوى)
  bool _fbVisible = false, _fbForward = true;
  Timer? _fbTimer, _hideTimer, _saveTimer;
  int _tapSide = 0; // -1 يسار، 1 يمين
  Offset? _lastTap;
  DateTime _lastTapAt = DateTime(2000);

  // الترجمة
  SubStyle _subStyle = const SubStyle();
  String _subText = '';
  bool _subOn = true, _stylePanel = false;
  // مسارات منفصلة: الفيديو صورة فقط، والصوت والترجمة ملفات مستقلة (توفير للمساحة)
  late final List<FilmTrack> _audios = (_ep != null && _ep!.audio.isNotEmpty) ? _ep!.audio : _film.audioTracks;
  late final List<FilmTrack> _subTracks = (_ep != null && _ep!.subs.isNotEmpty) ? _ep!.subs : _film.subtitleTracks;
  int _audioIdx = -1; // -1 = صوت الملف نفسه (إن وُجد)
  int _subIdx = -1; // -1 = بدون ترجمة

  // العرض
  BoxFit _fit = BoxFit.contain;
  double _rate = 1.0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AdsManager.instance.hideBanner();
    SystemChrome.setPreferredOrientations(
        [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    WakelockPlus.enable();

    _listen();
    _tune().then((_) {
      if (mounted) _start();
    });
    // كل 20 ثانية: إن تقطّع التشغيل كثيراً نرسل بلاغ تشخيص واحداً (يظهر في شاشة الأخطاء بالمتحكم)
    _diagTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (!_diagSent && _stalls >= 3 && _stallMs >= 5000) _diagReport();
    });
    FilmPlayerPrefs.loadSkip().then((v) => mounted ? setState(() => _skip = v) : null);
    SubStyle.load().then((v) => mounted ? setState(() => _subStyle = v) : null);
    _scheduleHide();
  }

  /// ضبط تحميل الشبكة قبل الفتح: انتظار أطول قبل استئناف التشغيل بعد نفاد المخزّن (توقف واحد أطول بدل تقطيع متكرر)،
  /// وقراءة أبعد للأمام، وإعادة اتصال تلقائية إن قطع الخادم الاتصال (archive.org يفعل ذلك أحياناً).
  Future<void> _tune() async {
    final pl = _player.platform as dynamic;
    const opts = {
      'cache-pause-wait': '6',
      'cache-secs': '120',
      'demuxer-readahead-secs': '60',
      'network-timeout': '25',
      'stream-lavf-o': 'reconnect=1,reconnect_streamed=1,reconnect_delay_max=5',
    };
    for (final e in opts.entries) {
      try {
        await pl.setProperty(e.key, e.value);
      } catch (_) {}
    }
  }

  bool _looksNetwork(String d) {
    final t = d.toLowerCase();
    return t.contains('failed to open') ||
        t.contains('http') ||
        t.contains('tls') ||
        t.contains('timed out') ||
        t.contains('connection') ||
        t.contains('network') ||
        t.contains('i/o error');
  }

  String get _host => Uri.tryParse(_url)?.host ?? '';

  void _diagLog(String extra) {
    final id = '${FilmState.currentFilm['id'] ?? ''}${_ep == null ? '' : ' ${_ep!.key}'}';
    ErrorReporter.log(
        'تقطّع مشغّل الفيلم $id ($_host): توقفات=$_stalls مجموعها=${(_stallMs / 1000).round()}ث عند ${_pos.inSeconds}ث؛ $extra',
        level: 'warning',
        ctx: 'film:$id $_host');
  }

  Future<void> _diagReport() async {
    _diagSent = true;
    final pl = _player.platform as dynamic;
    Future<String> g(String k) async {
      try {
        return '${await pl.getProperty(k)}';
      } catch (_) {
        return '?';
      }
    }

    final hw = await g('hwdec-current');
    final fmt = await g('video-format');
    final w = await g('width');
    final h = await g('height');
    final drop = await g('decoder-frame-drop-count');
    final vodrop = await g('vo-drop-frame-count');
    final speed = await g('cache-speed');
    _diagLog('فك=$hw صيغة=$fmt ${w}x$h إسقاط=$drop/$vodrop سرعة_الشبكة=${speed}B/s');
  }

  /// فشل التشغيل. أخطاء الشبكة (فتح الرابط، مهلة، انقطاع) نعيد فيها المحاولة بالإعدادات نفسها مرتين قبل أي تغيير.
  /// وغيرها: المحاولة الأولى تلقائياً بفك ترميز برمجي (hwdec=no) فبعض الأجهزة تُفسد فك العتاد،
  /// وإن فشلت أيضاً تظهر الرسالة مع نص الخطأ.
  Future<void> _fail(String detail) async {
    if (_looksNetwork(detail) && _netRetries < 2) {
      _netRetries++;
      if (mounted) setState(() => _buffering = true);
      await Future.delayed(Duration(seconds: 2 * _netRetries));
      if (!mounted) return;
      await _start();
      return;
    }
    if (!_triedSoftware) {
      _triedSoftware = true;
      try {
        await (_player.platform as dynamic).setProperty('hwdec', 'no');
      } catch (_) {}
      if (mounted) setState(() => _buffering = true);
      await _start();
      return;
    }
    if (mounted) {
      setState(() {
        _error = 'تعذّر تشغيل الفيلم — قد يكون الرابط معطّلاً أو الصيغة غير مدعومة';
        _errDetail = detail;
      });
    }
    // بلاغ مجهول إلى شاشة الأخطاء في المتحكم: رقم الفيلم ومضيف الرابط فقط (لا الرابط كاملاً)
    final id = '${FilmState.currentFilm['id'] ?? ''}';
    final host = Uri.tryParse(_url)?.host ?? '';
    final epk = _ep == null ? '' : ' ${_ep!.key}';
    ErrorReporter.log('مشغّل الفيلم $id$epk ($host): $detail', level: 'error', ctx: 'film:$id$epk $host');
  }

  Future<void> _start() async {
    if (!_url.startsWith('https://')) {
      setState(() => _error = 'رابط الفيلم غير صالح');
      return;
    }
    if (_ep != null) {
      // آخر حلقة شاهدتها (لتمييزها في قائمة الحلقات)
      SharedPreferences.getInstance().then((p) => p.setString('film_last_ep_${FilmConfig.key(_film)}', _ep!.key)).catchError((_) => false);
    }
    final saved = await FilmPlayerPrefs.loadPos(_id);
    try {
      await _player.open(Media(_url, start: saved > 5 ? Duration(seconds: saved) : null));
      // الصوت: آخر لغة اخترتها، وإلا لغة الواجهة، وإلا أول مسار
      final aLang = await FilmPlayerPrefs.loadLang('film_audio_lang');
      var ai = _audios.indexWhere((t) => t.lang == aLang);
      if (ai < 0) ai = _audios.indexWhere((t) => t.lang == L10n.resolved);
      if (ai < 0 && _audios.isNotEmpty) ai = 0;
      if (ai >= 0) await _setAudio(ai, remember: false);
      // الترجمة: آخر اختيار فقط ('off' = بدون)، وأول مرة بدون ترجمة
      final sLang = await FilmPlayerPrefs.loadLang('film_sub_lang');
      final si = sLang.isEmpty || sLang == 'off' ? -1 : _subTracks.indexWhere((t) => t.lang == sLang);
      if (si >= 0) await _setSub(si, remember: false);
    } catch (e) {
      if (mounted) _fail('$e');
    }
  }

  void _listen() {
    final s = _player.stream;
    _subs.addAll([
      s.position.listen((v) {
        if (!mounted) return;
        if (!_dragging) setState(() => _pos = v);
      }),
      s.duration.listen((v) {
        if (mounted) setState(() {
          _dur = v;
          if (v > Duration.zero) _ready = true;
        });
      }),
      s.buffer.listen((v) => mounted ? setState(() => _buf = v) : null),
      s.playing.listen((v) {
        if (!mounted) return;
        setState(() => _playing = v);
        v ? WakelockPlus.enable() : WakelockPlus.disable();
      }),
      s.buffering.listen((v) {
        if (!mounted) return;
        setState(() => _buffering = v);
        if (v) {
          if (_ready && _stallStart == null) {
            _stallStart = DateTime.now();
            _stalls++;
          }
        } else if (_stallStart != null) {
          _stallMs += DateTime.now().difference(_stallStart!).inMilliseconds;
          _stallStart = null;
        }
      }),
      s.completed.listen((v) {
        if (!mounted || !v) return;
        setState(() {
          _ended = true;
          _controls = true;
        });
        FilmPlayerPrefs.savePos(_id, 0); // انتهى: لا استئناف
        if (_nextEpisode != null) Future.delayed(const Duration(seconds: 3), _goNext); // المسلسل: الحلقة التالية
      }),
      s.error.listen((e) {
        if (!mounted || e.isEmpty) return;
        // خطأ mpv قد يكون عابراً (فك ترميز إطار) والفيلم يعمل: ننتظر 3 ثوانٍ ونحكم بتقدّم التشغيل لا بالخطأ نفسه
        final at = _player.state.position;
        Timer(const Duration(seconds: 3), () {
          if (!mounted || _error != null) return;
          final progressed = _player.state.playing && _player.state.position > at + const Duration(milliseconds: 500);
          if (!progressed) _fail(e);
        });
      }),
      s.subtitle.listen((lines) {
        if (!mounted) return;
        final t = lines.where((l) => l.trim().isNotEmpty).join('\n');
        if (t != _subText) setState(() => _subText = t);
      }),
    ]);
    // حفظ موضع الاستئناف كل 5 ثوانٍ
    _saveTimer = Timer.periodic(const Duration(seconds: 5), (_) => _savePos());
  }

  /// الحلقة التالية في المسلسل (null للأفلام أو آخر حلقة).
  FilmEpisode? get _nextEpisode {
    final e = _ep;
    if (e == null) return null;
    final all = _film.episodes;
    final i = all.indexWhere((x) => x.key == e.key);
    return (i >= 0 && i + 1 < all.length) ? all[i + 1] : null;
  }

  void _goNext() {
    final n = _nextEpisode;
    if (n == null || !mounted || !_ended) return; // أُعيد التشغيل أو غادر المستخدم
    FilmState.currentEpisode = n.raw;
    FilmState.currentVideoUrl = n.url;
    Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const FilmPlayerScreen()));
  }

  void _savePos() {
    if (!_ready || _ended) return;
    FilmPlayerPrefs.savePos(_id, _player.state.position.inSeconds);
  }

  // ───── العناصر المساعدة ─────
  void _toggleMute() {
    if (_vol > 0) {
      _volBefore = _vol;
      _vol = 0;
    } else {
      _vol = _volBefore > 0 ? _volBefore : 100;
    }
    _player.setVolume(_vol);
    setState(() {});
    _scheduleHide();
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _playing && !_dragging && !_stylePanel) setState(() => _controls = false);
    });
  }

  void _toggleControls() {
    setState(() => _controls = !_controls);
    if (_controls) _scheduleHide();
  }

  void _togglePlay() {
    if (_ended) {
      _player.seek(Duration.zero);
      setState(() => _ended = false);
    }
    _player.playOrPause();
    _scheduleHide();
  }

  Duration _clamp(Duration d) {
    if (d < Duration.zero) return Duration.zero;
    if (_dur > Duration.zero && d > _dur) return _dur;
    return d;
  }

  void _skipBy(bool forward) {
    final target = _clamp(_player.state.position + Duration(seconds: forward ? _skip : -_skip));
    _player.seek(target);
    setState(() {
      _pos = target;
      _fbForward = forward;
      _fbVisible = true;
    });
    _fbTimer?.cancel();
    _fbTimer = Timer(const Duration(milliseconds: 600), () => mounted ? setState(() => _fbVisible = false) : null);
  }

  /// نقرة واحدة تُظهر/تُخفي الأزرار، ونقرتان متتاليتان على أحد النصفين تقدّمان/ترجعان.
  void _onTap(TapDownDetails d, double width) {
    final now = DateTime.now();
    final side = d.localPosition.dx > width / 2 ? 1 : -1;
    final isDouble = now.difference(_lastTapAt) < const Duration(milliseconds: 280) && _tapSide == side;
    _lastTapAt = now;
    _tapSide = side;
    _lastTap = d.localPosition;
    if (isDouble) {
      _skipBy(side == 1);
      _lastTapAt = DateTime(2000);
    } else {
      Timer(const Duration(milliseconds: 290), () {
        if (mounted && _lastTap == d.localPosition && now == _lastTapAt) _toggleControls();
      });
    }
  }

  Future<void> _pickSkip() async {
    final v = await showSeekPicker(context, _skip);
    if (v != null) {
      setState(() => _skip = v);
      FilmPlayerPrefs.saveSkip(v);
    }
  }

  Future<void> _pickSheet<T>(String title, List<MapEntry<String, T>> items, T current, ValueChanged<T> onPick) async {
    _hideTimer?.cancel();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xEE14091F),
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              Padding(
                padding: const EdgeInsets.all(14),
                child: Text(title,
                    style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800)),
              ),
              for (final e in items)
                ListTile(
                  title: Text(e.key, style: const TextStyle(color: Colors.white)),
                  trailing: e.value == current ? const Icon(Icons.check_rounded, color: Color(0xFFE040FB)) : null,
                  onTap: () {
                    Navigator.pop(ctx);
                    onPick(e.value);
                  },
                ),
            ],
          ),
        ),
      ),
    );
    _scheduleHide();
  }

  String _trackName(FilmTrack t, int i, String fallback) {
    if (t.title.isNotEmpty) return t.title;
    if (t.lang.isNotEmpty) return L10n.options[t.lang] ?? t.lang;
    return '$fallback ${i + 1}';
  }

  Future<void> _setAudio(int i, {bool remember = true}) async {
    if (i < 0 || i >= _audios.length) return;
    final t = _audios[i];
    try {
      await _player.setAudioTrack(AudioTrack.uri(t.url, title: _trackName(t, i, 'صوت'), language: t.lang));
    } catch (_) {}
    if (mounted) setState(() => _audioIdx = i);
    if (remember) FilmPlayerPrefs.saveLang('film_audio_lang', t.lang);
  }

  Future<void> _setSub(int i, {bool remember = true}) async {
    if (i < 0) {
      await _player.setSubtitleTrack(SubtitleTrack.no());
      if (mounted) setState(() {
        _subIdx = -1;
        _subOn = false;
        _subText = '';
      });
      if (remember) FilmPlayerPrefs.saveLang('film_sub_lang', 'off');
      return;
    }
    if (i >= _subTracks.length) return;
    final t = _subTracks[i];
    try {
      await _player.setSubtitleTrack(SubtitleTrack.uri(t.url, title: _trackName(t, i, 'ترجمة'), language: t.lang));
    } catch (_) {}
    if (mounted) setState(() {
      _subIdx = i;
      _subOn = true;
    });
    if (remember) FilmPlayerPrefs.saveLang('film_sub_lang', t.lang);
  }

  void _subtitleMenu() {
    final items = <MapEntry<String, int>>[
      MapEntry('بدون ترجمة', -1),
      for (var i = 0; i < _subTracks.length; i++) MapEntry(_trackName(_subTracks[i], i, 'ترجمة'), i),
    ];
    _pickSheet<int>('الترجمة', items, _subIdx, (i) => _setSub(i));
  }

  void _audioMenu() {
    if (_audios.length < 2) return;
    final items = [for (var i = 0; i < _audios.length; i++) MapEntry(_trackName(_audios[i], i, 'صوت'), i)];
    _pickSheet<int>('الصوت', items, _audioIdx, (i) => _setAudio(i));
  }

  void _speedMenu() {
    const rates = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];
    _pickSheet<double>('سرعة التشغيل', [for (final r in rates) MapEntry('${r}x', r)], _rate, (r) {
      _player.setRate(r);
      setState(() => _rate = r);
    });
  }

  Future<void> _exit() async {
    _savePos();
    Navigator.of(context).maybePop();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _savePos();
      _player.pause();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _savePos();
    for (final s in _subs) {
      s.cancel();
    }
    _fbTimer?.cancel();
    _hideTimer?.cancel();
    _saveTimer?.cancel();
    _diagTimer?.cancel();
    if (!_diagSent && _stalls >= 3 && _stallMs >= 5000) _diagLog('عند الخروج');
    WakelockPlus.disable();
    // إيقاف المشغّل أولاً ثم التخلص منه (يقابل _exit_tree في جودوت)
    _player.stop();
    _player.dispose();
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp, DeviceOrientation.portraitDown]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    super.dispose();
  }

  // ───── الواجهة ─────
  @override
  Widget build(BuildContext context) {
    final title = ((FilmState.currentFilm['main_scene'] is Map
                ? (FilmState.currentFilm['main_scene']['title_ar'] ?? '')
                : '')
            .toString()) +
        (_ep == null ? '' : ' — ${_ep!.label}');
    final ratio = _dragging
        ? _dragRatio
        : (_dur.inMilliseconds <= 0 ? 0.0 : _pos.inMilliseconds / _dur.inMilliseconds);
    final bufRatio = _dur.inMilliseconds <= 0 ? 0.0 : _buf.inMilliseconds / _dur.inMilliseconds;
    final shownPos = _dragging ? Duration(milliseconds: (_dur.inMilliseconds * _dragRatio).round()) : _pos;

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _savePos();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Directionality(
          textDirection: TextDirection.rtl,
          child: LayoutBuilder(builder: (context, box) {
            return Stack(
              fit: StackFit.expand,
              children: [
                Video(
                  controller: _video,
                  controls: NoVideoControls,
                  fit: _fit,
                  fill: Colors.black,
                  subtitleViewConfiguration: const SubtitleViewConfiguration(visible: false),
                ),
                // طبقة اللمس
                GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTapDown: (d) => _onTap(d, box.maxWidth),
                  child: const SizedBox.expand(),
                ),
                if (_subOn && _subText.isNotEmpty)
                  Positioned(
                    left: 40,
                    right: 40,
                    bottom: _controls ? 100 : 28,
                    child: Center(child: SubtitleOverlay(text: _subText, style: _subStyle)),
                  ),
                Positioned.fill(
                  child: SeekFeedback(visible: _fbVisible, forward: _fbForward, seconds: _skip),
                ),
                if ((_buffering || !_ready) && _error == null)
                  const Center(child: CircularProgressIndicator(color: Color(0xFFE040FB))),
                if (_error != null) _errorView(),
                if (_controls && _error == null) ..._controlsLayer(title, ratio, bufRatio, shownPos),
                if (_stylePanel)
                  Align(
                    alignment: Alignment.centerRight,
                    child: SizedBox(
                      width: 340,
                      child: SubtitleStylePanel(
                        style: _subStyle,
                        onChanged: (s) => setState(() => _subStyle = s),
                        onClose: () {
                          _subStyle.save();
                          setState(() => _stylePanel = false);
                          _scheduleHide();
                        },
                      ),
                    ),
                  ),
              ],
            );
          }),
        ),
      ),
    );
  }

  Widget _errorView() => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.error_outline_rounded, color: Colors.white70, size: 56),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 60),
            child: Text(_error!,
                textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 18)),
          ),
          if (_errDetail.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(60, 8, 60, 0),
              child: Text(_errDetail,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(color: Colors.white54, fontSize: 12)),
            ),
          const SizedBox(height: 16),
          Row(mainAxisSize: MainAxisSize.min, children: [
            FilledButton(
              onPressed: () {
                setState(() {
                  _error = null;
                  _errDetail = '';
                  _buffering = true;
                });
                _start();
              },
              child: const Text('إعادة المحاولة'),
            ),
            const SizedBox(width: 12),
            OutlinedButton(onPressed: _exit, child: const Text('رجوع')),
          ]),
        ]),
      );

  List<Widget> _controlsLayer(String title, double ratio, double bufRatio, Duration shownPos) {
    Widget icon(IconData i, VoidCallback f, {String? tip}) => IconButton(
          onPressed: () {
            f();
            _scheduleHide();
          },
          tooltip: tip,
          icon: Icon(i, color: Colors.white, size: 28),
        );

    return [
      // شريط علوي
      Positioned(
        top: 0,
        left: 0,
        right: 0,
        child: Container(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 24),
          decoration: const BoxDecoration(
              gradient: LinearGradient(
                  begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.black87, Colors.transparent])),
          child: Row(children: [
            IconButton(onPressed: _exit, icon: const Icon(Icons.arrow_forward_rounded, color: Colors.white, size: 28)),
            Expanded(
              child: Text(title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
            ),
            icon(Icons.speed_rounded, _speedMenu, tip: 'السرعة'),
            if (_audios.length > 1)
              IconButton(
                onPressed: () {
                  _audioMenu();
                  _scheduleHide();
                },
                tooltip: 'الدبلجة',
                icon: KIcon(KIcons.voiceVideo, 34), // تبديل الدبلجات
              ),
            if (_subTracks.isNotEmpty)
              IconButton(
                onPressed: () {
                  _subtitleMenu();
                  _scheduleHide();
                },
                tooltip: 'الترجمة',
                icon: KIcon(KIcons.translate, 34),
              ),
            if (_subTracks.isNotEmpty)
              icon(Icons.text_fields_rounded, () => setState(() => _stylePanel = true), tip: 'مظهر الترجمة'),
            icon(Icons.timer_rounded, _pickSkip, tip: 'مدة التقديم'),
            IconButton(
              onPressed: () {
                // ثلاثة أوضاع: عادي ← ملء (قص الأطراف) ← طويل سينمائي (تمديد لملء الشاشة) ← عادي
                setState(() => _fit = _fit == BoxFit.contain ? BoxFit.cover : (_fit == BoxFit.cover ? BoxFit.fill : BoxFit.contain));
                _scheduleHide();
              },
              tooltip: _fit == BoxFit.contain ? 'ملء الشاشة' : (_fit == BoxFit.cover ? 'طويل سينمائي' : 'الحجم العادي'),
              icon: KIcon(_fit == BoxFit.contain ? KIcons.fitWide : (_fit == BoxFit.cover ? KIcons.fitFill : KIcons.fitTall), 34),
            ),
          ]),
        ),
      ),
      // الأزرار الوسطى
      Center(
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(
              iconSize: 44,
              onPressed: () => _skipBy(false),
              icon: const Icon(Icons.replay_10_rounded, color: Colors.white)),
          const SizedBox(width: 28),
          GestureDetector(
            onTap: _togglePlay,
            child: Container(
              width: 84,
              height: 84,
              decoration: const BoxDecoration(color: Colors.black45, shape: BoxShape.circle),
              child: Center(
                child: _ended
                    ? const Icon(Icons.replay_rounded, color: Color(0xFFE040FB), size: 56)
                    : KIcon(_playing ? KIcons.pause : KIcons.play, 54),
              ),
            ),
          ),
          const SizedBox(width: 28),
          IconButton(
              iconSize: 44,
              onPressed: () => _skipBy(true),
              icon: const Icon(Icons.forward_10_rounded, color: Colors.white)),
        ]),
      ),
      // الشريط السفلي
      Positioned(
        bottom: 0,
        left: 0,
        right: 0,
        child: Container(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
          decoration: const BoxDecoration(
              gradient: LinearGradient(
                  begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Colors.black87, Colors.transparent])),
          child: Row(children: [
            Text(fmtTime(shownPos), style: const TextStyle(color: Colors.white, fontSize: 16)),
            const SizedBox(width: 14),
            Expanded(
              // الشريط يعمل باتجاه يسار→يمين دائماً مهما كان اتجاه الواجهة
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: SafeSeekBar(
                  ratio: ratio,
                  buffered: bufRatio,
                  enabled: _ready,
                  onStart: () {
                    _hideTimer?.cancel();
                    setState(() {
                      _dragging = true;
                      _dragRatio = ratio;
                    });
                  },
                  onUpdate: (r) => setState(() => _dragRatio = r),
                  onEnd: (r) {
                    final t = Duration(milliseconds: (_dur.inMilliseconds * r).round());
                    _player.seek(t);
                    setState(() {
                      _dragging = false;
                      _pos = t;
                      _ended = false;
                    });
                    _scheduleHide();
                  },
                ),
              ),
            ),
            const SizedBox(width: 14),
            Text(fmtTime(_dur), style: const TextStyle(color: Colors.white, fontSize: 16)),
            const SizedBox(width: 10),
            GestureDetector(onTap: _toggleMute, child: KIcon(KIcons.volume(_vol), 34)),
            SizedBox(
              width: 110,
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 3,
                    thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                    overlayShape: SliderComponentShape.noOverlay,
                    activeTrackColor: Colors.white,
                    inactiveTrackColor: Colors.white24,
                    thumbColor: Colors.white,
                  ),
                  child: Slider(
                    min: 0,
                    max: 100,
                    value: _vol,
                    onChangeStart: (_) => _hideTimer?.cancel(),
                    onChanged: (v) {
                      setState(() => _vol = v);
                      _player.setVolume(v);
                    },
                    onChangeEnd: (_) => _scheduleHide(),
                  ),
                ),
              ),
            ),
          ]),
        ),
      ),
    ];
  }
}
