"""Единый ledger судейских вызовов (S6-P5.3, S6-QA).

Зачем. Судьи S5 писали usage только в свои артефакты (`judge_ledger.json`,
`judge-summary.json`), а сквозной `orchestration/orch3/live_cost.jsonl` видел
только генерацию: фактический расход приходилось складывать вручную в отчётах.
Здесь — одна точка записи строки судьи в тот же ledger, чтобы сумма считалась
одной командой, а не собиралась по пяти файлам.

Форма строки совпадает со стендом (`test/live/generation_bench_live_test.dart`):
`ts, run_id, scenario, stage, tariff, model, prompt_tokens, cache_hit,
cache_miss, completion_tokens, reasoning_tokens, cost_cny, ok`; судейские поля —
`call_type: "judge"`, `agent_role: "Judge"`, `stage: "judge"`. `run_id` судьи —
`"<label>|<scenario>|<judge>|<ts>"`, где `<ts>` — момент вызова из поля `ts`
(ISO-8601 UTC): повторный вызов того же судьи получает новый `run_id`, а не
переиспользует строку прежнего прогона. `run_id` — ключ дедупликации
исторического бэкфилла (`tool/orch3/backfill_judge_costs.dart`) вместе с
content-hash golden-файлом `orchestration/orch3/judge_cost_keys.json`.
Строка успешного вызова пишется **один раз после успеха и вне retry**;
неудачная попытка пишется отдельной строкой через `write_ok_false`
(`ok: false`, одна строка на попытку).

Тариф — единая шкала с генерацией (**Пекин**, `Asia/Shanghai`): пик пн–пт
09:00–12:00 и 14:00–18:00, иначе `off_peak`; выходные — `off_peak`.
unified with generation (Asia/Shanghai); Berlin-вариант отклонён — генерация уже Пекин.
Окна генерации — `lib/domain/generation/deepseek_pricing.dart`.

Цены ¥ за 1M токенов, off_peak: hit **0.02**, miss **1.00**, output **4.00**;
peak — ×2. Это прайс `deepseek-flash` из
`lib/domain/generation/deepseek_pricing.dart` (`kDeepSeekFlashPriceTable`);
прежние 0.2 / 2.0 / 8.0 завышали судейские расходы в 10 раз. `completion_tokens`
включает reasoning, отдельно он не суммируется.
"""
from __future__ import annotations

import json
from datetime import datetime, timezone
from pathlib import Path
from typing import Any
from zoneinfo import ZoneInfo

#: Корень репозитория (`orchestration/orch3/judge_ledger.py` → 3 уровня вверх).
ROOT = Path(__file__).resolve().parents[2]

#: Сквозной журнал всех платных вызовов.
LEDGER_PATH = ROOT / "orchestration/orch3/live_cost.jsonl"

#: Часовой пояс тарифа отчёта: Пекин (единая шкала с генерацией).
SHANGHAI = ZoneInfo("Asia/Shanghai")

#: Пиковые окна Пекина в минутах от полуночи: 09:00–12:00 и 14:00–18:00.
PEAK_WINDOWS: tuple[tuple[int, int], ...] = ((9 * 60, 12 * 60), (14 * 60, 18 * 60))

#: Цены off-peak ¥/1M: cache hit, cache miss, output (паритет с
#: `lib/domain/generation/deepseek_pricing.dart`, `kDeepSeekFlashPriceTable`).
OFF_PEAK_HIT_CNY = 0.02
OFF_PEAK_MISS_CNY = 1.0
OFF_PEAK_OUTPUT_CNY = 4.0


def peak_tariff(instant: datetime) -> str:
    """Тариф по Пекину: ``peak`` в пиковые окна будней, иначе ``off_peak``."""
    if instant.tzinfo is None:
        instant = instant.replace(tzinfo=timezone.utc)
    local = instant.astimezone(SHANGHAI)
    if local.weekday() > 4:  # суббота/воскресенье
        return "off_peak"
    minutes = local.hour * 60 + local.minute
    for start, end in PEAK_WINDOWS:
        if start <= minutes < end:
            return "peak"
    return "off_peak"


