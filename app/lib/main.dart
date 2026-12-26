import 'package:material_ui/material_ui.dart';

import 'design/design.dart';
import 'src/app_data.dart';
import 'src/home.dart';
import 'src/saved.dart';
import 'src/welcome_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(ShadowMasterApp(data: await AppData.load(PhoneShelf())));
}

class ShadowMasterApp extends StatelessWidget {
  const ShadowMasterApp({super.key, required this.data});
  final AppData data;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: data.settings,
    builder: (context, _) => MaterialApp(
      title: 'ShadowMaster3000',
      debugShowCheckedModeBanner: false,
      theme: shadowTheme(Brightness.light),
      darkTheme: shadowTheme(Brightness.dark),
      themeMode: data.settings.theme,
      locale: switch (data.settings.language) {
        Language.phone => null,
        Language.russian => const Locale('ru'),
        Language.english => const Locale('en'),
      },
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const [Locale('en'), Locale('ru')],
      home: data.settings.welcomed
          ? Home(data: data)
          : WelcomePage(settings: data.settings),
    ),
  );
}
