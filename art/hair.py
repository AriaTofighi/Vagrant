"""Dark hair that falls out of the hood and hides the eyes.

Game hair is layered cards: thin strips that carry a texture of many strands.
Wide cards set the shape, narrower ones break it up and stray hairs sit on top.
"""
import numpy as np
import bpy
from figure import skull, CROWN, HEAD
from sculpt import vec, unit, ease, egg, join, spline, Shape

# Columns of the strand sheet: (left, right) and how dense the strands are.
SHEET = [((0, .30), 150, .50), ((.31, .56), 105, .46), ((.57, .76), 58, .40), ((.77, .90), 20, .34), ((.91, 1.0), 6, .30)]


def strands(path, width=512, height=1024, seed=3):
    """Paint the strand sheet. Colour varies per hair and alpha tapers at the tips."""
    rng = np.random.default_rng(seed)
    color = np.zeros((height, width, 3), np.float32)
    alpha = np.zeros((height, width), np.float32)
    rows = np.arange(height)
    t = rows/(height-1)          # 0 at the root
    xs = np.arange(width)[None,:]
    for (left, right), count, spread in SHEET:
        a, b = left*width+3, right*width-3
        order = rng.permutation(count)
        for n, i in enumerate(order):
            root = a+(b-a)*(.06+.88*(i+rng.uniform(0,1))/count)
            # Hairs lean together into a few tips.
            tips = max(1, int(count**.5*.6))
            tip = a+(b-a)*(.12+.76*(np.floor((i/count)*tips)+.5+rng.normal(0,.22))/tips)
            lean = ease(t, .25, 1)**1.3*spread*1.5
            x = root*(1-lean)+tip*lean+rng.uniform(.4,2.2)*np.sin(t*rng.uniform(4,10)+rng.uniform(0,6))
            end = rng.uniform(.70, .995) if n > count*.2 else rng.uniform(.45,.8)
            thick = rng.uniform(.75, 1.55)*np.sqrt(np.clip((end-t)/.35, 0, 1))
            cover = np.clip(thick[:,None]+.5-np.abs(xs-x[:,None]), 0, 1)*(t < end)[:,None]
            depth = .45+.55*n/count
            shade = depth*rng.uniform(.72,1.25)*(.55+.45*ease(t, 0, .35)+.30*ease(t, .55, 1))
            warm = np.array([1.0, rng.uniform(.80,.88), rng.uniform(.62,.74)])
            color += cover[...,None]*(shade[:,None,None]*warm-color)
            alpha = np.maximum(alpha, cover)
    # Fill the gaps with nearby colour so mipmaps do not darken the edges.
    fill = np.array([.62,.52,.43])
    color = np.where(alpha[...,None] > .02, color, fill*(.55+.45*ease(t, 0, .35)[:,None,None]))
    image = bpy.data.images.new('Hair strands', width, height, alpha=True)
    image.alpha_mode = 'STRAIGHT'
    data = np.concatenate([np.clip(color*.62, 0, 1), alpha[...,None]], axis=2)[::-1]
    image.pixels.foreach_set(data.astype(np.float32).ravel())
    image.filepath_raw = str(path)
    image.file_format = 'PNG'
    image.save()
    return image


def at(x, y, z):
    return (vec(x,y,z)-CROWN)*HEAD+CROWN


def head(p):
    """A smooth form that stands clear of the nose, so the fringe hangs like a curtain."""
    d = skull(p)
    return join(d, egg(p, at(0,.056,1.640), vec(.062,.066,.080)*HEAD), .03)


def push(points, gap):
    p = points.copy()
    for _ in range(5):
        d = head(p)
        e = 1e-3
        g = np.stack([head(p+a)-d for a in np.eye(3)*e], axis=1)
        p += unit(g)*np.maximum(gap-d, 0)[:,None]
    return p


