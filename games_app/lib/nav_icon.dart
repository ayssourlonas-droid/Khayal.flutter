import 'package:flutter/material.dart';

import 'glow_button.dart';

/// أيقونة تنقّل: تكبر قليلاً ما دام الإصبع عليها ثم تعود بنعومة (مع توهج اللمس المعتاد).
class NavIcon extends StatefulWidget {
  final String asset;
  final double width, height;
  final VoidCallback onTap;
  const NavIcon(this.asset, this.width, this.height, this.onTap, {super.key});

  @override
  State<NavIcon> createState() => _NavIconState();
}

class _NavIconState extends State<NavIcon> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v && mounted) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) => Listener(
        onPointerDown: (_) => _set(true),
        onPointerUp: (_) => _set(false),
        onPointerCancel: (_) => _set(false),
        child: AnimatedScale(
          scale: _down ? 1.18 : 1.0,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          child: GlowButton(
            onTap: widget.onTap,
            child: SizedBox(width: widget.width, height: widget.height, child: Image.asset(widget.asset, fit: BoxFit.contain)),
          ),
        ),
      );
}
