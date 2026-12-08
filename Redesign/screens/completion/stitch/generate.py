#!/usr/bin/env python3
"""REDESIGN-11 — precise 390x844 design sources for three completion concepts.

Three substantially different compositions (Calm Achievement, Progress Summary,
Motivational Finish), eight states each, plus adaptive renders. The script is a
design artifact, not part of the Flutter application.

    python Redesign/screens/completion/stitch/generate.py
    python Redesign/screens/completion/stitch/generate.py --no-render
"""
from __future__ import annotations

import pathlib
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[4]
OUT = pathlib.Path(__file__).resolve().parent
HTML = OUT / "html"
STATES = OUT / "states"
ADAPTIVE = OUT / "adaptive"
HTML.mkdir(parents=True, exist_ok=True)
STATES.mkdir(parents=True, exist_ok=True)
ADAPTIVE.mkdir(parents=True, exist_ok=True)

MANROPE = (ROOT / "assets/fonts/Manrope-Variable.ttf").resolve().as_uri()
INTER = (ROOT / "assets/fonts/Inter-Variable.ttf").resolve().as_uri()
CHROME = pathlib.Path(r"C:\Program Files\Google\Chrome\Application\chrome.exe")

# ---------------------------------------------------------------------------
# Demonstration data. Every number is a labelled demo value, not app data.
# ---------------------------------------------------------------------------


def make_state(
    key: str,
    *,
    title: str,
    rated: int,
    total: int,
    counts: tuple[int, int, int, int] | None,
    elapsed: int | None,
    cta: str,
    note: str,
    subtitle: str,
    mode: str = "classic",
    remaining: int | None = None,
    empty: bool = False,
) -> dict:
    clean = counts[2] + counts[3] if counts else 0
    percent = round(clean * 100 / rated) if counts and rated else None
    return {
        "key": key,
        "title": title,
        "rated": rated,
        "total": total,
        "counts": counts,
        "clean": clean,
        "percent": percent,
        "elapsed": elapsed,
        "cta": cta,
        "note": note,
        "subtitle": subtitle,
        "mode": mode,
        "remaining": remaining if remaining is not None else max(0, total - rated),
        "empty": empty,
    }


STANDARD = make_state(
    "standard",
    title="Сессия завершена",
    rated=12,
    total=12,
    counts=(3, 2, 5, 2),
    elapsed=252,
    cta="К колоде",
    note="Карточки с трудностями вернутся раньше.",
    subtitle="Расписание повторений обновлено.",
)
LOW = make_state(
    "low",
    title="Сессия завершена",
    rated=8,
    total=8,
    counts=(4, 2, 2, 0),
    elapsed=188,
    cta="К колоде",
    note="Карточки с трудностями вернутся раньше.",
    subtitle="Расписание повторений обновлено.",
)
HIGH = make_state(
    "high",
    title="Сессия завершена",
    rated=16,
    total=16,
    counts=(0, 1, 9, 6),
    elapsed=326,
    cta="К колоде",
    note="Карточки с трудностями вернутся раньше.",
    subtitle="Расписание повторений обновлено.",
)
SMALL = make_state(
    "small",
    title="Сессия завершена",
    rated=2,
    total=2,
    counts=(0, 0, 1, 1),
    elapsed=42,
    cta="К колоде",
    note="",
    subtitle="Расписание повторений обновлено.",
)
LARGE = make_state(
    "large",
    title="Сессия завершена",
    rated=120,
    total=120,
    counts=(24, 18, 56, 22),
    elapsed=2310,
    cta="К колоде",
    note="Карточки с трудностями вернутся раньше.",
    subtitle="Расписание повторений обновлено.",
)
TIMEUP = make_state(
    "timeup",
    title="Время сессии истекло",
    rated=7,
    total=20,
    counts=(2, 1, 3, 1),
    elapsed=180,
    cta="Готово",
    note="Незавершённые карточки останутся на следующий раз.",
    subtitle="Осталось 13 из 20 карточек.",
    remaining=13,
)
FEED = make_state(
    "feed",
    title="Лента пройдена",
    rated=9,
    total=9,
    counts=None,
    elapsed=None,
    cta="Готово",
    note="Оценки в ленте не ставятся.",
    subtitle="Просмотр не меняет расписание повторений.",
    mode="feed",
)
EMPTY = make_state(
    "empty",
    title="Нет карточек к повторению",
    rated=0,
    total=0,
    counts=None,
    elapsed=None,
    cta="Назад",
    note="",
    subtitle="Все карточки на сегодня повторены. Возвращайтесь позже.",
    mode="empty",
    empty=True,
)

ALL_STATES = {
    "standard": STANDARD,
    "low": LOW,
    "high": HIGH,
    "small": SMALL,
    "large": LARGE,
    "timeup": TIMEUP,
    "feed": FEED,
    "empty": EMPTY,
}

RATING_LABELS = ("Не знаю", "Затрудняюсь", "Знаю", "Легко")
RATING_COLORS = ("#B3261E", "#5D5A52", "#315DEB", "#0C7057")


def plural(n: int, one: str, few: str, many: str) -> str:
    if n % 10 == 1 and n % 100 != 11:
        return one
    if 2 <= n % 10 <= 4 and not 12 <= n % 100 <= 14:
        return few
    return many


def cards_word(n: int) -> str:
    return plural(n, "карточка", "карточки", "карточек")


def duration(seconds: int | None) -> str:
    if seconds is None:
        return ""
    h, rem = divmod(seconds, 3600)
    m, s = divmod(rem, 60)
    if h:
        return f"{h} ч {m:02d} мин"
    if m:
        return f"{m}:{s:02d}"
    return f"{s} с"


def duration_long(seconds: int | None) -> str:
    if seconds is None:
        return ""
    h, rem = divmod(seconds, 3600)
    m, s = divmod(rem, 60)
    if h:
        return f"{h} ч {m:02d} мин"
    return f"{m} мин {s:02d} с"