def card(path, width, twist, column, flip):
    """A strip, bowed across its width, with UVs into one column of the sheet."""
    m, across = len(path), 4
    t = np.linspace(0, 1, m)
    tangent = unit(np.gradient(path, axis=0))
    out = unit(path-at(0,.004,1.655))
    out = unit(out-tangent*np.einsum('ij,ij->i', out, tangent)[:,None])
    side = np.cross(tangent, out)
    a = twist*(t-.2)
    side, out = (np.cos(a)[:,None]*side+np.sin(a)[:,None]*out, np.cos(a)[:,None]*out-np.sin(a)[:,None]*side)
    u = np.linspace(-1, 1, across)
    w = width*(.80+.20*ease(t, 0, .3))
    v = path[:,None]+(w[:,None]*u)[...,None]*side[:,None]-(w[:,None]*.30*u*u)[...,None]*out[:,None]
    left, right = SHEET[column][0]
    uv = np.stack(np.broadcast_arrays(left+(right-left)*(.5+.5*u*(1 if flip else -1))[None,:], .99-.98*t[:,None]), axis=2)
    faces = [(j*across+i, j*across+i+1, (j+1)*across+i+1, (j+1)*across+i) for j in range(m-1) for i in range(across-1)]
    s = Shape(v.reshape(-1,3), faces, 'Hair')
    # Light the whole fringe as one soft form instead of separate flat strips.
    soft = unit(v.reshape(-1,3)-at(0,-.01,1.650))
    s.normal = unit(.72*soft+.28*np.repeat(out, across, axis=0))
    s.uv = uv.reshape(-1,2)
    return s


def gather(cards):
    out = Shape(np.vstack([c.v for c in cards]), [], None)
    base = 0
    for c in cards:
        out.f += [tuple(i+base for i in f) for f in c.f]
        out.mats += c.mats
        base += len(c.v)
    out.uv = np.vstack([c.uv for c in cards])
    out.normal = np.vstack([c.normal for c in cards])
    return out


def hair(seed=11):
    rng = np.random.default_rng(seed)
    cards = []
    # Count, half width, gap to the face, wave, raggedness, sheet columns.
    layers = ((13, .0185, .0020, .0020, .006, (0,)), (17, .0165, .0050, .0035, .011, (0,1)),
              (22, .0130, .0085, .0060, .016, (1,2)), (22, .0100, .0120, .0085, .022, (2,3)), (18, .0080, .0155, .0120, .028, (3,4)))
    for count, width, gap, wave, ragged, columns in layers:
        for i in range(count):
            u = (i+rng.uniform(.1,.9))/count*2-1
            # The hair parts off-centre and sweeps across the brow.
            part = .22
            sweep = .024*np.sign(u-part)*min(1, abs(u-part)*2.2)
            root = at(.060*u*.9+.006, .052-.034*u*u+rng.uniform(-.014,.014), 1.772-.026*u*u)
            bottom = 1.622-.022*abs(u-part)-.030*max(0, abs(u)-.6)/.4+.013*np.sin(u*6.5+1.1)+rng.normal(0, ragged)
            end = at(np.clip(.066*u+sweep*.55, -.086, .086)+rng.normal(0,.004), .124-.070*u*u, np.clip(bottom, 1.560, 1.646))
            brow = at(.070*u+sweep*.10, .104-.058*u*u, 1.732-.012*u*u)
            mid = at(.074*u+sweep*.35, .122-.066*u*u, 1.680)
            path = spline([root, brow, mid, end], 14)
            t = np.linspace(0, 1, 14)
            phase, rate = rng.uniform(0, 6.28), rng.uniform(3, 6)
            path[:,0] += wave*np.sin(phase+t*rate)*ease(t, .1, .8)
            path[:,1] += .7*wave*np.cos(phase*1.7+t*rate)*ease(t, .2, 1)
            path = push(path, gap*(.8+.2*np.sin(phase)))
            cards.append(card(path, width*rng.uniform(.8,1.15), rng.normal(0,.35), int(rng.choice(columns)), rng.random() < .5))
    # Hair down both sides, in front of the ears.
    for s in (-1,1):
        for i in range(12):
            y = .070-.0075*i+rng.normal(0,.003)
            root = at(s*.050, y-.012, 1.758)
            path = spline([root, at(s*.084,y,1.712), at(s*.086,y+.004,1.655), at(s*(.077+rng.normal(0,.004)), y+.012, 1.592+rng.normal(0,.020))], 14)
            t = np.linspace(0, 1, 14)
            path[:,0] += .005*np.sin(t*5+rng.uniform(0,6))*t
            cards.append(card(push(path, .003+.004*(i%3)), .0125*rng.uniform(.7,1.1), rng.normal(0,.3), int(rng.choice((0,1,2,3))), rng.random() < .5))
    return gather(cards)


def scalp():
    """A dark base under the cards, so no skin shows between them."""
    from sculpt import surface, clip, relax, largest
    s = surface(lambda p: head(p)-.0008, (-.10,-.10,1.60), (.10,.15,1.80), .005, 'Scalp')
    # Follow the hairline: high on the forehead, down past the temples.
    return relax(largest(clip(s, lambda p: at(0,0,1.700)[2]-.022*ease(.045-p[:,1], 0, .05)-p[:,2])), 2)
