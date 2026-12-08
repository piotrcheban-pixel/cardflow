#!/usr/bin/env python3
"""Generate the 15 REDESIGN-07 study-screen concepts as fixed 390x844 HTML.

The HTML is also uploaded to Google Stitch (screens already exist there); this
script only builds the local design source and PNGs for the review.  It is not
part of the Flutter application.
"""
from __future__ import annotations

import base64
import pathlib
import textwrap
import urllib.parse

ROOT = pathlib.Path(__file__).resolve().parents[4]
OUT = pathlib.Path(__file__).resolve().parent
HTML = OUT / "html"
HTML.mkdir(parents=True, exist_ok=True)

MANROPE = (ROOT / "assets/fonts/Manrope-Variable.ttf").resolve().as_uri()
INTER = (ROOT / "assets/fonts/Inter-Variable.ttf").resolve().as_uri()

portrait = base64.b64encode(
    (ROOT / "journal/iteration-7.14/images/biology/02.png").read_bytes()
).decode()
landscape = base64.b64encode(
    (ROOT / "journal/iteration-7.14/images/biology/06.jpg").read_bytes()
).decode()

BASE_CSS = f"""
@import url('https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600;700&family=Manrope:wght@400;500;600;700;800&display=swap');
@font-face {{ font-family: 'ManropeLocal'; src: url('{MANROPE}') format('truetype'); font-weight: 200 800; }}
@font-face {{ font-family: 'InterLocal'; src: url('{INTER}') format('truetype'); font-weight: 100 900; }}
:root {{
  --canvas: #F8F7F2;
  --paper: #FFFDF9;
  --white: #FFFFFF;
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
  --danger: #B3261E;
  --danger-soft: #FCEDEA;
  --danger-line: #F2D4CE;
  --sand: #F4F1EB;
  --sand-line: #E8E2D8;
  --shadow: 0 6px 20px rgba(37, 42, 53, .06);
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
.screen {{ width: 390px; height: 844px; display: flex; flex-direction: column; overflow: hidden; position: relative; }}
.manrope {{ font-family: 'ManropeLocal', Manrope, sans-serif; }}
.icon {{ width: 20px; height: 20px; display: block; }}
.close {{ width: 44px; height: 44px; border: 0; background: transparent; display: grid; place-items: center; color: var(--muted); padding: 0; }}
.close svg {{ width: 18px; height: 18px; }}
.topbar {{ height: 56px; display: flex; align-items: center; padding: 0 12px; flex: none; }}
.topbar .deck {{ flex: 1; text-align: center; font-family: 'ManropeLocal', Manrope, sans-serif; font-weight: 700; font-size: 16px; line-height: 22px; letter-spacing: -.2px; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }}
.topbar .counter {{ width: 58px; text-align: right; font-size: 13px; line-height: 18px; font-weight: 600; color: var(--muted); font-variant-numeric: tabular-nums; }}
.topbar .spacer {{ width: 44px; }}
.progress-top {{ height: 3px; background: var(--track); flex: none; }}
.progress-top > span {{ display: block; height: 3px; width: 11.111%; background: var(--mint); }}
.progress-segments {{ display: flex; gap: 4px; padding: 0 20px; margin: 0 0 14px; flex: none; }}
.progress-segments i {{ display: block; height: 4px; flex: 1; border-radius: 99px; background: var(--track); }}
.progress-segments i.on {{ background: var(--mint); }}
.label {{ font-size: 11px; line-height: 14px; font-weight: 700; letter-spacing: .09em; text-transform: uppercase; color: var(--muted); }}
.label .dot {{ display: inline-block; width: 6px; height: 6px; border-radius: 50%; background: var(--mint); margin-right: 8px; vertical-align: 1px; }}
.divider {{ height: 1px; background: var(--divider); flex: none; }}
.answer-label {{ color: var(--mint); }}
.primary {{ height: 52px; width: 100%; border: 0; border-radius: 14px; background: var(--primary); color: #fff; font-family: 'InterLocal', Inter, sans-serif; font-size: 15px; line-height: 20px; font-weight: 600; display: flex; align-items: center; justify-content: center; gap: 8px; letter-spacing: -.05px; }}
.primary .chev {{ width: 16px; height: 16px; }}
.primary.tonal {{ background: var(--primary-soft); color: var(--primary); border: 1px solid var(--primary-line); }}
.meta {{ height: 20px; display: flex; align-items: center; justify-content: center; gap: 6px; color: var(--tertiary); font-size: 12px; line-height: 16px; font-weight: 500; }}
.fade-bottom {{ position: relative; }}
.fade-bottom:after {{ content: ''; position: absolute; left: 0; right: 0; bottom: 0; height: 54px; background: linear-gradient(to bottom, rgba(255,255,255,0), var(--white)); pointer-events: none; }}
.scrollbar {{ position: absolute; right: 6px; top: 8px; width: 3px; height: 72px; border-radius: 99px; background: #D8DCE2; opacity: .9; }}
.scroll-hint {{ position: absolute; left: 22px; bottom: 10px; font-size: 11px; line-height: 14px; color: var(--tertiary); background: rgba(255,255,255,.92); border-radius: 99px; padding: 5px 10px; border: 1px solid var(--divider); }}
"""

