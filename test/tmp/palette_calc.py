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

C = dict(
    canvas='0A0D13', s1='161C26', s2='1E2530', s3='28303D',
    onSurface='ECF0F7', onSurfaceVariant='B3BDCD', outline='6E7A91', outlineVariant='262E3A',
    surfaceDim='06090D', surfaceBright='28303D', lowest='161C26', low='1E2530', container='232A36',
    high='2C3542', highest='343E4D', primary='8AB0FF', onPrimary='081430',
    primaryContainer='182B5C', onPrimaryContainer='DCE6FF', secondary='4FC7A1', onSecondary='04231B',
    secondaryContainer='0F4A3C', onSecondaryContainer='8FE6C8', tertiary='E7B45A',
    tertiaryContainer='5A3F00', onTertiaryContainer='FFE0A6', error='FF8A80', onError='2B0605',
    errorContainer='7A2620', onErrorContainer='FFD4CE', inverseSurface='ECF0F7',
    onInverseSurface='0C1119', surfaceTint='8AB0FF', onTertiary='2B1700',
    primaryFixed='1E3A8A', onPrimaryFixed='D8E2FF', inversePrimary='1E4FD8',
    deckCanvas='0A0D13', deckSurface='161C26', deckPrimary='8AB0FF', deckOnPrimary='081430',
    tint='17233A', tintPressed='1E2C46', tintDisabled='232A36', mintSurface='0F4A3C',
    mintText='8FE6C8', mintFill='4FC7A1', track='262E3A', cardDivider='262E3A',
    rowDivider='262E3A', textPrimary='ECF0F7', textSecondary='B3BDCD', cardPressed='1B222D',
    gradEnd='141A26',
)

def blend(fg, bg, alpha):
    f = hexrgb(fg); b = hexrgb(bg)
    return '#%02X%02X%02X' % tuple(round((f[i]*alpha + b[i]*(1-alpha))*255) for i in range(3))

pairs = [
    ('onSurface/surface', 'ECF0F7', '0A0D13'),
    ('onSurface/s1', 'ECF0F7', '161C26'),
    ('onSurface/s2', 'ECF0F7', '1E2530'),
    ('onSurface/s3', 'ECF0F7', '28303D'),
    ('onSurface/lowest', 'ECF0F7', '161C26'),
    ('onSurface/container', 'ECF0F7', '232A36'),
    ('onSurface/high', 'ECF0F7', '2C3542'),
    ('onSurface/highest', 'ECF0F7', '343E4D'),
    ('onSurfaceVariant/surface', 'B3BDCD', '0A0D13'),
    ('onSurfaceVariant/s1', 'B3BDCD', '161C26'),
    ('onSurfaceVariant/s2', 'B3BDCD', '1E2530'),
    ('onSurfaceVariant/s3', 'B3BDCD', '28303D'),
    ('onSurfaceVariant/high', 'B3BDCD', '2C3542'),
    ('onSurfaceVariant/highest', 'B3BDCD', '343E4D'),
    ('outline/surface', '6E7A91', '0A0D13'),
    ('outline/s1', '6E7A91', '161C26'),
    ('outline/s2', '6E7A91', '1E2530'),
    ('outline/s3', '6E7A91', '28303D'),
    ('outline/highest', '6E7A91', '343E4D'),
    ('primary/surface', '8AB0FF', '0A0D13'),
    ('primary/s1', '8AB0FF', '161C26'),
    ('primary/s2', '8AB0FF', '1E2530'),
    ('primary/s3', '8AB0FF', '28303D'),
    ('primary/highest', '8AB0FF', '343E4D'),
    ('onPrimary/primary', '081430', '8AB0FF'),
    ('onPrimaryContainer/primaryContainer', 'DCE6FF', '182B5C'),
    ('onSecondary/secondary', '04231B', '4FC7A1'),
    ('onSecondaryContainer/secondaryContainer', '8FE6C8', '0F4A3C'),
    ('onTertiary/tertiary', '2B1700', 'E7B45A'),
    ('onTertiaryContainer/tertiaryContainer', 'FFE0A6', '5A3F00'),
    ('onError/error', '2B0605', 'FF8A80'),
    ('onErrorContainer/errorContainer', 'FFD4CE', '7A2620'),
    ('error/surface', 'FF8A80', '0A0D13'),
    ('error/s1', 'FF8A80', '161C26'),
    ('secondary/surface', '4FC7A1', '0A0D13'),
    ('tertiary/surface', 'E7B45A', '0A0D13'),
    ('onInverseSurface/inverseSurface', '0C1119', 'ECF0F7'),
    ('onPrimaryFixed/primaryFixed', 'D8E2FF', '1E3A8A'),
    ('inversePrimary/inverseSurface', '1E4FD8', 'ECF0F7'),
    ('onSurfaceVariant/tint', 'B3BDCD', '17233A'),
    ('onSurfaceVariant/tintPressed', 'B3BDCD', '1E2C46'),
    ('onSurfaceVariant/tintDisabled', 'B3BDCD', '232A36'),
    ('textPrimary/deckCanvas', 'ECF0F7', '0A0D13'),
    ('textSecondary/deckCanvas', 'B3BDCD', '0A0D13'),
    ('textSecondary/deckSurface', 'B3BDCD', '161C26'),
    ('deckPrimary/deckCanvas', '8AB0FF', '0A0D13'),
    ('deckOnPrimary/deckPrimary', '081430', '8AB0FF'),
    ('textPrimary/tint', 'ECF0F7', '17233A'),
    ('mintText/mintSurface', '8FE6C8', '0F4A3C'),
    ('mintFill/track', '4FC7A1', '262E3A'),
    ('mintFill/deckSurface', '4FC7A1', '161C26'),
    ('onSurfaceVariant/onDeckSurface', 'B3BDCD', '161C26'),
    ('outlineVariant/surface', '262E3A', '0A0D13'),
    ('surfaceBright/s3', '28303D', '28303D'),
]
for name, fg, bg in pairs:
    print('%-42s %6.2f' % (name, ratio(C.get(fg, fg), C.get(bg, bg))))

print('\n-- rating surfaces --')
for role, base, fg, alpha in [
    ('again', '161C26', 'FF8A80', 0.08),
    ('hard', '161C26', 'ECF0F7', 0.05),
]:
    bg = blend(fg, base, alpha)
    print(role, bg, '%.2f' % ratio('#' + fg, bg))
print('good onPrimary/primary %.2f' % ratio(C['onPrimary'], C['primary']))
print('easy onSecondaryContainer/secondaryContainer %.2f' % ratio(C['onSecondaryContainer'], C['secondaryContainer']))

print('\n-- deck card pressed / canvas --')
print('cardPressed/canvas %.2f' % ratio(C['cardPressed'], C['deckCanvas']))
print('gradEnd/canvas %.2f' % ratio(C['gradEnd'], C['deckCanvas']))

print('\n-- session completion roles --')
print('errorContainer/onErrorContainer light? (dark) %.2f' % ratio(C['onErrorContainer'], C['errorContainer']))
print('tertiaryContainer vs deck canvas %.2f' % ratio(C['tertiaryContainer'], C['deckCanvas']))
print('onTertiaryContainer on tertiaryContainer %.2f' % ratio(C['onTertiaryContainer'], C['tertiaryContainer']))
print('secondaryContainer vs canvas %.2f' % ratio(C['secondaryContainer'], C['deckCanvas']))
