"""Plain black lace-up work boots. Built for the right foot, then mirrored.

The ankle joint is the origin here. The sole sits 103 mm below it, where the
game's foot placement expects it.
"""
from functools import lru_cache
import numpy as np
from sculpt import (vec, unit, ease, ball, egg, cone, box, join, carve, surface, clip, relax, largest,
                    Shape, sweep, spline, resample, stitches)

FLOOR = -.103
TOE, HEEL = .190, -.082


def outline(y):
    """Inner and outer edge of the footprint, along the length of the foot."""
    at = [-.045, .0, .05, .10, .14, TOE]
    out = np.interp(y, at, [.0365, .037, .043, .0480, .0465, .0455])
    inn = np.interp(y, at, [.0350, .031, .032, .0385, .0400, .0395])
    # Round off the heel and the toe.
    toe = np.clip((y-TOE+.066)/.066, 0, 1)
    heel = np.clip((HEEL+.036-y)/.036, 0, 1)
    end = np.sqrt(np.clip(1-toe**2.3, 0, 1))*np.sqrt(np.clip(1-heel**2.2, 0, 1))
    shift = .006*toe**2
    return -inn*end-shift, out*end-shift


@lru_cache(1)
def sole_distance():
    """True distance to the outline, sampled every half millimetre."""
    a = (1-np.cos(np.linspace(0, np.pi, 90)))/2
    ys = HEEL+(TOE-HEEL)*a
    lo, hi = outline(ys)
    ring = np.concatenate([np.stack([hi, ys], axis=1), np.stack([lo, ys], axis=1)[::-1]])
    gx, gy = np.arange(-.07, .0751, .0005), np.arange(-.12, .2301, .0005)
    q = np.stack(np.meshgrid(gx, gy, indexing='ij'), axis=2).reshape(-1,2)
    best = np.full(len(q), np.inf)
    for p, r in zip(ring, np.roll(ring, -1, axis=0)):
        d = r-p
        if d@d < 1e-14:
            continue
        t = np.clip((q-p)@d/(d@d), 0, 1)
        best = np.minimum(best, np.linalg.norm(q-p-t[:,None]*d, axis=1))
    lo, hi = outline(q[:,1])
    inside = (q[:,0] > lo) & (q[:,0] < hi) & (q[:,1] > HEEL) & (q[:,1] < TOE)
    return np.where(inside, -best, best).reshape(len(gx), len(gy))


def footprint(p, grow=0.0):
    grid = sole_distance()
    x = np.clip((p[:,0]+.07)/.0005, 0, grid.shape[0]-1.001)
    y = np.clip((p[:,1]+.12)/.0005, 0, grid.shape[1]-1.001)
    i, j = x.astype(int), y.astype(int)
    a, b = x-i, y-j
    return (grid[i,j]*(1-a)+grid[i+1,j]*a)*(1-b)+(grid[i,j+1]*(1-a)+grid[i+1,j+1]*a)*b-grow


def upper(p):
    """The leather: a rounded toe box, the instep and a shaft up to the calf."""
    # Ridge height of the foot from heel to toe.
    crest = np.interp(p[:,1], [-.09,-.065,-.03,.0,.03,.06,.09,.125,.155,.175,.186,.19], [-.075,-.050,-.030,-.016,-.012,-.022,-.036,-.0445,-.0475,-.056,-.069,-.080])
    lo, hi = outline(p[:,1])
    mid, half = (lo+hi)/2, (hi-lo)/2
    h = np.clip((p[:,2]-(FLOOR+.020))/np.maximum(crest-FLOOR-.020, .01), 0, 2)
    reach = half*np.sqrt(np.clip(1-h**2.4, 0, 1))+.001
    foot = np.maximum(np.abs(p[:,0]-mid)-reach, p[:,2]-crest)*.7
    foot = np.maximum(foot, np.maximum(p[:,1]-TOE+.003, HEEL+.003-p[:,1]))
    foot = np.maximum(foot, FLOOR+.018-p[:,2])
    k = vec(1,.88,1)
    shaft = cone(p*k, vec(0,-.020,-.040)*k, vec(0,-.008,.118)*k, .0335, .0450)
    shaft = np.maximum(shaft, p[:,2]-.090)
    heel = egg(p, vec(0,-.040,-.060), vec(.0325,.0410,.042))
    d = join(join(foot, heel, .016), shaft, .034)
    # Tuck the leather in where it meets the sole.
    return np.maximum(d, footprint(p, .0005+.020*ease(p[:,2], FLOOR+.035, FLOOR+.115))*.8)


