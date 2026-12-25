import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'design/design.dart';
import 'src/engine.dart';
import 'src/home.dart';
import 'src/walk.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final pack = await rootBundle.load('assets/lisbon.smpk');
  final engine = Engine(Uint8List.sublistView(pack));
  runApp(ShadowMasterApp(walk: Walk(engine)));
}

class ShadowMasterApp extends StatelessWidget {
  const ShadowMasterApp({super.key, required this.walk});
  final Walk walk;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'ShadowMaster3000',
    debugShowCheckedModeBanner: false,
    theme: shadowTheme(Brightness.light),
    darkTheme: shadowTheme(Brightness.dark),
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    supportedLocales: const [Locale('en'), Locale('ru')],
    home: Home(walk: walk),
  );
}