# --- A: Focus -----------------------------------------------------------------

A_CSS = """
.a-screen { background: var(--canvas); padding: 0 20px 0; }
.a-topbar { padding: 0 0; height: 56px; }
.a-topbar .deck { font-size: 17px; }
.a-stage { flex: 1; min-height: 0; display: flex; flex-direction: column; justify-content: center; padding: 8px 0 14px; }
.a-card { width: 100%; flex: none; background: var(--white); border-radius: 24px; box-shadow: var(--shadow); display: flex; flex-direction: column; overflow: hidden; }
.a-card.question { height: 420px; }
.a-card.answer { height: 604px; }
.a-card.image { height: 740px; }
.a-card.long { height: 740px; }
.a-card.ratings { height: 604px; }
.a-meta { height: 30px; display: flex; align-items: center; justify-content: center; color: var(--tertiary); font-size: 12px; line-height: 16px; }
.a-body { flex: 1; min-height: 0; padding: 24px 24px 18px; display: flex; flex-direction: column; position: relative; }
.a-q-wrap { flex: 1; min-height: 0; display: flex; flex-direction: column; justify-content: center; padding: 8px 0 22px; }
.a-question { font-family: 'ManropeLocal', Manrope, sans-serif; font-weight: 700; font-size: 34px; line-height: 46px; letter-spacing: -1px; margin: 18px 0 0; }
.a-echo { font-family: 'ManropeLocal', Manrope, sans-serif; font-weight: 600; font-size: 18px; line-height: 26px; color: var(--muted); margin: 0 0 12px; }
.a-answer { font-family: 'InterLocal', Inter, sans-serif; font-weight: 400; font-size: 25px; line-height: 37px; letter-spacing: -.25px; margin: 12px 0 0; }
.a-answer strong { font-weight: 600; color: var(--ink); }
.a-footer { flex: none; padding: 12px 20px 20px; border-top: 1px solid var(--divider); background: var(--white); }
.a-btn { height: 52px; }
.a-footer-hint { font-size: 11px; line-height: 14px; color: var(--tertiary); text-align: center; margin: 0 0 8px; }
.a-ratings { display: grid; grid-template-columns: 1fr 1fr; gap: 8px; }
.a-rate { height: 46px; border-radius: 12px; border: 1px solid var(--sand-line); background: #fff; font-size: 14px; line-height: 18px; font-weight: 600; display: flex; align-items: center; justify-content: center; position: relative; }
.a-rate.again { background: var(--danger-soft); border-color: var(--danger-line); color: var(--danger); }
.a-rate.hard { background: var(--sand); color: var(--ink); }
.a-rate.good { background: var(--primary); border-color: var(--primary); color: #fff; }
.a-rate.easy { background: var(--mint-soft); border-color: var(--mint-line); color: var(--mint); }
.a-rate.focus:after { content: ''; position: absolute; inset: -3px; border-radius: 14px; border: 2px solid var(--primary); }
.a-rating-title { font-size: 12px; line-height: 16px; color: var(--muted); margin: 0 0 9px; }
.a-image-wrap { width: 100%; height: 380px; border-radius: 16px; background: var(--canvas); display: flex; align-items: center; justify-content: center; overflow: hidden; flex: none; border: 1px solid #EFECE4; }
.a-image-wrap img { max-width: 100%; max-height: 100%; display: block; }
.a-image-q { font-size: 27px; line-height: 36px; margin: 18px 0 0; }
.a-image-caption { display: flex; align-items: center; gap: 6px; font-size: 11px; line-height: 14px; color: var(--tertiary); margin-top: 8px; }
.a-long-scroll { flex: 1; min-height: 0; overflow: hidden; position: relative; padding-right: 8px; }
.a-long-q { font-family: 'ManropeLocal', Manrope, sans-serif; font-weight: 600; font-size: 22px; line-height: 32px; letter-spacing: -.4px; margin: 12px 0 0; }
.a-long-a { font-size: 19px; line-height: 30px; color: var(--ink); margin: 12px 0 0; }
.a-long-a p { margin: 0 0 12px; }
.a-long-fade { position: absolute; left: 0; right: 0; bottom: 0; height: 62px; background: linear-gradient(to bottom, rgba(255,255,255,0), #fff); }
.a-rating-state .a-body { padding-bottom: 12px; }
.a-rating-state .a-answer { font-size: 22px; line-height: 33px; }
.a-rating-state .a-echo { font-size: 17px; line-height: 24px; }
.a-rating-state .a-footer { background: #FCFBF8; }
"""

