import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'package:tezo/l10n/app_localizations.dart';
import 'package:tezo/ui/components/app_surfaces.dart';
import 'package:tezo/ui/router/app_router.dart';
import 'package:tezo/ui/theme/app_tokens.dart';

/// Страница неизвестного маршрута (CF-04).
///
/// GoRouter по умолчанию показывает англоязычную «Page Not Found» с сырым
/// `GoException` в тексте. Здесь — обычное пустое состояние продукта на
/// русском: что случилось и одно понятное действие возврата на главную.
/// Сам маршрут/исключение пользователю не показываются.
class RouteNotFoundScreen extends StatelessWidget {
  /// Создаёт страницу.
  const RouteNotFoundScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: AppSizes.dialogMaxWidth,
              ),
              child: AppEmptyState(
                icon: Icons.travel_explore,
                title: l10n.routeNotFoundTitle,
                message: l10n.routeNotFoundMessage,
                hero: true,
                actions: <Widget>[
                  FilledButton.icon(
                    key: const ValueKey<String>('route-not-found-home'),
                    onPressed: () => context.go(AppRoutes.decksPath),
                    icon: const Icon(Icons.home_outlined),
                    label: Text(l10n.routeNotFoundHomeAction),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