def icon(name: str, size: int = 20) -> str:
    paths = {
        "check": '<path d="M20 6L9 17l-5-5"/>',
        "clock": '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>',
        "back": '<path d="M15 18l-6-6 6-6"/>',
        "book": '<path d="M4 5.5A2.5 2.5 0 0 1 6.5 3H20v16H6.5A2.5 2.5 0 0 0 4 21.5z"/><path d="M4 18.5A2.5 2.5 0 0 1 6.5 16H20"/>',
        "check-all": '<path d="M18 6L7 17l-4-4"/><path d="M22 10l-7 7-2-2"/>',
    }
    body = paths[name]
    return (
        f'<svg class="icon" width="{size}" height="{size}" viewBox="0 0 24 24" '
        f'fill="none" stroke="currentColor" stroke-width="2" '
        f'stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">'
        f"{body}</svg>"
    )


# ---------------------------------------------------------------------------
# Shared CSS
# ---------------------------------------------------------------------------

BASE_CSS = f"""
@font-face {{ font-family: 'ManropeLocal'; src: url('{MANROPE}') format('truetype'); font-weight: 200 800; }}
@font-face {{ font-family: 'InterLocal'; src: url('{INTER}') format('truetype'); font-weight: 100 900; }}
:root {{
  --canvas: #F8F7F2;
  --paper: #FFFFFF;
  --ink: #252A35;
  --muted: #646B78;
  --tertiary: #8B919C;
  --primary: #315DEB;
  --primary-soft: #F1F4FE;
  --primary-line: #DCE4FB;
  --mint: #0F8A6B;
  --mint-text: #0C7057;
  --mint-soft: #E7F7F0;
  --mint-fill: #A8E6CD;
  --mint-line: #CFEADD;
  --track: #ECEBE6;
  --divider: #F0EFEA;
  --sand: #F4F1EB;
  --err-soft: #FBE9E7;
  --err: #B3261E;
  --shadow: 0 10px 28px rgba(37, 42, 53, .075);
  --shadow-soft: 0 6px 20px rgba(37, 42, 53, .06);
  --ts: 1;
}}
* {{ box-sizing: border-box; }}
html, body {{ margin: 0; width: var(--w); height: var(--h); overflow: hidden; }}
body {{
  font-family: 'InterLocal', Inter, sans-serif;
  color: var(--ink);
  background: var(--canvas);
  -webkit-font-smoothing: antialiased;
  text-rendering: geometricPrecision;
}}
.screen {{
  position: relative; width: var(--w); height: var(--h); overflow: hidden;
  background: var(--canvas); display: flex; flex-direction: column;
}}
.screen.t130 {{ --ts: 1.3; }}
.screen.t150 {{ --ts: 1.5; }}
.manrope {{ font-family: 'ManropeLocal', Manrope, sans-serif; }}
.icon {{ display: block; flex: none; }}
.tnum {{ font-variant-numeric: tabular-nums; }}
.muted {{ color: var(--muted); }}
.top-deck {{
  display: flex; align-items: center; justify-content: center; gap: 7px;
  font-size: calc(11px * var(--ts)); line-height: calc(15px * var(--ts));
  font-weight: 600; letter-spacing: .02em; color: var(--tertiary);
  margin: 16px 20px 0; flex: none;
}}
.top-deck .dot {{ width: 5px; height: 5px; border-radius: 50%; background: var(--mint-fill); }}
.footer {{ flex: none; padding: 0 20px max(18px, env(safe-area-inset-bottom)); }}
.btn {{
  height: 48px; width: 100%; border: 0; border-radius: 12px; display: flex;
  align-items: center; justify-content: center; gap: 8px; color: #fff;
  background: var(--primary); font-family: 'InterLocal', Inter, sans-serif;
  font-size: calc(15px * var(--ts)); line-height: calc(20px * var(--ts));
  font-weight: 600; letter-spacing: -.05px;
}}
.kicker {{
  display: inline-flex; align-items: center; gap: 8px; font-size: calc(11px * var(--ts));
  line-height: calc(14px * var(--ts)); font-weight: 700; letter-spacing: .1em;
  text-transform: uppercase; color: var(--mint-text);
}}
.kicker .rule {{ width: 18px; height: 2px; border-radius: 2px; background: var(--mint-fill); }}
.note {{
  display: flex; align-items: flex-start; gap: 7px; color: var(--muted);
  font-size: calc(12px * var(--ts)); line-height: calc(18px * var(--ts));
  font-weight: 500;
}}
.note .icon {{ color: var(--mint-text); margin-top: 1px; }}
.rating-dot {{ width: 6px; height: 6px; border-radius: 50%; flex: none; }}
"""

# ---------------------------------------------------------------------------
# A — Calm Achievement
# ---------------------------------------------------------------------------