# --- B: Balanced --------------------------------------------------------------

B_CSS = """
.b-screen { background: var(--canvas); }
.b-title { font-size: 17px; }
.b-main { flex: 1; min-height: 0; display: flex; flex-direction: column; }
.b-card { margin: auto 20px; background: #fff; border-radius: 20px; box-shadow: var(--shadow); overflow: hidden; display: flex; flex-direction: column; flex: none; }
.b-card.question { height: 500px; }
.b-card.answer { height: 500px; }
.b-card.image { height: 640px; }
.b-card.long { height: 500px; }
.b-body { flex: 1; min-height: 0; padding: 22px 22px 0; display: flex; flex-direction: column; position: relative; }
.b-kicker { display: flex; align-items: center; justify-content: space-between; gap: 12px; flex: none; }
.b-mode { font-size: 11px; line-height: 14px; font-weight: 600; letter-spacing: .04em; text-transform: uppercase; color: #A0A5AF; }
.b-q-wrap { flex: 1; min-height: 0; display: flex; flex-direction: column; justify-content: center; padding: 6px 0 20px; }
.b-question { font-family: 'ManropeLocal', Manrope, sans-serif; font-weight: 700; font-size: 31px; line-height: 42px; letter-spacing: -.75px; margin: 16px 0 0; }
.b-spacer { display: none; }
.b-dock { flex: none; margin: 0 20px 15px; }
.b-dock .primary { height: 52px; }
.b-dock-row { display: flex; align-items: center; justify-content: space-between; margin: 0 2px 8px; color: var(--tertiary); font-size: 11px; line-height: 14px; }
.b-meta { height: 18px; margin-top: 8px; display: flex; align-items: center; justify-content: center; font-size: 12px; line-height: 16px; color: var(--tertiary); }
.b-meta b { color: var(--muted); font-weight: 600; }
.b-echo { font-family: 'ManropeLocal', Manrope, sans-serif; font-weight: 600; font-size: 17px; line-height: 24px; color: var(--muted); margin: 0 0 12px; }
.b-answer { font-size: 22px; line-height: 33px; letter-spacing: -.2px; margin: 10px 0 0; }
.b-answer strong { font-weight: 600; }
.b-ratings { display: grid; grid-template-columns: 1fr 1fr; gap: 8px; }
.b-rate { height: 58px; border-radius: 13px; border: 1px solid var(--sand-line); background: #fff; display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 2px; position: relative; }
.b-rate .name { font-size: 14px; line-height: 18px; font-weight: 600; }
.b-rate .int { font-size: 11px; line-height: 13px; font-weight: 500; opacity: .78; letter-spacing: .01em; }
.b-rate.again { background: var(--danger-soft); border-color: var(--danger-line); color: var(--danger); }
.b-rate.hard { background: var(--sand); color: #4A5260; }
.b-rate.good { background: var(--primary); border-color: var(--primary); color: #fff; }
.b-rate.easy { background: var(--mint-soft); border-color: var(--mint-line); color: var(--mint); }
.b-rate.focus { outline: 2px solid var(--primary); outline-offset: 2px; }
.b-image-wrap { height: 400px; margin: 16px 0 0; border-radius: 15px; background: var(--canvas); border: 1px solid #EFECE4; display: flex; align-items: center; justify-content: center; overflow: hidden; position: relative; flex: none; }
.b-image-wrap img { max-width: 100%; max-height: 100%; display: block; }
.b-image-expand { position: absolute; right: 10px; top: 10px; width: 32px; height: 32px; border-radius: 50%; background: rgba(255,255,255,.92); border: 1px solid #E4E1D9; display: grid; place-items: center; color: var(--muted); }
.b-image-q { font-size: 27px; line-height: 36px; margin: 16px 0 0; }
.b-long-scroll { flex: 1; min-height: 0; overflow: hidden; position: relative; padding-right: 8px; }
.b-long-q { font-family: 'ManropeLocal', Manrope, sans-serif; font-weight: 600; font-size: 20px; line-height: 30px; letter-spacing: -.3px; margin: 12px 0 0; }
.b-long-a { font-size: 17px; line-height: 28px; margin: 12px 0 0; }
.b-long-a p { margin: 0 0 10px; }
.b-long-fade { position: absolute; left: 0; right: 0; bottom: 0; height: 56px; background: linear-gradient(to bottom, rgba(255,255,255,0), #fff); }
.b-scrollbar { position: absolute; right: 4px; top: 10px; width: 3px; height: 82px; border-radius: 99px; background: #D9DDE3; }
.b-caption { display: flex; align-items: center; gap: 6px; color: var(--tertiary); font-size: 11px; line-height: 14px; margin-top: 8px; }
.b-long .b-body { padding-bottom: 0; }
.b-image .b-body { padding-bottom: 0; }
"""

