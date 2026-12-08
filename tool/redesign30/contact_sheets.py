"""Контактные листы REDESIGN-30: before/after по сценариям.

    python tool/redesign30/contact_sheets.py

Каждый лист — пары «до/после» по одному сценарию. Пишет PNG в
`Redesign/audit/final/r30/contact_sheets/`.
"""
import os
from PIL import Image, ImageDraw

ROOT = os.path.join('Redesign', 'audit', 'final', 'r30')
OUT = os.path.join(ROOT, 'contact_sheets')

SCENARIOS = {
    'p3-01-completion': 'P3-01 · легенда «Затрудняюсь»',
    'p3-02-dock': 'P3-02 · подсказка дока',
    'p3-03-generation': 'P3-03 · H1 генерации',
    'p3-04-preview-message': 'P3-04 · сообщение о картинке',
    'p3-05-preview-mark': 'P3-05 · «Без источника»',
    'p3-06-study-results': 'P3-06 · итоги Study',
    'p3-07-formula': 'P3-07 · индикатор прокрутки формулы',
    'aud-18-04-home': 'AUD-18-04 · KPI главной',
    'r26-stitch': 'REDESIGN-26 · главная (сверка со Stitch)',
}

PAD = 12
LABEL = 22


def names(scenario):
    folder_b = os.path.join(ROOT, 'before', scenario)
    folder_a = os.path.join(ROOT, 'after', scenario)
    if not os.path.isdir(folder_b) or not os.path.isdir(folder_a):
        return []
    before = {n for n in os.listdir(folder_b) if n.endswith('.png')}
    after = {n for n in os.listdir(folder_a) if n.endswith('.png')}
    return sorted(before & after)


def load(path, max_h=560):
    image = Image.open(path).convert('RGB')
    scale = min(1.0, max_h / image.height)
    if scale < 1.0:
        image = image.resize(
            (max(1, int(image.width * scale)), int(image.height * scale)),
            Image.LANCZOS,
        )
    return image


def sheet(scenario):
    common = names(scenario)
    if not common:
        return None
    rows = []
    for name in common:
        before = load(os.path.join(ROOT, 'before', scenario, name))
        after = load(os.path.join(ROOT, 'after', scenario, name))
        rows.append((name, before, after))
    width = max(b.width for _, b, _ in rows) + max(a.width for _, _, a in rows) + PAD * 3
    height = sum(max(b.height, a.height) + LABEL + PAD for _, b, a in rows) + PAD
    canvas = Image.new('RGB', (width, height), (250, 250, 248))
    draw = ImageDraw.Draw(canvas)
    y = PAD
    for name, before, after in rows:
        draw.text((PAD, y), f'{name}   ·   BEFORE / AFTER', fill=(40, 44, 52))
        y += LABEL
        canvas.paste(before, (PAD, y))
        canvas.paste(after, (PAD * 2 + before.width, y))
        y += max(before.height, after.height) + PAD
    return canvas


def main():
    os.makedirs(OUT, exist_ok=True)
    index = []
    for scenario, title in SCENARIOS.items():
        image = sheet(scenario)
        if image is None:
            print(f'skip {scenario}: нет пары before/after')
            continue
        path = os.path.join(OUT, f'{scenario}.png')
        image.save(path)
        index.append((scenario, title, path))
        print(f'{path}  {image.width}x{image.height}')
    with open(os.path.join(OUT, 'README.md'), 'w', encoding='utf-8') as handle:
        handle.write('# REDESIGN-30 · контактные листы\n\n')
        handle.write('Пары «до/после» по сценариям (`before` / `after`).\n\n')
        for scenario, title, path in index:
            handle.write(f'- **{title}** — `{os.path.basename(path)}` '
                         f'(источник: `r30/before/{scenario}/`, '
                         f'`r30/after/{scenario}/`)\n')


if __name__ == '__main__':
    main()
