import 'package:flutter/material.dart' hide Text;
import 'package:shared_preferences/shared_preferences.dart';

import 'colors.dart';
import 'l10n.dart';

/// الألعاب المضافة منذ آخر فتح للتطبيق (رقم أكبر من أعلى رقم رآه اللاعب). أول تشغيل: لا شيء يُعدّ جديداً.
class NewGames {
  NewGames._();
  static const _key = 'new_seen_max';
  static final Set<String> _ids = {};
  static bool _done = false;

  static bool isNew(String id) => _ids.contains(id);

  static Future<void> update(List<Map<String, dynamic>> games) async {
    if (_done || games.isEmpty) return;
    try {
      var max = 0;
      final nums = <String, int>{};
      for (final g in games) {
        final id = (g['id'] ?? '').toString();
        final n = int.tryParse(id);
        if (n == null) continue;
        nums[id] = n;
        if (n > max) max = n;
      }
      if (max == 0) return;
      _done = true;
      final p = await SharedPreferences.getInstance();
      final saved = p.getInt(_key);
      if (saved != null) {
        nums.forEach((id, n) {
          if (n > saved) _ids.add(id);
        });
      }
      if (saved == null || max > saved) await p.setInt(_key, max);
    } catch (_) {}
  }
}

class NewBadge extends StatelessWidget {
  final double size;
  const NewBadge({super.key, this.size = 22});

  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.symmetric(horizontal: size * 0.5, vertical: size * 0.15),
        decoration: BoxDecoration(
          color: AppColors.yellowLabel,
          borderRadius: BorderRadius.circular(size),
          boxShadow: const [BoxShadow(color: Color(0x88000000), blurRadius: 6)],
        ),
        child: Text('جديد', style: TextStyle(fontSize: size, fontWeight: FontWeight.w800, color: Colors.black, decoration: TextDecoration.none)),
      );
}
