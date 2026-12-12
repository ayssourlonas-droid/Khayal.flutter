import 'package:flutter/widgets.dart';

/// زوج أيقونتين: العادية (فارغة) ولحظة الضغط (مملوءة).
class KPair {
  final String normal;
  final String pressed;
  const KPair(this.normal, this.pressed);
}

/// أيقونات الواجهة المرسومة (WebP شفاف) بتسمية المجلد: a2b ثم a2c ... (آخر ما سبقها a2a).
/// الاستعمال: KIcon(KIcons.share, 60).
class KIcons {
  KIcons._();
  static const _b = 'assets/images/';
  static const headsetGear = '${_b}a2b.webp'; // headset_gear
  static const gavel = '${_b}a2c.webp'; // gavel
  static const headphones = '${_b}a2d.webp'; // headphones
  static const headsetMic = '${_b}a2e.webp'; // headset_mic
  static const volMute = '${_b}a2f.webp'; // vol_mute
  static const vol0 = '${_b}a2g.webp'; // vol_0
  static const vol1 = '${_b}a2h.webp'; // vol_1
  static const vol2 = '${_b}a2i.webp'; // vol_2
  static const ads = '${_b}a2j.webp'; // ads
  static const voiceVideo = '${_b}a2k.webp'; // voice_video
  static const shareOutline = '${_b}a2n.webp'; // share_outline
  static const share = '${_b}a2o.webp'; // share
  static const kLogo = '${_b}a2p.webp'; // k_logo
  static const fitFill = '${_b}a2q.webp'; // fit_fill
  static const fitWide = '${_b}a2r.webp'; // fit_wide
  static const fitTall = '${_b}a2s.webp'; // fit_tall
  static const play = '${_b}a2t.webp'; // play
  static const pause = '${_b}a2u.webp'; // pause
  static const game = '${_b}a2v.webp'; // يد التحكم (زر الألعاب)
  static const translate = '${_b}a2w.webp'; // الترجمة
  static const bug = '${_b}a2x.webp'; // الحشرة والقفل (الإبلاغ عن مشكلة)
  static const heart = '${_b}a2y.webp'; // قلب (المفضلة: غير مضافة)
  static const achievements = '${_b}a2z.webp'; // وسام النجمة (الإنجازات)
  static const credits = '${_b}a3a.webp'; // حرف C (حقوق المطورين)
  static const hearts = '${_b}a3b.webp'; // قلبان (المفضلة: مضافة)
  static const appLang = '${_b}a3c.webp'; // كرة أرضية مع K (لغة التطبيق)

  /// أيقونة مستوى الصوت (0..100): صفر ← علامة ×، أقل من 20 ← vol0، من 20 إلى أقل من 70 ← vol1، من 70 ← vol2 (خطّا الموجات).
  static String volume(double pct) => pct <= 0 ? volMute : (pct < 20 ? vol0 : (pct < 70 ? vol1 : vol2));
}

class KIcon extends StatelessWidget {
  final String asset;
  final double size;
  const KIcon(this.asset, this.size, {super.key});

  /// تغيّر الأيقونة (تبديل مفضلة/صوت/تشغيل…) يتم بتلاشٍ ناعم بين القديمة والجديدة.
  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        child: Image.asset(
          asset,
          key: ValueKey(asset),
          width: size,
          height: size,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, __, ___) => SizedBox(width: size, height: size),
        ),
      );
}

/// تعرض الأيقونة العادية، وتتحول للمملوءة لحظة اللمس (نحو ربع ثانية) دون أن تعترض الضغط.
class KIconPress extends StatefulWidget {
  final KPair pair;
  final double size;
  const KIconPress(this.pair, this.size, {super.key});

  @override
  State<KIconPress> createState() => _KIconPressState();
}

class _KIconPressState extends State<KIconPress> {
  bool _down = false;

  void _set(bool v) {
    if (mounted && _down != v) setState(() => _down = v);
  }

  void _release() => Future.delayed(const Duration(milliseconds: 250), () => _set(false));

  @override
  Widget build(BuildContext context) => Listener(
        onPointerDown: (_) => _set(true),
        onPointerUp: (_) => _release(),
        onPointerCancel: (_) => _release(),
        child: KIcon(_down ? widget.pair.pressed : widget.pair.normal, widget.size),
      );
}