def panels(p):
    """The upper with its overlays: toe cap, heel counter and eyelet facings."""
    d = upper(p)
    edge = .0016
    cap = .118-.35*p[:,0]**2/.048-p[:,1]
    counter = p[:,1]+.030-.30*np.clip(p[:,2]+.03, 0, .06)
    counter = np.maximum(counter, p[:,2]-.004)
    face = np.maximum(.0165+.004*ease(-p[:,2], -.10, .03)-np.abs(p[:,0]), np.abs(p[:,0])-.0385)
    front = p[:,1]-np.interp(p[:,2], [-.06,-.02,.02,.10], [.028,.008,.0,-.002])
    face = np.maximum(np.maximum(face, -front), -.040-p[:,2])
    collar = .072-p[:,2]
    for zone in (cap, counter, face, collar):
        d = np.minimum(d, np.maximum(d-edge, zone*.6))
    # The gap over the tongue.
    slot = np.maximum(np.abs(p[:,0])-.0155, -(p[:,1]-np.interp(p[:,2], [-.05,.0,.1], [.035,.006,.002])))
    slot = np.maximum(slot, -.036-p[:,2])
    return np.maximum(d, -np.maximum(slot, -(d+.0035)))


def sole(p):
    d = np.maximum(footprint(p, .0045), np.abs(p[:,2]-(FLOOR+.0165))-.0085)
    # A stacked heel and a lugged forefoot, with a raised arch between them.
    low = np.maximum(footprint(p, .003), np.maximum(FLOOR-p[:,2], p[:,2]-(FLOOR+.012)))
    gap = np.maximum(np.abs(p[:,1]+.002)-.021, p[:,2]-(FLOOR+.0095))
    low = np.maximum(low, -gap)
    lugs = np.minimum(np.abs((p[:,1]+.5) % .0165-.00825)-.0024, np.abs(p[:,0])-.0022)
    low = np.maximum(low, -np.maximum(lugs, p[:,2]-(FLOOR+.0062)))
    # Side notches.
    d = np.maximum(d, -np.maximum(np.abs((p[:,1]+.5) % .009-.0045)-.0009,
                                  np.maximum(-footprint(p, .0030), np.abs(p[:,2]-(FLOOR+.0140))-.0036)))
    d = np.minimum(d, low)
    # The toe springs up slightly at the tip.
    return d


def tongue(p):
    c = np.interp(p[:,2], [-.05,-.02,.02,.06,.128], [.044,.021,.0195,.024,.034])
    d = np.maximum(np.abs(p[:,1]-c-.6*np.abs(p[:,0])**2/-.03)-.0030, np.abs(p[:,0])-.0245)
    return np.maximum(d, np.maximum(-.045-p[:,2], p[:,2]-.104))*.7


def front_at(z):
    """How far forward the leather sits at a height on the shaft."""
    ys = np.linspace(-.02, .16, 361)
    p = np.stack([np.full_like(ys, .026), ys, np.full_like(ys, z)], axis=1)
    inside = np.flatnonzero(panels(p) < 0)
    return ys[inside[-1]] if len(inside) else 0


