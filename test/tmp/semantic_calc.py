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

checks = [
    ('light due', '001849', 'DCE6FF'),
    ('light correct', '1B5E20', 'E8F5E9'),
    ('light almost', '5D4300', 'FFF8E1'),
    ('light wrong', 'B71C1C', 'FFEBEE'),
    ('dark due', 'D8E2FF', '1E3A8A'),
    ('dark correct', 'C8E6C9', '1B5E20'),
    ('dark almost', 'FFE082', '5D4300'),
    ('dark wrong', 'FFCDD2', 'B71C1C'),
    ('dark error/errorContainer-as-text', 'FF8A80', '7A2620'),
    ('light error/errorContainer-as-text', 'B3261E', 'F9DEDC'),
    ('dark onErrorContainer/errorContainer', 'FFD4CE', '7A2620'),
    ('light onErrorContainer/errorContainer', '410E0B', 'F9DEDC'),
    ('dark onSurfaceVariant/surfaceBright', 'B3BDCD', '28303D'),
    ('dark onSurface/surfaceBright', 'ECF0F7', '28303D'),
    ('dark textTertiary/surface', '94A0B4', '161C26'),
    ('dark textTertiary/canvas', '94A0B4', '0A0D13'),
    ('light textTertiary/surface', '6B7280', 'FFFFFF'),
    ('dark onSurfaceVariant/errorContainer', 'B3BDCD', '7A2620'),
    ('dark onSurface/tertiaryContainer', 'ECF0F7', '5A3F00'),
    ('dark onSurfaceVariant/tertiaryContainer', 'B3BDCD', '5A3F00'),
    ('dark onSurfaceVariant/secondaryContainer', 'B3BDCD', '0F4A3C'),
    ('light onSurfaceVariant/tertiaryContainer', '4A5260', 'FFDF9E'),
    ('light onSurfaceVariant/secondaryContainer', '4A5260', 'C9EFE6'),
    ('light onSurfaceVariant/errorContainer', '4A5260', 'F9DEDC'),
]
for name, fg, bg in checks:
    print('%-52s %6.2f' % (name, ratio('#' + fg, '#' + bg)))
