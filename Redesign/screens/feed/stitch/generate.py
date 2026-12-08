#!/usr/bin/env python3
"""REDESIGN-09 — precise 390x844 design sources for the three Feed concepts.

The script builds 24 full-screen HTML mockups (3 concepts x 8 states) with the
project fonts and real card imagery, then renders them to 2x PNG with Chrome.
It is a design artifact, not part of the Flutter application.

    python Redesign/screens/feed/stitch/generate.py
    python Redesign/screens/feed/stitch/generate.py --no-render
"""
from __future__ import annotations

import base64
import pathlib
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[4]
OUT = pathlib.Path(__file__).resolve().parent
HTML = OUT / "html"
HTML.mkdir(parents=True, exist_ok=True)

MANROPE = (ROOT / "assets/fonts/Manrope-Variable.ttf").resolve().as_uri()
INTER = (ROOT / "assets/fonts/Inter-Variable.ttf").resolve().as_uri()
CHROME = pathlib.Path(r"C:\Program Files\Google\Chrome\Application\chrome.exe")

portrait = base64.b64encode(
    (ROOT / "journal/iteration-7.14/images/biology/02.png").read_bytes()
).decode()
landscape = base64.b64encode(
    (ROOT / "journal/iteration-7.14/images/biology/06.jpg").read_bytes()
).decode()

DECK = "Биология клетки"
Q_SHORT = "Что такое митохондрия?"
A_SHORT = "Органелла, в которой происходит клеточное дыхание и синтез АТФ."
Q_IMAGE = "Что обозначено цифрой 10 на схеме?"
A_IMAGE = (
    "Ядро клетки — структура, в которой хранится наследственная информация "
    "и созревают рибосомные субъединицы."
)
A_IMAGE_SHORT = "На снимке видны кристы — складки внутренней мембраны."
Q_LONG = (
    "Почему при симметричной нагрузке трёхфазной цепи ток в нейтральном "
    "проводе равен нулю?"
)
A_LONG = (
    "При симметричной нагрузке фазные токи равны по действующему значению "
    "и сдвинуты друг относительно друга на 120 градусов. Векторная сумма "
    "трёх таких токов равна нулю, поэтому в нейтральном проводе ток "
    "отсутствует. Это позволяет выполнять нейтральный провод без изоляции "
    "в сетях с глухозаземлённой нейтралью и снижает потери. При "
    "несимметричной нагрузке равенство нарушается: появляется ток "
    "несимметрии, который протекает по нейтральному проводу. Поэтому "
    "предохранитель в нейтральном проводе не устанавливают — его "
    "перегорание привело бы к опасному смещению нейтрали и перенапряжению "
    "на менее загруженных фазах."
)
Q_FORMULA = "Чему равна энергия покоя частицы?"
FORMULA = "E<sub>0</sub> = mc<sup>2</sup>"
FORMULA_CAPTION = "где m — масса покоя, c — скорость света в вакууме"
END_TITLE = "Лента пройдена"
END_MSG = "Расписание повторений не изменилось."

ICONS = {
    "back": '<path d="M15 18l-6-6 6-6" />',
    "next": '<path d="M9 18l6-6-6-6" />',
    "down": '<path d="M12 5v14M6 13l6 6 6-6" />',
    "swap": '<path d="M8 7l4-4 4 4M12 3v14M16 17l-4 4-4-4M12 21V7" />',
    "tap": '<path d="M9 11V6a2 2 0 1 1 4 0v7" /><path d="M13 10V8a2 2 0 1 1 4 0v7" /><path d="M17 11v-1a2 2 0 1 1 4 0v5a7 7 0 0 1-7 7h-2a6 6 0 0 1-5-3l-3-5a2 2 0 0 1 3.5-2L9 16" />',
    "eye": '<path d="M2 12s3.5-6.5 10-6.5S22 12 22 12s-3.5 6.5-10 6.5S2 12 2 12z" /><circle cx="12" cy="12" r="3" />',
    "arrow": '<path d="M5 12h14M13 6l6 6-6 6" />',
    "check": '<path d="M20 6L9 17l-5-5" />',
    "book": '<path d="M4 5a3 3 0 0 1 3-3h13v18H7a3 3 0 0 0-3 3z" /><path d="M4 19a3 3 0 0 1 3-3h13" />',
    "close": '<path d="M6 6l12 12M18 6L6 18" />',
    "spark": '<path d="M12 3l1.8 5.2L19 10l-5.2 1.8L12 17l-1.8-5.2L5 10l5.2-1.8z" />',
}


def icon(name: str, size: int = 20, cls: str = "") -> str:
    body = ICONS[name]
    return (
        f'<svg class="icon {cls}" width="{size}" height="{size}" '
        f'viewBox="0 0 24 24" fill="none" stroke="currentColor" '
        f'stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" '
        f'aria-hidden="true">{body}</svg>'
    )


def image(which: str = "portrait", cls: str = "") -> str:
    data = portrait if which == "portrait" else landscape
    return f'<img class="{cls}" src="data:image/png;base64,{data}" alt="">'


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
  --primary-pressed: #2447C4;
  --primary-soft: #F1F4FE;
  --primary-line: #DCE4FB;
  --mint: #0F8A6B;
  --mint-soft: #E7F7F0;
  --mint-line: #CFEADD;
  --track: #ECEBE6;
  --divider: #F0EFEA;
  --sand: #F4F1EB;
  --sand-line: #E8E2D8;
  --shadow: 0 8px 26px rgba(37, 42, 53, .07);
  --shadow-soft: 0 6px 20px rgba(37, 42, 53, .06);
}}
* {{ box-sizing: border-box; }}
html, body {{ margin: 0; width: 390px; height: 844px; overflow: hidden; }}
body {{
  font-family: 'InterLocal', Inter, sans-serif;
  color: var(--ink);
  background: var(--canvas);
  -webkit-font-smoothing: antialiased;
  text-rendering: geometricPrecision;
}}
.screen {{ position: relative; width: 390px; height: 844px; overflow: hidden; background: var(--canvas); }}
.manrope {{ font-family: 'ManropeLocal', Manrope, sans-serif; }}
.icon {{ display: block; flex: none; }}
.muted {{ color: var(--muted); }}
.tertiary {{ color: var(--tertiary); }}
.tnum {{ font-variant-numeric: tabular-nums; }}

