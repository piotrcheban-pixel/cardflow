import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/components/app_message_relay.dart';
import 'package:tezo/ui/state/app_providers.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

/// Неблокирующее сообщение сессии над панелью оценок (находка D4 аудита).
///
/// Раньше «Оценка отменена» / «Не удалось сохранить оценку» показывались
/// снекбаром поверх нижней панели: тост перекрывал 2 из 4 кнопок оценок, а на
/// узких экранах — и подписи. Теперь сообщение сессии живёт в собственной
/// строке над панелью: не перекрывает действия, закрывается крестиком и само
/// исчезает через несколько секунд.
///
/// REDESIGN-21 (AUD-18-01): сюда же попадает активное сообщение предыдущего
/// экрана — сессия забирает его из [AppMessageRelay] один раз и показывает
/// in-flow над доком вместо снекбара, который перекрывал «Показать ответ».
///
/// REDESIGN-22 (AUD-18-01-R1/R2): сообщение может нести типизированное
/// действие ([AppMessageAction]) — «Отменить» архивацию; высота текста
/// ограничивается с учётом действия и родительского слота, чтобы длинное
/// сообщение не выходило за экран и не перекрывало карточку.
class SessionNotice extends StatelessWidget {
  /// Создаёт сообщение.
  const SessionNotice({
    required this.message,
    required this.onDismiss,
    required this.dismissTooltip,
    this.actionLabel,
    this.onAction,
    this.actionEnabled = true,
    super.key,
  });

  /// Текст сообщения (из ARB).
  final String message;

  /// Закрыть сообщение.
  final VoidCallback onDismiss;

  /// Подпись кнопки закрытия (tooltip/семантика).
  final String dismissTooltip;

  /// Подпись действия («Отменить»); `null` — действия нет.
  final String? actionLabel;

  /// Выполнить действие.
  final VoidCallback? onAction;