# --- C: Immersive -------------------------------------------------------------

C_CSS = """
.c-screen { background: var(--paper); }
.c-shell { flex: 1; min-height: 0; padding: 0 28px; display: flex; flex-direction: column; position: relative; }
.c-topbar { padding: 0; height: 56px; }
.c-topbar .deck { font-size: 14px; font-weight: 600; color: var(--muted); letter-spacing: 0; }
.c-topbar .close {{ width: 40px; }}
.c-progress {{ height: 2px; }}
.c-progress > span {{ height: 2px; }}
.c-content { flex: 1; min-height: 0; display: flex; flex-direction: column; position: relative; }
.c-q-wrap { flex: 1; min-height: 0; display: flex; flex-direction: column; justify-content: center; padding: 6px 0 24px; }
.c-question { font-family: 'ManropeLocal', Manrope, sans-serif; font-weight: 700; font-size: 35px; line-height: 47px; letter-spacing: -1.1px; margin: 26px 0 0; }
.c-actions { flex: none; margin-top: auto; padding: 0 0 18px; display: flex; flex-direction: column; align-items: center; }
.c-pill { height: 52px; width: 250px; border-radius: 999px; border: 1px solid var(--primary-line); background: var(--primary-soft); color: var(--primary); font-size: 15px; line-height: 20px; font-weight: 600; display: flex; align-items: center; justify-content: center; gap: 8px; }
.c-hint { margin-top: 10px; font-size: 11px; line-height: 14px; color: var(--tertiary); }
.c-echo { font-family: 'ManropeLocal', Manrope, sans-serif; font-weight: 600; font-size: 17px; line-height: 24px; color: var(--muted); margin: 4px 0 16px; }
.c-answer { font-size: 24px; line-height: 36px; letter-spacing: -.25px; margin: 18px 0 0; }
.c-answer strong { font-weight: 600; }
.c-rating-dock { flex: none; padding: 12px 0 16px; }
.c-rating-head { display: flex; align-items: center; justify-content: space-between; margin: 0 2px 9px; font-size: 11px; line-height: 14px; color: var(--tertiary); }
.c-ratings { display: grid; grid-template-columns: 1fr 1fr; gap: 8px; }
.c-rate { height: 54px; border-radius: 14px; border: 1px solid var(--sand-line); background: rgba(255,255,255,.55); display: flex; align-items: center; justify-content: center; gap: 7px; font-size: 14px; line-height: 18px; font-weight: 600; }
.c-rate .int { font-size: 11px; line-height: 13px; font-weight: 500; opacity: .72; }
.c-rate.again { color: var(--danger); border-color: var(--danger-line); background: var(--danger-soft); }
.c-rate.hard { color: #4A5260; background: var(--sand); }
.c-rate.good { background: var(--primary); border-color: var(--primary); color: #fff; }
.c-rate.easy { color: var(--mint); border-color: var(--mint-line); background: var(--mint-soft); }
.c-rate.focus { outline: 2px solid var(--primary); outline-offset: 2px; }
.c-image-wrap { width: 100%; height: 400px; border-radius: 20px; background: #F7F3EA; display: flex; align-items: center; justify-content: center; overflow: hidden; position: relative; margin-top: 4px; }
.c-image-wrap img { max-width: 100%; max-height: 100%; display: block; }
.c-image-q { font-size: 30px; line-height: 41px; letter-spacing: -.65px; margin: 24px 0 0; }
.c-expand { position: absolute; right: 12px; top: 12px; width: 34px; height: 34px; border-radius: 50%; background: rgba(255,253,249,.94); border: 1px solid #E9E3D7; display: grid; place-items: center; color: var(--muted); }
.c-long { flex: 1; min-height: 0; overflow: hidden; position: relative; padding-right: 10px; }
.c-long-q { font-family: 'ManropeLocal', Manrope, sans-serif; font-weight: 600; font-size: 23px; line-height: 34px; letter-spacing: -.45px; margin: 12px 0 0; }
.c-long-a { font-size: 18px; line-height: 30px; margin: 14px 0 0; }
.c-long-a p { margin: 0 0 12px; }
.c-long-fade { position: absolute; left: 0; right: 0; bottom: 0; height: 70px; background: linear-gradient(to bottom, rgba(255,253,249,0), var(--paper)); }
.c-scrollbar { position: absolute; right: 3px; top: 8px; width: 2px; height: 76px; border-radius: 99px; background: #D8D2C6; }
.c-divider { height: 1px; background: #E8E3D8; margin: 0 0 14px; }
"""


