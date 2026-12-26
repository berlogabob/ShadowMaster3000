import 'package:material_ui/material_ui.dart';

import '../design/design.dart';
import 'gps.dart';
import 'saved.dart';
import 'texts.dart';

/// Shown once: what the app does, and why it asks for the location.
class WelcomePage extends StatelessWidget {
  const WelcomePage({super.key, required this.settings});
  final Settings settings;

  @override
  Widget build(BuildContext context) {
    final texts = Texts.of(context);
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(kSpace24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Center(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          texts.welcome,
                          style: theme.textTheme.headlineMedium,
                        ),
                        const SizedBox(height: kSpace24),
                        for (final (icon, words) in [
                          (Icons.park, texts.welcomeRoute),
                          (Icons.offline_pin, texts.welcomeOffline),
                          (Icons.lock, texts.private),
                        ])
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: kSpace12,
                            ),
                            child: Row(
                              children: [
                                Icon(icon, color: theme.colorScheme.primary),
                                const SizedBox(width: kSpace16),
                                Expanded(
                                  child: Text(
                                    words,
                                    style: theme.textTheme.bodyLarge,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              FilledButton(
                onPressed: () async {
                  await gpsAllowed();
                  settings.set(welcomed: true);
                },
                child: Text(texts.allowGps),
              ),
              const SizedBox(height: kSpace8),
              TextButton(
                onPressed: () => settings.set(welcomed: true),
                child: Text(texts.later),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
