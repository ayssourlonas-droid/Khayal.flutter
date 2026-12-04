import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';

/// أين يخرج الصوت الآن (كما في سبوتيفاي): 0 مكبّر الجهاز، 1 سماعات (سلكية أو بلوتوث)، 2 كاسك بميكروفون.
/// يتحدّث تلقائياً عند توصيل السماعة أو نزعها. أي فشل ← 0 بصمت.
class AudioRoute {
  AudioRoute._();

  static final ValueNotifier<int> state = ValueNotifier<int>(0);
  static StreamSubscription<dynamic>? _sub;

  static const _phones = {'wiredHeadphones', 'bluetoothA2dp', 'bluetoothLe', 'usbAudio'};
  static const _mic = {'wiredHeadset', 'bluetoothSco'};

  static Future<void> start() async {
    try {
      final s = await AudioSession.instance;
      await _refresh(s);
      _sub ??= s.devicesChangedEventStream.listen((_) => _refresh(s));
    } catch (e) {
      debugPrint('[AudioRoute] $e');
    }
  }

  static void stop() {
    _sub?.cancel();
    _sub = null;
  }

  static Future<void> _refresh(AudioSession s) async {
    try {
      final ds = await s.getDevices();
      final types = {for (final d in ds) d.type.name};
      final hasWiredMic = types.contains('wiredHeadset');
      final hasPhones = types.any(_phones.contains);
      final hasSco = types.any(_mic.contains);
      state.value = hasWiredMic ? 2 : (hasPhones ? 1 : (hasSco ? 2 : 0));
    } catch (e) {
      debugPrint('[AudioRoute] $e');
    }
  }
}
