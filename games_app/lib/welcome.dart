import 'package:flutter/material.dart' hide Text;
import 'package:shared_preferences/shared_preferences.dart';

import 'colors.dart';
import 'l10n.dart';
import 'nav.dart';

/// ترحيب يظهر مرة واحدة عند أول تشغيل.
class Welcome {
  static const _key = 'welcome_seen';
  static bool _shown = false;

  static Future<void> maybeShow() async {
    if (_shown) return;
    try {
      final p = await SharedPreferences.getInstance();
      if (p.getBool(_key) ?? false) {
        _shown = true;
        return;
      }
      // لا نعرض فوق نافذة أخرى (قيد التطوير، تحديث) ولا فوق شاشة داخلية: ننتظر حتى تُغلق ثم نعرض
      var tries = 0;
      while (Nav.navKey.currentState?.canPop() ?? true) {
        if (++tries > 20) return; // بقيت نافذة مفتوحة: نؤجل إلى تشغيل لاحق (لم نسجّل أنه شوهد)
        await Future.delayed(const Duration(seconds: 1));
      }
      if (_shown) return;
      _shown = true;
      final overlay = Nav.navKey.currentState?.overlay;
      if (overlay == null) return;
      late OverlayEntry e;
      e = OverlayEntry(builder: (_) => _WelcomeCard(onDone: () {
            e.remove();
            p.setBool(_key, true);
          }));
      overlay.insert(e);
    } catch (_) {}
  }
}

class _WelcomeCard extends StatelessWidget {
  final VoidCallback onDone;
  const _WelcomeCard({required this.onDone});

  Widget _line(IconData i, String t) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(children: [
          Icon(i, color: AppColors.yellowLabel, size: 26),
          const SizedBox(width: 12),
          Expanded(child: Text(t, style: const TextStyle(fontSize: 15, color: Colors.white, decoration: TextDecoration.none, fontWeight: FontWeight.w500))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: Material(
        color: const Color(0xCC000000),
        child: Center(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 28),
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 16),
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [Color(0xFF3A0B52), Color(0xFF160420)], begin: Alignment.topRight, end: Alignment.bottomLeft),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: AppColors.popupBorder, width: 2),
            ),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text('أهلاً بك في خيال', textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Colors.white, decoration: TextDecoration.none)),
              const SizedBox(height: 14),
              _line(Icons.sports_esports, 'ألعاب مجانية تعمل مباشرة دون تثبيت'),
              _line(Icons.star, 'اضغط النجمة لحفظ ألعابك المفضلة'),
              _line(Icons.military_tech, 'اجمع الإنجازات من صفحة الإعدادات'),
              _line(Icons.language, 'غيّر اللغة من الإعدادات متى شئت'),
              const SizedBox(height: 14),
              GestureDetector(
                onTap: onDone,
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  decoration: BoxDecoration(color: AppColors.yellowLabel, borderRadius: BorderRadius.circular(30)),
                  child: const Text('ابدأ اللعب', textAlign: TextAlign.center, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: Colors.black, decoration: TextDecoration.none)),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
