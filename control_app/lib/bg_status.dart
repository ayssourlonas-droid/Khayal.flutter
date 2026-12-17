import 'dart:async';
import 'package:flutter/material.dart';
import 'actions_api.dart';
import 'store.dart';
import 'theme.dart';

enum Lamp { off, queued, on, error, unknown }

Color lampColorOf(Lamp l) => switch (l) {
      Lamp.on => Pal.ok,
      Lamp.queued => Pal.warn,
      Lamp.error => Pal.bad,
      Lamp.off || Lamp.unknown => Colors.white24,
    };

/// حالة الخلفية للنافذتين: تشغيلات GitHub Actions ولمبتا Kaggle. طلب واحد يخدم الاثنين.
/// يعمل فقط والتطبيق ظاهر (يتوقف في الخلفية ويُحدَّث فور العودة). ما يجري على GitHub وKaggle لا يتوقف بخروجك.
class BgStatus extends ChangeNotifier with WidgetsBindingObserver {
  BgStatus._();
  static final BgStatus i = BgStatus._();

  final Map<String, Lamp> lamps = {'cpu': Lamp.unknown, 'gpu': Lamp.unknown};
  final Map<String, String> notes = {};
  List<Map<String, dynamic>> runs = []; // تشغيلات GitHub (بلا kaggle-worker)، الأحدث أولاً
  final Map<int, Map<String, dynamic>> progress = {}; // runId → {step, done, total}
  String error = '';
  bool loading = false;
  DateTime? updatedAt;

  Timer? _timer;
  bool _fast = false;
  bool _started = false;

  void start() {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    _arm();
    refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      _arm();
      refresh();
    } else if (s == AppLifecycleState.paused) {
      _timer?.cancel();
    }
  }

  /// أسرع (10 ث) ما دامت إحدى النافذتين مفتوحة، وإلا 40 ث.
  void setFast(bool v) {
    if (_fast == v) return;
    _fast = v;
    _arm();
    if (v) refresh();
  }

  void _arm() {
    _timer?.cancel();
    _timer = Timer.periodic(Duration(seconds: _fast ? 10 : 40), (_) => refresh());
  }

  bool get anyGithubActive => runs.any((r) => _active('${r['status']}'));
  bool get anyKaggleOn => lamps.values.any((l) => l == Lamp.on || l == Lamp.queued);

  static bool _active(String st) => const {'in_progress', 'queued', 'waiting', 'requested', 'pending'}.contains(st);

  Future<void> refresh() async {
    if (Store.ghToken.isEmpty || Store.acRepo.isEmpty) return;
    if (loading) return;
    loading = true;
    try {
      final all = await ActionsApi.allRuns(n: 40); // الأحدث أولاً
      final kg = <Map<String, dynamic>>[];
      final other = <Map<String, dynamic>>[];
      for (final r in all) {
        final path = '${r['path'] ?? ''}';
        (path.contains('kaggle-worker') ? kg : other).add(r);
      }
      for (final kind in ['cpu', 'gpu']) {
        final r = kg.where((e) => '${e['display_title'] ?? e['name'] ?? ''}'.toLowerCase().contains('kaggle $kind')).toList();
        if (r.isEmpty) {
          lamps[kind] = Lamp.off;
          notes[kind] = 'لم يُشغَّل بعد';
          continue;
        }
        final st = '${r.first['status']}', cc = '${r.first['conclusion'] ?? ''}';
        if (st == 'in_progress') {
          lamps[kind] = Lamp.on;
          notes[kind] = 'يعمل';
        } else if (st == 'queued' || st == 'waiting' || st == 'requested' || st == 'pending') {
          lamps[kind] = Lamp.queued;
          notes[kind] = 'في الانتظار';
        } else if (cc == 'failure' || cc == 'timed_out') {
          lamps[kind] = Lamp.error;
          notes[kind] = 'فشل: راجع نافذة GitHub';
        } else {
          lamps[kind] = Lamp.off;
          notes[kind] = 'متوقف';
        }
      }
      runs = other.take(15).toList();
      // تقدّم الخطوات للتشغيلات الجارية (طلب لكل واحد، بحد أقصى 4)
      final act = runs.where((r) => r['status'] == 'in_progress').take(4).toList();
      final keep = <int>{};
      for (final r in act) {
        final id = (r['id'] as num).toInt();
        keep.add(id);
        try {
          final js = await ActionsApi.jobs(id);
          var total = 0, done = 0;
          var step = '';
          for (final j in js) {
            final steps = j['steps'] is List ? j['steps'] as List : [];
            for (final s in steps) {
              if (s is! Map) continue;
              total++;
              if (s['status'] == 'completed') done++;
              if (s['status'] == 'in_progress') step = '${s['name']}';
            }
          }
          progress[id] = {'done': done, 'total': total, 'step': step};
        } catch (_) {}
      }
      progress.removeWhere((k, _) => !keep.contains(k));
      error = '';
      updatedAt = DateTime.now();
    } catch (e) {
      error = '$e';
      for (final k in ['cpu', 'gpu']) {
        lamps[k] = Lamp.unknown;
        notes[k] = 'تعذّر قراءة الحالة من GitHub';
      }
    } finally {
      loading = false;
      notifyListeners();
    }
  }
}