A_CSS = """
.a-top { margin-top: 18px; }
.a-main {
  flex: 1; min-height: 0; display: flex; flex-direction: column; align-items: center;
  justify-content: center; padding: 6px 20px 18px; text-align: center; overflow: hidden;
}
.a-main .footer { width: 100%; padding: 0; margin-top: 24px; }
.a-seal {
  width: 58px; height: 58px; border-radius: 50%; background: var(--mint-soft);
  border: 1px solid var(--mint-line); display: grid; place-items: center;
  color: var(--mint-text); flex: none; margin-top: 8px;
}
.a-seal .icon { width: 25px; height: 25px; }
.a-title {
  font-family: 'ManropeLocal', Manrope, sans-serif;
  font-size: calc(26px * var(--ts)); line-height: calc(34px * var(--ts));
  font-weight: 700; letter-spacing: -.5px; margin: 18px 0 0;
}
.a-sub {
  font-size: calc(13px * var(--ts)); line-height: calc(19px * var(--ts));
  color: var(--muted); margin: 7px 0 0;
}
.a-metric { margin-top: 20px; display: flex; flex-direction: column; align-items: center; }
.a-num {
  font-family: 'ManropeLocal', Manrope, sans-serif;
  font-size: calc(62px * var(--ts)); line-height: calc(62px * var(--ts));
  font-weight: 700; letter-spacing: -2.6px; color: var(--primary);
  font-variant-numeric: tabular-nums;
}
.a-label {
  font-size: calc(13px * var(--ts)); line-height: calc(18px * var(--ts));
  color: var(--muted); margin-top: 5px;
}
.a-panel {
  width: 100%; max-width: 350px; background: var(--paper); border-radius: 20px;
  box-shadow: var(--shadow-soft); padding: 16px 16px 15px; margin-top: 22px;
  display: flex; flex-direction: column; text-align: left;
}
.a-two {
  display: grid; grid-template-columns: 1fr 1fr;
}
.a-stat { padding: 0 12px; }
.a-stat:first-child { padding-left: 0; border-right: 1px solid var(--divider); }
.a-stat:last-child { padding-right: 0; }
.a-stat-label {
  font-size: calc(10px * var(--ts)); line-height: calc(14px * var(--ts));
  letter-spacing: .08em; text-transform: uppercase; font-weight: 700;
  color: var(--tertiary);
}
.a-stat-value {
  font-family: 'ManropeLocal', Manrope, sans-serif;
  margin-top: 3px; font-size: calc(19px * var(--ts));
  line-height: calc(25px * var(--ts)); font-weight: 700;
  letter-spacing: -.2px; font-variant-numeric: tabular-nums;
}
.a-breakdown {
  display: grid; grid-template-columns: repeat(4, 1fr); gap: 0;
  border-top: 1px solid var(--divider); margin-top: 14px; padding-top: 13px;
}
.a-rate { display: flex; flex-direction: column; align-items: center; gap: 3px; min-width: 0; }
.a-rate-top { display: flex; align-items: center; gap: 5px; }
.a-rate-count {
  font-family: 'ManropeLocal', Manrope, sans-serif;
  font-size: calc(15px * var(--ts)); line-height: calc(19px * var(--ts));
  font-weight: 700; font-variant-numeric: tabular-nums;
}
.a-rate-label {
  font-size: calc(10px * var(--ts)); line-height: calc(14px * var(--ts));
  color: var(--muted); font-weight: 500; white-space: nowrap;
}
.a-note {
  margin-top: 13px; max-width: 330px; display: flex; justify-content: center;
  color: var(--muted); font-size: calc(12px * var(--ts));
  line-height: calc(17px * var(--ts));
}
.a-feed-card {
  width: 100%; max-width: 350px; background: var(--paper); border-radius: 20px;
  box-shadow: var(--shadow-soft); padding: 20px; margin-top: 24px; text-align: left;
}
.a-feed-row { display: flex; align-items: center; gap: 10px; }
.a-feed-row + .a-feed-row { margin-top: 13px; }
.a-feed-icon { color: var(--mint-text); }
.a-feed-title {
  font-size: calc(13px * var(--ts)); line-height: calc(18px * var(--ts)); font-weight: 600;
}
.a-feed-text {
  font-size: calc(12px * var(--ts)); line-height: calc(17px * var(--ts)); color: var(--muted);
}
.a-empty-main {
  flex: 1; display: flex; flex-direction: column; align-items: center; justify-content: center;
  text-align: center; padding: 0 22px;
}
.a-empty-icon {
  width: 58px; height: 58px; border-radius: 50%; background: var(--primary-soft);
  color: var(--primary); display: grid; place-items: center;
}
.a-empty-title {
  font-family: 'ManropeLocal', Manrope, sans-serif;
  font-size: calc(25px * var(--ts)); line-height: calc(33px * var(--ts));
  font-weight: 700; letter-spacing: -.45px; margin: 18px 0 0; max-width: 300px;
}
.a-empty-msg {
  font-size: calc(14px * var(--ts)); line-height: calc(22px * var(--ts));
  color: var(--muted); margin: 8px 0 0; max-width: 310px;
}
.a-panel.incomplete { box-shadow: none; border: 1px solid var(--divider); }
.t150 .a-panel { margin-top: 14px; padding-top: 14px; }
.t150 .a-breakdown { grid-template-columns: repeat(2, 1fr); row-gap: 9px; }
.t150 .a-note { display: none; }
.t130 .a-breakdown .a-rate-label { font-size: calc(9px * var(--ts)); }
"""

# ---------------------------------------------------------------------------
# B — Progress Summary
# ---------------------------------------------------------------------------

