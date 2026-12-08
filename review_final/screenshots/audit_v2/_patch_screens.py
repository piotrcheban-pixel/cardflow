import io

p = 'review_final/tools_audit_v2/render_screens_test.dart'
s = io.open(p, encoding='utf-8').read()
add = (
    "const Cfg _cfhd100 = Cfg('fhd100', Size(1920, 1080), 1.0, 1.0);\n"
    "const Cfg _cw1680 = Cfg('w1680', Size(1680, 1050), 1.0, 1.0);\n"
    "const Cfg _cw1440 = Cfg('w1440', Size(1440, 900), 1.0, 1.0);\n"
    "const Cfg _cw1366 = Cfg('w1366', Size(1366, 768), 1.0, 1.0);\n"
    "const Cfg _cwuxga = Cfg('wuxga', Size(1280, 1024), 1.0, 1.0);\n"
    "const Cfg _cw21x9 = Cfg('w21x9', Size(2560, 1080), 1.0, 1.0);\n"
)
anchor = "const Cfg _cm844 = Cfg('m844', Size(844, 390), 1.0, 1.0);\n"
assert anchor in s
s = s.replace(anchor, anchor + add, 1)
old = ('for (final Cfg cfg in <Cfg>[_c2k, _c4k, _cfhd, _c1024, _c800, '
       '_cm390, _cm844]) {')
new = ('for (final Cfg cfg in <Cfg>[_cfhd100, _cw1680, _cw1440, _cw1366, '
       '_cwuxga, _cw21x9]) {')
assert old in s
s = s.replace(old, new, 1)
io.open(p, 'w', encoding='utf-8').write(s)
print('patched')
