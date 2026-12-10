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

dark = dict(
    surface='0A0D13', lowest='161C26', low='1E2530', container='232A36',
    high='2C3542', highest='343E4D', bright='28303D',
    primary='8AB0FF', secondary='4FC7A1', tertiary='E7B45A', error='FF8A80',
    onSurface='ECF0F7', onSurfaceVariant='B3BDCD',
)
for role in ['primary', 'secondary', 'tertiary', 'error']:
    for level in ['lowest', 'low', 'container', 'high', 'highest']:
        print('%-10s/%-8s %5.2f' % (role, level, ratio('#' + dark[role], '#' + dark[level])))
for level in ['lowest', 'low', 'container', 'high', 'highest']:
    print('onSurfaceVariant/%-7s %5.2f' % (level, ratio('#' + dark['onSurfaceVariant'], '#' + dark[level])))
print('outline/lowest %.2f' % ratio('#6E7A91', '#161C26'))
print('outline/low %.2f' % ratio('#6E7A91', '#1E2530'))
print('outline/bright %.2f' % ratio('#6E7A91', '#28303D'))