B_CSS = """
.b-top {
  display: flex; align-items: center; justify-content: space-between;
  margin: 16px 20px 0; flex: none;
}
.b-top.b-top-inline { margin: 0 0 22px; }
.b-deck {
  font-size: calc(11px * var(--ts)); line-height: calc(15px * var(--ts));
  color: var(--tertiary); font-weight: 600;
}
.b-mode {
  font-size: calc(10px * var(--ts)); line-height: calc(14px * var(--ts));
  letter-spacing: .08em; text-transform: uppercase; font-weight: 700;
  color: var(--mint-text);
}
.b-main {
  flex: 1; min-height: 0; padding: 14px 20px 18px; overflow: hidden;
  display: flex; flex-direction: column; justify-content: center;
}
.b-main .footer { padding: 0; margin-top: 22px; }
.b-kicker {}
.b-title {
  font-family: 'ManropeLocal', Manrope, sans-serif;
  font-size: calc(26px * var(--ts)); line-height: calc(33px * var(--ts));
  font-weight: 700; letter-spacing: -.55px; margin: 10px 0 0;
}
.b-sub {
  font-size: calc(13px * var(--ts)); line-height: calc(19px * var(--ts));
  color: var(--muted); margin: 5px 0 0;
}
.b-panel {
  background: var(--paper); border-radius: 20px; box-shadow: var(--shadow-soft);
  padding: 18px 18px 16px; margin-top: 18px; display: flex; flex-direction: column;
}
.b-hero { display: flex; align-items: flex-end; justify-content: space-between; gap: 16px; }
.b-count {
  font-family: 'ManropeLocal', Manrope, sans-serif;
  font-size: calc(46px * var(--ts)); line-height: calc(46px * var(--ts));
  font-weight: 700; letter-spacing: -1.8px; font-variant-numeric: tabular-nums;
}
.b-count-label {
  font-size: calc(11px * var(--ts)); line-height: calc(15px * var(--ts));
  color: var(--muted); margin-top: 3px;
}
.b-percent {
  font-family: 'ManropeLocal', Manrope, sans-serif; text-align: right;
  font-size: calc(29px * var(--ts)); line-height: calc(31px * var(--ts));
  font-weight: 700; letter-spacing: -.8px; color: var(--mint-text);
  font-variant-numeric: tabular-nums;
}
.b-percent-label {
  font-size: calc(10px * var(--ts)); line-height: calc(14px * var(--ts));
  color: var(--tertiary); text-align: right; margin-top: 2px;
}
.b-percent.none { color: var(--muted); font-family: 'InterLocal', Inter, sans-serif;
  font-size: calc(13px * var(--ts)); line-height: calc(18px * var(--ts));
  font-weight: 600; letter-spacing: 0; }
.b-bar {
  height: 10px; display: flex; overflow: hidden; border-radius: 99px;
  background: var(--track); margin-top: 16px;
}
.b-bar i { display: block; height: 100%; }
.b-legend {
  display: grid; grid-template-columns: repeat(4, 1fr); gap: 8px; margin-top: 11px;
}
.b-legend div { display: flex; flex-direction: column; align-items: flex-start; min-width: 0; }
.b-legend-top { display: flex; align-items: center; gap: 5px; }
.b-legend-count {
  font-family: 'ManropeLocal', Manrope, sans-serif;
  font-size: calc(14px * var(--ts)); line-height: calc(18px * var(--ts));
  font-weight: 700; font-variant-numeric: tabular-nums;
}
.b-legend-label {
  font-size: calc(10px * var(--ts)); line-height: calc(14px * var(--ts));
  color: var(--muted); white-space: nowrap;
}
.b-footrow {
  display: grid; grid-template-columns: 1fr 1fr; border-top: 1px solid var(--divider);
  margin-top: 15px; padding-top: 13px;
}
.b-footrow > div:first-child { border-right: 1px solid var(--divider); padding-right: 12px; }
.b-footrow > div:last-child { padding-left: 12px; }
.b-meta-label {
  font-size: calc(10px * var(--ts)); line-height: calc(14px * var(--ts));
  letter-spacing: .07em; text-transform: uppercase; font-weight: 700; color: var(--tertiary);
}
.b-meta-value {
  font-family: 'ManropeLocal', Manrope, sans-serif;
  font-size: calc(16px * var(--ts)); line-height: calc(21px * var(--ts));
  font-weight: 700; font-variant-numeric: tabular-nums; margin-top: 2px;
}
.b-note {
  display: flex; align-items: flex-start; gap: 8px; margin-top: 14px;
  color: var(--muted); font-size: calc(12px * var(--ts));
  line-height: calc(18px * var(--ts)); padding: 0 2px;
}
.b-note .icon { color: var(--mint-text); margin-top: 1px; }
.b-progress {
  height: 8px; background: var(--track); border-radius: 99px; overflow: hidden;
  margin-top: 14px;
}
.b-progress span { display: block; height: 100%; background: var(--primary); border-radius: 99px; }
.b-remaining {
  font-size: calc(12px * var(--ts)); line-height: calc(17px * var(--ts));
  color: var(--muted); margin-top: 6px;
}
.b-feed-panel .b-hero { align-items: flex-start; }
.b-feed-strip {
  border-top: 1px solid var(--divider); margin-top: 16px; padding-top: 13px;
  display: flex; flex-direction: column; gap: 10px;
}
.b-feed-line { display: flex; align-items: center; gap: 8px; }
.b-feed-line .icon { color: var(--mint-text); }
.b-feed-line b {
  font-size: calc(12px * var(--ts)); line-height: calc(18px * var(--ts)); font-weight: 600;
}
.b-feed-line span {
  font-size: calc(12px * var(--ts)); line-height: calc(18px * var(--ts)); color: var(--muted);
}
.b-empty-main {
  flex: 1; display: flex; flex-direction: column; padding: 28px 20px 0;
}
.b-empty-title {
  font-family: 'ManropeLocal', Manrope, sans-serif;
  font-size: calc(25px * var(--ts)); line-height: calc(34px * var(--ts));
  font-weight: 700; letter-spacing: -.5px; margin: 14px 0 0;
}
.b-empty-msg {
  font-size: calc(14px * var(--ts)); line-height: calc(22px * var(--ts));
  color: var(--muted); margin-top: 8px; max-width: 320px;
}
.b-empty-panel {
  background: var(--paper); border-radius: 20px; box-shadow: var(--shadow-soft);
  padding: 18px; margin-top: 22px; display: flex; align-items: center; gap: 13px;
}
.b-empty-badge {
  width: 42px; height: 42px; border-radius: 14px; background: var(--primary-soft);
  color: var(--primary); display: grid; place-items: center; flex: none;
}
.b-empty-panel b { font-size: calc(13px * var(--ts)); line-height: calc(18px * var(--ts)); }
.b-empty-panel span { display: block; color: var(--muted); font-size: calc(12px * var(--ts));
  line-height: calc(17px * var(--ts)); margin-top: 2px; }
.t150 .b-main { padding-top: 14px; }
.t150 .b-legend { grid-template-columns: repeat(2, 1fr); row-gap: 7px; }
.t150 .b-note { margin-top: 10px; }
.t150 .b-panel { margin-top: 12px; }
.t150 .b-footrow { margin-top: 10px; padding-top: 10px; }
"""

# ---------------------------------------------------------------------------
# C — Motivational Finish
# ---------------------------------------------------------------------------

