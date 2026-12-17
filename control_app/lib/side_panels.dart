import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'actions_api.dart';
import 'bg_status.dart';
import 'jobs_service.dart';
import 'kaggle_panel.dart';
import 'run_detail_screen.dart';
import 'theme.dart';
import 'ui.dart';

/// مفتاح المتنقّل العام: تفتح منه النافذتان فوق أي شاشة.
final GlobalKey<NavigatorState> navKey = GlobalKey<NavigatorState>();

/// يلفّ التطبيق كله بمقبضين على الحافة اليمنى (اسحب لليسار أو المس): GitHub Actions وKaggle.
/// لون نقطة المقبض يعكس حالة الخلفية دون فتح النافذة.
class PanelHost extends StatefulWidget {
  final Widget child;
  const PanelHost({super.key, required this.child});
  @override
  State<PanelHost> createState() => _PanelHostState();
}

bool _panelOpen = false;

/// يفتح إحدى النافذتين فوق الشاشة الحالية (من المقبض أو من شريط الخلفية في الرئيسية).
Future<void> openSidePanel({required bool kaggle}) async {
  final nav = navKey.currentState;
  if (_panelOpen || nav == null) return;
  _panelOpen = true;
  HapticFeedback.selectionClick();
  BgStatus.i.setFast(true);
  try {
    await nav.push(_SideRoute(
      title: kaggle ? 'Kaggle' : 'GitHub Actions',
      icon: kaggle ? Icons.memory : Icons.account_tree,
      color: kaggle ? Pal.teal : Pal.purple,
      body: kaggle ? const KaggleWindow() : const GithubWindow(),
    ));
  } finally {
    _panelOpen = false;
    BgStatus.i.setFast(false);
  }
}

class _PanelHostState extends State<PanelHost> {
  @override
  void initState() {
    super.initState();
    BgStatus.i.start();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      widget.child,
      _Handle(top: 0.34, icon: Icons.account_tree, kaggle: false, onOpen: () => openSidePanel(kaggle: false)),
      _Handle(top: 0.50, icon: Icons.memory, kaggle: true, onOpen: () => openSidePanel(kaggle: true)),
    ]);
  }
}

class _Handle extends StatelessWidget {
  final double top;
  final IconData icon;
  final bool kaggle;
  final VoidCallback onOpen;
  const _Handle({required this.top, required this.icon, required this.kaggle, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.of(context).size.height;
    return Positioned(
      right: 0,
      top: h * top,
      child: AnimatedBuilder(
        animation: Listenable.merge([BgStatus.i, VideoJobs.i]),
        builder: (c, _) {
          final bg = BgStatus.i;
          Color dot;
          bool pulse;
          if (kaggle) {
            final jobs = VideoJobs.i.jobs.any((j) => j.active);
            final anyErr = bg.lamps.values.any((l) => l == Lamp.error);
            pulse = jobs || bg.anyKaggleOn;
            dot = anyErr ? Pal.bad : (jobs ? Pal.teal : (bg.lamps.values.any((l) => l == Lamp.on) ? Pal.ok : (bg.anyKaggleOn ? Pal.warn : Colors.white24)));
          } else {
            pulse = bg.anyGithubActive;
            final failed = bg.runs.isNotEmpty && bg.runs.first['conclusion'] == 'failure';
            dot = failed ? Pal.bad : (pulse ? Pal.ok : Colors.white24);
          }
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onOpen,
            onHorizontalDragEnd: (d) {
              if ((d.primaryVelocity ?? 0) < -150) onOpen();
            },
            child: Container(
              width: 30,
              height: 64,
              decoration: BoxDecoration(
                color: Pal.surface2.withOpacity(0.92),
                borderRadius: const BorderRadius.horizontal(left: Radius.circular(16)),
                border: Border.all(color: Colors.white12),
                boxShadow: [if (pulse) BoxShadow(color: dot.withOpacity(0.5), blurRadius: 10)],
              ),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(icon, size: 18, color: Colors.white70),
                const SizedBox(height: 6),
                Container(width: 9, height: 9, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
              ]),
            ),
          );
        },
      ),
    );
  }
}

/// مسار يفتح نافذة جانبية فوق الشاشة الحالية (زر الرجوع والمس خارجها والسحب لليمين تغلقها).
class _SideRoute extends PopupRoute<void> {
  final String title;
  final IconData icon;
  final Color color;
  final Widget body;
  _SideRoute({required this.title, required this.icon, required this.color, required this.body});

  @override
  Color? get barrierColor => Colors.black54;
  @override
  bool get barrierDismissible => true;
  @override
  String? get barrierLabel => 'إغلاق';
  @override
  Duration get transitionDuration => const Duration(milliseconds: 260);

