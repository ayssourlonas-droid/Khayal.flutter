import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'bg_status.dart';
import 'jobs_service.dart';
import 'side_panels.dart';
import 'store.dart';
import 'theme.dart';
import 'fonts_screen.dart';
import 'games_hub_screen.dart';
import 'films_hub_screen.dart'; // [أفلام]
import 'server_screen.dart';
import 'settings_screen.dart';
import 'errors_screen.dart';
import 'stats_screen.dart';
import 'limits_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  Future<void> _go(Widget w) async {
    HapticFeedback.selectionClick();
    await Navigator.push(context, MaterialPageRoute(builder: (_) => w));
    if (mounted) setState(() {});
  }

  int _n = 0; // ترتيب ظهور العناصر (حركة دخول متتابعة)

  Widget _appear(Widget child) {
    final d = Duration(milliseconds: 60 * (_n++));
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 420) + d,
      curve: Curves.easeOutCubic,
      builder: (c, v, ch) => Opacity(opacity: v, child: Transform.translate(offset: Offset(0, 18 * (1 - v)), child: ch)),
      child: child,
    );
  }

  Widget _tile(IconData icon, String title, String sub, List<Color> colors, VoidCallback onTap) {
    return _appear(Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(20),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: LinearGradient(colors: colors, begin: Alignment.topRight, end: Alignment.bottomLeft),
            boxShadow: [BoxShadow(color: colors.last.withOpacity(0.35), blurRadius: 14, offset: const Offset(0, 6))],
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
              child: Row(children: [
                Container(
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(color: Colors.white.withOpacity(0.18), shape: BoxShape.circle),
                  child: Icon(icon, size: 30, color: Colors.white),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold, color: Colors.white)),
                    const SizedBox(height: 3),
                    Text(sub, style: TextStyle(fontSize: 13, color: Colors.white.withOpacity(0.8))),
                  ]),
                ),
                const Icon(Icons.chevron_left, color: Colors.white70),
              ]),
            ),
          ),
        ),
      ),
    ));
  }

  /// مربع صغير (يوضع اثنان بجانب بعضهما).
  Widget _square(IconData icon, String title, String sub, List<Color> colors, VoidCallback onTap) {
    return AspectRatio(
      aspectRatio: 1,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(20),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: LinearGradient(colors: colors, begin: Alignment.topRight, end: Alignment.bottomLeft),
            boxShadow: [BoxShadow(color: colors.last.withOpacity(0.35), blurRadius: 14, offset: const Offset(0, 6))],
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 54,
                    height: 54,
                    decoration: BoxDecoration(color: Colors.white.withOpacity(0.18), shape: BoxShape.circle),
                    child: Icon(icon, size: 30, color: Colors.white),
                  ),
                  const SizedBox(height: 12),
                  Text(title,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Colors.white)),
                  const SizedBox(height: 3),
                  Text(sub,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: Colors.white.withOpacity(0.8))),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    _n = 0;
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF2A0A3A), Pal.bg],
            stops: [0, 0.45],
          ),
        ),
        child: SafeArea(
          child: ListView(padding: const EdgeInsets.fromLTRB(18, 20, 18, 24), children: [
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                gradient: Pal.headerGradient,
                borderRadius: BorderRadius.circular(24),
                boxShadow: [BoxShadow(color: Pal.magenta.withOpacity(0.4), blurRadius: 20, offset: const Offset(0, 8))],
              ),
              child: Row(children: [
                Container(
                  width: 62,
                  height: 62,
                  decoration: BoxDecoration(color: Colors.white.withOpacity(0.2), borderRadius: BorderRadius.circular(18)),
                  child: const Icon(Icons.sports_esports, size: 36, color: Pal.lime),
                ),
                const SizedBox(width: 16),
                const Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Game Control', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: Colors.white)),
                    SizedBox(height: 4),
                    Text('إدارة ألعاب خيال', style: TextStyle(fontSize: 14, color: Colors.white70)),
                  ]),
                ),
              ]),
            ),
            const SizedBox(height: 14),
            const _BgStrip(),
            const SizedBox(height: 4),
            if (!Store.hasGithub)
              Container(
                margin: const EdgeInsets.only(bottom: 16),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Pal.warn.withOpacity(0.12),
                  border: Border.all(color: Pal.warn.withOpacity(0.6)),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Row(children: [
                  Icon(Icons.warning_amber_rounded, color: Pal.warn),
                  SizedBox(width: 10),
                  Expanded(child: Text('ابدأ من الإعدادات: أدخل GitHub Token (وCloudinary لرفع الصور).')),
                ]),
              ),
            _tile(Icons.sports_esports, 'الألعاب', 'إضافة، تعديل، مراجعة، استيراد وبحث شامل',
                const [Color(0xFF7B1FA2), Color(0xFFFF9800)], () => _go(const GamesHubScreen())),
            _tile(Icons.movie, 'الأفلام', 'إضافة وتعديل: فيديو بلا صوت + أصوات وترجمات منفصلة',
                const [Color(0xFFC2185B), Color(0xFF7C4DFF)], () => _go(const FilmsHubScreen())),
            _tile(Icons.bar_chart, 'إحصاءات اللعب', 'أكثر الألعاب فتحاً (يحتاج Worker)',
                const [Color(0xFF1565C0), Color(0xFF42A5F5)], () => _go(const StatsScreen())),
            _tile(Icons.speed, 'الحدود والاستهلاك', 'GitHub وCloudflare وCloudinary وRender في مكان واحد',
                const [Color(0xFFEF6C00), Color(0xFFFFB74D)], () => _go(const LimitsScreen())),
            _tile(Icons.bug_report, 'أخطاء خيال', 'أخطاء تحدث في هواتف اللاعبين: النوع، المكان، الجهاز وأندرويد',
                const [Color(0xFFB71C1C), Color(0xFFFF7043)], () => _go(const ErrorsScreen())),
            _tile(Icons.font_download, 'الخطوط', 'تضمين محلي واستبدال حسب نوع اللعبة',
                const [Color(0xFF6A1B9A), Color(0xFFB34DE6)], () => _go(const FontsScreen())),
            Row(children: [
              Expanded(
                child: _square(Icons.cloud_upload, 'الإصدار وروابط الدعم', 'version.json ومحرر JSON',
                    const [Color(0xFF00695C), Color(0xFF26A69A)], () => _go(const ServerScreen())),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: _square(Icons.settings, 'الإعدادات', 'GitHub وCloudinary',
                    const [Color(0xFF37474F), Color(0xFF607D8B)], () => _go(const SettingsScreen())),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}


/// شريط حالة الخلفية في الرئيسية: GitHub وعاملا Kaggle والمهام الجارية. يفتح النافذة المناسبة عند اللمس.
class _BgStrip extends StatelessWidget {
  const _BgStrip();

  Widget _chip(IconData icon, String text, Color c, VoidCallback onTap) {
    return Expanded(
      child: Material(
        color: Pal.surface2,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: c.withOpacity(0.35))),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Container(width: 9, height: 9, decoration: BoxDecoration(color: c, shape: BoxShape.circle, boxShadow: [BoxShadow(color: c.withOpacity(0.6), blurRadius: 6)])),
              const SizedBox(width: 7),
              Icon(icon, size: 16, color: Colors.white70),
              const SizedBox(width: 5),
              Flexible(child: Text(text, style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis)),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!Store.hasGithub) return const SizedBox.shrink();
    return AnimatedBuilder(
      animation: Listenable.merge([BgStatus.i, VideoJobs.i]),
      builder: (c, _) {
        final bg = BgStatus.i;
        final running = bg.runs.where((r) => r['status'] == 'in_progress' || r['status'] == 'queued').length;
        final failed = bg.runs.isNotEmpty && bg.runs.first['conclusion'] == 'failure';
        final jobs = VideoJobs.i.activeCount;
        final cpu = bg.lamps['cpu'] ?? Lamp.unknown, gpu = bg.lamps['gpu'] ?? Lamp.unknown;
        final kLamp = (cpu == Lamp.on || gpu == Lamp.on) ? Lamp.on : ((cpu == Lamp.queued || gpu == Lamp.queued) ? Lamp.queued : (cpu == Lamp.error || gpu == Lamp.error ? Lamp.error : Lamp.off));
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(children: [
            _chip(Icons.account_tree, running > 0 ? '$running جارٍ' : 'GitHub', failed ? Pal.bad : (running > 0 ? Pal.ok : Colors.white24),
                () => openSidePanel(kaggle: false)),
            const SizedBox(width: 10),
            _chip(Icons.memory, jobs > 0 ? '$jobs مهمة' : 'Kaggle', jobs > 0 ? Pal.teal : lampColorOf(kLamp),
                () => openSidePanel(kaggle: true)),
          ]),
        );
      },
    );
  }
}
