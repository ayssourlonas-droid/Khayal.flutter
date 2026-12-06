import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart' hide Text;

import 'app_state.dart';
import 'colors.dart';
import 'favorites.dart';
import 'film_data.dart';
import 'glow_button.dart';
import 'l10n.dart';
import 'new_games.dart';
import 'play_stats.dart';
import 'tag_labels.dart';
import 'ui_image.dart';

typedef OpenItem = void Function(Map<String, dynamic> item, Uint8List? poster);

Map<String, dynamic> _m(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};

/// عنصر واحد في القائمة المختلطة: لعبة أو فيلم.
class _It {
  final bool film;
  final Map<String, dynamic> d;
  const _It(this.film, this.d);
  String get id => (d['id'] ?? '').toString();
  String get uid => film ? 'f$id' : 'g$id';
  String get favKey => film ? FilmConfig.key(d) : id;
  String get title => (_m(d['main_scene'])['title_ar'] ?? '').toString();
  String get poster => (_m(d['main_scene'])['poster_url'] ?? '').toString();
  List<String> get tags => d['category_tags'] is List ? (d['category_tags'] as List).map((e) => e.toString()).toList() : <String>[];
  String get typeLabel => film ? 'فيلم' : 'لعبة';
}

int _daySeed() {
  final d = DateTime.now();
  return d.year * 10000 + d.month * 100 + d.day;
}

/// الصفحة الرئيسية الموحّدة: ألعاب وأفلام في قوائم مختلطة، على كل بطاقة وسم يدل على نوعها.
/// الأقسام: تابع ← المفضلة ← اقتراحات اليوم ← الأحدث.
class UnifiedHomeFeed extends StatefulWidget {
  final List<Map<String, dynamic>> games;
  final List<Map<String, dynamic>> films;
  final OpenItem onOpenGame;
  final OpenItem onOpenFilm;
  final void Function(String tag) onTag;
  const UnifiedHomeFeed({super.key, required this.games, required this.films, required this.onOpenGame, required this.onOpenFilm, required this.onTag});

  @override
  State<UnifiedHomeFeed> createState() => _UnifiedHomeFeedState();
}

class _UnifiedHomeFeedState extends State<UnifiedHomeFeed> {
  static const _font = 'Tajawal';
  static const _lav = Color(0xFFE3B8FF);

  String _lastFilmId = '';

  @override
  void initState() {
    super.initState();
    Favorites.instance.ensureLoaded();
    FilmRepository.readLastId().then((id) {
      if (mounted) setState(() => _lastFilmId = id);
    });
  }

  _It? _game(String id) {
    if (id.isEmpty) return null;
    for (final g in widget.games) {
      if ((g['id'] ?? '').toString() == id) return _It(false, g);
    }
    return null;
  }

  _It? _film(String id) {
    if (id.isEmpty) return null;
    for (final f in widget.films) {
      if ((f['id'] ?? '').toString() == id) return _It(true, f);
    }
    return null;
  }

  void _open(_It it) => it.film ? widget.onOpenFilm(it.d, null) : widget.onOpenGame(it.d, null);

  List<_It> _continue() {
    final out = <_It>[];
    final seen = <String>{};
    void add(_It? it) {
      if (it != null && seen.add(it.uid)) out.add(it);
    }

    add(_film(_lastFilmId) ?? (FilmState.lastWatched != null ? _It(true, FilmState.lastWatched!) : null));
    add(_game(Favorites.instance.lastId) ?? (AppState.lastWatchedGame != null ? _It(false, AppState.lastWatchedGame!) : null));
    for (final id in PlayStats.instance.recent) {
      add(_game(id));
    }
    return out.take(8).toList();
  }

  List<_It> _favs() {
    final out = <_It>[];
    for (final key in Favorites.instance.ids) {
      final it = key.startsWith('film_') ? _film(key.substring(5)) : _game(key);
      if (it != null) out.add(it);
    }
    return out;
  }

  _It? _dayPick(bool film) {
    final src = film ? widget.films : widget.games;
    final pool = src.where((x) => (x['id'] ?? '').toString().isNotEmpty).toList()
      ..sort((a, b) => (a['id'] ?? '').toString().compareTo((b['id'] ?? '').toString()));
    if (pool.isEmpty) return null;
    return _It(film, pool[Random(_daySeed() + (film ? 7 : 0)).nextInt(pool.length)]);
  }

