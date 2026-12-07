import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'models/profile.dart';
import 'services/app_store.dart';
import 'services/avatar_server.dart';
import 'services/conversation_session.dart';
import 'services/official_service.dart';
import 'screens/character_screen.dart';
import 'screens/config_screen.dart';
import 'screens/settings_screen.dart';
import 'widgets/avatar_view.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    for (final item in [
      ('xiaozhi-android-client', 'xiaozhi-client-LICENSE.txt'),
      ('mesh-avatar', 'mesh-avatar-LICENSE.txt'),
    ]) {
      yield LicenseEntryWithLineBreaks([
        item.$1,
      ], await rootBundle.loadString('assets/viewer/${item.$2}'));
    }
  });
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  runApp(const CompanionApp());
}

class CompanionApp extends StatefulWidget {
  const CompanionApp({super.key});
  @override
  State<CompanionApp> createState() => _CompanionAppState();
}

class _CompanionAppState extends State<CompanionApp> {
  late Future<({AppStore store, AvatarServer server})> _startup;
  @override
  void initState() {
    super.initState();
    _startup = _open();
  }

  Future<({AppStore store, AvatarServer server})> _open() async {
    final store = await AppStore.open();
    final server = AvatarServer(store);
    await server.start();
    return (store: store, server: server);
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: '小智绘声',
    navigatorObservers: [avatarRouteObserver],
    locale: const Locale('zh', 'CN'),
    supportedLocales: const [Locale('zh', 'CN'), Locale('en', 'US')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xff426c60),
        surface: const Color(0xfff7f6f1),
      ),
      scaffoldBackgroundColor: const Color(0xfff7f6f1),
      appBarTheme: const AppBarTheme(backgroundColor: Color(0xfff7f6f1)),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xffdedfd7)),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
      ),
    ),
    home: FutureBuilder(
      future: _startup,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('无法打开本地资料，请重试'),
                  TextButton(
                    onPressed:
                        () => setState(() {
                          _startup = _open();
                        }),
                    child: const Text('重试'),
                  ),
                ],
              ),
            ),
          );
        }
        if (!snapshot.hasData) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        return _Home(
          store: snapshot.data!.store,
          server: snapshot.data!.server,
        );
      },
    ),
  );
}

class _Home extends StatefulWidget {
  const _Home({required this.store, required this.server});
  final AppStore store;
  final AvatarServer server;
  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> with WidgetsBindingObserver {
  final _session = ConversationSession();
  AgentProfile? _current;
  bool _settings = false;
  bool _wasPaused = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _session.setInputThreshold(
      widget.store.preferences.getInt('inputP90Threshold') ??
          ConversationSession.defaultInputThreshold,
    );
    _session.setAutoInterrupt(
      widget.store.preferences.getBool('autoInterrupt') ?? false,
    );
    widget.store.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_) => _changed());
  }

  void _changed() {
    if (!mounted) return;
    final active = widget.store.active;
    if (_current != active) {
      _current = active;
      if (!_settings && active != null) {
        unawaited(_connect());
      } else if (active == null) {
        unawaited(_session.suspend());
      }
    }
    setState(() {});
  }

  Future<void> _connect() async {
    final profile = widget.store.active;
    if (profile == null) return;
    try {
      var connection = profile;
      var token = await widget.store.token(profile.id);
      if (profile.kind == ServerKind.official) {
        final service = OfficialService();
        try {
          final result = await service.query(profile);
          if (!result.bound) {
            _session.reportError('官方设备需要重新绑定，请打开设置编辑配置');
            return;
          }
          connection = profile.copyWith(url: result.url);
          token = result.token;
        } finally {
          service.close();
        }
      }
      if (mounted && widget.store.active == profile && !_settings) {
        await _session.connect(connection, token);
      }
    } catch (_) {
      _session.reportError('无法获取连接配置，请检查网络或重新保存配置');
    }
  }

  Future<void> _openSettings() async {
    _settings = true;
    await _session.suspend();
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => SettingsScreen(store: widget.store)),
    );
    _settings = false;
    if (mounted) await _connect();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky),
      );
      if (_wasPaused && !_settings) unawaited(_connect());
      _wasPaused = false;
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _wasPaused = true;
      unawaited(_session.suspend());
    }
  }

  @override
  void dispose() {
    widget.store.removeListener(_changed);
    WidgetsBinding.instance.removeObserver(this);
    _session.dispose();
    unawaited(widget.server.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final profile = widget.store.active;
    if (profile == null) {
      return ConfigScreen(store: widget.store, onSaved: _changed);
    }
    return CharacterScreen(
      profile: profile,
      server: widget.server,
      session: _session,
      onAutoInterruptChanged: (value) {
        unawaited(widget.store.preferences.setBool('autoInterrupt', value));
      },
      onThresholdChanged: (value) {
        unawaited(widget.store.preferences.setInt('inputP90Threshold', value));
      },
      onSettings: _openSettings,
      onRetry: _connect,
    );
  }
}