C_CSS = """
.c-hero {
  flex: 1; min-height: 0; background: var(--mint-soft); border-radius: 0 0 34px 34px;
  padding: 18px 20px 0; position: relative; overflow: hidden;
  display: flex; flex-direction: column;
}
.c-hero-main {
  flex: 1; min-height: 0; display: flex; flex-direction: column;
  align-items: center; justify-content: center; padding-bottom: 52px;
  position: relative; z-index: 1;
}
.c-hero:before {
  content: ''; position: absolute; width: 220px; height: 220px; border-radius: 50%;
  border: 1px solid rgba(15,138,107,.14); right: -98px; top: -108px;
}
.c-hero:after {
  content: ''; position: absolute; width: 124px; height: 124px; border-radius: 50%;
  border: 1px solid rgba(49,93,235,.13); left: -56px; bottom: -46px;
}
.c-hero-top {
  display: flex; align-items: center; justify-content: center; gap: 7px;
  color: #4F7668; font-size: calc(11px * var(--ts)); line-height: calc(15px * var(--ts));
  font-weight: 600; position: relative; z-index: 1;
}
.c-hero-top .dot { width: 5px; height: 5px; border-radius: 50%; background: var(--mint-fill); }
.c-seal-wrap { display: flex; justify-content: center; margin-top: 0; position: relative; z-index: 1; }
.c-seal {
  width: 104px; height: 104px; border-radius: 50%; background: var(--paper);
  box-shadow: 0 10px 24px rgba(15,138,107,.12); display: grid; place-items: center;
  position: relative; color: var(--primary);
}
.c-seal:before {
  content: ''; position: absolute; inset: 8px; border-radius: 50%;
  border: 1px solid var(--mint-fill);
}
.c-seal .icon { width: 38px; height: 38px; }
.c-title {
  font-family: 'ManropeLocal', Manrope, sans-serif; text-align: center;
  font-size: calc(28px * var(--ts)); line-height: calc(35px * var(--ts));
  font-weight: 700; letter-spacing: -.6px; margin: 26px 0 0;
  position: relative; z-index: 1;
}
.c-metric {
  display: flex; align-items: baseline; justify-content: center; gap: 8px;
  margin-top: 16px; position: relative; z-index: 1;
}
.c-num {
  font-family: 'ManropeLocal', Manrope, sans-serif;
  font-size: calc(68px * var(--ts)); line-height: calc(72px * var(--ts));
  font-weight: 700; letter-spacing: -2.6px; color: var(--ink);
  font-variant-numeric: tabular-nums;
}
.c-num-sub {
  font-family: 'ManropeLocal', Manrope, sans-serif;
  font-size: calc(20px * var(--ts)); line-height: calc(25px * var(--ts));
  font-weight: 700; color: #4F7668;
}
.c-label {
  text-align: center; color: #4F7668; font-size: calc(12px * var(--ts));
  line-height: calc(17px * var(--ts)); margin-top: 3px; position: relative; z-index: 1;
}
.c-hero-sub {
  text-align: center; color: var(--muted); font-size: calc(13px * var(--ts));
  line-height: calc(19px * var(--ts)); margin-top: 7px; position: relative; z-index: 1;
}
.c-sheet {
  background: var(--paper); border-radius: 24px; box-shadow: var(--shadow);
  margin: -32px 20px 14px; padding: 22px 18px 18px; position: relative; z-index: 2;
  flex: none; display: flex; flex-direction: column; overflow: hidden;
}
.c-sheet .c-note { margin: 18px 2px 0; }
.c-sheet .btn { flex: none; margin-top: 20px; }
.c-stats { display: grid; grid-template-columns: 1fr 1fr 1fr; }
.c-stat { padding: 0 10px; }
.c-stat:first-child { padding-left: 0; }
.c-stat:last-child { padding-right: 0; }
.c-stat + .c-stat { border-left: 1px solid var(--divider); }
.c-stat-label {
  font-size: calc(9px * var(--ts)); line-height: calc(13px * var(--ts));
  font-weight: 700; letter-spacing: .08em; text-transform: uppercase;
  color: var(--tertiary); white-space: nowrap;
}
.c-stat-value {
  font-family: 'ManropeLocal', Manrope, sans-serif;
  font-size: calc(18px * var(--ts)); line-height: calc(23px * var(--ts));
  font-weight: 700; letter-spacing: -.2px; margin-top: 3px;
  font-variant-numeric: tabular-nums;
}
.c-stat-hint { font-size: calc(10px * var(--ts)); line-height: calc(14px * var(--ts));
  color: var(--muted); margin-top: 1px; }
.c-strip { display: flex; height: 9px; border-radius: 99px; overflow: hidden;
  background: var(--track); margin-top: 16px; }
.c-strip i { display: block; height: 100%; }
.c-legend { display: flex; justify-content: space-between; gap: 6px; margin-top: 9px; }
.c-legend span {
  display: flex; align-items: center; gap: 4px; color: var(--muted);
  font-size: calc(9px * var(--ts)); line-height: calc(13px * var(--ts));
  white-space: nowrap;
}
.c-legend b { color: var(--ink); font-weight: 700; font-variant-numeric: tabular-nums; }
.c-note {
  display: flex; align-items: flex-start; gap: 7px; color: var(--muted);
  font-size: calc(12px * var(--ts)); line-height: calc(18px * var(--ts));
  margin: 16px 20px 0; padding: 0 2px;
}
.c-note .icon { color: var(--mint-text); margin-top: 1px; }
.c-feed-stats { display: flex; flex-direction: column; gap: 14px; margin-top: 2px; }
.c-feed-line { display: flex; align-items: flex-start; gap: 9px; }
.c-feed-line .icon { color: var(--mint-text); margin-top: 1px; }
.c-feed-line b { display: block; font-size: calc(12px * var(--ts)); line-height: calc(18px * var(--ts)); font-weight: 600; }
.c-feed-line span { display: block; color: var(--muted); font-size: calc(12px * var(--ts)); line-height: calc(18px * var(--ts)); margin-top: 2px; }
.c-hero.c-hero-empty { flex: none; padding-bottom: 34px; }
.c-hero-empty .c-hero-main { padding-bottom: 0; }
.c-empty-main {
  flex: 1; display: flex; flex-direction: column; align-items: center; justify-content: center;
  text-align: center; padding: 0 22px;
}
.c-empty-seal {
  width: 64px; height: 64px; border-radius: 50%; background: var(--paper);
  color: var(--mint-text); box-shadow: 0 8px 20px rgba(15,138,107,.10);
  display: grid; place-items: center; border: 1px solid var(--mint-line);
}
.c-empty-title {
  font-family: 'ManropeLocal', Manrope, sans-serif;
  font-size: calc(25px * var(--ts)); line-height: calc(33px * var(--ts));
  font-weight: 700; letter-spacing: -.5px; margin: 18px 0 0; max-width: 310px;
}
.c-empty-msg {
  font-size: calc(14px * var(--ts)); line-height: calc(22px * var(--ts));
  color: var(--muted); margin-top: 8px; max-width: 310px;
}
.t150 .c-hero { padding: 14px 20px 0; }
.t150 .c-hero-main { justify-content: flex-start; padding-bottom: 34px; }
.t150 .c-seal { width: 74px; height: 74px; }
.t150 .c-seal .icon { width: 28px; height: 28px; }
.t150 .c-title { margin-top: 8px; }
.t150 .c-metric { margin-top: 2px; }
.t150 .c-sheet { margin-top: -24px; padding-top: 14px; padding-bottom: 12px; }
.t150 .c-sheet .btn { margin-top: 12px; }
.t150 .c-stat-label { font-size: calc(8px * var(--ts)); }
.t150 .c-legend { display: grid; grid-template-columns: 1fr 1fr; row-gap: 5px; }
.t150 .c-sheet .c-note { margin-top: 11px; }
"""


