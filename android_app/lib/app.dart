import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/constants/app_constants.dart';
import 'core/theme/jarvis_theme.dart';
import 'features/settings/settings_provider.dart';
import 'router/jarvis_shell.dart';

class JarvisApp extends ConsumerWidget {
  const JarvisApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lowRamMode = ref.watch(
      settingsProvider.select((s) => s.value?.lowRamMode ?? true),
    );

    return MaterialApp(
      title: AppConstants.appTitle,
      debugShowCheckedModeBanner: false,
      theme: JarvisTheme.build(lowRamMode: lowRamMode),
      home: const JarvisShell(),
    );
  }
}
