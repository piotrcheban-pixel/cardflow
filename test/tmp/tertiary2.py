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

for c in ['6B7280', '636B79', '5F6673', '5C6472', '5A6270', '59616E', '5D5A52', '616875']:
    print(c, 'white %.2f' % ratio('#' + c, '#FFFFFF'),
          'lowest %.2f' % ratio('#' + c, '#FFFFFF'),
          'high E1E4E9 %.2f' % ratio('#' + c, '#E1E4E9'),
          'highest D8DCE2 %.2f' % ratio('#' + c, '#D8DCE2'),
          'dark surface %.2f' % ratio('#' + c, '#161C26'))
