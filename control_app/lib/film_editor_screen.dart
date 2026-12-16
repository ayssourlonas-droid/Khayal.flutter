import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'film_editor_html.dart';
import 'film_tools_screen.dart';
import 'ui.dart';

/// محرر فيديو فوري: يشغّل الفيديو ويعرض أدوات (قص، حذف مقطع، اقتصاص، طمس، تدوير وقلب، سرعة، صوت، ألوان، نص، فيد، تحسين)
/// مع معاينة حية، ثم يرسل العمليات إلى عامل Kaggle عبر شاشة المعالجة (ffmpeg هناك، لا على الهاتف).
class FilmEditorScreen extends StatefulWidget {
  final String videoUrl;
  const FilmEditorScreen({super.key, required this.videoUrl});
  @override
  State<FilmEditorScreen> createState() => _FilmEditorScreenState();
}

class _FilmEditorScreenState extends State<FilmEditorScreen> {
  late final WebViewController _c;

  @override
  void initState() {
    super.initState();
    final html = kFilmEditorHtml.replaceFirst('__SRC__', jsonEncode(widget.videoUrl));
    _c = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF12001A))
      ..addJavaScriptChannel('Editor', onMessageReceived: _onMessage)
      ..loadHtmlString(html, baseUrl: 'https://editor.khayal.local/');
  }

  void _onMessage(JavaScriptMessage m) {
    try {
      final j = jsonDecode(m.message);
      final ops = [for (final o in (j['ops'] as List)) Map<String, dynamic>.from(o as Map)];
      if (ops.isEmpty) return;
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => FilmToolsScreen(sourceUrl: widget.videoUrl, extraOps: ops, autoSend: true)),
      );
    } catch (e) {
      if (mounted) toast(context, 'تعذّر قراءة التعديلات: $e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('محرر الفيديو')),
        body: WebViewWidget(controller: _c),
      );
}
