import 'package:flutter/material.dart';
import 'store.dart';
import 'theme.dart';
import 'home_screen.dart';
import 'side_panels.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Store.init();
  runApp(const AdminApp());
}

class AdminApp extends StatelessWidget {
  const AdminApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Game Control',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      navigatorKey: navKey,
      builder: (c, child) => Directionality(textDirection: TextDirection.rtl, child: PanelHost(child: child!)),
      home: const HomeScreen(),
    );
  }
}
