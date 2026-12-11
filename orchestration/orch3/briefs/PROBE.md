# PROBE · Подтверждение возможностей DSH в сессии ORCH3

Роль: Verifier
Часть/фаза: Старт (П8)   Зависит от: —   Блокирует: A2

## Цель (1–3 предложения, измеримо)
Фактическими вызовами (а не по документации) подтвердить, что в этой сессии работают: `workflow` с хуками
`agent(prompt,{schema})`, `parallel([...])`, `phase`, валидация `opts.schema`, запись подагентом файла в
`orchestration/orch3/**` и чтение им файлов дерева. Результат — три структурированных объекта + файл
`orchestration/orch3/results/PROBE-<id>.md`, из которых оркестратор соберёт `orchestration/orch3/CAPABILITY.md`.

## Контекст: что прочитать
- `orchestration/ORCH2_CAPABILITY_DISCOVERY.md` (35 строк) — прошлая проверка возможностей; сверить с ней.
- `.fvmrc` (версия Flutter) и `pubspec.yaml` (первые 40 строк — имя, sdk).
- `orchestration/orch3/baseline/status.txt` (первые 20 строк) — масштаб незакоммиченного дерева.

## Входные артефакты
Нет. Это первая задача сессии.

## Рамки
- Разрешено менять: **только** `orchestration/orch3/results/PROBE-<твой id>.md`.
- Запрещено всегда: git commit/push/reset/clean/stash/checkout --, `git add .`; правка `lib/ui/decks/decks_screen.dart`;
  ослабление/удаление/skip тестов; перезапись golden без просмотра PNG.
- Запрещено в этой задаче: любые правки вне `orchestration/orch3/results/PROBE-*.md`, запуск долгих команд
  (`flutter analyze`, `flutter test`, `pub get`), вызовы внешних API.

## Шаги
1. Прочитай перечисленные файлы (только эти; большие исходники `lib/` не читай вообще).
2. Создай файл `orchestration/orch3/results/PROBE-<твой id>.md` с содержимым:
   ```
   # PROBE-<id>
   role: Verifier
   read_files: [пути]
   orch2_capability_confirmed: true|false
   flutter_version_from_fvmrc: "…"
   pubspec_name: "…"
   dirty_status_lines: <число>
   notes: <2–4 предложения: что сходится с ORCH2_CAPABILITY_DISCOVERY.md, что расходится>
   ```
   и убедись, что файл реально записан (прочитай его обратно, размер > 0).
3. Верни JSON строго по схеме: `ok` (boolean — удалось ли прочитать файлы и записать результат),
   `agent_id`, `file_lines` (число строк `ORCH2_CAPABILITY_DISCOVERY.md`), `wrote_path`, `notes`.

## DoD — проверяемые пункты
1. Файл `orchestration/orch3/results/PROBE-<id>.md` существует и непуст — путь вернуть в `wrote_path`.
2. Прочитан `orchestration/ORCH2_CAPABILITY_DISCOVERY.md` и `file_lines` совпадает с фактическим числом строк
   (проверь сам: 35) — иначе `ok:false` с пояснением.
3. `pubspec_name` заполнен фактическим именем пакета из `pubspec.yaml`.
4. JSON валиден по схеме и содержит все обязательные поля.

## Команды
Нет долгих команд. Разрешено: чтение файлов, запись одного md в `orchestration/orch3/results/`.

## Выход
`orchestration/orch3/results/PROBE-<id>.md` + JSON по схеме `RESULT_V1` (поля `findings`/`metrics` могут быть пустыми).

## Условия остановки
Нужен файл вне allowlist → `blocked`. Записать результат в `orchestration/orch3/results/` не удалось → `blocked`
с текстом ошибки в `notes`.

## Лимиты
Не больше 1 файла на запись, diff ≤ 40 строк. Времени — минимум: это проверка инфраструктуры, не исследование.
