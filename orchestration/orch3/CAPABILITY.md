# ORCH3 · CAPABILITY — подтверждённые возможности DSH в этой сессии

**Дата:** 2026-12-10 13:0x Europe/Moscow. Проверка — **фактическими вызовами**, не по документации.
Агенты: PROBE-P1/P2/P3 (Verifier), результаты — `results/PROBE-P{1,2,3}.md`.

| Возможность | Статус | Доказательство (артефакт) |
|---|---|---|
| `workflow` с хуками `phase`/`agent`/`parallel`/`pipeline` | **YES** | workflow `orch3-capability-probe`: elapsed 219 s, 3 агента, `null_count=0` |
| `agent(prompt, opts)` — создание подагента | **YES** | 3 агента вернули результаты, у каждого свой id/роль |
| `opts.schema` (object-rooted JSON Schema) на полный `RESULT_V1` | **YES** | все три ответа провалидированы по `RESULT_V1` (10 полей + вложенные `dod`/`commands`/`findings`) |
| `parallel([...])` | **YES** | P2 и P3 стартовали одним вызовом, оба `done` |
| Запись подагентом файла в `orchestration/orch3/results/` | **YES** | `results/PROBE-P1.md` (10 строк), `PROBE-P2.md` (25), `PROBE-P3.md` (8); все прочитаны обратно |
| Чтение подагентом файлов дерева | **YES** | прочитаны `ORCH2_CAPABILITY_DISCOVERY.md` (35 строк — совпало), `.fvmrc`, `pubspec.yaml`, `baseline/status.txt` |
| Фоновые команды `run_in_background` → `job_output` | **YES** | job `pwsh-e1014bdc589b478e`: `fvm flutter --version` → Flutter 3.47.9 / Dart 3.13.7, exit 0, лог `.dsh-orch3-A2-toolchain.log` |
| Continuable-агенты (`startContinuable`/`followup`) | **NO (проверять не нужно)** | P3 заметил `send_message`/`list_agents` в своей поверхности, но контракт сессии ORCH3 — одна задача = один запуск; файловый handoff |
| Изоляция workspace | **NO** | единое дерево; параллельно — только read-only роли |
| API стоимости/токенов DSH | **NO** | бюджет считает оркестратор вручную |
| Статус фоновых job | **YES** | `job_output` отдал полный лог завершённой команды |

## Окружение (факт из команд)

- Flutter **3.47.9** (stable, revision c197ca5199), Dart **3.13.7** — через `fvm` (`C:\Users\piotr\fvm\fvm.exe`, `.fvmrc` = 3.47.9).
- `fvm flutter --version` — exit 0, лог `.dsh-orch3-A2-toolchain.log`.
- Python: `C:\Python314\python.exe`. `git`: `main`, HEAD `fbbae9c0`.
- **`DEEPSEEK_API_KEY` — absent** (проверено `if ($env:DEEPSEEK_API_KEY)` → present/absent, значение не печаталось).

## Расхождения с ORCH2_CAPABILITY_DISCOVERY.md

1. ORCH2 описывал дерево как «одно изменение владельца»; фактически baseline — **142 строки** `git status`
   (71 ` M` + 71 `??`), см. `baseline/status.txt`. Запрет трогать `decks_screen.dart` сохраняется.
2. ORCH2 фиксировал отсутствие continuable-сессий; в поверхности подагента видны `send_message`/`list_agents`
   (P3), но это не интерактивный followup с сохранением контекста задачи — не используем.

## Следствия

- Все роли запускаются **одноразово**, брифы самодостаточны, handoff — файлы `orch3/results/<ID>.md`.
- Параллельность — только read-only (Auditor/Reviewer/Visual-Reviewer/Judge/Verifier-чтение).
- П6 полагается на `orchestration/orch3/baseline/hashes_start.csv` (1235 файлов) + `tools/check_diff.ps1`:
  базовая линия дерева зафиксирована до первой правки, поэтому `git diff` от HEAD — не показатель.