  @override
  Widget buildPage(BuildContext context, Animation<double> a, Animation<double> s) {
    final w = MediaQuery.of(context).size.width;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Align(
        alignment: Alignment.centerRight,
        child: SizedBox(
          width: w * 0.93,
          child: Scaffold(
            backgroundColor: Colors.transparent,
            body: Container(
              decoration: BoxDecoration(
                color: Pal.bg,
                borderRadius: const BorderRadius.horizontal(left: Radius.circular(22)),
                border: Border.all(color: Colors.white12),
              ),
              clipBehavior: Clip.antiAlias,
              child: SafeArea(
                child: Column(children: [
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragEnd: (d) {
                      if ((d.primaryVelocity ?? 0) > 250) Navigator.of(context).pop();
                    },
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 6, 6),
                      child: Row(children: [
                        Icon(icon, color: color),
                        const SizedBox(width: 10),
                        Expanded(child: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
                        IconButton(onPressed: BgStatus.i.refresh, icon: const Icon(Icons.refresh)),
                        IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close)),
                      ]),
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(child: body),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget buildTransitions(BuildContext context, Animation<double> a, Animation<double> s, Widget child) {
    return SlideTransition(
      textDirection: TextDirection.ltr, // إزاحة فيزيائية: من اليمين
      position: Tween<Offset>(begin: const Offset(1, 0), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
      child: child,
    );
  }
}

// ───────────── نافذة GitHub Actions ─────────────
class GithubWindow extends StatelessWidget {
  const GithubWindow({super.key});

  (IconData, Color) _look(Map<String, dynamic> r) {
    final st = '${r['status']}', cc = '${r['conclusion'] ?? ''}';
    if (st == 'in_progress') return (Icons.autorenew, Pal.ok);
    if (st != 'completed') return (Icons.hourglass_top, Pal.warn);
    return switch (cc) {
      'success' => (Icons.check_circle, Pal.ok),
      'failure' || 'timed_out' => (Icons.error, Pal.bad),
      'cancelled' => (Icons.cancel, Colors.white38),
      _ => (Icons.help_outline, Colors.white38),
    };
  }

  String _ago(String iso) {
    final t = DateTime.tryParse(iso);
    if (t == null) return '';
    return ago(t.millisecondsSinceEpoch);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: BgStatus.i,
      builder: (context, _) {
        final bg = BgStatus.i;
        if (bg.error.isNotEmpty && bg.runs.isEmpty) {
          return Center(child: Padding(padding: const EdgeInsets.all(20), child: Text(bg.error, textAlign: TextAlign.center, style: const TextStyle(color: Pal.bad))));
        }
        return RefreshIndicator(
          onRefresh: BgStatus.i.refresh,
          child: ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 30), children: [
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text('كل ما يعمل على GitHub (استيراد، ترجمة، فحص رخص، بناء…). يكمل العمل بخروجك من التطبيق؛ عد وافتح النافذة لترى الحالة. التقدّم بالخطوات.',
                  style: TextStyle(fontSize: 12, color: Colors.white54)),
            ),
            if (bg.runs.isEmpty && !bg.loading) const Padding(padding: EdgeInsets.all(20), child: Center(child: Text('لا تشغيلات بعد', style: TextStyle(color: Colors.white38)))),
            for (final r in bg.runs) _runCard(context, r, bg),
          ]),
        );
      },
    );
  }

  Widget _runCard(BuildContext context, Map<String, dynamic> r, BgStatus bg) {
    final (icon, color) = _look(r);
    final id = (r['id'] as num).toInt();
    final p = bg.progress[id];
    final active = '${r['status']}' != 'completed';
    final title = '${r['display_title'] ?? r['name'] ?? ''}';
    final name = '${r['name'] ?? ''}';
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => navKey.currentState?.push(MaterialPageRoute(builder: (_) => RunDetailScreen(run: r))),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(icon, color: color, size: 20),
              const SizedBox(width: 8),
              Expanded(child: Text(name, style: const TextStyle(fontWeight: FontWeight.bold), overflow: TextOverflow.ellipsis)),
              Text(_ago('${r['run_started_at'] ?? r['created_at'] ?? ''}'), style: const TextStyle(fontSize: 11, color: Colors.white54)),
              if ('${r['status']}' == 'in_progress' || '${r['status']}' == 'queued')
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.stop_circle_outlined, color: Pal.bad),
                  onPressed: () async {
                    if (!await confirm(context, 'إلغاء التشغيل', 'إلغاء «$name»؟', ok: 'إلغاء')) return;
                    try {
                      await ActionsApi.cancel(id);
                      if (context.mounted) toast(context, 'طُلب الإلغاء');
                      BgStatus.i.refresh();
                    } catch (e) {
                      if (context.mounted) toast(context, '$e', error: true);
                    }
                  },
                ),
            ]),
            if (title.isNotEmpty && title != name)
              Padding(padding: const EdgeInsets.only(top: 4), child: Text(title, style: const TextStyle(fontSize: 12, color: Colors.white70), maxLines: 2, overflow: TextOverflow.ellipsis)),
            if (active) ...[
              const SizedBox(height: 8),
              LinearProgressIndicator(
                minHeight: 4,
                value: (p != null && (p['total'] as int) > 0) ? (p['done'] as int) / (p['total'] as int) : null,
              ),
              if (p != null && '${p['step']}'.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('${p['step']}  (${p['done']}/${p['total']})', style: const TextStyle(fontSize: 12, color: Pal.teal)),
                )
              else
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('${r['status']}' == 'in_progress' ? 'جارٍ التنفيذ' : 'في الانتظار', style: const TextStyle(fontSize: 12, color: Colors.white54)),
                ),
            ],
          ]),
        ),
      ),
    );
  }
}
