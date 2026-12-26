import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../design/design.dart';
import 'app_data.dart';
import 'saved.dart';
import 'texts.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.data});
  final AppData data;

  @override
  Widget build(BuildContext context) {
    final texts = Texts.of(context);
    final settings = data.settings;
    return Scaffold(
      appBar: AppBar(title: Text(texts.settings)),
      body: ListenableBuilder(
        listenable: settings,
        builder: (context, _) => ListView(
          children: [
            _choice(
              context,
              texts.theme,
              {
                ThemeMode.system: texts.auto,
                ThemeMode.light: texts.light,
                ThemeMode.dark: texts.dark,
              },
              settings.theme,
              (v) => settings.set(theme: v),
            ),
            _choice(
              context,
              texts.language,
              {
                Language.phone: texts.auto,
                Language.russian: 'Русский',
                Language.english: 'English',
              },
              settings.language,
              (v) => settings.set(language: v),
            ),
            _Heading(texts.offlineMap),
            ListTile(
              leading: const Icon(Icons.offline_pin),
              title: Text(data.city.name),
              subtitle: Text(texts.mapSize(data.mapBytes)),
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.info_outline),
              title: Text(texts.about),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (_) => AboutPage(data: data)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _choice<T>(
    BuildContext context,
    String title,
    Map<T, String> options,
    T chosen,
    ValueChanged<T> onChosen,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _Heading(title),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: kSpace16),
        child: SegmentedButton<T>(
          showSelectedIcon: false,
          segments: [
            for (final MapEntry(key: value, value: label) in options.entries)
              ButtonSegment(value: value, label: Text(label)),
          ],
          selected: {chosen},
          onSelectionChanged: (v) => onChosen(v.first),
        ),
      ),
    ],
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.words);
  final String words;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(kSpace16, kSpace16, kSpace16, kSpace8),
    child: Text(
      words,
      style: Theme.of(context).textTheme.titleSmall
          ?.copyWith(color: Theme.of(context).colorScheme.primary),
    ),
  );
}

class AboutPage extends StatelessWidget {
  const AboutPage({super.key, required this.data});
  final AppData data;

  static const _source = 'https://github.com/berlogabob/ShadowMaster3000';

  @override
  Widget build(BuildContext context) {
    final texts = Texts.of(context);
    final theme = Theme.of(context);
    final quiet = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    Widget link(IconData icon, String title, String address) => ListTile(
      leading: Icon(icon),
      title: Text(title),
      onTap: () => launchUrl(
        Uri.parse(address),
        mode: LaunchMode.externalApplication,
        // Without a browser there is nothing to open it with.
      ).catchError((Object _) => false),
    );
    return Scaffold(
      appBar: AppBar(title: Text(texts.about)),
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: kSpace16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('ShadowMaster3000', style: theme.textTheme.headlineSmall),
                Text(texts.version(appVersion), style: quiet),
                const SizedBox(height: kSpace16),
                Text(texts.aboutApp, style: theme.textTheme.bodyLarge),
                const SizedBox(height: kSpace8),
                Text(texts.careful, style: theme.textTheme.bodyLarge),
                const SizedBox(height: kSpace8),
                Text(texts.private, style: theme.textTheme.bodyLarge),
              ],
            ),
          ),
          _Heading(texts.mapData),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: kSpace16),
            child: Text(data.city.attribution, style: quiet),
          ),
          const SizedBox(height: kSpace8),
          const Divider(),
          link(Icons.code, texts.sourceCode, _source),
          link(Icons.description, texts.licence, '$_source/blob/main/LICENSE'),
          ListTile(
            leading: const Icon(Icons.library_books),
            title: Text(texts.otherLicences),
            onTap: () => showLicensePage(
              context: context,
              applicationName: 'ShadowMaster3000',
              applicationVersion: appVersion,
            ),
          ),
        ],
      ),
    );
  }
}