def boot():
    out = Shape(np.zeros((0,3)), [])
    lo, hi = (-.062,-.105,FLOOR-.004), (.066,.205,.125)
    skin = relax(largest(surface(panels, lo, hi, .0022, 'Leather')), 1)
    # Open the top of the shaft.
    skin = clip(skin, lambda p: p[:,2]-.0885)
    # Creases where the toes bend and around the ankle.
    from clothes import creases
    bends = [[(-.046,y-.014,-.074), (-.026,y-.003,-.046), (.004,y+.004,-.036), (.030,y-.002,-.046), (.048,y-.016,-.074)]
             for y in (.072, .088, .103)]
    ankle = [[(s*.018,.030,z+.008), (s*.036,.004,z), (s*.038,-.030,z+.004)] for s in (-1,1) for z in (-.012,.012,.036)]
    skin = creases(creases(skin, bends, .0040, -.0022), ankle, .0060, -.0024)
    out.add(skin)
    out.add(relax(surface(tongue, (-.03,-.03,-.055), (.03,.09,.135), .0024, 'Leather'), 1))
    out.add(largest(surface(sole, (-.06,-.10,FLOOR-.003), (.065,.205,FLOOR+.030), .0019, 'Rubber')))
    # Padded collar.
    ring = [i for i in skin.loops()[0]]
    path = resample(skin.v[ring], .006, closed=True)
    out.add(sweep(path-vec(0,0,.003), .0046, 'Leather', 10, closed=True))
    # Welt stitching around the top of the sole.
    ys = HEEL+(TOE-HEEL)*(1-np.cos(np.linspace(0, np.pi, 120)))/2
    lo_, hi_ = outline(ys)
    welt = np.concatenate([np.stack([hi_, ys], axis=1), np.stack([lo_, ys], axis=1)[::-1]])
    out_ = unit(welt-vec(.003,0)-np.stack([np.zeros(240), np.clip(welt[:,1], HEEL+.04, TOE-.05)], axis=1))
    welt = np.concatenate([welt+out_*.0020, np.full((240,1), FLOOR+.0255)], axis=1)
    out.add(stitches(welt, np.tile(vec(0,0,1), (240,1)), 'Dark thread', .0036, .0024, .0008))
    out.add(laces())
    return out


def laces():
    out = Shape(np.zeros((0,3)), [])
    # Space the rows evenly along the curve of the instep.
    zs = np.linspace(-.030, .060, 40)
    rows = resample(np.array([(0, front_at(z), z) for z in zs]), .0188)
    eyes = []
    for z in rows[:,2]:
        y = front_at(z)
        eyes.append([vec(s*(.0225), y+.0045, z) for s in (-1,1)])
    n = unit(vec(0,.92,.40))
    for i, pair in enumerate(eyes):
        for s, e in zip((-1,1), pair):
            a = np.linspace(0, 2*np.pi, 13)[:-1]
            side, up = vec(1,0,0), unit(np.cross(n, vec(1,0,0)))
            ring = e+np.cos(a)[:,None]*side*.0034+np.sin(a)[:,None]*up*.0034-n*.0010
            out.add(sweep(ring, .0011, 'Eyelet', 6, closed=True))
    def cord(points, r=.0019, n_=34):
        return sweep(spline(points, n_), r, 'Lace', 7)
    # A straight first bar, then crossed rows.
    l, r = eyes[0]
    out.add(cord([l-n*.003, l+n*.0020, (l+r)/2+n*.0036, r+n*.0020, r-n*.003], n_=16))
    for i, (a, b) in enumerate(zip(eyes, eyes[1:])):
        for s in (0,1):
            p, q = a[s], b[1-s]
            over = .0052 if s else .0026
            out.add(cord([p-n*.003, p+n*.0022, (p+q)/2+n*over, q+n*.0022, q-n*.003], n_=16))
    # The bow, with loops that droop and two loose ends.
    top = (eyes[-1][0]+eyes[-1][1])/2+vec(0,.007,-.002)
    for s in (0,1):
        out.add(cord([eyes[-1][s]-n*.002, eyes[-1][s]+n*.002, top], n_=10))
    out.add(relax(surface(lambda p: egg(p, top, vec(.0052,.0042,.0044)), top-.009, top+.009, .0014, 'Lace'), 1))
    for s, droop in ((-1,.000), (1,.004)):
        out.add(cord([top, top+vec(s*.012,.008,.006), top+vec(s*.029,.008,-.004-droop), top+vec(s*.034,.004,-.018-droop),
                      top+vec(s*.022,.007,-.016), top+vec(s*.008,.006,-.004), top], n_=34))
        end = [top, top+vec(s*.007,.007,-.010), top+vec(s*.016,.009,-.028), top+vec(s*.017,.013,-.047-droop)]
        out.add(cord(end, n_=20))
        out.add(sweep([end[-1], end[-1]+vec(s*.0005,.001,-.009)], .0021, 'Eyelet', 7))
    return out