# ---------------------------------------------------------------------------
# Render helpers
# ---------------------------------------------------------------------------


def check_seal_a() -> str:
    return f'<div class="a-seal">{icon("check", 25)}</div>'


def feed_a() -> str:
    return f"""
<div class="a-feed-card">
  <div class="a-feed-row">
    <span class="a-feed-icon">{icon("check-all", 20)}</span>
    <div><div class="a-feed-title">Свободный просмотр</div>
    <div class="a-feed-text">Все карточки ленты доступны для чтения.</div></div>
  </div>
  <div class="a-feed-row">
    <span class="a-feed-icon">{icon("check", 18)}</span>
    <div><div class="a-feed-title">Расписание не изменилось</div>
    <div class="a-feed-text">Оценки в этом режиме не ставятся.</div></div>
  </div>
</div>"""


def a_body(state: dict) -> str:
    s = state
    if s["empty"]:
        return f"""
<div class="a-top top-deck"><span class="dot"></span>Биология клетки</div>
<div class="a-empty-main">
  <div class="a-empty-icon">{icon("check-all", 25)}</div>
  <h1 class="a-empty-title">{s['title']}</h1>
  <p class="a-empty-msg">{s['subtitle']}</p>
</div>
<div class="footer"><button class="btn">{s['cta']}</button></div>"""
    if s["mode"] == "feed":
        panel = feed_a()
        subtitle = s["subtitle"]
        label = "карточек в ленте"
    elif s["mode"] == "timeup":
        panel = f"""
<div class="a-panel">
  <div class="a-two">
    <div class="a-stat"><div class="a-stat-label">Осталось</div>
      <div class="a-stat-value">{s['remaining']} из {s['total']}</div></div>
    <div class="a-stat"><div class="a-stat-label">Время</div>
      <div class="a-stat-value tnum">{duration(s['elapsed'])}</div></div>
  </div>
  {rating_breakdown_a(s)}
</div>"""
        subtitle = s["subtitle"]
        label = "карточек повторено"
    else:
        panel = f"""
<div class="a-panel">
  <div class="a-two">
    <div class="a-stat"><div class="a-stat-label">Время</div>
      <div class="a-stat-value tnum">{duration(s['elapsed'])}</div></div>
    <div class="a-stat"><div class="a-stat-label">Уверенно</div>
      <div class="a-stat-value tnum">{s['percent']}%</div></div>
  </div>
  {rating_breakdown_a(s)}
</div>"""
        subtitle = s["subtitle"]
        label = f"карточек повторено"
    note = (
        f'<div class="a-note">{s["note"]}</div>'
        if s["note"] and s["mode"] != "feed"
        else ""
    )
    return f"""
<div class="a-top top-deck"><span class="dot"></span>Биология клетки</div>
<div class="a-main">
  {check_seal_a()}
  <h1 class="a-title">{s['title']}</h1>
  <p class="a-sub">{subtitle}</p>
  <div class="a-metric"><div class="a-num">{s['rated']}</div>
    <div class="a-label">{label}</div></div>
  {panel}
  {note}
  <div class="footer"><button class="btn">{s['cta']}</button></div>
</div>"""


def rating_breakdown_a(state: dict) -> str:
    counts = state["counts"]
    if not counts:
        return ""
    cells = []
    for i, label in enumerate(RATING_LABELS):
        cells.append(
            f'<div class="a-rate"><div class="a-rate-top">'
            f'<span class="rating-dot" style="background:{RATING_COLORS[i]}"></span>'
            f'<span class="a-rate-count">{counts[i]}</span></div>'
            f'<span class="a-rate-label">{label}</span></div>'
        )
    return '<div class="a-breakdown">' + "".join(cells) + "</div>"


def rating_bar_b(state: dict) -> str:
    counts = state["counts"]
    if not counts:
        return ""
    total = sum(counts) or 1
    colors = ("#E8B4AE", "#D9D4C8", "#315DEB", "#A8E6CD")
    segs = "".join(
        f'<i style="width:{counts[i] * 100 / total:.4f}%;background:{colors[i]}"></i>'
        for i in range(4)
    )
    cells = []
    for i, label in enumerate(RATING_LABELS):
        cells.append(
            f'<div><div class="b-legend-top"><span class="rating-dot" '
            f'style="background:{RATING_COLORS[i]}"></span>'
            f'<span class="b-legend-count">{counts[i]}</span></div>'
            f'<span class="b-legend-label">{label}</span></div>'
        )
    return (
        f'<div class="b-bar">{segs}</div>'
        '<div class="b-legend">' + "".join(cells) + "</div>"
    )