  /// Действие доступно (false — идёт операция, повторное нажатие запрещено).
  final bool actionEnabled;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final TextStyle? bodyStyle = theme.textTheme.bodyMedium;
    final double lineHeight =
        MediaQuery.textScalerOf(context).scale(bodyStyle?.fontSize ?? 14) *
        (bodyStyle?.height ?? 1.4);
    final double screenHeight = MediaQuery.sizeOf(context).height;
    final bool hasAction = actionLabel != null && onAction != null;
    // AUD-18-01: сообщение без ellipsis, но с ограниченной высотой текста и
    // внутренней прокруткой. Действие «Отменить» занимает отдельную строку,
    // поэтому при нём текст ограничен четырьмя строками.
    final double desired = lineHeight * (hasAction ? 4 : 6);
    final double screenCeiling = screenHeight * 0.35;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        double maxTextHeight = math.min(desired, screenCeiling);
        if (constraints.hasBoundedHeight) {
          // Резерв: внешние поля/внутренние отступы (12), строка иконки и
          // крестика (44), вертикальные поля текста (8) и строка действия (44).
          final double reserved = 12 + 44 + 8 + (hasAction ? 44 : 0);
          maxTextHeight = math.min(
            maxTextHeight,
            math.max(0, constraints.maxHeight - reserved),
          );
        }
        return Semantics(
          key: const ValueKey<String>('session-notice'),
          container: true,
          liveRegion: true,
          child: Container(
            margin: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.xs,
              AppSpacing.md,
              0,
            ),
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.sm + 4,
              AppSpacing.xxs,
              AppSpacing.xxs,
              AppSpacing.xxs,
            ),
            decoration: BoxDecoration(
              // F23: одно уведомление системы — тот же inverseSurface/радиус/поля,
              // что у снекбара темы; отличает только способ вызова (in-flow/тост).
              color: scheme.inverseSurface,
              borderRadius: BorderRadius.circular(AppRadii.input),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.xxs),
                      child: Icon(
                        Icons.info_outline,
                        size: AppSizes.icon,
                        color: scheme.onInverseSurface.withValues(alpha: 0.8),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: AppSpacing.xs,
                        ),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(maxHeight: maxTextHeight),
                          child: SingleChildScrollView(
                            key: const ValueKey<String>(
                              'session-notice-scroll',
                            ),
                            child: Text(
                              message,
                              // Без maxLines/overflow: текст не усекается
                              // ellipsis; видимая высота ограничена рамкой,
                              // остальное — прокрутка.
                              style: bodyStyle?.copyWith(
                                color: scheme.onInverseSurface,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      key: const ValueKey<String>('session-notice-dismiss'),
                      tooltip: dismissTooltip,
                      iconSize: AppSizes.iconSmall,
                      color: scheme.onInverseSurface,
                      visualDensity: VisualDensity.compact,
                      onPressed: onDismiss,
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                if (hasAction)
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: Padding(
                      padding: const EdgeInsets.only(
                        right: AppSpacing.sm,
                        bottom: AppSpacing.xxs,
                      ),
                      child: TextButton(
                        key: const ValueKey<String>('session-notice-action'),
                        style: TextButton.styleFrom(
                          foregroundColor: scheme.inversePrimary,
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.sm,
                          ),
                        ),
                        onPressed: actionEnabled ? onAction : null,
                        child: Text(actionLabel!),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Состояние сообщения сессии: показ с автоскрытием, ручным закрытием и
/// выполнением типизированного действия.
///
/// Миксин для `ConsumerState` экранов сессий: заменяет снекбар, который
/// перекрывал панель оценок (D4), и принимает сообщение предыдущего экрана.
/// Вызывать `super.dispose()` в экране обязательно — как и раньше.
///
/// REDESIGN-21 (AUD-18-01): при первом `didChangeDependencies` экран забирает
/// активное сообщение предыдущего экрана из [AppMessageRelay] и снимает только
/// его снекбар. Очередь посторонних снекбаров не очищается (REDESIGN-22).
mixin SessionNoticeMixin<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  String? _sessionNotice;
  AppMessageAction? _sessionNoticeAction;
  Timer? _sessionNoticeTimer;
  bool _adoptedAppMessage = false;
  bool _sessionNoticeActionRunning = false;

  /// Текущее сообщение; `null` — строки нет.
  String? get sessionNotice => _sessionNotice;

  /// Действие текущего сообщения; `null` — действия нет.
  AppMessageAction? get sessionNoticeAction => _sessionNoticeAction;

  /// Показать сообщение над панелью оценок на 4 секунды.
  void showSessionNotice(String message) {
    _sessionNoticeTimer?.cancel();
    setState(() {
      _sessionNotice = message;
      _sessionNoticeAction = null;
    });
    _startSessionNoticeTimer(const Duration(seconds: 4));
  }

  /// Закрыть сообщение сразу.
  void dismissSessionNotice() {
    _sessionNoticeTimer?.cancel();
    if (_sessionNotice == null) return;
    setState(() {
      _sessionNotice = null;
      _sessionNoticeAction = null;
    });
  }

  /// Собирает `SessionNotice` с действием текущего сообщения.
  ///
  /// Единая точка для Classic/Practice/Feed и Study-режимов: кнопка
  /// «Отменить» появляется только у сообщения, которое действительно несёт
  /// [AppMessageAction].
  SessionNotice buildSessionNotice() {
    final AppMessageAction? action = _sessionNoticeAction;
    final AppLocalizations l10n = AppLocalizations.of(context);
    return SessionNotice(
      message: _sessionNotice!,
      onDismiss: dismissSessionNotice,
      dismissTooltip: l10n.sessionNoticeDismiss,
      actionLabel: action == null ? null : l10n.undo,
      onAction: action == null
          ? null
          : () => unawaited(runSessionNoticeAction()),
      actionEnabled: !_sessionNoticeActionRunning,
    );
  }

  /// Выполняет действие сообщения через актуальный сервис приложения.
  ///
  /// Для undo архивации — `DeckRepository.unarchiveDeck(deckId)`: та же
  /// операция, что и у снекбара до REDESIGN-21. Повторное нажатие во время
  /// выполнения игнорируется.
  Future<void> runSessionNoticeAction() async {
    final AppMessageAction? action = _sessionNoticeAction;
    if (action == null || _sessionNoticeActionRunning) return;
    setState(() => _sessionNoticeActionRunning = true);
    final AppLocalizations l10n = AppLocalizations.of(context);
    try {
      switch (action) {
        case UndoDeckArchiveAction(:final String deckId):
          await ref.read(deckRepositoryProvider).unarchiveDeck(deckId);
      }
      if (!mounted) return;
      showSessionNotice(l10n.archiveRestoredMessage);
    } on Object {
      if (!mounted) return;
      showSessionNotice(l10n.genericError);
    } finally {
      if (mounted) setState(() => _sessionNoticeActionRunning = false);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_adoptedAppMessage) return;
    _adoptedAppMessage = true;

    final AppMessage? pending = AppMessageRelay.takeActive();
    // Нет сообщения — не трогаем ScaffoldMessenger: посторонние снекбары
    // (обычные уведомления вне сессии) должны работать как раньше.
    if (pending == null) return;
    // Снимаем только снекбар этого сообщения. `clearSnackBars` уничтожал и
    // очередь чужих; здесь важно сохранить её. `hideCurrentSnackBar` меняет
    // состояние мессенджера, поэтому вызываем его после текущего кадра —
    // в `didChangeDependencies` ещё нельзя (setState во время build).
    // Если снекбар уже закрылся (флаг relay сброшен), чужой не трогаем.
    if (pending.snackBarVisible) {
      final ScaffoldMessengerState? messenger = ScaffoldMessenger.maybeOf(
        context,
      );
      if (messenger != null) {
        SchedulerBinding.instance.addPostFrameCallback((_) {
          if (!messenger.mounted) return;
          messenger.hideCurrentSnackBar();
        });
      }
    }

    _sessionNoticeTimer?.cancel();
    _sessionNotice = pending.text;
    _sessionNoticeAction = pending.action;
    // Срок жизни не продлевается переходом: 8 секунд архивации продолжают
    // отсчитываться от момента показа снекбара.
    final Duration remaining = pending.expiresAt.difference(DateTime.now());
    _startSessionNoticeTimer(
      remaining > Duration.zero ? remaining : Duration.zero,
    );
  }

  void _startSessionNoticeTimer(Duration duration) {
    _sessionNoticeTimer?.cancel();
    _sessionNoticeTimer = Timer(duration, () {
      if (!mounted) return;
      setState(() {
        _sessionNotice = null;
        _sessionNoticeAction = null;
      });
    });
  }

  @override
  void dispose() {
    _sessionNoticeTimer?.cancel();
    super.dispose();
  }
}
