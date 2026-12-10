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

light = dict(
    surface='FFFFFF', onSurface='14181F', onSurfaceVariant='4A5260',
    lowest='FFFFFF', low='F0F2F5', container='E9EBEF', high='E1E4E9', highest='D8DCE2',
    outline='6E7683', outlineVariant='CDD2DA', primary='1E4FD8', onPrimary='FFFFFF',
    secondary='0F6B5C', tertiary='8A5300', error='B3261E',
    primaryContainer='D8E2FF', onPrimaryContainer='0B2A78',
    secondaryContainer='C9EFE6', onSecondaryContainer='063E36',
    tertiaryContainer='FFDF9E', onTertiaryContainer='2B1700',
    errorContainer='F9DEDC', onErrorContainer='410E0B',
    surfaceTint='1E4FD8',
)

pairs = [
    ('onSurface/low', 'onSurface', 'low'),
    ('onSurface/container', 'onSurface', 'container'),
    ('onSurface/high', 'onSurface', 'high'),
    ('onSurface/highest', 'onSurface', 'highest'),
    ('onSurfaceVariant/low', 'onSurfaceVariant', 'low'),
    ('onSurfaceVariant/container', 'onSurfaceVariant', 'container'),
    ('onSurfaceVariant/high', 'onSurfaceVariant', 'high'),
    ('onSurfaceVariant/highest', 'onSurfaceVariant', 'highest'),
    ('primary/surface', 'primary', 'surface'),
    ('primary/low', 'primary', 'low'),
    ('primary/container', 'primary', 'container'),
    ('primary/high', 'primary', 'high'),
    ('primary/highest', 'primary', 'highest'),
    ('secondary/surface', 'secondary', 'surface'),
    ('tertiary/surface', 'tertiary', 'surface'),
    ('error/surface', 'error', 'surface'),
    ('error/container', 'error', 'container'),
    ('onPrimary/primaryContainer', 'onPrimary', 'primaryContainer'),
    ('onSurfaceVariant/surface', 'onSurfaceVariant', 'surface'),
    ('outline/surface', 'outline', 'surface'),
    ('outline/low', 'outline', 'low'),
    ('outline/container', 'outline', 'container'),
]
for name, fg, bg in pairs:
    print('%-38s %6.2f' % (name, ratio('#' + light[fg], '#' + light[bg])))