def topbar(concept: str, counter: str = "1 / 9") -> str:
    cls = {"A": "a-topbar", "B": "", "C": "c-topbar"}[concept]
    deck = "Биология клетки"
    return f"""
    <div class="topbar {cls}">
      <button class="close" aria-label="Закрыть">
        <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round"><path d="M6 6l12 12M18 6L6 18"/></svg>
      </button>
      <div class="deck">{deck}</div>
      <div class="counter">{counter}</div>
    </div>
    """


def a_page(state: str) -> str:
    if state == "question":
        body = f"""
        <div class="a-stage">
        <div class="a-card question">
          <div class="a-body">
            <div class="label">Вопрос</div>
            <div class="a-q-wrap">
              <h1 class="a-question">Что такое митохондрия?</h1>
            </div>
          </div>
          <div class="a-footer"><button class="primary a-btn">Показать ответ</button></div>
        </div>
        <div class="a-meta">Осталось 8 карточек</div>
        </div>"""
    elif state == "answer":
        body = f"""
        <div class="a-stage">
        <div class="a-card answer">
          <div class="a-body">
            <div class="label">Вопрос · ответ</div>
            <div class="a-q-wrap" style="justify-content:flex-start;padding-top:26px">
              <p class="a-echo">Что такое митохондрия?</p>
              <div class="divider"></div>
              <div class="label answer-label" style="margin-top:14px">Ответ</div>
              <p class="a-answer">Двумембранная органелла: внутренняя мембрана образует кристы, на которых синтезируется АТФ — основной источник энергии клетки.</p>
            </div>
          </div>
          <div class="a-footer">
            <div class="a-rating-title">Насколько легко вспомнилось?</div>
            <div class="a-ratings">
              <div class="a-rate again">Не знаю</div>
              <div class="a-rate hard">Затрудняюсь</div>
              <div class="a-rate good">Знаю</div>
              <div class="a-rate easy">Легко</div>
            </div>
          </div>
        </div>
        <div class="a-meta">Осталось 8 карточек</div>
        </div>"""
    elif state == "image":
        body = f"""
        <div class="a-stage">
        <div class="a-card image">
          <div class="a-body">
            <div class="label">Вопрос</div>
            <div class="a-image-wrap"><img src="data:image/png;base64,{portrait}" alt="Схема клетки"></div>
            <div class="a-image-caption"><svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8"><path d="M4 9V4h5M20 15v5h-5M20 9V4h-5M4 15v5h5"/></svg>Нажмите, чтобы увеличить</div>
            <p class="a-question a-image-q">Что обозначено цифрой 10 на схеме?</p>
          </div>
          <div class="a-footer"><button class="primary a-btn">Показать ответ</button></div>
        </div>
        <div class="a-meta">Осталось 8 карточек</div>
        </div>"""
    elif state == "long":
        body = f"""
        <div class="a-stage">
        <div class="a-card long">
          <div class="a-body">
            <div class="label">Вопрос · ответ</div>
            <div class="a-long-scroll">
              <p class="a-long-q">Почему митохондрии обладают собственной кольцевой ДНК и рибосомами прокариотического типа?</p>
              <div class="divider" style="margin:12px 0"></div>
              <div class="label answer-label">Ответ</div>
              <div class="a-long-a">
                <p>Согласно теории эндосимбиоза, митохондрии произошли от свободноживущих аэробных бактерий, захваченных предковой эукариотической клеткой.</p>
                <p>Собственная кольцевая ДНК и рибосомы прокариотического типа — наследие этого события. Они обеспечивают автономный синтез части белков дыхательной цепи.</p>
                <p>Такая организация позволяет быстро менять число и активность митохондрий при изменении энергетических потребностей клетки.</p>
              </div>
            </div>
            <div class="a-long-fade"></div>
            <div class="scrollbar"></div>
            <div class="scroll-hint">Прокрутите, чтобы прочитать</div>
          </div>
          <div class="a-footer">
            <div class="a-ratings">
              <div class="a-rate again">Не знаю</div>
              <div class="a-rate hard">Затрудняюсь</div>
              <div class="a-rate good">Знаю</div>
              <div class="a-rate easy">Легко</div>
            </div>
          </div>
        </div>
        <div class="a-meta">Осталось 8 карточек</div>
        </div>"""
    else:  # ratings
        body = f"""
        <div class="a-stage">
        <div class="a-card ratings a-rating-state">
          <div class="a-body">
            <div class="label">Ответ</div>
            <div class="a-q-wrap" style="justify-content:flex-start;padding-top:20px">
              <p class="a-echo">Что такое митохондрия?</p>
              <div class="divider"></div>
              <p class="a-answer">Двумембранная органелла: внутренняя мембрана образует кристы, на которых синтезируется АТФ — основной источник энергии клетки.</p>
            </div>
          </div>
          <div class="a-footer">
            <div class="a-rating-title">Оцените ответ — одна оценка меняет расписание</div>
            <div class="a-ratings">
              <div class="a-rate again">Не знаю</div>
              <div class="a-rate hard">Затрудняюсь</div>
              <div class="a-rate good">Знаю</div>
              <div class="a-rate easy">Легко</div>
            </div>
          </div>
        </div>
        <div class="a-meta">Осталось 8 карточек</div>
        </div>"""
    return f"""<!doctype html><html lang="ru"><head><meta charset="utf-8"><style>{BASE_CSS}{A_CSS}</style></head>
<body><div class="screen a-screen">
  <div class="progress-top"><span></span></div>
  {topbar("A")}
  {body}
</div></body></html>"""


