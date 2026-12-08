"""Разовая правка харнессов v12 (feed/len): каталог кадров, кегли, имена."""
import io

feed = r'review_visual/tools/audit_v12_feed_test.dart'
s = io.open(feed, encoding='utf-8').read()

head_old = '''// Аудит v11 (точечная проверка 03f9ce9), гейты G5/G8/G10/G1: «Лента».
//
// Автор заявляет: дубль подписи «ВОПРОС» убран, подсказка о свайпах одна и
// внутри карточки, карточка ленты на 15 % ниже (полоса 29,4 % / 19,0 %).
// Этот харнесс рендерит production FeedSessionScreen с production-темой и
// честным пользовательским масштабом текста (как lib/ui/app.dart) и печатает:
//   META/CARD/CARDVIS — геометрию карточки (для пиксельных замеров G8);
//   TXT — все тексты внутри слота карточки с признаком inside видимой карточки;
//   DUPS — дубли текстов внутри карточки (G5);
//   HINT — число ключей feed-rate-hint (всего / внутри видимой карточки);
//   BTN — панель оценок (нет до раскрытия, 4 после, одна строка, внутри);
//   REVEAL/EXC/SCROLL — «Показать ответ», исключения, внутренняя прокрутка.
//
// Run:
//   fvm flutter test review_visual/tools/audit_v11_feed_test.dart --no-pub'''
head_new = '''// Аудит v12 (снимок 8a85eb0), гейты G1/G2/G5/G7/G10: «Лента».
//
// Автор удалил невидимый SizedBox из Column(spaceEvenly) и заявил полосу
// 19,6 % / 20,9 % на живом 2K. Этот харнесс рендерит production
// FeedSessionScreen с production-темой и честным пользовательским масштабом
// текста (как lib/ui/app.dart) и печатает:
//   META/CARD/CARDVIS — геометрию карточки (для пиксельных замеров G8);
//   TXT — все тексты внутри слота карточки: rect, кегль, высота строки,
//         расчётное число строк и признак inside видимой карточки;
//   DUPS — дубли текстов внутри карточки (G5);
//   HINT — число ключей feed-rate-hint (всего / внутри видимой карточки);
//   BTN — панель оценок (нет до раскрытия, 4 после, одна строка, внутри);
//   REVEAL/EXC/SCROLL — «Показать ответ», исключения, внутренняя прокрутка.
//
// Run:
//   fvm flutter test review_visual/tools/audit_v12_feed_test.dart --no-pub'''
assert head_old in s
s = s.replace(head_old, head_new)
s = s.replace("const String _outDir = 'review_visual/screenshots/v11';",
              "const String _outDir = 'review_visual/screenshots/v12';")

txt_old = '''    final RenderBox box = e.renderObject! as RenderBox;
    final Offset o = box.localToGlobal(Offset.zero);
    // ignore: avoid_print
    print(
      'TXT $label "$plain" rect=${o.dx.toStringAsFixed(1)},'
      '${o.dy.toStringAsFixed(1)},${box.size.width.toStringAsFixed(1)},'
      '${box.size.height.toStringAsFixed(1)} inside='
      '${o.dy >= vr.top - 0.5 && o.dy + box.size.height <= vr.bottom + 0.5}',
    );'''
txt_new = '''    final RenderBox box = e.renderObject! as RenderBox;
    final Offset o = box.localToGlobal(Offset.zero);
    final TextStyle? ts = rt.text.style;
    final double fs = ts?.fontSize ?? 0;
    final double lh = fs * (ts?.height ?? 1);
    final int lines = lh > 0 ? (box.size.height / lh).round() : 0;
    // ignore: avoid_print
    print(
      'TXT $label "$plain" rect=${o.dx.toStringAsFixed(1)},'
      '${o.dy.toStringAsFixed(1)},${box.size.width.toStringAsFixed(1)},'
      '${box.size.height.toStringAsFixed(1)} font=${fs.toStringAsFixed(2)} '
      'lineH=${lh.toStringAsFixed(2)} lines=$lines inside='
      '${o.dy >= vr.top - 0.5 && o.dy + box.size.height <= vr.bottom + 0.5}',
    );'''
assert txt_old in s
s = s.replace(txt_old, txt_new)
s = s.replace("'v11feed_", "'v12feed_")
io.open(feed, 'w', encoding='utf-8', newline='\n').write(s)

# --- len harness -----------------------------------------------------------
ln = r'review_visual/tools/audit_v12_len_test.dart'
t = io.open(ln, encoding='utf-8').read()
t = t.replace("const String _outDir = 'review_visual/screenshots/v11';",
              "const String _outDir = 'review_visual/screenshots/v12';")
t = t.replace("'v11len_", "'v12len_")
print('feed patched:', len(s), 'bytes; len patched:', len(t), 'bytes')
