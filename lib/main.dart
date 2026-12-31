import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'agent/agent.dart';
import 'agent/config.dart';
import 'model/appearance.dart';
import 'services/agent.dart';
import 'services/chat_compose.dart';
import 'services/history.dart';
import 'services/model.dart';
import 'services/preferences.dart';
import 'services/sediment.dart';
import 'widgets/chat_page.dart';
import 'widgets/theme.dart';

void main() => runAgenticLite(const MainApp());

void runAgenticLite(MainApp app) {
  LucideIcons.forceCompileTimeTreeShaking();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'DM Sans',
    ], await rootBundle.loadString('assets/fonts/OFL.txt'));
    yield LicenseEntryWithLineBreaks([
      'DM Mono',
    ], await rootBundle.loadString('assets/fonts/DMMono-OFL.txt'));
  });
  runApp(app);
}

class MainApp extends StatefulWidget {
  const MainApp({
    super.key,
    this.storage,
    this.createModels = ModelService.new,
    this.createAgent,
    this.settingsKey = 'settings',
    this.historyCategory = 'chats',
  });

  final SedimentService? storage;
  final ModelService Function(SedimentService, SharedPreferencesAsync)
  createModels;
  final Agent Function(AgentConfig)? createAgent;
  final String settingsKey;
  final String historyCategory;

  @override
  State<MainApp> createState() => _MainAppState();
}

class _MainAppState extends State<MainApp> {
  late final _storage = widget.storage ?? createSedimentService();
  late final _prefs = SharedPreferencesAsync();
  late final _models = widget.createModels(_storage, _prefs);
  late final _preferences = Preferences(_prefs, key: widget.settingsKey);
  late final _history = ChatHistory(_storage, category: widget.historyCategory);
  final _composer = ChatComposeService();
  late final AgentService _agent;
  Appearance? _preview;

  void _previewAppearance(Appearance? appearance) {
    if (_preview != appearance) setState(() => _preview = appearance);
  }

  @override
  void initState() {
    super.initState();
    // Indexing can take much longer than restoring the current model.
    // Neither task is a prerequisite for rendering or writing a draft.
    unawaited(_history.load());
    _agent = AgentService(
      models: _models,
      preferences: _preferences,
      history: _history,
      createAgent: widget.createAgent,
      initialization: Future.wait([_models.load(), _preferences.load()]),
    );
  }

  @override
  void dispose() {
    _composer.dispose();
    _agent.dispose();
    _history.dispose();
    _preferences.dispose();
    _models.dispose();
    if (widget.storage == null) _storage.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _preferences,
    builder: (context, _) {
      final accent = _preview?.accent ?? _preferences.accent;
      final mode = _preview?.mode ?? _preferences.theme;
      return MaterialApp(
        title: 'Agentic Lite',
        debugShowCheckedModeBanner: false,
        color: accent,
        theme: appTheme(Brightness.light, accent: accent),
        darkTheme: appTheme(Brightness.dark, accent: accent),
        themeMode: switch (mode) {
          AppearanceMode.system => ThemeMode.system,
          AppearanceMode.light => ThemeMode.light,
          AppearanceMode.dark => ThemeMode.dark,
        },
        home: ChatPage(
          agent: _agent,
          composer: _composer,
          onPreviewAppearance: _previewAppearance,
        ),
      );
    },
  );
}
