import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/domain/settings/app_settings.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/components/app_message_relay.dart';
import 'package:tezo/ui/components/escape_to_back.dart';
import 'package:tezo/ui/m3e/m3e.dart';
import 'package:tezo/ui/router/app_router.dart';
import 'package:tezo/ui/state/app_providers.dart';
import 'package:tezo/ui/theme/app_theme.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

/// Экран критической ошибки старта (например, если БД не открылась).
///
/// Показывается вместо приложения, если инициализация БД/хранилища упала:
/// пользователю — только сообщение из ARB, без сырых исключений (SPEC A8.6).
/// Если причина — недоступная папка данных, добавляется подсказка о правах
/// (ADR-057): «перезапустите» в этом случае не помогает.
class StartupErrorApp extends StatelessWidget {
  /// Создаёт экран ошибки старта.
  const StartupErrorApp({super.key, this.accessDenied = false});

  /// `true` — открытие упало из-за прав на файл/каталог данных.
  final bool accessDenied;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
      debugShowCheckedModeBanner: false,
      locale: const Locale('ru'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: ThemeMode.system,
      home: Builder(
        builder: (context) {
          final l10n = AppLocalizations.of(context);
          return Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      l10n.databaseOpenError,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                    if (accessDenied) ...<Widget>[
                      const SizedBox(height: 12),
                      Text(
                        l10n.databaseOpenAccessHint,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Корневое приложение TEZO: единственная локаль — `ru` (SPEC 3.1, 3.5).
///
/// База Material — официальный пакет `material_ui` (ADR-001). Системные строки
/// Material/Cupertino — делегаты `material_ui`, свой текст — из ARB.
///
/// Пользовательские настройки (A6.6, ADR-019) применяются здесь: тема,
/// dynamic color, повышенный контраст, шрифт для дислексии и масштаб текста.
///
/// M3 Expressive: `M3EMaterialApp` не принимает `routerConfig`/GoRouter, поэтому
/// корень — `MaterialApp.router`, а `M3ETheme` подключается в `builder` (ADR-007).
class TezoApp extends ConsumerStatefulWidget {
  /// Создаёт корневое приложение.
  ///
  /// [router] — override для widget-тестов (по умолчанию [createAppRouter]).
  /// [recoveredDatabaseFileName] — путь отложенного повреждённого файла БД
  /// (ADR-057): после первого кадра показывается уведомление о восстановлении.
  /// [storageReadOnly] — файл БД открыт только для чтения (ADR-059): данные
  /// читаются, но изменения не сохранятся; пользователь видит причину.
  const TezoApp({
    super.key,
    this.router,
    this.recoveredDatabaseFileName,
    this.storageReadOnly = false,
  });

  /// Маршрутизатор приложения (если не задан — создаётся стандартный).
  final GoRouter? router;

  /// Файл повреждённой БД, отложенный при аварийном восстановлении.
  final String? recoveredDatabaseFileName;

  /// Файл БД доступен только для чтения (нет прав на запись).
  final bool storageReadOnly;

  @override
  ConsumerState<TezoApp> createState() => _TezoAppState();
}

class _TezoAppState extends ConsumerState<TezoApp> with WidgetsBindingObserver {
  /// Ключ навигатора: [EscapeToBack] стоит выше него и обрабатывает Esc.
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();

  /// Router создаётся один раз: смена темы/настроек перестраивает приложение,
  /// но не должна сбрасывать навигацию (ADR-019).
  late final GoRouter _router =
      widget.router ?? createAppRouter(navigatorKey: _navigatorKey);

  /// Адаптивная ступень типографики по физическому размеру экрана (2K/4K).
  ///
  /// Аудит v4 (V8): шкала была константой, поэтому на 2K приложение выглядело
  /// как растянутый FullHD. Ступень пересчитывается при изменении метрик окна.
  double _scale = 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scale = AppAdaptive.factorForCurrentWindow();
    // Первый кадр: размер окна может появиться только после метрик.
    WidgetsBinding.instance.addPostFrameCallback((_) => _updateScale());
    // Уведомление о восстановлении БД (ADR-057) — после первого кадра, когда у
    // навигатора уже есть контекст с локализацией и мессенджером Scaffold.
    if (widget.recoveredDatabaseFileName != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _showRecoveryNotice(),
      );
    }
    // Предупреждение о работе без записи (ADR-059): молчать нельзя — иначе
    // пользователь узнает об этом только при сохранении карточек.
    if (widget.storageReadOnly) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _showStorageReadOnlyNotice(),
      );
    }
  }

  /// Сообщает, что папка данных недоступна для записи, и что с этим делать.
  void _showStorageReadOnlyNotice() {
    if (!mounted || !widget.storageReadOnly) return;
    final BuildContext? context = _navigatorKey.currentContext;
    if (context == null) return;
    final String message = AppLocalizations.of(context).storageReadOnlyNotice;
    // REDESIGN-21 (AUD-18-01): если пользователь сразу откроет сессию,
    // сообщение переедет в in-flow notice, а не останется снекбаром над доком.
    final Object token = AppMessageRelay.remember(
      message,
      duration: const Duration(seconds: 12),
    );
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final ScaffoldFeatureController<SnackBar, SnackBarClosedReason> controller =
        messenger.showSnackBar(
          SnackBar(
            content: Text(message),
            // Текст длиннее обычного уведомления: даём время прочитать.
            duration: const Duration(seconds: 12),
          ),
        );
    AppMessageRelay.markSnackBarShown(token);
    controller.closed.whenComplete(
      () => AppMessageRelay.markSnackBarClosed(token),
    );
  }

  /// Сообщает, что повреждённый файл БД сохранён, а работа продолжается с новой
  /// базой: молча терять данные пользователя нельзя (ADR-057).
  void _showRecoveryNotice() {
    if (!mounted || widget.recoveredDatabaseFileName == null) return;
    final BuildContext? context = _navigatorKey.currentContext;
    if (context == null) return;
    final String message = AppLocalizations.of(context).databaseRecoveredNotice;
    final Object token = AppMessageRelay.remember(message);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final ScaffoldFeatureController<SnackBar, SnackBarClosedReason> controller =
        messenger.showSnackBar(SnackBar(content: Text(message)));
    AppMessageRelay.markSnackBarShown(token);
    controller.closed.whenComplete(
      () => AppMessageRelay.markSnackBarClosed(token),
    );
  }

  @override
  void didChangeMetrics() {
    _updateScale();
  }

  void _updateScale() {
    final double next = AppAdaptive.factorForCurrentWindow();
    if (!mounted || (next - _scale).abs() < 0.005) return;
    setState(() => _scale = next);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (widget.router == null) _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AppSettings settings = ref.watch(effectiveAppSettingsProvider);
    if (!settings.dynamicColor) {
      return _buildApp(settings);
    }
    return DynamicColorBuilder(
      builder: (ColorScheme? lightDynamic, ColorScheme? darkDynamic) {
        return _buildApp(
          settings,
          lightScheme: lightDynamic,
          darkScheme: darkDynamic,
        );
      },
    );
  }

  Widget _buildApp(
    AppSettings settings, {
    ColorScheme? lightScheme,
    ColorScheme? darkScheme,
  }) {
    return MaterialApp.router(
      onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
      debugShowCheckedModeBanner: false,
      locale: const Locale('ru'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      theme: AppTheme.light(
        scheme: lightScheme,
        highContrast: settings.highContrast,
        dyslexiaFont: settings.dyslexiaFont,
        scale: _scale,
      ),
      darkTheme: AppTheme.dark(
        scheme: darkScheme,
        highContrast: settings.highContrast,
        dyslexiaFont: settings.dyslexiaFont,
        scale: _scale,
      ),
      themeMode: switch (settings.theme) {
        AppThemePreference.system => ThemeMode.system,
        AppThemePreference.light => ThemeMode.light,
        AppThemePreference.dark => ThemeMode.dark,
      },
      routerConfig: _router,
      builder: (context, child) {
        // M3E-тема проецируется из Material-темы: так dynamic color, контраст
        // и шрифт дислексии из настроек действуют и на M3E-компоненты
        // (M3EResolvedTheme заменяет textTheme — ADR-019 §2).
        final M3EThemeData data = M3EThemeData.fromMaterial(Theme.of(context));
        final MediaQueryData media = MediaQuery.of(context);
        // Пользовательский масштаб применяется поверх системного, а не
        // вместо него: настройка доступности ОС продолжает работать.
        // Для линейных системных шкал (Windows/десктоп) пересчёт точный.
        final double probe = media.textScaler.scale(16);
        final double systemFactor = probe.isFinite && probe > 0
            ? probe / 16
            : 1;
        return MediaQuery(
          data: media.copyWith(
            textScaler: TextScaler.linear(systemFactor * settings.textScale),
          ),
          // Esc = системный «назад» на всех экранах и диалогах (N3).
          child: EscapeToBack(
            navigatorKey: _navigatorKey,
            child: M3ETheme(
              data: data,
              // Аудит v5 (V5-1): `M3EResolvedTheme` проецирует свою схему на
              // Material-тему, но в ней нет fixed-ролей (`primaryFixed`,
              // `onPrimaryFixed`) — Flutter подставлял вместо них `primary`, и
              // «Легко»/info-чипы заливались основным цветом. Внутренняя
              // Material-тема возвращает полную схему ролей; M3E-компоненты
              // продолжают читать свой inherited-тему.
              child: Theme(
                data: Theme.of(context),
                child: child ?? const SizedBox.shrink(),
              ),
            ),
          ),
        );
      },
    );
  }
}