def usage_fields(usage: dict[str, Any] | None) -> dict[str, int]:
    """Токены из `usage` ответа DeepSeek (недостающее — 0, не «пусто»).

    Сплит входа берётся из `prompt_cache_hit_tokens`/`prompt_cache_miss_tokens`;
    если их нет — из `prompt_tokens_details.cached_tokens` и разности с
    `prompt_tokens`. Reasoning — из `completion_tokens_details.reasoning_tokens`;
    `completion_tokens` уже включает его.
    """
    payload = usage or {}
    prompt = _non_negative_int(payload.get("prompt_tokens"))
    hit = payload.get("prompt_cache_hit_tokens")
    if hit is None:
        details = payload.get("prompt_tokens_details")
        if isinstance(details, dict):
            hit = details.get("cached_tokens")
    hit = min(_non_negative_int(hit), prompt)
    miss = payload.get("prompt_cache_miss_tokens")
    miss = prompt - hit if miss is None else _non_negative_int(miss)
    completion = _non_negative_int(payload.get("completion_tokens"))
    completion_details = payload.get("completion_tokens_details")
    reasoning = 0
    if isinstance(completion_details, dict):
        reasoning = _non_negative_int(completion_details.get("reasoning_tokens"))
    return {
        "prompt_tokens": prompt,
        "cache_hit": hit,
        "cache_miss": miss,
        "completion_tokens": completion,
        "reasoning_tokens": reasoning,
    }


def cost_cny(
    *, cache_hit: int, cache_miss: int, completion_tokens: int, tariff: str
) -> float:
    """Цена вызова в ¥ по тарифу (peak — ×2 ко всем категориям)."""
    factor = 2.0 if tariff == "peak" else 1.0
    return (
        factor
        * (
            cache_hit * OFF_PEAK_HIT_CNY
            + cache_miss * OFF_PEAK_MISS_CNY
            + completion_tokens * OFF_PEAK_OUTPUT_CNY
        )
        / 1_000_000
    )


def judge_row(
    *,
    label: str,
    scenario: str,
    judge: str,
    model: str,
    usage: dict[str, Any] | None,
    ts: datetime | None = None,
) -> dict[str, Any]:
    """Строка ledger для одного судейского вызова (успех: `ok: true`).

    `run_id` включает момент вызова (`<label>|<scenario>|<judge>|<ts>`), поэтому
    строка уникальна даже при повторном вызове того же судьи.
    """
    moment = ts or datetime.now(timezone.utc)
    if moment.tzinfo is None:
        moment = moment.replace(tzinfo=timezone.utc)
    moment = moment.astimezone(timezone.utc)
    stamp = moment.isoformat().replace("+00:00", "Z")
    fields = usage_fields(usage)
    tariff = peak_tariff(moment)
    return {
        "ts": stamp,
        "run_id": f"{label}|{scenario}|{judge}|{stamp}",
        "call_type": "judge",
        "agent_role": "Judge",
        "scenario": scenario,
        "stage": "judge",
        "tariff": tariff,
        "model": model,
        "prompt_tokens": fields["prompt_tokens"],
        "cache_hit": fields["cache_hit"],
        "cache_miss": fields["cache_miss"],
        "completion_tokens": fields["completion_tokens"],
        "reasoning_tokens": fields["reasoning_tokens"],
        "cost_cny": cost_cny(
            cache_hit=fields["cache_hit"],
            cache_miss=fields["cache_miss"],
            completion_tokens=fields["completion_tokens"],
            tariff=tariff,
        ),
        "ok": True,
    }


def append_rows(path: Path, rows: list[dict[str, Any]]) -> None:
    """Дописывает строки в JSONL (append, UTF-8, компактный JSON)."""
    if not rows:
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("a", encoding="utf-8") as handle:
        for row in rows:
            handle.write(json.dumps(row, ensure_ascii=False, separators=(",", ":")))
            handle.write("\n")


def write_judge_call(
    *,
    label: str,
    scenario: str,
    judge: str,
    model: str,
    usage: dict[str, Any] | None,
    ts: datetime | None = None,
    path: Path = LEDGER_PATH,
) -> dict[str, Any]:
    """Считает и сразу пишет строку судьи в ledger; возвращает её.

    Вызывается **один раз после успешного ответа** судьи (вне retry);
    неудачные попытки пишет `write_ok_false` — отдельными строками.
    """
    row = judge_row(
        label=label,
        scenario=scenario,
        judge=judge,
        model=model,
        usage=usage,
        ts=ts,
    )
    append_rows(path, [row])
    return row


def write_ok_false(
    *,
    label: str,
    scenario: str,
    judge: str,
    model: str,
    usage: dict[str, Any] | None = None,
    error: Any = None,
    ts: datetime | None = None,
    path: Path = LEDGER_PATH,
) -> dict[str, Any]:
    """Строка неудачной попытки судьи (`ok: false`) — одна строка на попытку.

    Токены и ¥ считаются по `usage`, если провайдер его вернул, иначе нули;
    `error` — короткий текст исключения (без секретов и тел запросов).
    """
    row = judge_row(
        label=label,
        scenario=scenario,
        judge=judge,
        model=model,
        usage=usage,
        ts=ts,
    )
    row["ok"] = False
    if error is not None:
        row["error"] = str(error)[:300]
    append_rows(path, [row])
    return row


def _non_negative_int(value: Any) -> int:
    """Неотрицательное целое из JSON-значения (иначе 0)."""
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        return 0
    return max(0, int(value))