/* shared chrome */
.back {{ width: 44px; height: 44px; border: 0; background: transparent; display: grid;
  place-items: center; color: var(--muted); padding: 0; margin-left: 2px; }}
.back svg {{ width: 20px; height: 20px; }}
.counter {{ font-size: 12px; line-height: 16px; font-weight: 600; color: var(--muted);
  font-variant-numeric: tabular-nums; letter-spacing: .01em; }}

.kicker {{ display: flex; align-items: center; gap: 8px; font-size: 11px; line-height: 14px;
  font-weight: 700; letter-spacing: .09em; text-transform: uppercase; color: var(--mint); }}
.kicker i {{ width: 6px; height: 6px; border-radius: 50%; background: currentColor; flex: none; }}
.kicker.question {{ color: var(--mint); }}
.kicker.answer {{ color: var(--mint); }}
.kicker .line {{ width: 24px; height: 2px; border-radius: 2px; background: var(--mint-line); }}

.hint {{ display: flex; align-items: center; justify-content: center; gap: 7px;
  font-size: 12px; line-height: 16px; font-weight: 500; color: var(--tertiary); }}
.hint .icon {{ color: var(--tertiary); }}
.hint b {{ font-weight: 600; color: var(--muted); }}

.btn {{ height: 48px; border: 0; border-radius: 12px; display: flex; align-items: center;
  justify-content: center; gap: 8px; font-family: 'InterLocal', Inter, sans-serif;
  font-size: 15px; line-height: 20px; font-weight: 600; letter-spacing: -.05px; width: 100%; }}