def b_page(state: str) -> str:
    segments = "".join('<i class="on"></i>' if i == 0 else "<i></i>" for i in range(9))
    ratings = """
          <div class="b-ratings">
            <div class="b-rate again"><span class="name">Не знаю</span><span class="int">&lt; 1 мин</span></div>
            <div class="b-rate hard"><span class="name">Затрудняюсь</span><span class="int">6 мин</span></div>
            <div class="b-rate good{FOCUS}"><span class="name">Знаю</span><span class="int">10 мин</span></div>
            <div class="b-rate easy"><span class="name">Легко</span><span class="int">4 дн</span></div>
          </div>"""
    if state == "question":
        body = f"""
        <div class="b-main">
          <div class="b-card question">
            <div class="b-body">
              <div class="b-kicker"><div class="label">Вопрос</div><div class="b-mode">Классика</div></div>
              <div class="b-q-wrap">
                <h1 class="b-question">Почему митохондрии называют энергетическими станциями клетки?</h1>
              </div>
            </div>
          </div>
          <div class="b-spacer"></div>
          <div class="b-dock">
            <div class="b-dock-row"><span>Ответ скрыт</span><span>1 / 9</span></div>
            <button class="primary">Показать ответ</button>
            <div class="b-meta">Осталось <b>8 карточек</b></div>
          </div>
        </div>"""
    elif state == "answer":
        body = f"""
        <div class="b-main">
          <div class="b-card answer">
            <div class="b-body">
              <div class="b-kicker"><div class="label">Ответ</div><div class="b-mode">Классика</div></div>
              <div class="b-q-wrap" style="justify-content:center;padding-top:4px">
                <p class="b-echo">Почему митохондрии называют энергетическими станциями клетки?</p>
                <div class="divider"></div>
                <div class="label answer-label" style="margin-top:14px">Ответ</div>
                <p class="b-answer">Они синтезируют АТФ в реакциях клеточного дыхания и снабжают клетку энергией для роста, транспорта и синтеза веществ.</p>
              </div>
            </div>
          </div>
          <div class="b-spacer"></div>
          <div class="b-dock">
            <div class="b-dock-row"><span>Насколько легко вспомнилось?</span><span>1 из 9</span></div>
            {ratings.format(FOCUS="")}
          </div>
        </div>"""
    elif state == "image":
        body = f"""
        <div class="b-main">
          <div class="b-card image">
            <div class="b-body">
              <div class="b-kicker"><div class="label">Вопрос</div><div class="b-mode">Классика</div></div>
              <div class="b-image-wrap"><img src="data:image/png;base64,{portrait}" alt="Схема клетки"><div class="b-image-expand"><svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8"><path d="M4 9V4h5M20 15v5h-5M20 9V4h-5M4 15v5h5"/></svg></div></div>
              <p class="b-question b-image-q">Что обозначено цифрой 10 на схеме?</p>
              <div class="b-caption"><svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8"><circle cx="12" cy="12" r="9"/><path d="M12 11v5M12 8h.01"/></svg>Нажмите на изображение, чтобы рассмотреть</div>
            </div>
          </div>
          <div class="b-spacer"></div>
          <div class="b-dock">
            <button class="primary">Показать ответ</button>
            <div class="b-meta">Осталось <b>8 карточек</b></div>
          </div>
        </div>"""
    elif state == "long":
        body = f"""
        <div class="b-main">
          <div class="b-card long">
            <div class="b-body">
              <div class="b-kicker"><div class="label">Ответ</div><div class="b-mode">Классика</div></div>
              <div class="b-long-scroll">
                <p class="b-long-q">Почему митохондрии обладают собственной кольцевой ДНК и рибосомами прокариотического типа?</p>
                <div class="divider" style="margin:12px 0"></div>
                <div class="b-long-a">
                  <p>Согласно теории эндосимбиоза, митохондрии произошли от свободноживущих аэробных бактерий, захваченных предковой эукариотической клеткой.</p>
                  <p>Собственная кольцевая ДНК и рибосомы прокариотического типа — наследие этого события. Они обеспечивают автономный синтез части белков дыхательной цепи.</p>
                  <p>Такая организация позволяет быстро менять число и активность митохондрий при изменении энергетических потребностей клетки.</p>
                </div>
                <div class="b-long-fade"></div>
                <div class="b-scrollbar"></div>
              </div>
            </div>
          </div>
          <div class="b-spacer"></div>
          <div class="b-dock">
            <div class="b-dock-row"><span>Насколько легко вспомнилось?</span><span>1 из 9</span></div>
            {ratings.format(FOCUS="")}
          </div>
        </div>"""
    else:  # ratings
        body = f"""
        <div class="b-main">
          <div class="b-card answer">
            <div class="b-body">
              <div class="b-kicker"><div class="label">Ответ</div><div class="b-mode">Классика</div></div>
              <div class="b-q-wrap" style="justify-content:center;padding-top:4px">
                <p class="b-echo">Почему митохондрии называют энергетическими станциями клетки?</p>
                <div class="divider"></div>
                <p class="b-answer">Они синтезируют АТФ в реакциях клеточного дыхания и снабжают клетку энергией для роста, транспорта и синтеза веществ.</p>
                <div style="text-align:center;color:var(--tertiary);font-size:11px;line-height:14px;padding-top:18px">Оценка сразу перелистнёт карточку</div>
              </div>
            </div>
          </div>
          <div class="b-spacer"></div>
          <div class="b-dock">
            <div class="b-dock-row"><span>Оцените ответ</span><span>1 из 9</span></div>
            {ratings.format(FOCUS="")}
          </div>
        </div>"""
    return f"""<!doctype html><html lang="ru"><head><meta charset="utf-8"><style>{BASE_CSS}{B_CSS}</style></head>
<body><div class="screen b-screen">
  {topbar("B")}
  <div class="progress-segments">{segments}</div>
  {body}
</div></body></html>"""


