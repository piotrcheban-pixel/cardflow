/// Подсказка о пиковом тарифе DeepSeek перед запуском генерации (S2-R8).
///
/// Показывается, только когда действует пиковый тариф (Beijing Mon–Fri
/// 09:00–12:00 и 14:00–18:00); в off-peak и на выходных виджета нет — это не
/// постоянная плашка, а предупреждение о деньгах в конкретный момент.
///
/// Время окончания пика — **локальное** (`HH:mm`): пользователь планирует
/// работу в своём поясе, названия часовых поясов в интерфейс не хардкодятся.
/// Виджет пересчитывается при перерисовке экрана; таймера нет (AGENTS:
/// постоянных анимаций/таймеров в приложении нет), поэтому экран, открытый
/// через границу окна, обновит подсказку при следующем rebuild.
///
/// Как и весь UI, виджет не содержит литералов: тексты — только ARB.
library;

import 'package:material_ui/material_ui.dart';

import 'package:tezo/domain/generation/deepseek_pricing.dart';
import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

/// Баннер «сейчас пиковый тариф» с временем начала дешёвого тарифа.
class GenerationPeakTariffHint extends StatelessWidget {
  /// Создаёт подсказку; [now] — часы экрана (инъектируемые, не `DateTime.now`).
  const GenerationPeakTariffHint({
    super.key,
    required this.now,
    required this.providerLabel,
  });

  /// Ключ видимой подсказки; в off-peak виджета с этим ключом нет.
  static const String viewKey = 'generation-peak-tariff';

  /// Момент, на который определяется тариф (часы экрана).
  final DateTime now;

  /// Отображаемое имя провайдера из аккаунта — данные, а не литерал в ARB.
  final String providerLabel;

  @override
  Widget build(BuildContext context) {
    const DeepSeekPricing pricing = DeepSeekPricing();
    if (!pricing.tariffAt(now).isPeak) {
      // Off-peak: ни плашки, ни пустого места — про тариф говорить нечего.
      return const SizedBox.shrink();
    }
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final String offPeakTime = _clockTime(pricing.nextOffPeakStart(now));
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Container(
        key: const ValueKey<String>(viewKey),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
        decoration: BoxDecoration(
          color: scheme.tertiaryContainer,
          borderRadius: BorderRadius.circular(AppRadii.input),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Icon(
              Icons.schedule_outlined,
              size: AppSizes.iconSmall,
              color: scheme.onTertiaryContainer,
            ),
            const SizedBox(width: AppSpacing.xxs),
            Expanded(
              child: Text(
                l10n.generationPeakTariffHint(providerLabel, offPeakTime),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onTertiaryContainer,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Время `HH:mm` без названий поясов: `padLeft` не зависит от локали.
  static String _clockTime(DateTime moment) {
    final String hour = moment.hour.toString().padLeft(2, '0');
    final String minute = moment.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }
}