def b_body(state: dict) -> str:
    s = state
    if s["empty"]:
        return f"""
<div class="b-top"><div class="b-deck">Биология клетки</div><div class="b-mode">Повторение</div></div>
<div class="b-empty-main">
  <div class="b-empty-badge">{icon("check-all", 21)}</div>
  <h1 class="b-empty-title">{s['title']}</h1>
  <p class="b-empty-msg">{s['subtitle']}</p>
  <div class="b-empty-panel"><div class="b-empty-badge">{icon("book", 20)}</div>
    <div><b>Вернуться к колоде</b><span>Новые карточки появятся по расписанию.</span></div></div>
</div>
<div class="footer"><button class="btn">{s['cta']}</button></div>"""
    if s["mode"] == "feed":
        panel = f"""
<div class="b-panel b-feed-panel">
  <div class="b-hero">
    <div><div class="b-count tnum">{s['rated']}</div>
      <div class="b-count-label">карточек в ленте</div></div>
    <div><div class="b-percent none">Без оценок</div>
      <div class="b-percent-label">свободный просмотр</div></div>
  </div>
  <div class="b-feed-strip">
    <div class="b-feed-line">{icon("check", 17)}<b>Расписание не изменилось</b></div>
    <div class="b-feed-line"><span>Лента не записывает повторения и не меняет интервалы.</span></div>
  </div>
</div>"""
        note = ""
    elif s["mode"] == "timeup":
        pct = s["rated"] * 100 / s["total"]
        panel = f"""
<div class="b-panel">
  <div class="b-hero">
    <div><div class="b-count tnum">{s['rated']}</div>
      <div class="b-count-label">из {s['total']} карточек</div></div>
    <div><div class="b-percent tnum">{s['percent']}%</div>
      <div class="b-percent-label">уверенно</div></div>
  </div>
  <div class="b-progress"><span style="width:{pct:.2f}%"></span></div>
  <div class="b-remaining">Осталось {s['remaining']} карточек · время вышло</div>
  {rating_bar_b(s)}
  <div class="b-footrow">
    <div><div class="b-meta-label">Время</div><div class="b-meta-value tnum">{duration(s['elapsed'])}</div></div>
    <div><div class="b-meta-label">Сложные</div><div class="b-meta-value tnum">{s['counts'][0] + s['counts'][1]}</div></div>
  </div>
</div>"""
        note = f'<div class="b-note">{icon("clock", 16)}<span>{s["note"]}</span></div>'
    else:
        panel = f"""
<div class="b-panel">
  <div class="b-hero">
    <div><div class="b-count tnum">{s['rated']}</div>
      <div class="b-count-label">карточек повторено</div></div>
    <div><div class="b-percent tnum">{s['percent']}%</div>
      <div class="b-percent-label">уверенно</div></div>
  </div>
  {rating_bar_b(s)}
  <div class="b-footrow">
    <div><div class="b-meta-label">Время</div><div class="b-meta-value tnum">{duration(s['elapsed'])}</div></div>
    <div><div class="b-meta-label">Сложные</div><div class="b-meta-value tnum">{s['counts'][0] + s['counts'][1]}</div></div>
  </div>
</div>"""
        note = (
            f'<div class="b-note">{icon("check", 16)}<span>{s["note"]}</span></div>'
            if s["note"]
            else ""
        )
    mode_label = "Лента" if s["mode"] == "feed" else "Классика"
    return f"""
<div class="b-main">
  <div class="b-top b-top-inline"><div class="b-deck">Биология клетки</div><div class="b-mode">{mode_label}</div></div>
  <div class="kicker"><span class="rule"></span>Итог сессии</div>
  <h1 class="b-title">{s['title']}</h1>
  <p class="b-sub">{s['subtitle']}</p>
  {panel}
  {note}
  <div class="footer"><button class="btn">{s['cta']}</button></div>
</div>"""


def rating_strip_c(state: dict) -> str:
    counts = state["counts"]
    if not counts:
        return ""
    total = sum(counts) or 1
    colors = ("#E8B4AE", "#D9D4C8", "#315DEB", "#A8E6CD")
    segs = "".join(
        f'<i style="width:{counts[i] * 100 / total:.4f}%;background:{colors[i]}"></i>'
        for i in range(4)
    )
    legend = "".join(
        f'<span><i class="rating-dot" style="background:{RATING_COLORS[i]}"></i>'
        f"{RATING_LABELS[i]} <b>{counts[i]}</b></span>"
        for i in range(4)
    )
    return f'<div class="c-strip">{segs}</div><div class="c-legend">{legend}</div>'