  List<_It> _newest() {
    int n(Map<String, dynamic> x) => int.tryParse((x['id'] ?? '').toString()) ?? 0;
    final g = ([...widget.games]..sort((a, b) => n(b).compareTo(n(a)))).take(6).map((x) => _It(false, x)).toList();
    final f = ([...widget.films]..sort((a, b) => n(b).compareTo(n(a)))).take(6).map((x) => _It(true, x)).toList();
    final out = <_It>[];
    for (var i = 0; i < max(g.length, f.length); i++) {
      if (i < g.length) out.add(g[i]);
      if (i < f.length) out.add(f[i]);
    }
    return out;
  }

  /// كلمات مقترحة (وسوم الألعاب): أولاً ما يشبه ذوق اللاعب (آخر لعبة والمفضلة) ثم وسوم أخرى، بترتيب يتبدّل يومياً.
  List<String> _suggestedTags(List<_It> favs) {
    List<String> tagsOf(Map<String, dynamic> g) {
      TagLabels.absorb(g);
      return g['category_tags'] is List ? (g['category_tags'] as List).map((e) => e.toString()).toList() : <String>[];
    }

    final taste = <String>{};
    final last = _game(Favorites.instance.lastId) ?? (AppState.lastWatchedGame != null ? _It(false, AppState.lastWatchedGame!) : null);
    if (last != null) taste.addAll(tagsOf(last.d));
    for (final f in favs) {
      if (!f.film) taste.addAll(tagsOf(f.d));
    }
    final all = <String>{};
    for (final g in widget.games) {
      all.addAll(tagsOf(g));
    }
    final rnd = Random(_daySeed());
    List<String> shuffled(Iterable<String> s) => (s.toList()..sort())..shuffle(rnd);
    final out = <String>[...shuffled(taste.where(all.contains)).take(4), ...shuffled(all.where((t) => !taste.contains(t))).take(4)];
    return out.take(6).toList();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: DefaultTextStyle.merge(
        style: const TextStyle(fontFamily: _font, decoration: TextDecoration.none),
        child: ListenableBuilder(
          listenable: Listenable.merge([Favorites.instance, PlayStats.instance]),
          builder: (_, __) {
            final cont = _continue();
            final favs = _favs();
            final dg = _dayPick(false), df = _dayPick(true);
            final newest = _newest();
            final tags = _suggestedTags(favs);
            return Padding(
              padding: const EdgeInsets.fromLTRB(40, 10, 40, 40),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (cont.isNotEmpty) ...[
                  _label('تابع', Icons.play_circle_fill),
                  _row(cont),
                  const SizedBox(height: 44),
                ],
                _label('المفضلة', Icons.star),
                if (favs.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(28),
                    decoration: BoxDecoration(
                      color: const Color(0x88100418),
                      borderRadius: BorderRadius.circular(32),
                      border: Border.all(color: AppColors.purpleOutline.withOpacity(0.6), width: 2),
                    ),
                    child: const Text('اضغط ⭐ على أي لعبة أو فيلم ليظهر هنا وتصل إليه بسرعة.',
                        style: TextStyle(fontSize: 38, color: _lav, fontWeight: FontWeight.w500)),
                  )
                else
                  _row(favs),
                const SizedBox(height: 44),
                if (dg != null || df != null) ...[
                  _label('اقتراحات اليوم لك', Icons.wb_sunny),
                  if (dg != null) _Big(it: dg, button: 'العب', accent: const Color(0xFFFF6BE5), onOpen: _open),
                  if (dg != null && df != null) const SizedBox(height: 30),
                  if (df != null) _Big(it: df, button: 'شاهد', accent: AppColors.yellowLabel, onOpen: _open),
                  const SizedBox(height: 44),
                ],
                if (newest.isNotEmpty) ...[
                  _label('الأحدث', Icons.local_fire_department),
                  _row(newest),
                  const SizedBox(height: 44),
                ],
                if (tags.isNotEmpty) ...[
                  _label('كلمات مقترحة لك', Icons.tag),
                  Wrap(
                    spacing: 18,
                    runSpacing: 18,
                    children: [for (final t in tags) _TagChip(tag: t, onTap: () => widget.onTag(t))],
                  ),
                ],
              ]),
            );
          },
        ),
      ),
    );
  }

  Widget _row(List<_It> items) => SizedBox(
        height: 400,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: items.length,
          separatorBuilder: (_, __) => const SizedBox(width: 26),
          itemBuilder: (_, i) => _Mini(it: items[i], onOpen: _open),
        ),
      );

  Widget _label(String t, IconData icon) => Padding(
        padding: const EdgeInsets.only(right: 8, bottom: 16),
        child: Row(children: [
          Icon(icon, color: AppColors.yellowLabel, size: 52),
          const SizedBox(width: 14),
          Text(t, style: const TextStyle(fontSize: 54, fontWeight: FontWeight.w800, color: Colors.white)),
        ]),
      );
}

