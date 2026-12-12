import 'package:flutter/material.dart' hide Text;

import 'alert_popup.dart';
import 'colors.dart';
import 'film_player_widgets.dart';
import 'l10n.dart';

// نوافذ المشغّل تستعمل نافذة التنبيه نفسها ([showAppPopup]) بنفس الإطار والعنوان والحركة والأزرار.

/// سرعة التشغيل: رقاقات تُلمس فتختار وتُغلق النافذة.
Future<double?> showSpeedPopup(BuildContext context, double current) {
  const rates = [0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0];
  return showAppPopup<double>(
    context,
    title: 'سرعة التشغيل',
    builder: (ctx) => Center(
      child: SingleChildScrollView(
        child: Wrap(
          alignment: WrapAlignment.center,
          spacing: 18,
          runSpacing: 18,
          children: [
            for (final r in rates) PopupChip(label: '${r}x', selected: r == current, onTap: () => Navigator.pop(ctx, r)),
          ],
        ),
      ),
    ),
  );
}

/// قائمة اختيار (دبلجة/ترجمة…): لمسة صف تختاره وتُغلق النافذة.
Future<T?> showListPopup<T>(BuildContext context, String title, List<MapEntry<String, T>> items, T current) {
  return showAppPopup<T>(
    context,
    title: title,
    height: 900,
    builder: (ctx) => ListView(
      children: [
        for (final e in items)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.pop(ctx, e.value),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
              child: Row(children: [
                Expanded(
                  child: Text(e.key,
                      textDirection: TextDirection.rtl,
                      style: TextStyle(
                        fontSize: 34,
                        fontWeight: e.value == current ? FontWeight.w800 : FontWeight.w500,
                        color: e.value == current ? const Color(0xFFE3B8FF) : Colors.white,
                      )),
                ),
                if (e.value == current) const Icon(Icons.check_rounded, color: Color(0xFFE040FB), size: 44),
              ]),
            ),
          ),
      ],
    ),
  );
}

/// مدة التقديم والرجوع: عجلة بالثواني من 1 إلى 120 (خطوة ثانية واحدة).
Future<int?> showSkipPopup(BuildContext context, int current) {
  return showAppPopup<int>(
    context,
    title: 'مدة التقديم والرجوع',
    builder: (ctx) => _SkipBody(current: current),
  );
}

class _SkipBody extends StatefulWidget {
  final int current;
  const _SkipBody({required this.current});

  @override
  State<_SkipBody> createState() => _SkipBodyState();
}

class _SkipBodyState extends State<_SkipBody> {
  static const _min = FilmPlayerPrefs.skipMin, _max = FilmPlayerPrefs.skipMax;
  late int _sel = widget.current.clamp(_min, _max).toInt();
  late final FixedExtentScrollController _ctl = FixedExtentScrollController(initialItem: _sel - _min);

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Expanded(
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          SizedBox(
            width: 220,
            child: ListWheelScrollView.useDelegate(
              controller: _ctl,
              itemExtent: 70,
              diameterRatio: 1.8,
              physics: const FixedExtentScrollPhysics(),
              onSelectedItemChanged: (i) => setState(() => _sel = _min + i),
              childDelegate: ListWheelChildListDelegate(children: [
                for (var v = _min; v <= _max; v++)
                  Center(
                    child: Text(
                      '$v',
                      style: TextStyle(
                        fontSize: v == _sel ? 64 : 38,
                        fontWeight: FontWeight.w800,
                        color: v == _sel ? const Color(0xFFFFD633) : Colors.white54,
                      ),
                    ),
                  ),
              ]),
            ),
          ),
          const SizedBox(width: 16),
          const Text('ثانية', textDirection: TextDirection.rtl, style: TextStyle(fontSize: 34, color: Colors.white70)),
        ]),
      ),
      const SizedBox(height: 12),
      PopupButton(btn: const PopupBtn('موافق'), onTap: () => Navigator.pop(context, _sel)),
    ]);
  }
}

class PopupChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const PopupChip({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 38, vertical: 16),
          decoration: BoxDecoration(
            color: selected ? AppColors.popupBorder : const Color(0xB3100418),
            borderRadius: BorderRadius.circular(50),
            border: Border.all(color: AppColors.popupBorder, width: 3),
          ),
          child: Text(label,
              style: TextStyle(fontSize: 40, fontWeight: FontWeight.w700, color: selected ? Colors.white : const Color(0xFFE3B8FF))),
        ),
      );
}

/// عنوان فرعي داخل نافذة منبثقة.
Widget popupHeading(String t) => Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 14),
      child: Text(t, textDirection: TextDirection.rtl, style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800, color: Color(0xFFFFD633))),
    );