def c_body(state: dict) -> str:
    s = state
    if s["empty"]:
        return f"""
<div class="c-hero c-hero-empty">
  <div class="c-hero-top"><span class="dot"></span>Биология клетки</div>
  <div class="c-hero-main">
    <div class="c-seal-wrap"><div class="c-seal">{icon("check-all", 30)}</div></div>
  </div>
</div>
<div class="c-empty-main">
  <h1 class="c-empty-title">{s['title']}</h1>
  <p class="c-empty-msg">{s['subtitle']}</p>
</div>
<div class="footer"><button class="btn">{s['cta']}</button></div>"""
    if s["mode"] == "feed":
        hero_metric = f"""
<div class="c-metric"><span class="c-num tnum">{s['rated']}</span></div>
<div class="c-label">карточек в ленте</div>
<div class="c-hero-sub">{s['subtitle']}</div>"""
        sheet = f"""
<div class="c-sheet">
  <div class="c-feed-stats">
    <div class="c-feed-line">{icon("check", 17)}
      <div><b>Без оценок</b><span>Карточки открываются без оценки.</span></div></div>
    <div class="c-feed-line">{icon("check", 17)}
      <div><b>Расписание не изменилось</b>
      <span>Интервалы повторений не тронуты.</span></div></div>
  </div>
  <button class="btn">{s['cta']}</button>
</div>"""
    elif s["mode"] == "timeup":
        hero_metric = f"""
<div class="c-metric"><span class="c-num tnum">{s['rated']}</span>
  <span class="c-num-sub">/ {s['total']}</span></div>
<div class="c-label">карточек повторено</div>
<div class="c-hero-sub">{s['subtitle']}</div>"""
        sheet = f"""
<div class="c-sheet">
  <div class="c-stats">
    <div class="c-stat"><div class="c-stat-label">Пройдено</div>
      <div class="c-stat-value tnum">{round(s['rated'] * 100 / s['total'])}%</div>
      <div class="c-stat-hint">плана сессии</div></div>
    <div class="c-stat"><div class="c-stat-label">Уверенно</div>
      <div class="c-stat-value tnum">{s['percent']}%</div>
      <div class="c-stat-hint">знаю и легко</div></div>
    <div class="c-stat"><div class="c-stat-label">Время</div>
      <div class="c-stat-value tnum">{duration(s['elapsed'])}</div>
      <div class="c-stat-hint">занятие</div></div>
  </div>
  {rating_strip_c(s)}
  <div class="c-note">{icon("clock", 16)}<span>{s["note"]}</span></div>
  <button class="btn">{s['cta']}</button>
</div>"""
    else:
        hero_metric = f"""
<div class="c-metric"><span class="c-num tnum">{s['rated']}</span></div>
<div class="c-label">карточек повторено</div>
<div class="c-hero-sub">{s['subtitle']}</div>"""
        note = (
            f'<div class="c-note">{icon("check", 16)}<span>{s["note"]}</span></div>'
            if s["note"]
            else ""
        )
        sheet = f"""
<div class="c-sheet">
  <div class="c-stats">
    <div class="c-stat"><div class="c-stat-label">Уверенно</div>
      <div class="c-stat-value tnum">{s['percent']}%</div>
      <div class="c-stat-hint">знаю и легко</div></div>
    <div class="c-stat"><div class="c-stat-label">Сложные</div>
      <div class="c-stat-value tnum">{s['counts'][0] + s['counts'][1]}</div>
      <div class="c-stat-hint">не знаю и трудно</div></div>
    <div class="c-stat"><div class="c-stat-label">Время</div>
      <div class="c-stat-value tnum">{duration(s['elapsed'])}</div>
      <div class="c-stat-hint">занятие</div></div>
  </div>
  {rating_strip_c(s)}
  {note}
  <button class="btn">{s['cta']}</button>
</div>"""
    return f"""
<div class="c-hero">
  <div class="c-hero-top"><span class="dot"></span>Биология клетки</div>
  <div class="c-hero-main">
    <div class="c-seal-wrap"><div class="c-seal">{icon("check", 32)}</div></div>
    <h1 class="c-title">{s['title']}</h1>
    {hero_metric}
  </div>
</div>
{sheet}"""


CONCEPTS = {
    "A": (A_CSS, a_body),
    "B": (B_CSS, b_body),
    "C": (C_CSS, c_body),
}

TITLES = {
    "A": "Calm Achievement",
    "B": "Progress Summary",
    "C": "Motivational Finish",
}


def page(concept: str, state: dict, width: int, height: int, scale: float) -> str:
    css, body_builder = CONCEPTS[concept]
    cls = "screen"
    if scale == 1.3:
        cls += " t130"
    elif scale == 1.5:
        cls += " t150"
    body = body_builder(state)
    return f"""<!DOCTYPE html>
<html lang="ru"><head><meta charset="utf-8">
<title>{concept} · {TITLES[concept]} · {state['key']}</title>
<style>{BASE_CSS}{css}</style></head>
<body><div class="{cls}" style="--w:{width}px;--h:{height}px">{body}</div></body></html>
"""


def render(html_path: pathlib.Path, png_path: pathlib.Path, width: int, height: int) -> None:
    subprocess.run(
        [
            str(CHROME),
            "--headless=new",
            "--disable-gpu",
            "--hide-scrollbars",
            "--force-device-scale-factor=2",
            f"--window-size={width},{height}",
            f"--screenshot={png_path}",
            html_path.as_uri(),
        ],
        check=True,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )


def main() -> None:
    if "--no-render" not in sys.argv:
        pass
    made = []
    # Eight states per concept, canonical 390x844.
    for concept in CONCEPTS:
        for key, state in ALL_STATES.items():
            name = f"{concept}_{key}"
            html_path = HTML / f"{name}.html"
            html_path.write_text(page(concept, state, 390, 844, 1.0), encoding="utf-8")
            png_path = STATES / f"{name}.png"
            if "--no-render" not in sys.argv:
                render(html_path, png_path, 390, 844)
            made.append(name)
            print(f"state {name}", flush=True)
    # Adaptive verification: 360/430 and 130/150 % on 390, plus 360 + 150 %.
    variants = (
        ("360x800", 360, 800, 1.0),
        ("390x844", 390, 844, 1.0),
        ("430x932", 430, 932, 1.0),
        ("390x844_text130", 390, 844, 1.3),
        ("390x844_text150", 390, 844, 1.5),
        ("360x800_text150", 360, 800, 1.5),
    )
    for concept in CONCEPTS:
        state = STANDARD
        for label, width, height, scale in variants:
            name = f"{concept}_{label}"
            html_path = HTML / f"{name}.html"
            html_path.write_text(
                page(concept, state, width, height, scale), encoding="utf-8"
            )
            if "--no-render" not in sys.argv:
                render(html_path, ADAPTIVE / f"{name}.png", width, height)
            print(f"adaptive {name}", flush=True)


if __name__ == "__main__":
    main()