class _TypeTag extends StatelessWidget {
  final _It it;
  final double size;
  const _TypeTag(this.it, this.size);

  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.symmetric(horizontal: size * 0.6, vertical: size * 0.18),
        decoration: BoxDecoration(
          color: it.film ? const Color(0xE6C21AE0) : const Color(0xE61B6BFF),
          borderRadius: BorderRadius.circular(size),
        ),
        child: Text(it.typeLabel, style: TextStyle(fontSize: size, fontWeight: FontWeight.w800, color: Colors.white, decoration: TextDecoration.none)),
      );
}

class _Mini extends StatelessWidget {
  final _It it;
  final void Function(_It) onOpen;
  const _Mini({required this.it, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 250,
      child: Column(children: [
        Stack(children: [
          GlowButton(
            onTap: () => onOpen(it),
            child: Container(
              width: 250,
              height: 330,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(28),
                border: Border.all(color: AppColors.purpleOutline, width: 3),
                boxShadow: [BoxShadow(color: AppColors.cardShadow.withOpacity(0.6), blurRadius: 18)],
              ),
              child: ClipRRect(borderRadius: BorderRadius.circular(25), child: NetImage(url: it.poster, fit: BoxFit.cover)),
            ),
          ),
          Positioned(top: 10, right: 10, child: FavStar(id: it.favKey, size: 56)),
          Positioned(bottom: 12, left: 12, child: _TypeTag(it, 28)),
          if (!it.film && NewGames.isNew(it.id)) const Positioned(top: 12, left: 12, child: NewBadge(size: 30)),
        ]),
        const SizedBox(height: 8),
        Text(it.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w700, color: Colors.white)),
      ]),
    );
  }
}

class _Big extends StatelessWidget {
  final _It it;
  final String button;
  final Color accent;
  final void Function(_It) onOpen;
  const _Big({required this.it, required this.button, required this.accent, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final tags = it.tags.take(3).map(TagLabels.of).join(' • ');
    final year = (it.d['release_year'] ?? '').toString();
    return Stack(children: [
      GlowButton(
        onTap: () => onOpen(it),
        child: Container(
          height: 440,
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            gradient: const LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color(0xFF7A0EA0), Color(0xFF1B0626)]),
            borderRadius: BorderRadius.circular(44),
            border: Border.all(color: accent, width: 4),
            boxShadow: [BoxShadow(color: accent.withOpacity(0.28), blurRadius: 30)],
          ),
          child: Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(30),
              child: SizedBox(width: 290, height: 396, child: NetImage(url: it.poster, fit: BoxFit.cover)),
            ),
            const SizedBox(width: 30),
            Expanded(
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                _TypeTag(it, 32),
                const SizedBox(height: 14),
                Text(it.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 62, height: 1.15, fontWeight: FontWeight.w800, color: Colors.white)),
                const SizedBox(height: 12),
                Text([if (tags.isNotEmpty) tags, if (year.isNotEmpty) year].join('  |  '),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 36, color: Color(0xFFE3B8FF), fontWeight: FontWeight.w500)),
                const SizedBox(height: 26),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 44, vertical: 14),
                  decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(40)),
                  child: Text(button, style: const TextStyle(fontSize: 46, fontWeight: FontWeight.w800, color: Colors.black)),
                ),
              ]),
            ),
          ]),
        ),
      ),
      Positioned(top: 34, right: 34, child: FavStar(id: it.favKey, size: 70)),
    ]);
  }
}


class _TagChip extends StatelessWidget {
  final String tag;
  final VoidCallback onTap;
  const _TagChip({required this.tag, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GlowButton(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 38, vertical: 16),
        decoration: BoxDecoration(
          color: const Color(0xB3100418),
          borderRadius: BorderRadius.circular(50),
          border: Border.all(color: AppColors.purpleOutline, width: 3),
        ),
        child: Text('# ${TagLabels.of(tag)}', style: const TextStyle(fontSize: 42, fontWeight: FontWeight.w700, color: Color(0xFFE3B8FF))),
      ),
    );
  }
}