def c_page(state: str) -> str:
    if state == "question":
        body = f"""
        <div class="c-content">
          <div class="c-q-wrap">
            <div class="label"><span class="dot"></span>Вопрос</div>
            <h1 class="c-question">Почему митохондрии называют энергетическими станциями клетки?</h1>
          </div>
          <div class="c-actions">
            <button class="c-pill">Показать ответ <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8"><path d="M6 9l6 6 6-6"/></svg></button>
            <div class="c-hint">Коснитесь карточки, чтобы перевернуть</div>
          </div>
        </div>"""
    elif state == "answer":
        body = f"""
        <div class="c-content">
          <div style="flex:1;display:flex;flex-direction:column;justify-content:center;padding-top:22px">
            <div class="label"><span class="dot"></span>Вопрос</div>
            <p class="c-echo">Почему митохондрии называют энергетическими станциями клетки?</p>
            <div class="c-divider"></div>
            <div class="label answer-label">Ответ</div>
            <p class="c-answer">Они синтезируют <strong>АТФ</strong> в реакциях клеточного дыхания и снабжают клетку энергией для роста, транспорта и синтеза веществ.</p>
          </div>
        </div>
        <div class="c-rating-dock">
          <div class="c-rating-head"><span>Насколько легко вспомнилось?</span><span>1 / 9</span></div>
          <div class="c-ratings">
            <div class="c-rate again"><span>Не знаю</span><span class="int">&lt;1 мин</span></div>
            <div class="c-rate hard"><span>Затрудняюсь</span><span class="int">6 мин</span></div>
            <div class="c-rate good"><span>Знаю</span><span class="int">10 мин</span></div>
            <div class="c-rate easy"><span>Легко</span><span class="int">4 дн</span></div>
          </div>
        </div>"""
    elif state == "image":
        body = f"""
        <div class="c-content">
          <div style="padding-top:6px">
            <div class="label"><span class="dot"></span>Вопрос</div>
            <div class="c-image-wrap"><img src="data:image/png;base64,{portrait}" alt="Схема клетки"><div class="c-expand"><svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8"><path d="M4 9V4h5M20 15v5h-5M20 9V4h-5M4 15v5h5"/></svg></div></div>
            <p class="c-question c-image-q">Что обозначено цифрой 10 на схеме?</p>
          </div>
          <div class="c-actions" style="padding-top:12px">
            <button class="c-pill">Показать ответ <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8"><path d="M6 9l6 6 6-6"/></svg></button>
          </div>
        </div>"""
    elif state == "long":
        body = f"""
        <div class="c-content">
          <div class="c-long">
            <div class="label" style="margin-top:10px"><span class="dot"></span>Вопрос</div>
            <p class="c-long-q">Почему митохондрии обладают собственной кольцевой ДНК и рибосомами прокариотического типа? Как это связано с теорией эндосимбиоза?</p>
            <div class="c-divider" style="margin-top:16px"></div>
            <div class="label answer-label">Ответ</div>
            <div class="c-long-a">
              <p>Согласно теории эндосимбиоза, митохондрии произошли от свободноживущих аэробных бактерий, захваченных предковой эукариотической клеткой.</p>
              <p>Собственная кольцевая ДНК и рибосомы прокариотического типа — наследие этого события. Они обеспечивают автономный синтез части белков дыхательной цепи.</p>
              <p>Такая организация позволяет быстро менять число и активность митохондрий при изменении энергетических потребностей клетки.</p>
            </div>
            <div class="c-long-fade"></div>
            <div class="c-scrollbar"></div>
          </div>
          <div class="c-actions" style="padding:10px 0 14px">
            <button class="c-pill">Показать ответ <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8"><path d="M6 9l6 6 6-6"/></svg></button>
          </div>
        </div>"""
    else:  # ratings
        body = f"""
        <div class="c-content">
          <div style="flex:1;display:flex;flex-direction:column;justify-content:center;padding-top:18px">
            <div class="label"><span class="dot"></span>Ответ</div>
            <p class="c-echo">Почему митохондрии называют энергетическими станциями клетки?</p>
            <div class="c-divider"></div>
            <p class="c-answer">Они синтезируют <strong>АТФ</strong> в реакциях клеточного дыхания и снабжают клетку энергией.</p>
            <p style="text-align:center;color:var(--tertiary);font-size:11px;line-height:14px;padding-top:18px">Оценка сразу перелистнёт карточку</p>
          </div>
        </div>
        <div class="c-rating-dock">
          <div class="c-rating-head"><span>Оцените ответ</span><span>1 из 9</span></div>
          <div class="c-ratings">
            <div class="c-rate again"><span>Не знаю</span><span class="int">&lt;1 мин</span></div>
            <div class="c-rate hard"><span>Затрудняюсь</span><span class="int">6 мин</span></div>
            <div class="c-rate good"><span>Знаю</span><span class="int">10 мин</span></div>
            <div class="c-rate easy"><span>Легко</span><span class="int">4 дн</span></div>
          </div>
        </div>"""
    return f"""<!doctype html><html lang="ru"><head><meta charset="utf-8"><style>{BASE_CSS}{C_CSS}</style></head>
<body><div class="screen c-screen">
  <div class="progress-top c-progress"><span></span></div>
  {topbar("C")}
  <div class="c-shell">{body}</div>
</div></body></html>"""


