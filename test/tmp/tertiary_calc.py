def hexrgb(h):
    h = h.lstrip('#')
    return tuple(int(h[i:i+2], 16) / 255 for i in (0, 2, 4))

def lum(c):
    def ch(v):
        return v / 12.92 if v <= 0.03928 else ((v + 0.055) / 1.055) ** 2.4
    r, g, b = hexrgb(c)
    return 0.2126 * ch(r) + 0.7152 * ch(g) + 0.0722 * ch(b)

def ratio(a, b):
    la, lb = lum(a), lum(b)
    hi, lo = max(la, lb), min(la, lb)
    return (hi + 0.05) / (lo + 0.05)

for c in ['6B7280', '5F6673', '646B78', '6E7683', '94A0B4', '97A3B6', '9AA6B9', 'A0ABBE', '8B95A7']:
    print(c, 'on white %.2f' % ratio('#' + c, '#FFFFFF'),
          'on 161C26 %.2f' % ratio('#' + c, '#161C26'),
          'on 0A0D13 %.2f' % ratio('#' + c, '#0A0D13'))
print('old hardInk light 5D5A52 on white %.2f' % ratio('#5D5A52', '#FFFFFF'))
print('old hardInk dark D8D3C7 on 161C26 %.2f' % ratio('#D8D3C7', '#161C26'))
print('onErrorContainer dark FFD4CE on 161C26 %.2f' % ratio('#FFD4CE', '#161C26'))
print('old againInk light B3261E on white %.2f' % ratio('#B3261E', '#FFFFFF'))
print('new againInk light 410E0B on white %.2f' % ratio('#410E0B', '#FFFFFF'))
print('old againInk dark FFB4AB on 161C26 %.2f' % ratio('#FFB4AB', '#161C26'))
