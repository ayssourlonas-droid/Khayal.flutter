import 'dart:math';

import 'package:flutter/material.dart' hide Text;

import 'colors.dart';
import 'design.dart';
import 'l10n.dart';
import 'rating_service.dart';

const _blue = Color(0xFF3380F2); // لون النجوم المختارة (وزر التقييم بعد التقييم)

// عبارات السؤال: تتبدل عشوائياً كي لا يملّ اللاعب. تتبعها «اسم العمل» دائماً (صياغة محايدة للّعبة والفيلم).
const _asks = <String>[
  'ما رأيك في',
  'كيف وجدت',
  'دع تقييمك على',
  'أعطِ نجومك لـ',
  'شاركنا رأيك في',
  'كم نجمة تمنح لـ',
  'ماذا تمنح من النجوم لـ',
  'تقييمك يهمّنا على',
];

const _thanks = <String>[
  'شكراً لك!',
  'وصل تقييمك، شكراً!',
  'شكراً لدعمك خيال!',
  'تم، شكراً لك!',
];

const _thanksSub = <String>[
  'سيُحسب مع تقييمات لاعبي خيال.',
  'رأيك يساعد غيرك على الاختيار.',
  'نجومك تساعدنا على التحسن.',
];

/// نافذة التقييم بنجوم: تُرجع التقييم (1..5) إن أُرسل بنجاح، وإلا null.
/// بلا أزرار: لمسة نجمة تختار وترسل وتُغلق النافذة بعد لحظة. إن كان [mine] > 0 تعرض تقييمه السابق فقط (تقييم واحد لكل لاعب).
/// الخروج دون تقييم: لمسة خارج النافذة أو زر الرجوع.
Future<int?> showRatePopup(
  BuildContext context, {
  required String item,
  required String name,
  required bool film,
  required int mine,
}) {
  return showGeneralDialog<int>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'close',
    barrierColor: Colors.black54,
    transitionDuration: const Duration(milliseconds: 250),
    pageBuilder: (ctx, a, b) => Design(builder: (c, h) => Center(child: _RateBox(item: item, name: name, film: film, mine: mine))),
    transitionBuilder: (ctx, anim, sec, child) {
      final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutBack, reverseCurve: Curves.easeIn);
      return FadeTransition(
        opacity: anim,
        child: ScaleTransition(scale: Tween<double>(begin: 0.7, end: 1).animate(curved), child: child),
      );
    },
  );
}

enum _Phase { pick, sending, thanks, fail, done }

class _RateBox extends StatefulWidget {
  final String item, name;
  final bool film;
  final int mine;
  const _RateBox({required this.item, required this.name, required this.film, required this.mine});

  @override
  State<_RateBox> createState() => _RateBoxState();
}

class _RateBoxState extends State<_RateBox> {
  static final _rnd = Random();
  static int _lastAsk = -1;

  late final String _ask;
  late final String _thank;
  late final String _thankSub;
  late _Phase _phase;
  int _picked = 0;

  @override
  void initState() {
    super.initState();
    var i = _rnd.nextInt(_asks.length);
    if (i == _lastAsk) i = (i + 1 + _rnd.nextInt(_asks.length - 1)) % _asks.length;
    _lastAsk = i;
    _ask = _asks[i];
    _thank = _thanks[_rnd.nextInt(_thanks.length)];
    _thankSub = _thanksSub[_rnd.nextInt(_thanksSub.length)];
    _picked = widget.mine;
    _phase = widget.mine > 0 ? _Phase.done : _Phase.pick;
  }

  Future<void> _tap(int i) async {
    if (_phase != _Phase.pick && _phase != _Phase.fail) return;
    setState(() {
      _picked = i;
      _phase = _Phase.sending;
    });
    final res = await RatingService.instance.submit(widget.item, i);
    if (!mounted) return;
    if (res.outcome == RateOutcome.failed) {
      setState(() {
        _picked = 0;
        _phase = _Phase.fail;
      });
      return;
    }
    if (res.outcome == RateOutcome.already) {
      setState(() {
        _picked = res.mine;
        _phase = _Phase.done;
      });
      return;
    }
    setState(() {
      _picked = res.mine;
      _phase = _Phase.thanks;
    });
    await Future.delayed(const Duration(milliseconds: 1100));
    if (mounted) Navigator.of(context).pop(res.mine);
  }

  @override
  Widget build(BuildContext context) {
    final name = '«${widget.name}»';
    final String line;
    switch (_phase) {
      case _Phase.thanks:
        line = L10n.tr(_thank);
        break;
      case _Phase.done:
        line = '${L10n.tr('سبق أن قيّمت')} $name';
        break;
      case _Phase.sending:
        line = L10n.tr('جارٍ إرسال تقييمك…');
        break;
      case _Phase.fail:
        line = L10n.tr('تعذّر إرسال التقييم. تأكد من الاتصال وحاول مرة أخرى.');
        break;
      case _Phase.pick:
        line = '${L10n.tr(_ask)} $name';
        break;
    }
    final dir = L10n.isAr ? TextDirection.rtl : TextDirection.ltr;
    final canTap = _phase == _Phase.pick || _phase == _Phase.fail;

    return Material(
      color: Colors.transparent,
      child: SizedBox(
        width: 800,
        height: 420,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.98),
                borderRadius: BorderRadius.circular(25),
                border: Border.all(color: AppColors.popupBorder, width: 5),
                boxShadow: [BoxShadow(color: AppColors.popupBorder.withOpacity(0.6), blurRadius: 30)],
              ),
              padding: const EdgeInsets.fromLTRB(40, 90, 40, 30),
              child: Column(
                children: [
                  Expanded(
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(line,
                              textAlign: TextAlign.center,
                              textDirection: dir,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 32, color: Colors.white, height: 1.3, decoration: TextDecoration.none)),
                          if (_phase == _Phase.sending)
                            const Padding(
                              padding: EdgeInsets.only(top: 14),
                              child: SizedBox(width: 30, height: 30, child: CircularProgressIndicator(color: _blue, strokeWidth: 4)),
                            ),
                          if (_phase == _Phase.thanks)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(L10n.tr(_thankSub),
                                  textAlign: TextAlign.center,
                                  textDirection: dir,
                                  style: const TextStyle(fontSize: 26, color: Color(0xFFE3B8FF), decoration: TextDecoration.none)),
                            ),
                          const SizedBox(height: 22),
                          // النجمة الجاهزة تُستبدل هنا بصورة النجمة المنسجمة عند وصولها
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            textDirection: TextDirection.ltr,
                            children: [
                              for (var i = 1; i <= 5; i++)
                                GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: canTap ? () => _tap(i) : null,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 6),
                                    child: Icon(i <= _picked ? Icons.star_rounded : Icons.star_border_rounded, size: 96, color: i <= _picked ? _blue : Colors.white54),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              top: 18,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 8),
                  decoration: BoxDecoration(color: AppColors.popupBorder, borderRadius: BorderRadius.circular(18)),
                  child: Text(L10n.tr(widget.film ? 'قيّم الفيلم' : 'قيّم اللعبة'),
                      textDirection: dir, style: const TextStyle(fontSize: 38, color: Colors.white, decoration: TextDecoration.none)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