def main() -> None:
    pages = {}
    for concept, builder in (("A", a_page), ("B", b_page), ("C", c_page)):
        for state in ("question", "answer", "image", "long", "ratings"):
            name = f"{concept}_{state}"
            html = builder(state)
            (HTML / f"{name}.html").write_text(html, encoding="utf-8")
            pages[name] = len(html)
    for name, size in pages.items():
        print(f"{name:16} {size/1024:7.1f} KB")

    # A small contact sheet page for review (not uploaded).
    cells = []
    for name in pages:
        cells.append(f'<figure><img src="screens/{name}.png"><figcaption>{name}</figcaption></figure>')
    contact = """<!doctype html><html><head><meta charset="utf-8"><style>
    body{margin:0;background:#DDD8CE;font:12px Inter,Arial;padding:18px}
    .grid{display:grid;grid-template-columns:repeat(5,1fr);gap:14px}
    figure{margin:0;background:#fff;padding:6px;border-radius:8px}
    img{width:100%;display:block;border-radius:4px}
    figcaption{padding:5px 2px 1px;color:#444}
    </style></head><body><div class="grid">""" + "".join(cells) + "</div></body></html>"
    (OUT / "contact_sheet.html").write_text(contact, encoding="utf-8")


if __name__ == "__main__":
    main()