.btn.primary {{ background: var(--primary); color: #fff; }}
.btn.tonal {{ background: var(--primary-soft); color: var(--primary); border: 1px solid var(--primary-line); }}
.btn.mint {{ background: var(--mint); color: #fff; }}
.btn.ghost {{ background: transparent; color: var(--primary); }}

.media {{ display: flex; align-items: center; justify-content: center; overflow: hidden; }}
.media img {{ width: 100%; height: 100%; object-fit: contain; display: block; }}
.fade {{ position: absolute; left: 0; right: 0; bottom: 0; height: 92px; pointer-events: none; }}
.formula {{ font-family: 'Cambria', 'Times New Roman', serif; font-style: italic;
  letter-spacing: .01em; color: var(--ink); }}
.formula sub, .formula sup {{ font-size: .55em; font-style: normal; }}
"""

# --------------------------------------------------------------------------
# A — Immersive Feed
# --------------------------------------------------------------------------

A_CSS = """
.a-topline { position: absolute; top: 0; left: 0; right: 0; height: 3px; background: var(--track); z-index: 4; }
.a-topline span { display: block; height: 3px; width: 11.111%; background: var(--mint); }
.a-topbar { height: 48px; margin-top: 3px; display: flex; align-items: center; gap: 4px; padding: 0 10px; }
.a-deck { flex: 1; min-width: 0; font-family: 'ManropeLocal', Manrope, sans-serif;
  font-weight: 700; font-size: 15px; line-height: 20px; letter-spacing: -.2px;
  white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.a-card { position: absolute; left: 12px; right: 12px; top: 60px; bottom: 12px;
  background: var(--paper); border-radius: 26px; box-shadow: var(--shadow);
  overflow: hidden; display: flex; flex-direction: column; }
.a-body { flex: 1; min-height: 0; padding: 24px 28px 22px; display: flex; flex-direction: column; }
.a-body.center { justify-content: center; }
.a-card.dark { background: var(--ink); color: #FDFBF6; }
.a-card.dark .kicker { color: #8FE3C7; }
.a-card.dark .hint { color: #AEB4C1; }
.a-card.dark .hint .icon { color: #AEB4C1; }
.a-card.dark .hint b { color: #E6E9F2; }
.a-q { font-family: 'ManropeLocal', Manrope, sans-serif; font-weight: 700;
  font-size: 34px; line-height: 46px; letter-spacing: -.9px; text-align: center;
  margin: auto 0; max-width: 300px; align-self: center; }
.a-a { font-size: 22px; line-height: 34px; letter-spacing: -.15px; text-align: center;
  margin: auto 0; max-width: 300px; align-self: center; color: var(--ink); }
.a-card.dark .a-a { color: #FDFBF6; }
.a-foot { margin-top: auto; padding-top: 18px; }
.a-media { height: 400px; flex: none; background: #FFFFFF; border-bottom: 1px solid var(--divider);
  display: flex; align-items: center; justify-content: center; overflow: hidden; padding: 0; }
.a-media img { width: 100%; height: 100%; object-fit: contain; display: block; }
.a-media.tall { height: 360px; }
.a-image-body { flex: 1; min-height: 0; padding: 20px 26px 20px; display: flex; flex-direction: column; }
.a-image-q { font-family: 'ManropeLocal', Manrope, sans-serif; font-weight: 700;
  font-size: 26px; line-height: 35px; letter-spacing: -.55px; margin: 12px 0 0; }
.a-image-a { font-size: 19px; line-height: 30px; letter-spacing: -.1px; margin: 12px 0 0; }
.a-card.dark .a-image-a { color: #FDFBF6; }
.a-long-wrap { position: relative; margin-top: 12px; }
.a-long { font-size: 17px; line-height: 29px; letter-spacing: -.05px; color: var(--ink);
  margin: 0; max-height: 470px; overflow: hidden; }
.a-long-fade { position: absolute; left: 0; right: 0; bottom: 0; height: 70px;
  background: linear-gradient(to bottom, rgba(37,42,53,0), var(--ink)); pointer-events: none; }
.a-card.dark .a-long-fade { background: linear-gradient(to bottom, rgba(37,42,53,0), var(--ink)); }
.a-card.dark .a-long { color: #E9ECF4; }
.a-read { display: flex; align-items: center; gap: 7px; color: var(--primary);
  font-size: 14px; line-height: 20px; font-weight: 600; margin-top: 10px; }
.a-card.dark .a-read { color: #A9B9FF; }
.a-formula-card { background: var(--sand); border-radius: 18px; padding: 30px 20px 26px;
  text-align: center; margin-top: 18px; }
.a-card.dark .a-formula-card { background: rgba(255, 255, 255, .06);
  border: 1px solid rgba(255, 255, 255, .08); }
.a-formula { font-size: 48px; line-height: 58px; }
.a-card.dark .a-formula { color: #FDFBF6; }
.a-caption { font-size: 13px; line-height: 20px; color: var(--muted); margin-top: 8px; text-align: center; }
.a-card.dark .a-caption { color: #AEB4C1; }
.a-next { position: absolute; left: 12px; right: 12px; top: 720px; bottom: -120px;
  background: var(--paper); border-radius: 26px; box-shadow: var(--shadow); overflow: hidden; padding: 20px 26px; }
.a-next .kicker { opacity: .85; }
.a-next-q { font-family: 'ManropeLocal', Manrope, sans-serif; font-weight: 700;
  font-size: 24px; line-height: 33px; letter-spacing: -.5px; margin-top: 10px; color: var(--ink); }
.a-pull { position: absolute; left: 50%; transform: translateX(-50%); top: 704px;
  width: 38px; height: 4px; border-radius: 99px; background: #D8D6CF; z-index: 3; }
.a-pos-next { position: absolute; right: 22px; top: 20px; }
.a-end { align-items: center; text-align: center; padding: 28px 30px 28px; }
.a-end-main { flex: 1; width: 100%; display: flex; flex-direction: column; align-items: center; justify-content: center; }
.a-end .badge { width: 68px; height: 68px; border-radius: 50%; background: var(--mint-soft);
  display: grid; place-items: center; color: var(--mint); margin: 0 auto 22px; }
.a-end .badge svg { width: 30px; height: 30px; }
.a-end-kicker { font-size: 11px; line-height: 14px; font-weight: 700; letter-spacing: .1em;
  text-transform: uppercase; color: var(--tertiary); }
.a-end-title { font-family: 'ManropeLocal', Manrope, sans-serif; font-weight: 700;
  font-size: 32px; line-height: 40px; letter-spacing: -.8px; margin: 10px 0 0; }
.a-end-metric { font-family: 'ManropeLocal', Manrope, sans-serif; font-weight: 700;
  font-size: 46px; line-height: 54px; color: var(--primary); margin: 22px 0 0; }
.a-end-metric small { font-size: 15px; font-weight: 600; color: var(--muted); letter-spacing: 0; }
.a-end-msg { font-size: 14px; line-height: 22px; color: var(--muted); margin: 8px 0 0; max-width: 260px; }
.a-end .btn { margin-top: auto; }
"""


def a_shell(inner: str, pos: str = "1 / 9", pct: int = 11, cls: str = "") -> str:
    return f"""
<div class="a-topline"><span style="width:{pct}%"></span></div>
<div class="a-topbar">
  <button class="back" aria-label="Назад">{icon('back')}</button>
  <div class="a-deck">{DECK}</div>
  <div class="counter">{pos}</div>
</div>
<div class="a-card {cls}">{inner}</div>
"""


def a_page(
    state: str, inner: str, pos: str = "1 / 9", pct: int = 11, dark: bool = False
) -> str:
    card_cls = "dark" if dark else ""
    return f"""<!DOCTYPE html>
<html lang="ru"><head><meta charset="utf-8"><title>A · {state}</title>
<style>{BASE_CSS}{A_CSS}</style></head>
<body><div class="screen">{a_shell(inner, pos, pct, card_cls)}</div></body></html>
"""


def a_q_text() -> str:
    return a_page(
        "вопрос",
        f"""<div class="a-body">
  <div class="kicker question"><i></i>Вопрос</div>
  <div class="a-q">{Q_SHORT}</div>
  <div class="a-foot"><div class="hint">{icon('tap', 16)}Тап — показать ответ</div></div>
</div>""",
    )


def a_q_image() -> str:
    return a_page(
        "вопрос с изображением",
        f"""<div class="a-media">{image()}</div>
<div class="a-image-body">
  <div class="kicker question"><i></i>Вопрос</div>
  <div class="a-image-q">{Q_IMAGE}</div>
  <div class="a-foot"><div class="hint">{icon('tap', 16)}Тап — показать ответ</div></div>
</div>""",
    )


def a_answer() -> str:
    return a_page(
        "ответ",
        f"""<div class="a-body center">
  <div class="kicker answer"><i></i>Ответ</div>
  <div class="a-a">{A_SHORT}</div>
  <div class="a-foot"><div class="hint">{icon('swap', 16)}Тап — вопрос · свайп ↑↓ — далее</div></div>
</div>""",
        dark=True,
    )


def a_answer_image() -> str:
    return a_page(
        "ответ с изображением",
        f"""<div class="a-media tall">{image()}</div>
<div class="a-image-body">
  <div class="kicker answer"><i></i>Ответ</div>
  <div class="a-image-a">{A_IMAGE_SHORT}</div>
  <div class="a-foot"><div class="hint">{icon('swap', 16)}Тап — вопрос · свайп ↑↓ — далее</div></div>
</div>""",
        dark=True,
    )


def a_long() -> str:
    return a_page(
        "длинный текст",
        f"""<div class="a-body">
  <div class="kicker answer"><i></i>Ответ</div>
  <div class="a-long-wrap"><div class="a-long">{A_LONG}</div><div class="a-long-fade"></div></div>
  <div class="a-read">{icon('book', 16)}Читать целиком</div>
  <div class="a-foot"><div class="hint">{icon('swap', 16)}Свайп ↑↓ — далее</div></div>
</div>""",
        dark=True,
    )


def a_formula() -> str:
    return a_page(
        "формула",
        f"""<div class="a-body center">
  <div class="kicker answer"><i></i>Ответ</div>
  <div class="a-formula-card">
    <div class="formula a-formula">{FORMULA}</div>
    <div class="a-caption">{FORMULA_CAPTION}</div>
  </div>
  <div class="a-foot" style="width:100%"><div class="hint">{icon('swap', 16)}Тап — вопрос · свайп ↑↓ — далее</div></div>
</div>""",
        dark=True,
    )


def a_transition() -> str:
    return f"""<!DOCTYPE html>
<html lang="ru"><head><meta charset="utf-8"><title>A · переход</title>
<style>{BASE_CSS}{A_CSS}
.a-card {{ bottom: 124px; transform: translateY(-18px); }}
.a-card .a-q {{ font-size: 30px; line-height: 41px; }}
</style></head>
<body><div class="screen">
<div class="a-topline"><span style="width:22.222%"></span></div>
<div class="a-topbar">
  <button class="back" aria-label="Назад">{icon('back')}</button>
  <div class="a-deck">{DECK}</div>
  <div class="counter">2 / 9</div>
</div>
<div class="a-card">
  <div class="a-body">
    <div class="kicker question"><i></i>Вопрос</div>
    <div class="a-q">{Q_SHORT}</div>
    <div class="a-foot"><div class="hint">{icon('tap', 16)}Тап — показать ответ</div></div>
  </div>
</div>
<div class="a-pull"></div>
<div class="a-next">
  <div class="kicker question"><i></i>Вопрос</div>
  <div class="a-next-q">Какую функцию выполняют кристы митохондрии?</div>
  <div class="a-pos-next counter">2 / 9</div>
</div>
</div></body></html>
"""


def a_end() -> str:
    return f"""<!DOCTYPE html>
<html lang="ru"><head><meta charset="utf-8"><title>A · конец ленты</title>
<style>{BASE_CSS}{A_CSS}</style></head>
<body><div class="screen">
<div class="a-topline"><span style="width:100%"></span></div>
<div class="a-topbar">
  <button class="back" aria-label="Назад">{icon('back')}</button>
  <div class="a-deck">{DECK}</div>
  <div class="counter">9 / 9</div>
</div>
<div class="a-card">
  <div class="a-body a-end">
    <div class="a-end-main">
      <div class="badge">{icon('check', 30)}</div>
      <div class="a-end-kicker">Просмотр завершён</div>
      <div class="a-end-title">{END_TITLE}</div>
      <div class="a-end-metric">9 <small>карточек</small></div>
      <div class="a-end-msg">{END_MSG}</div>
    </div>
    <button class="btn primary">Готово</button>
  </div>
</div>
</div></body></html>
"""


# --------------------------------------------------------------------------
# B — Smart Feed
# --------------------------------------------------------------------------

B_CSS = """
.b-topbar { height: 56px; display: flex; align-items: center; gap: 4px; padding: 0 14px; }
.b-deck { flex: 1; min-width: 0; text-align: center; font-family: 'ManropeLocal', Manrope, sans-serif;
  font-weight: 700; font-size: 17px; line-height: 22px; letter-spacing: -.3px;
  white-space: nowrap; overflow: hidden; text-overflow: ellipsis; padding: 0 4px; }
.b-topbar .back { margin-left: -8px; }
.b-topbar .counter { width: 46px; text-align: right; }
.b-segs { display: flex; gap: 4px; padding: 0 20px; margin: 2px 0 12px; flex: none; }
.b-segs i { display: block; height: 4px; flex: 1; border-radius: 99px; background: var(--track); }
.b-segs i.on { background: var(--primary); }
.b-segs i.done { background: var(--mint); }
.b-card { position: absolute; left: 20px; right: 20px; top: 86px; bottom: 20px;
  background: var(--paper); border-radius: 20px; box-shadow: var(--shadow-soft);
  overflow: hidden; display: flex; flex-direction: column; }
.b-pad { padding: 22px 20px 20px; display: flex; flex-direction: column; flex: 1; min-height: 0; }
.b-chip { align-self: flex-start; display: inline-flex; align-items: center; gap: 7px;
  height: 28px; padding: 0 10px; border-radius: 8px; background: var(--mint-soft);
  color: var(--mint); font-size: 11px; line-height: 14px; font-weight: 700;
  letter-spacing: .09em; text-transform: uppercase; }
.b-chip i { width: 5px; height: 5px; border-radius: 50%; background: currentColor; }
.b-q { font-family: 'ManropeLocal', Manrope, sans-serif; font-weight: 700;
  font-size: 30px; line-height: 42px; letter-spacing: -.7px; margin: 18px 0 0; }
.b-a { font-size: 21px; line-height: 32px; letter-spacing: -.15px; margin: 18px 0 0; }
.b-body { flex: 1; min-height: 0; display: flex; flex-direction: column; }
.b-action { margin-top: auto; padding-top: 16px; border-top: 1px solid var(--divider); }
.b-action .btn { height: 48px; }
.b-caption { font-size: 12px; line-height: 16px; color: var(--tertiary); text-align: center; margin-top: 8px; }
.b-hints { display: flex; align-items: center; justify-content: space-between; margin-top: auto;
  padding-top: 14px; border-top: 1px solid var(--divider); }
.b-hint { display: flex; align-items: center; gap: 6px; font-size: 12px; line-height: 16px;
  font-weight: 500; color: var(--tertiary); }
.b-hint .icon { color: var(--muted); }
.b-media { height: 376px; flex: none; margin: 18px 20px 0; border-radius: 14px; background: #FCFBF8;
  border: 1px solid var(--divider); }
.b-media.small { height: 250px; }
.b-image-body { padding: 18px 20px 20px; display: flex; flex-direction: column; flex: 1; min-height: 0; }
.b-image-q { font-family: 'ManropeLocal', Manrope, sans-serif; font-weight: 700;
  font-size: 25px; line-height: 35px; letter-spacing: -.5px; margin: 14px 0 0; }
.b-image-a { font-size: 19px; line-height: 29px; margin: 12px 0 0; }
.b-long-wrap { position: relative; margin-top: 14px; }
.b-long { font-size: 16px; line-height: 28px; margin: 0; max-height: 448px; overflow: hidden; }
.b-long-fade { position: absolute; left: 0; right: 0; bottom: 0; height: 70px;
  background: linear-gradient(to bottom, rgba(255,255,255,0), #fff); pointer-events: none; }
.b-formula { background: var(--mint-soft); border-radius: 14px; padding: 26px 18px 22px;
  text-align: center; margin-top: 20px; }
.b-formula .formula { font-size: 38px; line-height: 46px; }
.b-caption2 { font-size: 13px; line-height: 20px; color: var(--muted); text-align: center; margin-top: 6px; }
.b-next { position: absolute; left: 20px; right: 20px; top: 704px; bottom: -120px;
  background: var(--paper); border-radius: 20px; box-shadow: var(--shadow-soft);
  padding: 18px 20px; overflow: hidden; }
.b-next .b-chip { height: 24px; }
.b-next-q { font-family: 'ManropeLocal', Manrope, sans-serif; font-weight: 700;
  font-size: 23px; line-height: 32px; letter-spacing: -.5px; margin-top: 10px; }
.b-pull { position: absolute; left: 50%; transform: translateX(-50%); top: 688px;
  width: 38px; height: 4px; border-radius: 99px; background: #D8D6CF; }
.b-next-label { position: absolute; left: 0; right: 0; top: 668px; text-align: center;
  font-size: 11px; line-height: 14px; font-weight: 600; letter-spacing: .08em;
  text-transform: uppercase; color: var(--tertiary); }
.b-end { align-items: center; text-align: center; padding: 24px 24px 24px; }
.b-end-main { flex: 1; width: 100%; display: flex; flex-direction: column; align-items: center; justify-content: center; }
.b-end .badge { width: 64px; height: 64px; border-radius: 50%; background: var(--mint-soft);
  display: grid; place-items: center; color: var(--mint); margin: 4px auto 18px; }
.b-end-title { font-family: 'ManropeLocal', Manrope, sans-serif; font-weight: 700;
  font-size: 30px; line-height: 38px; letter-spacing: -.7px; margin: 0; }
.b-end-metric { font-family: 'ManropeLocal', Manrope, sans-serif; font-weight: 700;
  font-size: 52px; line-height: 60px; color: var(--primary); margin: 18px 0 0; }
.b-end-metric small { font-size: 14px; font-weight: 600; color: var(--muted); }
.b-end-msg { font-size: 14px; line-height: 22px; color: var(--muted); margin: 6px 0 0; }
.b-end-note { font-size: 12px; line-height: 18px; color: var(--tertiary); margin-top: 14px;
  padding-top: 14px; border-top: 1px solid var(--divider); width: 100%; }
.b-end .btn { margin-top: auto; }
"""


def b_shell(inner: str, active: int = 1, total: int = 9) -> str:
    segs = "".join(
        f'<i class="{"on" if i == active else ("done" if i < active else "")}"></i>'
        for i in range(1, total + 1)
    )
    return f"""
<div class="b-topbar">
  <button class="back" aria-label="Назад">{icon('back')}</button>
  <div class="b-deck">{DECK}</div>
  <div class="counter">{active} / {total}</div>
</div>
<div class="b-segs">{segs}</div>
{inner}
"""


def b_page(state: str, inner: str, active: int = 1) -> str:
    return f"""<!DOCTYPE html>
<html lang="ru"><head><meta charset="utf-8"><title>B · {state}</title>
<style>{BASE_CSS}{B_CSS}</style></head>
<body><div class="screen">{b_shell(inner, active)}</div></body></html>
"""


def b_q_text() -> str:
    return b_page(
        "вопрос",
        f"""<div class="b-card"><div class="b-pad">
  <div class="b-chip"><i></i>Вопрос</div>
  <div class="b-body"><div class="b-q">{Q_SHORT}</div></div>
  <div class="b-action">
    <button class="btn tonal">{icon('eye', 18)}Показать ответ</button>
    <div class="b-caption">или тапните по карточке · свайп ↑↓ — листать</div>
  </div>
</div></div>""",
    )


def b_q_image() -> str:
    return b_page(
        "вопрос с изображением",
        f"""<div class="b-card">
  <div class="media b-media">{image()}</div>
  <div class="b-image-body">
    <div class="b-chip"><i></i>Вопрос</div>
    <div class="b-image-q">{Q_IMAGE}</div>
    <div class="b-action">
      <button class="btn tonal">{icon('eye', 18)}Показать ответ</button>
      <div class="b-caption">или тапните по карточке · свайп ↑↓ — листать</div>
    </div>
  </div>
</div>""",
    )


def b_answer() -> str:
    return b_page(
        "ответ",
        f"""<div class="b-card"><div class="b-pad">
  <div class="b-chip"><i></i>Ответ</div>
  <div class="b-body"><div class="b-a">{A_SHORT}</div></div>
  <div class="b-hints">
    <div class="b-hint">{icon('tap', 16)}Тап — вопрос</div>
    <div class="b-hint">{icon('swap', 16)}Свайп ↑↓</div>
  </div>
</div></div>""",
    )


def b_answer_image() -> str:
    return b_page(
        "ответ с изображением",
        f"""<div class="b-card">
  <div class="media b-media small">{image()}</div>
  <div class="b-image-body">
    <div class="b-chip"><i></i>Ответ</div>
    <div class="b-image-a">{A_IMAGE_SHORT}</div>
    <div class="b-hints">
      <div class="b-hint">{icon('tap', 16)}Тап — вопрос</div>
      <div class="b-hint">{icon('swap', 16)}Свайп ↑↓</div>
    </div>
  </div>
</div>""",
    )


def b_long() -> str:
    return b_page(
        "длинный текст",
        f"""<div class="b-card"><div class="b-pad">
  <div class="b-chip"><i></i>Ответ</div>
  <div class="b-long-wrap"><div class="b-long">{A_LONG}</div><div class="b-long-fade"></div></div>
  <div class="b-action">
    <button class="btn tonal">{icon('book', 18)}Читать целиком</button>
    <div class="b-caption">Полный текст откроется в читаемом листе</div>
  </div>
</div></div>""",
    )


def b_formula() -> str:
    return b_page(
        "формула",
        f"""<div class="b-card"><div class="b-pad">
  <div class="b-chip"><i></i>Ответ</div>
  <div class="b-formula">
    <div class="formula">{FORMULA}</div>
    <div class="b-caption2">{FORMULA_CAPTION}</div>
  </div>
  <div class="b-hints">
    <div class="b-hint">{icon('tap', 16)}Тап — вопрос</div>
    <div class="b-hint">{icon('swap', 16)}Свайп ↑↓</div>
  </div>
</div></div>""",
    )


def b_transition() -> str:
    return f"""<!DOCTYPE html>
<html lang="ru"><head><meta charset="utf-8"><title>B · переход</title>
<style>{BASE_CSS}{B_CSS}
.b-card {{ bottom: 140px; transform: translateY(-14px); }}
.b-pull {{ top: 708px; }}
.b-next {{ top: 724px; }}
</style></head>
<body><div class="screen">
{b_shell("", 2)}
<div class="b-card"><div class="b-pad">
  <div class="b-chip"><i></i>Вопрос</div>
  <div class="b-body"><div class="b-q">{Q_SHORT}</div></div>
  <div class="b-action">
    <button class="btn tonal">{icon('eye', 18)}Показать ответ</button>
    <div class="b-caption">или тапните по карточке · свайп ↑↓ — листать</div>
  </div>
</div></div>
<div class="b-pull"></div>
<div class="b-next">
  <div class="b-chip"><i></i>Вопрос</div>
  <div class="b-next-q">Какую функцию выполняют кристы митохондрии?</div>
</div>
</div></body></html>
"""


def b_end() -> str:
    return f"""<!DOCTYPE html>
<html lang="ru"><head><meta charset="utf-8"><title>B · конец ленты</title>
<style>{BASE_CSS}{B_CSS}</style></head>
<body><div class="screen">
{b_shell("", 9)}
<div class="b-card"><div class="b-pad b-end">
  <div class="b-end-main">
    <div class="badge">{icon('check', 28)}</div>
    <div class="b-end-title">{END_TITLE}</div>
    <div class="b-end-metric">9 <small>карточек</small></div>
    <div class="b-end-msg">{END_MSG}</div>
    <div class="b-end-note">Оценки не выставлялись, карточки не изменились</div>
  </div>
  <button class="btn primary">Готово</button>
</div></div>
</div></body></html>
"""


# --------------------------------------------------------------------------
# C — Visual Feed
# --------------------------------------------------------------------------

C_CSS = """
.c-topbar { height: 56px; display: flex; align-items: center; gap: 4px; padding: 0 14px; }
.c-topbar .back { margin-left: -6px; }
.c-title { flex: 1; min-width: 0; text-align: center; font-size: 11px; line-height: 14px;
  font-weight: 700; letter-spacing: .1em; text-transform: uppercase; color: var(--muted);
  white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.c-pos { font-family: 'ManropeLocal', Manrope, sans-serif; font-weight: 700;
  font-size: 14px; line-height: 20px; letter-spacing: -.2px; color: var(--ink);
  font-variant-numeric: tabular-nums; }
.c-pos span { color: var(--tertiary); font-weight: 600; }
.c-rail { position: absolute; right: 12px; top: 82px; bottom: 74px; width: 8px;
  display: flex; flex-direction: column; align-items: center; justify-content: space-between; z-index: 3; }
.c-rail:before { content: ''; position: absolute; top: 0; bottom: 0; width: 2px;
  border-radius: 2px; background: var(--track); }
.c-dot { position: relative; width: 6px; height: 6px; border-radius: 50%;
  background: var(--track); }
.c-dot.done { background: var(--mint); }
.c-dot.on { width: 10px; height: 10px; background: var(--primary);
  box-shadow: 0 0 0 4px var(--primary-soft); }
.c-card { position: absolute; left: 14px; right: 22px; top: 60px; bottom: 16px;
  background: var(--paper); border-radius: 28px; box-shadow: var(--shadow);
  overflow: hidden; }
.c-mark { position: absolute; right: 16px; bottom: 74px; font-family: 'ManropeLocal', Manrope, sans-serif;
  font-weight: 700; font-size: 190px; line-height: 190px; color: #F5F2EA; pointer-events: none; z-index: 0; }
.c-index { position: absolute; top: 10px; right: 22px; font-family: 'ManropeLocal', Manrope, sans-serif;
  font-weight: 700; font-size: 62px; line-height: 62px; letter-spacing: -2px;
  color: #F2EFE7; pointer-events: none; }
.c-body { position: relative; height: 100%; display: flex; flex-direction: column; padding: 26px 26px 22px; }
.c-label { display: flex; align-items: center; gap: 10px; font-size: 11px; line-height: 14px;
  font-weight: 700; letter-spacing: .1em; text-transform: uppercase; color: var(--mint); }
.c-label:before { content: ''; width: 26px; height: 2px; border-radius: 2px; background: var(--mint); }
.c-q { position: relative; font-family: 'ManropeLocal', Manrope, sans-serif; font-weight: 700;
  font-size: 36px; line-height: 48px; letter-spacing: -1px; margin: 26px 0 0; max-width: 292px; }
.c-a { position: relative; font-family: 'ManropeLocal', Manrope, sans-serif; font-weight: 600;
  font-size: 26px; line-height: 38px; letter-spacing: -.5px; margin: 24px 0 0; max-width: 292px; }
.c-answer-card { background: var(--mint-soft); }
.c-answer-card .c-label { color: var(--mint); }
.c-quote { position: absolute; right: 20px; top: 8px; font-family: Georgia, serif;
  font-size: 140px; line-height: 120px; color: var(--mint-line); }
.c-foot { margin-top: auto; display: flex; align-items: flex-end; justify-content: space-between; gap: 12px; }
.c-tap { font-size: 12px; line-height: 16px; color: var(--tertiary); max-width: 190px; }
.c-round { width: 54px; height: 54px; border-radius: 50%; background: var(--primary);
  color: #fff; display: grid; place-items: center; border: 0; flex: none;
  box-shadow: 0 8px 18px rgba(49, 93, 235, .22); }
.c-round svg { width: 22px; height: 22px; }
.c-media { position: relative; height: 600px; flex: none; background: var(--sand); overflow: hidden; }
.c-media img { width: 100%; height: 100%; object-fit: contain; }
.c-sheet { position: absolute; left: 0; right: 0; bottom: 0; background: var(--paper);
  border-radius: 24px 24px 0 0; padding: 20px 26px 20px; box-shadow: 0 -10px 24px rgba(37,42,53,.06); }
.c-sheet .c-label { margin-bottom: 10px; }
.c-sheet-q { font-family: 'ManropeLocal', Manrope, sans-serif; font-weight: 700;
  font-size: 25px; line-height: 34px; letter-spacing: -.55px; }
.c-sheet-a { font-size: 18px; line-height: 28px; margin-top: 10px; }
.c-sheet .c-foot { margin-top: 14px; align-items: center; }
.c-sheet .c-round { width: 46px; height: 46px; }
.c-long-wrap { position: relative; margin-top: 20px; }
.c-long { font-size: 17px; line-height: 30px; letter-spacing: -.05px; margin: 0;
  max-height: 500px; overflow: hidden; }
.c-long-fade { position: absolute; left: 0; right: 0; bottom: 0; height: 80px;
  background: linear-gradient(to bottom, rgba(255,255,255,0), #fff); pointer-events: none; }
.c-readbar { position: absolute; left: 0; right: 0; bottom: 0; height: 92px;
  background: linear-gradient(to bottom, rgba(255,255,255,0), #fff 45%); }
.c-read { position: absolute; left: 26px; right: 26px; bottom: 20px; display: flex;
  align-items: center; justify-content: space-between; }
.c-read b { font-size: 14px; line-height: 20px; font-weight: 600; color: var(--primary); }
.c-formula { flex: 1; display: flex; flex-direction: column; justify-content: center; align-items: center; }
.c-formula .formula { font-size: 60px; line-height: 72px; text-align: center; }
.c-formula-line { width: 60px; height: 2px; background: var(--mint-line); margin: 18px 0; }
.c-caption { font-size: 14px; line-height: 22px; color: var(--muted); text-align: center; max-width: 250px; }
.c-next { position: absolute; left: 14px; right: 14px; top: 690px; bottom: -140px;
  background: var(--paper); border-radius: 28px; box-shadow: var(--shadow); overflow: hidden; }
.c-next .c-sheet { position: static; border-radius: 0; box-shadow: none; padding: 18px 22px; }
.c-next .c-sheet-q { font-size: 22px; line-height: 30px; }
.c-pull { position: absolute; left: 50%; transform: translateX(-50%); top: 674px;
  width: 38px; height: 4px; border-radius: 99px; background: #D8D6CF; }
.c-next .c-label { margin-bottom: 8px; }
.c-end { align-items: center; text-align: center; padding: 24px 26px 24px; }
.c-end-main { flex: 1; width: 100%; display: flex; flex-direction: column; align-items: center; justify-content: center; }
.c-end-metric { font-family: 'ManropeLocal', Manrope, sans-serif; font-weight: 700;
  font-size: 96px; line-height: 96px; letter-spacing: -4px; color: var(--mint); }
.c-end-kicker { font-size: 11px; line-height: 14px; font-weight: 700; letter-spacing: .1em;
  text-transform: uppercase; color: var(--tertiary); margin-top: 14px; }
.c-end-title { font-family: 'ManropeLocal', Manrope, sans-serif; font-weight: 700;
  font-size: 30px; line-height: 38px; letter-spacing: -.7px; margin: 8px 0 0; }
.c-end-msg { font-size: 14px; line-height: 22px; color: var(--muted); margin: 10px 0 0; }
.c-end-deck { font-size: 12px; line-height: 16px; font-weight: 600; color: var(--tertiary);
  margin-top: 16px; }
.c-end .btn { margin-top: auto; }
"""


def c_shell(inner: str, pos: int = 1, total: int = 9) -> str:
    dots = "".join(
        f'<i class="c-dot {"on" if i == pos else ("done" if i < pos else "")}"></i>'
        for i in range(1, total + 1)
    )
    return f"""
<div class="c-topbar">
  <button class="back" aria-label="Назад">{icon('back')}</button>
  <div class="c-title">{DECK}</div>
  <div class="c-pos">{pos:02d} <span>/ {total:02d}</span></div>
</div>
<div class="c-rail">{dots}</div>
{inner}
"""


def c_page(state: str, inner: str, pos: int = 1) -> str:
    return f"""<!DOCTYPE html>
<html lang="ru"><head><meta charset="utf-8"><title>C · {state}</title>
<style>{BASE_CSS}{C_CSS}</style></head>
<body><div class="screen">{c_shell(inner, pos)}</div></body></html>
"""


def c_q_text() -> str:
    return c_page(
        "вопрос",
        f"""<div class="c-card"><div class="c-body">
  <div class="c-index">01</div>
  <div class="c-mark">?</div>
  <div class="c-label">Вопрос</div>
  <div class="c-q">{Q_SHORT}</div>
  <div class="c-foot">
    <div class="c-tap">Тап по карточке — ответ</div>
    <button class="c-round" aria-label="Показать ответ">{icon('eye', 22)}</button>
  </div>
</div></div>""",
    )


def c_q_image() -> str:
    return c_page(
        "вопрос с изображением",
        f"""<div class="c-card">
  <div class="c-media">{image()}</div>
  <div class="c-sheet">
    <div class="c-label">Вопрос</div>
    <div class="c-sheet-q">{Q_IMAGE}</div>
    <div class="c-foot">
      <div class="c-tap">Тап — ответ</div>
      <button class="c-round" aria-label="Показать ответ">{icon('eye', 20)}</button>
    </div>
  </div>
</div>""",
    )


def c_answer() -> str:
    return c_page(
        "ответ",
        f"""<div class="c-card c-answer-card"><div class="c-body">
  <div class="c-quote">“</div>
  <div class="c-label">Ответ</div>
  <div class="c-a">{A_SHORT}</div>
  <div class="c-foot">
    <div class="c-tap">Тап — вернуться к вопросу</div>
    <button class="c-round" aria-label="Вопрос" style="background:var(--mint)">{icon('arrow', 20)}</button>
  </div>
</div></div>""",
    )


def c_answer_image() -> str:
    return c_page(
        "ответ с изображением",
        f"""<div class="c-card">
  <div class="c-media" style="height:540px">{image()}</div>
  <div class="c-sheet">
    <div class="c-label">Ответ</div>
    <div class="c-sheet-a">{A_IMAGE_SHORT}</div>
    <div class="c-foot">
      <div class="c-tap">Тап — вопрос · свайп ↑↓</div>
      <button class="c-round" aria-label="Вопрос" style="background:var(--mint)">{icon('arrow', 18)}</button>
    </div>
  </div>
</div>""",
    )


def c_long() -> str:
    return c_page(
        "длинный текст",
        f"""<div class="c-card"><div class="c-body">
  <div class="c-label">Ответ</div>
  <div class="c-long-wrap"><div class="c-long">{A_LONG}</div><div class="c-long-fade"></div></div>
  <div class="c-readbar"></div>
  <div class="c-read">
    <b>Читать целиком</b>
    {icon('arrow', 18)}
  </div>
</div></div>""",
    )


def c_formula() -> str:
    return c_page(
        "формула",
        f"""<div class="c-card"><div class="c-body">
  <div class="c-index">05</div>
  <div class="c-label">Ответ</div>
  <div class="c-formula">
    <div class="formula">{FORMULA}</div>
    <div class="c-formula-line"></div>
    <div class="c-caption">{FORMULA_CAPTION}</div>
  </div>
  <div class="c-foot">
    <div class="c-tap">Тап — вопрос</div>
    <button class="c-round" aria-label="Вопрос" style="background:var(--mint)">{icon('arrow', 20)}</button>
  </div>
</div></div>""",
    )


def c_transition() -> str:
    return f"""<!DOCTYPE html>
<html lang="ru"><head><meta charset="utf-8"><title>C · переход</title>
<style>{BASE_CSS}{C_CSS}
.c-card {{ bottom: 180px; }}
.c-pull {{ top: 672px; }}
.c-next {{ top: 688px; }}
</style></head>
<body><div class="screen">
{c_shell("", 2)}
<div class="c-card"><div class="c-body">
  <div class="c-index">01</div>
  <div class="c-label">Вопрос</div>
  <div class="c-q">{Q_SHORT}</div>
  <div class="c-foot">
    <div class="c-tap">Тап по карточке — показать ответ</div>
    <button class="c-round" aria-label="Показать ответ">{icon('eye', 22)}</button>
  </div>
</div></div>
<div class="c-pull"></div>
<div class="c-next">
  <div class="c-sheet">
    <div class="c-label">Вопрос</div>
    <div class="c-sheet-q">Какую функцию выполняют кристы митохондрии?</div>
  </div>
</div>
</div></body></html>
"""


def c_end() -> str:
    return f"""<!DOCTYPE html>
<html lang="ru"><head><meta charset="utf-8"><title>C · конец ленты</title>
<style>{BASE_CSS}{C_CSS}</style></head>
<body><div class="screen">
{c_shell("", 9)}
<div class="c-card"><div class="c-body c-end">
  <div class="c-end-main">
    <div class="c-end-metric">09</div>
    <div class="c-end-kicker">Просмотр завершён</div>
    <div class="c-end-title">{END_TITLE}</div>
    <div class="c-end-msg">{END_MSG}</div>
    <div class="c-end-deck">Просмотрено 9 карточек · {DECK}</div>
  </div>
  <button class="btn primary">Готово</button>
</div></div>
</div></body></html>
"""


PAGES = {
    "A_q_text": a_q_text,
    "A_q_image": a_q_image,
    "A_answer": a_answer,
    "A_answer_image": a_answer_image,
    "A_long": a_long,
    "A_formula": a_formula,
    "A_transition": a_transition,
    "A_end": a_end,
    "B_q_text": b_q_text,
    "B_q_image": b_q_image,
    "B_answer": b_answer,
    "B_answer_image": b_answer_image,
    "B_long": b_long,
    "B_formula": b_formula,
    "B_transition": b_transition,
    "B_end": b_end,
    "C_q_text": c_q_text,
    "C_q_image": c_q_image,
    "C_answer": c_answer,
    "C_answer_image": c_answer_image,
    "C_long": c_long,
    "C_formula": c_formula,
    "C_transition": c_transition,
    "C_end": c_end,
}


def render(html_path: pathlib.Path, png_path: pathlib.Path) -> None:
    subprocess.run(
        [
            str(CHROME),
            "--headless=new",
            "--disable-gpu",
            "--hide-scrollbars",
            "--force-device-scale-factor=2",
            "--window-size=390,844",
            f"--screenshot={png_path}",
            html_path.as_uri(),
        ],
        check=True,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )


def main() -> None:
    for name, build in PAGES.items():
        html_path = HTML / f"{name}.html"
        html_path.write_text(build(), encoding="utf-8")
        print(f"html  {name}.html")
    if "--no-render" in sys.argv:
        return
    for name in PAGES:
        html_path = HTML / f"{name}.html"
        png_path = OUT / f"{name}.png"
        render(html_path, png_path)
        print(f"png   {name}.png  {png_path.stat().st_size} B")


if __name__ == "__main__":
    main()
