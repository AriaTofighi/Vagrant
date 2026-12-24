"""Finish the player's clothes, weight them to the skeleton and join the model."""
import numpy as np
import bpy
from mathutils import Matrix
import boots
import clothes
import figure
import hair as locks
from clothes import along, garment, HEM, QUILT, level, pants_form
from figure import JOINTS, UPPER, LOWER, HIP, DOWN
from sculpt import (vec, unit, ease, arc, box, Shape, Noise, Pattern, settle, sweep, spline, resample, smooth_path, stitches,
                    modify, slim, cached)
from surfaces import material, palette

TILE = .08      # One repeat of the fabric textures, in metres.
FINE = {'Nylon': 34000, 'Canvas': 38000, 'Sleeve': 13000, 'Hood': 17000, 'Boot': 17000, 'Hand': 7000, 'Head': 7000}

MATERIALS = [
    ('Nylon', '0d0d0f', 0, .72), ('Hoodie', '323235', 0, .97), ('Rib knit', '2f2f32', 0, .97), ('Canvas', '2c2a27', 0, .94),
    ('Leather', '131211', 0, .62), ('Rubber', '141414', 0, .9), ('Lace', '1d1d1f', 0, .95), ('Thread', '47443d', 0, .92),
    ('Dark thread', '1e1e20', 0, .92), ('Eyelet', '3a3b3e', .75, .48), ('Zip', '46474b', .8, .45),
    ('Skin', 'b88d74', 0, .58), ('Nails', 'c39d88', 0, .42), ('Scalp', '1c1815', 0, .85), ('Hair', '483e38', 0, .58)]


class Part:
    """A finished piece with its weights, texture coordinates and tint."""
    def __init__(self, shape, weights, uv=None, tint=None, crease=50):
        self.shape, self.weights = shape, weights
        self.uv, self.crease = uv, crease
        self.tint = np.ones((len(shape.v),3)) if tint is None else tint.copy()
        # Threads lie in their own shade, so lift them back to their true colour.
        for f, m in zip(shape.f, shape.mats):
            if 'hread' in m:
                self.tint[list(f)] = 1.5


# Skin weights. Each helper joint turns half as far as the joint it eases.
def hats(t, knots):
    """Blend from bone to bone along a line of (position, name)."""
    at = [k for k, _ in knots]
    out = {}
    for i, (_, name) in enumerate(knots):
        value = np.interp(t, at, np.eye(len(at))[i])
        value = value*value*(3-2*value)
        out[name] = out.get(name, 0)+value
    return out


def mix(a, b, t):
    out = {k: v*(1-t) for k, v in a.items()}
    for k, v in b.items():
        out[k] = out.get(k, 0)+v*t
    return out


def side(s):
    return 'L' if s < 0 else 'R'


def trunk(p):
    w = hats(p[:,2], [(.930,'Belt'), (1.050,'Spine'), (1.210,'Torso')])
    for s in (-1,1):
        x = p[:,0]*s
        w = mix(w, {'Clavicle'+side(s): 1.0}, .55*ease(x, .080, .185)*ease(p[:,2], 1.25, 1.41))
    return mix(w, {'Neck': 1.0}, .30*ease(p[:,2], 1.480, 1.550))


def cowl(p):
    return hats(p[:,2], [(1.465,'Torso'), (1.545,'Neck'), (1.625,'Helmet')])


def limb(p, s):
    j, k = JOINTS[s], side(s)
    t, _ = along(p, [j['shoulder'], j['elbow'], j['wrist']])
    w = hats(t, [(-.075,'Clavicle'+k), (.0,'Shoulder'+k), (.085,'Arm'+k), (UPPER-.085,'Arm'+k), (UPPER,'Elbow'+k), (UPPER+.085,'Forearm'+k)])
    # The gusset under the arm is sewn to the body, so it stays under the vest.
    gusset = ease(.182-p[:,0]*s, 0, .045)
    # Lower down, cloth that lies on the ribs stays there when the arm lifts.
    ribs = ease(figure.arm(p, s)-figure.torso(p), -.022, .022)*ease(1.375-p[:,2], 0, .05)
    gusset = np.maximum(gusset, ribs)*(t < UPPER)
    return mix(w, trunk(p), gusset)


def legs(p):
    both = []
    for s in (-1,1):
        j, k = JOINTS[s], side(s)
        t, _ = along(p, [j['hip'], j['knee'], j['ankle']])
        both.append(hats(t, [(-.085,'Belt'), (.005,'Hip'+k), (.115,'Thigh'+k), (.415-.095,'Thigh'+k), (.415,'Knee'+k), (.415+.095,'Shin'+k)]))
    return mix(both[0], both[1], ease(p[:,0], -.022, .022))


def shoe(p, s):
    j, k = JOINTS[s], side(s)
    q = p-j['ankle']
    w = mix({'Boot'+k: 1.0}, {'Toe'+k: 1.0}, ease(q[:,1], .080, .146)*ease(-q[:,2], .020, .040))
    return mix(w, {'Shin'+k: 1.0}, .88*ease(q[:,2], .002, .085))


# Texture coordinates and tint.
def boxed(shape):
    """One UV per polygon corner, projected on the dominant axis."""
    out = []
    for f in shape.f:
        p = shape.v[list(f)]
        n = np.abs(np.cross(p[1]-p[0], p[2]-p[0]))
        a = n.argmax()
        out.append(p[:,((a+1)%3, (a+2)%3)]/TILE if a != 0 else p[:,(1,2)]/TILE)
    return out


def tube_uv(shape, points, radius):
    """Run the weave along a limb instead of across it."""
    t, off = along(shape.v, points)
    axis = unit(points[-1]-points[0])
    x = unit(np.cross(axis, vec(0,1,.2)))
    y = np.cross(axis, x)
    a = np.arctan2(off@y, off@x)
    out = []
    for f in shape.f:
        turnaround = a[list(f)]
        turnaround = np.where(turnaround-turnaround[0] > np.pi, turnaround-2*np.pi, turnaround)
        turnaround = np.where(turnaround-turnaround[0] < -np.pi, turnaround+2*np.pi, turnaround)
        out.append(np.stack([turnaround*radius, t[list(f)]], axis=1)/TILE)
    return out


def ridges(shape, reach=3):
    """Signed curvature: positive where a fold stands out and catches wear."""
    n = shape.normals()
    pairs = np.array(list(shape.edges()))
    a, b = np.concatenate([pairs[:,0], pairs[:,1]]), np.concatenate([pairs[:,1], pairs[:,0]])
    size = np.maximum(np.bincount(a, minlength=len(n)), 1)
    def around(x):
        total = np.zeros_like(x)
        np.add.at(total, a, x[b])
        return total/size.reshape(-1, *[1]*(x.ndim-1))
    step = np.linalg.norm(shape.v[a]-shape.v[b], axis=1).mean()
    curve = -np.einsum('ij,ij->i', around(shape.v)-shape.v, n)/step
    for _ in range(reach):
        curve = .5*curve+.5*around(curve)
    return np.clip(curve/(1.5*curve.std()+1e-9), -1.6, 1.6)


def tones(value, warm=0.0):
    return np.stack([value*(1+warm), value, value*(1-warm)], axis=1)


SPLOTCH, FLECK, GRIME = Noise(5, .16), Noise(8, .035), Noise(21, .09)


def finish(name, budget):
    """Smooth a simulated garment and spend its triangles where it folds."""
    flat, worn = garment(name)
    fine = modify(worn, ('SUBSURF', {'levels': 2, 'render_levels': 2}))
    fine = slim(fine, budget)
    pattern = Pattern(flat, worn)
    pattern.fine = fine.tree()
    return pattern, worn, fine


def edging(worn, r, mat, skip=lambda p: False):
    """Turned-over hems along the open edges."""
    out = []
    for loop in worn.loops():
        p = worn.v[loop]
        if len(loop) < 12 or skip(p):
            continue
        path = smooth_path(p, 2, closed=True)
        path = resample(path, .0065, closed=True)
        out.append(sweep(path, r, mat, 8, closed=True))
    return out


def seam(pattern, points, mat, lift=.0001, step=.004, double=0.0, **kw):
    """Stitches along a line drawn on the flat garment, sunk into the finished one."""
    p, n = pattern.place(resample(points, step))
    p = smooth_path(p, 1)
    rows = [p]
    if double:
        across = unit(np.cross(unit(np.gradient(p, axis=0)), n))
        rows = [p-across*double/2, p+across*double/2]
    return [stitches(*settle(r, pattern.fine, lift), mat, **kw) for r in rows]


def merged(parts):
    out = Shape(np.zeros((0,3)), [])
    for p in parts:
        if len(p.v):
            out.add(p)
    return out


def ribbed(path, radius, ribs, depth, mat, rows, lip=.002):
    """A knitted band with raised ribs, rolled in at both ends."""
    n = ribs*2
    path = spline(path, rows)
    tangent = unit(np.gradient(path, axis=0))
    x = unit(np.cross(tangent[0], vec(0,1,.3)))
    v, f = [], []
    r = np.broadcast_to(np.asarray(radius), (rows,)) if np.ndim(radius) else np.full(rows, radius)
    for j in range(rows):
        side_ = unit(x-tangent[j]*(x@tangent[j]))
        up = np.cross(tangent[j], side_)
        end = min(j, rows-1-j)
        size = r[j]-(lip if end == 0 else 0)
        for i in range(n):
            a = 2*np.pi*i/n
            v.append(path[j]+(size+(depth if i%2 else 0)*(end > 0))*(np.cos(a)*side_+np.sin(a)*up))
    for j in range(rows-1):
        for i in range(n):
            k = (i+1)%n
            f.append((j*n+i, j*n+k, (j+1)*n+k, (j+1)*n+i))
    return Shape(np.array(v), f, mat)


def vest_part():
    pattern, worn, fine = finish('vest', FINE['Nylon'])
    flat = pattern.flat
    trims = edging(worn, .0031, 'Nylon')
    for q in QUILT:
        # Walk around the body at one quilt level.
        band = np.abs(level(flat.v)-q) < .0045
        ring = flat.v[band]
        a = np.arctan2(ring[:,0], ring[:,1])
        order = np.argsort(a)
        ring, a = ring[order], a[order]
        gaps = np.flatnonzero(np.diff(a) > .16)
        for run in np.split(np.arange(len(ring)), gaps+1):
            if len(run) > 6:
                trims += seam(pattern, smooth_path(ring[run], 4), 'Dark thread')
    # Front zip: two tapes, teeth and a slider at the collar.
    top = flat.v[(np.abs(flat.v[:,0]) < .012) & (flat.v[:,1] > 0)][:,2].max()-.006
    zs = np.arange(.966, top, .004)
    line = np.stack([np.zeros_like(zs), np.full_like(zs, .14), zs], axis=1)
    p, n = pattern.place(line, .0025)
    p, n = smooth_path(p, 6), unit(smooth_path(n, 6))
    p[:,0], n[:,0] = 0, 0
    p[:,1] += .0025
    n = unit(n)
    for s in (-1,1):
        trims.append(sweep(p+vec(s*.0078,0,0)-n*.0008, .0052, 'Nylon', 8, up=n, flat=.36))
        trims += [stitches(p+vec(s*.0112,0,0)+n*.0013, n, 'Dark thread', .0040, .0028, .0006)]
    fine_line = resample(p, .0031)
    tangent = unit(np.gradient(fine_line, axis=0))
    ns = unit(np.stack([np.interp(np.linspace(0,1,len(fine_line)), np.linspace(0,1,len(n)), n[:,i]) for i in range(3)], axis=1))
    cube = np.array([[x,y,z] for x in (-1,1) for y in (-1,1) for z in (-1,1)], dtype=float)
    quads = [(0,1,3,2), (4,6,7,5), (0,4,5,1), (2,3,7,6), (0,2,6,4), (1,5,7,3)]
    v, f = [], []
    for i, (c, t, m) in enumerate(zip(fine_line, tangent, ns)):
        x = np.cross(t, m)
        s = 1 if i%2 else -1
        base = len(v)
        for q in cube:
            v.append(c+x*(s*.0011+q[0]*.0017)+m*(.0008+q[1]*.0011)+t*q[2]*.0009)
        f += [tuple(base+k for k in face) for face in quads]
    trims.append(Shape(np.array(v), f, 'Zip'))
    c, t, m = p[-6], unit(p[-5]-p[-7]), n[-6]
    slider = np.stack([np.cross(t, m), m, t], axis=1)
    from sculpt import surface
    def pull(q):
        d = box(q, vec(0,.0020,0), vec(.0042,.0022,.0062), .0014)
        tab = box(q, vec(0,.0052,-.017), vec(.0031,.0009,.0125), .0008)
        hole = box(q, vec(0,.0052,-.0255), vec(.0015,.003,.0022), .001)
        ring = np.abs(np.linalg.norm(q[:,1:]-vec(.0042,-.0040), axis=1)-.0026)-.0008
        ring = np.maximum(ring, np.abs(q[:,0])-.0010)
        return np.minimum(np.minimum(d, np.maximum(tab, -hole)), ring)
    trims.append(slim(surface(pull, (-.006,-.002,-.032), (.006,.009,.009), .0007, 'Zip').moved(slider, c+m*.001), 900))
    # Slanted welt pockets.
    for s in (-1,1):
        line = np.array([(s*.074,.13,1.092), (s*.086,.12,1.048), (s*.100,.10,1.004)])
        p, n = pattern.place(resample(line, .005), .0024)
        p, n = smooth_path(p, 4), unit(smooth_path(n, 4))
        trims.append(sweep(p, .0066, 'Nylon', 8, up=n, flat=.42))
        across = unit(np.cross(unit(np.gradient(p, axis=0)), n))
        for d in (-.0085,.0085):
            trims.append(stitches(p+across*d-n*.0004, n, 'Dark thread', .0036, .0024, .0006))
    shape = merged([fine]+trims)
    value = 1+.05*SPLOTCH(shape.v)+.03*FLECK(shape.v)
    value[:len(fine.v)] *= 1+.13*np.clip(ridges(fine, 4), -1, 1)
    return Part(shape, trunk(shape.v), boxed(shape), tones(value))


def hoodie_parts():
    parts = []
    lining = clothes.lining()
    parts.append(Part(lining, trunk(lining.v), boxed(lining), np.full((len(lining.v),3), .8)))
    for s in (-1,1):
        _, worn, fine = finish('sleeve'+side(s), FINE['Sleeve'])
        j = JOINTS[s]
        path = [j['shoulder'], j['elbow'], j['wrist']]
        end = j['elbow']+j['fore']*(LOWER-.030)
        cuff = ribbed([end-j['fore']*.018, end+j['fore']*.012, end+j['fore']*.042], np.array([.0345,.0355,.0350,.0340,.0335,.0330,.0325,.0322,.0318,.0310]),
                      46, .0013, 'Rib knit', 10)
        shape = merged([fine])
        value = 1+.05*SPLOTCH(shape.v+7)+.04*FLECK(shape.v)
        value *= 1+.09*np.clip(ridges(fine, 5), -1, 1)
        parts.append(Part(shape, limb(shape.v, s), tube_uv(shape, path, .052), tones(value)))
        parts.append(Part(cuff, {'Forearm'+side(s): np.ones(len(cuff.v))}, tube_uv(cuff, path, .036)))
    # Hood.
    pattern, worn, fine = finish('hood', FINE['Hood'])
    trims = []
    n = worn.normals()
    for loop in worn.loops():
        p = worn.v[loop]
        if p[:,2].max() > 1.6 and len(loop) > 20:
            edge = resample(smooth_path(p, 3, closed=True), .006, closed=True)
            trims.append(sweep(edge, .0052, 'Hoodie', 10, closed=True))
            # A casing for the drawstring, sewn behind the opening.
            centre = edge.mean(axis=0)
            back = edge+vec(0,-.019,0)+unit(edge-centre)*.004
            q, m = settle(np.vstack([back, back[:1]]), pattern.fine, .0001)
            trims.append(stitches(q, m, 'Dark thread'))
    # Two panel seams run from the brow over the crown to the nape.
    for x in (-.030,.030):
        line = [(x*.9,.10,1.79), (x,.04,1.80), (x,-.05,1.79), (x,-.13,1.72), (x,-.15,1.64), (x*.8,-.11,1.57)]
        trims += seam(pattern, spline(line, 40), 'Dark thread', double=.0056)
    shape = merged([fine]+trims)
    value = 1+.05*SPLOTCH(shape.v+3)+.04*FLECK(shape.v)
    value[:len(fine.v)] *= 1+.09*np.clip(ridges(fine, 5), -1, 1)
    parts.append(Part(shape, cowl(shape.v), boxed(shape), tones(value)))
    # Drawstrings hang over the collar. The left one sits lower.
    vest = Pattern(*garment('vest'))
    cords = []
    for s, drop in ((-1,.165), (1,.140)):
        hang = np.array([(s*.034,.16,1.485-t*drop) for t in np.linspace(0,1,9)])
        hang[:,0] += s*.006*np.sin(np.linspace(0,3,9))
        p, m = vest.place(hang, .0040)
        p, m = smooth_path(p, 3), unit(smooth_path(m, 3))
        start = np.array([(s*.024,.068,1.520), (s*.029,.088,1.508)])
        path = spline(np.vstack([start, p+m*.0010]), 40)
        cords.append(sweep(path, .0026, 'Lace', 8))
        d = unit(path[-1]-path[-3])
        cords.append(sweep([path[-1]-d*.002, path[-1]+d*.0005, path[-1]+d*.015, path[-1]+d*.0165], np.array([.0028,.0032,.0032,.0026]), 'Zip', 10))
    cords = merged(cords)
    w = mix(trunk(cords.v), {'Torso': 1.0}, .8)
    parts.append(Part(cords, w, boxed(cords)))
    # The ribbed waistband below the vest.
    n = 240
    angle = 2*np.pi*np.arange(n)/n
    v, f = [], []
    zs = [.985,.972,.955,.938,.926,.921,.924]
    grow = [.004,.008,.011,.011,.009,.005,-.004]
    for row, (z, g) in enumerate(zip(zs, grow)):
        low, high = np.full(n, .02), np.full(n, .30)
        d = np.stack([np.sin(angle), np.cos(angle), np.zeros(n)], axis=1)
        for _ in range(22):
            mid = (low+high)/2
            inside = clothes.pants_form(d*mid[:,None]+vec(0,0,z)) < 0
            low, high = np.where(inside, mid, low), np.where(inside, high, mid)
        # The top of the band stays under the vest.
        if z > .932:
            near, far = np.full(n, .02), np.full(n, .30)
            for _ in range(22):
                mid = (near+far)/2
                inside = clothes.vest_form(d*mid[:,None]+vec(0,0,z)) < 0
                near, far = np.where(inside, mid, near), np.where(inside, far, mid)
            low = np.minimum(low, near-g-.006*ease(z, .932, .955))
        rib = .0013*(np.arange(n)%2)*(0 < row < 5)
        v.append(d*(low+g+rib)[:,None]+vec(0,0,z))
    for row in range(len(zs)-1):
        for i in range(n):
            k = (i+1)%n
            f.append((row*n+i, (row+1)*n+i, (row+1)*n+k, row*n+k))
    band = Shape(np.vstack(v), f, 'Rib knit')
    parts.append(Part(band, mix({'Belt': np.ones(len(band.v))}, {'Spine': 1.0}, .25), boxed(band)))
    return parts


def pants_part():
    pattern, worn, fine = finish('pants', FINE['Canvas'])
    trims = edging(worn, .0030, 'Canvas', skip=lambda p: p[:,2].mean() > .5)
    knee = JOINTS[1]['knee'][2]
    for s in (-1,1):
        j = JOINTS[s]
        def on(z, x, y):
            """A point beside the leg axis at a height."""
            t = np.clip((j['hip'][2]-z)/(j['hip'][2]-j['ankle'][2]), 0, 1)
            axis = j['hip']*(1-t)+j['ankle']*t
            bow = j['knee'][1]*np.sin(np.pi*t)
            return vec(axis[0]+x, axis[1]*0+bow+y, z)
        # The outseam is double stitched from the pocket to the hem.
        trims += seam(pattern, [on(z, s*.10, -.004) for z in np.linspace(.94, HEM+.006, 60)], 'Thread', double=.0062)
        trims += seam(pattern, [on(z, -s*.09, -.004) for z in np.linspace(.78, HEM+.006, 50)], 'Thread')
        # The hem is turned up once.
        trims += seam(pattern, [on(HEM+.028+.010*np.cos(a), .09*np.sin(a), .09*np.cos(a)) for a in np.linspace(0, 2*np.pi, 60)], 'Thread')
        # Slanted front pocket and a back patch pocket.
        trims += seam(pattern, [(s*.092,.12,.945), (s*.118,.10,.900), (s*.150,.05,.856)], 'Thread', double=.0060)
        a = [(s*.040,-.14,.915), (s*.118,-.14,.922), (s*.114,-.14,.822), (s*.080,-.14,.803), (s*.046,-.14,.818), (s*.040,-.14,.915)]
        trims += seam(pattern, np.vstack([resample(np.array(a[i:i+2]), .02) for i in range(5)]), 'Thread', double=.0050)
        # Double-front knee panels.
        top, low, w = knee+.150, knee-.120, .050
        edge = [on(top, -w, .1), on(top, w, .1), on(low, w*.95, .1), on(low, -w*.95, .1), on(top, -w, .1)]
        trims += seam(pattern, np.vstack([resample(np.array(edge[i:i+2]), .02) for i in range(4)]), 'Thread', double=.0060)
    # Seat seam.
    trims += seam(pattern, [(0,-.14,z) for z in np.linspace(.95, .825, 14)], 'Thread', double=.0062)
    shape = merged([fine]+trims)
    p = shape.v
    m = len(fine.v)
    # Raise the sewn-on panels slightly.
    lift = np.zeros(m)
    n = fine.normals()
    for s in (-1,1):
        t = np.clip((.92-p[:m,2])/.80, 0, 1)
        x = p[:m,0]-(s*HIP*(1-t)+JOINTS[s]['ankle'][0]*t)
        panel = ease(.050-np.abs(x), 0, .004)*ease(knee+.150-p[:m,2], 0, .004)*ease(p[:m,2]-knee+.120, 0, .004)*(n[:,1] > .15)
        pocket = ease(p[:m,0]*s-.042, 0, .004)*ease(.116-p[:m,0]*s, 0, .004)*ease(p[:m,2]-.812, 0, .004)*ease(.918-p[:m,2], 0, .003)*(n[:,1] < -.2)
        lift = np.maximum(lift, np.maximum(panel*(p[:m,0]*s > 0), pocket))
    fine.v = fine.v+n*(.0015*lift)[:,None]
    shape.v[:m] = fine.v
    # Fading on the thighs, knees and raised folds. Dust works up from the hem.
    fold = np.clip(ridges(fine, 4), -1, 1)
    front = ease(n[:,1], -.1, .8)
    fade = .20*front*np.exp(-((p[:m,2]-.70)/.11)**2)+.30*front*np.exp(-((p[:m,2]-knee)/.065)**2)
    fade += .16*ease(-n[:,1], .2, .9)*np.exp(-((p[:m,2]-.86)/.05)**2)
    value = 1+.07*SPLOTCH(p)+.05*FLECK(p)
    value[:m] *= 1+fade*(1+.35*FLECK(p[:m]*1.7))+.17*fold
    dust = ease(HEM+.17-p[:,2], 0, .17)*np.clip(.55+.45*GRIME(p), 0, 1)
    tint = tones(value)
    tint = tint*(1+dust[:,None]*vec(.42,.34,.22))
    w = legs(p)
    left, right = (tube_uv(shape, [JOINTS[s]['hip'], JOINTS[s]['knee'], JOINTS[s]['ankle']], .080) for s in (-1,1))
    centre = np.array([shape.v[list(f)][:,0].mean() for f in shape.f])
    uv = [a if c < 0 else b for a, b, c in zip(left, right, centre)]
    return Part(shape, w, uv, tint)


def boot_parts():
    raw = cached('boot', boots.boot)
    groups = {}
    for f, m in zip(raw.f, raw.mats):
        groups.setdefault(m, []).append(f)
    done = Shape(np.zeros((0,3)), [])
    for m, faces in groups.items():
        used = sorted({i for f in faces for i in f})
        index = {old: new for new, old in enumerate(used)}
        piece = Shape(raw.v[used], [tuple(index[i] for i in f) for f in faces], m)
        budget = {'Leather': 9000, 'Rubber': 5200}.get(m)
        done.add(slim(piece, budget) if budget else modify(piece, ('TRIANGULATE', {})))
    parts = []
    for s in (-1,1):
        shape = (done if s > 0 else done.mirrored()).moved(at=JOINTS[s]['ankle'])
        z = shape.v[:,2]-JOINTS[s]['ankle'][2]
        y = shape.v[:,1]-JOINTS[s]['ankle'][1]
        leather = np.zeros(len(shape.v), dtype=bool)
        for f, m in zip(shape.f, shape.mats):
            if m == 'Leather':
                leather[list(f)] = True
        value = 1+.08*SPLOTCH(shape.v)+.06*FLECK(shape.v)
        # Scuffs on the toe and heel.
        scuff = np.exp(-((y-.172)/.028)**2)+np.exp(-((y+.078)/.018)**2)*ease(-z, .03, .06)
        value += leather*scuff*np.clip(.35+.45*FLECK(shape.v*1.6+2), 0, 1)*.75
        value += leather*.18*np.clip(ridges(shape, 2), -1, 1)
        dust = ease(-z, .055, .100)*np.clip(.6+.5*GRIME(shape.v), 0, 1.2)
        tint = tones(np.maximum(value, .3))*(1+dust[:,None]*vec(.75,.62,.44))
        parts.append(Part(shape, shoe(shape.v, s), boxed(shape), tint, crease=38))
    return parts


def body_parts():
    parts = []
    raw = figure.hand_mesh()
    hand = merged([slim(Shape(raw.v, [f for f, m in zip(raw.f, raw.mats) if m == 'Skin'], 'Skin'), FINE['Hand'])])
    loose = Shape(raw.v, [f for f, m in zip(raw.f, raw.mats) if m == 'Nails'], 'Nails')
    keep = sorted({i for f in loose.f for i in f})
    index = {old: new for new, old in enumerate(keep)}
    hand.add(Shape(raw.v[keep], [tuple(index[i] for i in f) for f in loose.f], 'Nails'))
    red = np.zeros(len(hand.v))
    for root, lengths, radii, curl, spread in figure.FINGERS:
        _, points = figure.finger(hand.v, root, lengths, radii, curl, spread)
        for p in points:
            red = np.maximum(red, np.exp(-(np.linalg.norm(hand.v-p, axis=1)/.0115)**2))
    tint = np.stack([1+.03*red, 1-.13*red, 1-.15*red], axis=1)*(1+.05*FLECK(hand.v*2.2))[:,None]
    for s in (-1,1):
        shape = figure.hand_at(s, hand)
        parts.append(Part(shape, {'Glove'+side(s): np.ones(len(shape.v))}, boxed(shape), tint))
    face = slim(figure.head_mesh(), FINE['Head'])
    n = face.normals()
    q = (face.v-figure.CROWN)/figure.HEAD+figure.CROWN
    lips = np.exp(-(((q[:,2]-1.602)/.0085)**2+(q[:,0]/.021)**2+((q[:,1]-.115)/.016)**2))
    nose = np.exp(-(np.linalg.norm(q-vec(0,.124,1.636), axis=1)/.016)**2)
    # Stubble shades the jaw.
    beard = ease(1.628-q[:,2], 0, .02)*ease(q[:,1], .0, .05)*ease(q[:,2], 1.535, 1.56)*(1-lips)
    tint = np.stack([1-.16*lips-.22*beard, 1-.40*lips-.10*nose-.20*beard, 1-.36*lips-.10*nose-.13*beard], axis=1)
    tint *= (1+.05*FLECK(face.v*1.8))[:,None]
    parts.append(Part(face, cowl(face.v), boxed(face), tint))
    cap = locks.scalp()
    parts.append(Part(cap, {'Helmet': np.ones(len(cap.v))}, boxed(cap)))
    return parts


def hair_part():
    h = locks.hair()
    part = Part(h, {'Helmet': np.ones(len(h.v))}, [h.uv[list(f)] for f in h.f])
    part.normal = h.normal
    return part


def make(part, name):
    """Turn a part into a Blender object with weights, UVs and tint."""
    shape = part.shape
    mesh = shape.mesh(name)
    names = list(dict.fromkeys(shape.mats))
    for m in names:
        mesh.materials.append(palette[m])
    mesh.polygons.foreach_set('material_index', [names.index(m) for m in shape.mats])
    mesh.polygons.foreach_set('use_smooth', [True]*len(mesh.polygons))
    uv = mesh.uv_layers.new(name='Surface')
    uv.data.foreach_set('uv', np.concatenate([np.asarray(c) for c in part.uv]).astype(np.float32).ravel())
    tint = mesh.attributes.new('Tint', 'FLOAT_VECTOR', 'POINT')
    tint.data.foreach_set('vector', part.tint.astype(np.float32).ravel())
    ob = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(ob)
    if hasattr(part, 'normal'):
        mesh.normals_split_custom_set_from_vertices(part.normal.tolist())
    else:
        mesh.set_sharp_from_angle(angle=np.radians(part.crease))
    n = len(shape.v)
    bones = list(part.weights)
    table = np.stack([np.broadcast_to(np.asarray(part.weights[b], dtype=float), (n,)) for b in bones], axis=1).copy()
    # Four influences per vertex.
    if len(bones) > 4:
        table[table < np.sort(table, axis=1)[:,[-4]]] = 0
    table /= table.sum(axis=1, keepdims=True)
    for b, column in zip(bones, table.T):
        group = ob.vertex_groups.new(name=b)
        for i in np.flatnonzero(column > .004):
            group.add([int(i)], float(column[i]), 'REPLACE')
    return ob


# Rest pose of every joint: parent, position and the direction the limb points.
def skeleton():
    bones = {'Belt': (None, vec(0,0,.94), DOWN), 'Spine': ('Belt', vec(0,0,.94), DOWN), 'Torso': ('Spine', vec(0,0,1.15), DOWN),
             'Helmet': ('Torso', vec(0,0,1.54), DOWN), 'Neck': ('Torso', vec(0,0,1.54), DOWN)}
    for s in (-1,1):
        j, k = JOINTS[s], side(s)
        def half(a, b):
            return unit(unit(a)+unit(b))
        bones['Thigh'+k] = ('Belt', j['hip'], j['thigh'])
        bones['Shin'+k] = ('Thigh'+k, j['knee'], j['shin'])
        bones['Boot'+k] = ('Shin'+k, j['ankle'], DOWN)
        bones['Toe'+k] = ('Boot'+k, j['ankle']+vec(0,.113,-.054), DOWN)
        bones['Clavicle'+k] = ('Torso', vec(s*.106,0,1.39), DOWN)
        bones['Arm'+k] = ('Clavicle'+k, j['shoulder'], j['upper'])
        bones['Forearm'+k] = ('Arm'+k, j['elbow'], j['fore'])
        bones['Glove'+k] = ('Forearm'+k, j['wrist'], j['fore'])
        for name, parent, a, b in (('Shoulder','Clavicle','Clavicle','Arm'), ('Elbow','Arm','Arm','Forearm'),
                                   ('Hip','Belt','Belt','Thigh'), ('Knee','Thigh','Thigh','Shin')):
            up = parent if parent == 'Belt' else parent+k
            first = bones[a if a == 'Belt' else a+k]
            second = bones[b+k]
            bones[name+k] = (up, second[1], None, first[2], second[2])
    return bones


def rest(entry):
    """Rest rotation. Helpers sit halfway between their two joints."""
    if entry[2] is not None:
        return Matrix(arc(DOWN, entry[2]).tolist()).to_quaternion()
    a, b = (Matrix(arc(DOWN, d).tolist()).to_quaternion() for d in entry[3:5])
    return a.slerp(b, .5)


def rig(body, name='Suit'):
    bones = skeleton()
    arm = bpy.data.armatures.new(name+'Rig')
    ob = bpy.data.objects.new(name+'Rig', arm)
    bpy.context.scene.collection.objects.link(ob)
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.mode_set(mode='EDIT')
    # An unrotated bone points up, which exports as an identity rest.
    upright = Matrix(((1,0,0),(0,0,-1),(0,1,0)))
    for key, entry in bones.items():
        bone = arm.edit_bones.new(key)
        bone.head, bone.tail = (0,0,0), (0,0,.09)
        frame = (rest(entry).to_matrix()@upright).to_4x4()
        frame.translation = entry[1].tolist()
        bone.matrix = frame
        bone.length = .09
        if entry[0]:
            bone.parent = arm.edit_bones[entry[0]]
    bpy.ops.object.mode_set(mode='OBJECT')
    body.parent = ob
    body.modifiers.new('Deformation', 'ARMATURE').object = ob
    return ob


def occlusion(body):
    """Bake soft contact shading into vertex colours and multiply in the wear."""
    scene = bpy.context.scene
    mesh = body.data
    baked = mesh.color_attributes.new('Bake', 'FLOAT_COLOR', 'POINT')
    mesh.color_attributes.active_color = baked
    scene.world = scene.world or bpy.data.worlds.new('World')
    scene.world.light_settings.distance = .10
    engine = scene.render.engine
    scene.render.engine = 'CYCLES'
    scene.cycles.samples = 64
    bpy.ops.object.select_all(action='DESELECT')
    body.select_set(True)
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.bake(type='AO', target='VERTEX_COLORS')
    scene.render.engine = engine
    n = len(mesh.vertices)
    shade = np.empty(n*4, np.float32)
    mesh.color_attributes['Bake'].data.foreach_get('color', shade)
    shade = shade.reshape(-1,4)[:,0]
    tint = np.empty(n*3, np.float32)
    mesh.attributes['Tint'].data.foreach_get('vector', tint)
    value = tint.reshape(-1,3)*(.30+.70*np.clip(shade, 0, 1)[:,None])
    # Leave headroom, so wear can be brighter than the base colour.
    value = np.clip(value/HEADROOM, 0, 1)
    mesh.color_attributes.remove(mesh.color_attributes['Bake'])
    mesh.attributes.remove(mesh.attributes['Tint'])
    colors = mesh.color_attributes.new('Occlusion', 'BYTE_COLOR', 'POINT')
    colors.data.foreach_set('color', np.concatenate([value, np.ones((n,1))], axis=1).astype(np.float32).ravel())
    mesh.color_attributes.active_color = colors


def tile(folder, name, height, depth, size=512):
    """Save a repeating height field as a normal map."""
    y, x = np.mgrid[0:size,0:size]/size
    h = height(x, y)*depth*size
    n = np.stack([np.roll(h,1,1)-np.roll(h,-1,1), np.roll(h,1,0)-np.roll(h,-1,0), np.full_like(h, 2)], axis=2)
    n = unit(n.reshape(-1,3)).reshape(size,size,3)*.5+.5
    image = bpy.data.images.new(name, size, size, alpha=False, is_data=True)
    image.pixels.foreach_set(np.concatenate([n, np.ones((size,size,1))], axis=2).astype(np.float32).ravel())
    image.filepath_raw, image.file_format = str(folder/(name+'.png')), 'PNG'
    image.save()
    return image


def rough_noise(x, y, seed, low, high, waves=60):
    """Tileable noise from whole-number frequencies."""
    rng = np.random.default_rng(seed)
    out = np.zeros_like(x)
    for _ in range(waves):
        a, f = rng.uniform(0, 2*np.pi), rng.uniform(low, high)
        out += np.sin(2*np.pi*(round(f*np.cos(a))*x+round(f*np.sin(a))*y)+rng.uniform(0, 2*np.pi))
    return out/np.sqrt(waves/2)


def knit(x, y):
    # Columns of V stitches, about 1.7 mm apart, with fuzz over them.
    u, v = x*48, y*60
    lean = np.abs((u % 1)-.5)*2
    yarn = np.abs(np.sin(np.pi*(v+lean*.9)))**.8
    column = np.sin(np.pi*(u % 1))**.5
    return .55*yarn*(.4+.6*column)+.45*column+.16*rough_noise(x, y, 1, 30, 90)+.22*rough_noise(x, y, 2, 3, 10)


def canvas(x, y):
    # A diagonal twill with uneven yarns and a few slubs.
    u, v = x*52, y*52
    warp = np.abs(np.sin(np.pi*(u+.05*rough_noise(x, y, 3, 2, 8))))**.7
    twill = .5+.5*np.sin(2*np.pi*(u+v)/2)
    return .5*warp+.6*twill+.10*rough_noise(x, y, 4, 40, 110)+.30*rough_noise(x, y, 5, 3, 12)


def nylon(x, y):
    # A tight plain weave with a ripstop grid, over soft crinkles.
    u, v = x*88, y*88
    weave = np.sin(np.pi*u)**2*(np.floor(v) % 2)+np.sin(np.pi*v)**2*(1-np.floor(v) % 2)
    grid = np.maximum(np.exp(-(((x*16) % 1-.5)/.07)**2), np.exp(-(((y*16) % 1-.5)/.07)**2))
    return .20*weave+.55*grid+.45*rough_noise(x, y, 6, 1, 5)+.10*rough_noise(x, y, 7, 6, 14)


def grain(x, y):
    # Pebbled cells with creases between them.
    rng = np.random.default_rng(8)
    n = 44
    jitter = rng.uniform(.1, .9, (n,n,2))
    i, j = np.floor(x*n).astype(int), np.floor(y*n).astype(int)
    first, second = np.full_like(x, 9), np.full_like(x, 9)
    for di in (-1,0,1):
        for dj in (-1,0,1):
            a, b = (i+di) % n, (j+dj) % n
            d = np.hypot(i+di+jitter[a,b,0]-x*n, j+dj+jitter[a,b,1]-y*n)
            second = np.where(d < first, first, np.minimum(second, d))
            first = np.minimum(first, d)
    return .8*ease(second-first, 0, .45)+.25*rough_noise(x, y, 9, 3, 10)


# File: height function, depth of the relief and the materials that use it.
FABRICS = {'knit_normal': (knit, .0036, ('Hoodie', 'Rib knit', 'Lace')), 'canvas_normal': (canvas, .0034, ('Canvas',)),
           'nylon_normal': (nylon, .0024, ('Nylon',)), 'leather_normal': (grain, .0034, ('Leather',))}


HEADROOM = 1.5


def paints(folder):
    for name, tone, metal, rough in MATERIALS:
        material(name, tone, metal, rough)
        base = palette[name].node_tree.nodes['Principled BSDF'].inputs['Base Color']
        base.default_value = [min(1, c*HEADROOM) for c in base.default_value[:3]]+[1]
    for name, (height, depth, _) in FABRICS.items():
        tile(folder, name, height, depth)
    locks.strands(folder/'hair_strands.png')


def dress(folder):
    """Give Blender's materials the maps that Godot adds on load, for renders."""
    for m in (palette[name] for name, *_ in MATERIALS):
        nodes, links = m.node_tree.nodes, m.node_tree.links
        shader = nodes['Principled BSDF']
        color = nodes.new('ShaderNodeVertexColor')
        color.layer_name = 'Occlusion'
        tone = nodes.new('ShaderNodeMix')
        tone.data_type, tone.blend_type = 'RGBA', 'MULTIPLY'
        tone.inputs[0].default_value = 1
        tone.inputs[6].default_value = shader.inputs['Base Color'].default_value
        links.new(color.outputs[0], tone.inputs[7])
        links.new(tone.outputs[2], shader.inputs['Base Color'])
        file = next((f for f, (_, _, names) in FABRICS.items() if m.name in names), None)
        if file:
            picture, bump = nodes.new('ShaderNodeTexImage'), nodes.new('ShaderNodeNormalMap')
            picture.image = bpy.data.images.load(str(folder/(file+'.png')), check_existing=True)
            picture.image.colorspace_settings.name = 'Non-Color'
            links.new(picture.outputs[0], bump.inputs['Color'])
            links.new(bump.outputs[0], shader.inputs['Normal'])
            shader.inputs['Specular IOR Level'].default_value = .3
        if m.name == 'Hair':
            picture = nodes.new('ShaderNodeTexImage')
            picture.image = bpy.data.images.load(str(folder/'hair_strands.png'), check_existing=True)
            shade = nodes.new('ShaderNodeMix')
            shade.data_type, shade.blend_type = 'RGBA', 'MULTIPLY'
            shade.inputs[0].default_value = 1
            links.new(tone.outputs[2], shade.inputs[6])
            links.new(picture.outputs['Color'], shade.inputs[7])
            links.new(shade.outputs[2], shader.inputs['Base Color'])
            edge = nodes.new('ShaderNodeMath')
            edge.operation = 'GREATER_THAN'
            edge.inputs[1].default_value = .42
            links.new(picture.outputs['Alpha'], edge.inputs[0])
            links.new(edge.outputs[0], shader.inputs['Alpha'])


def build(folder):
    paints(folder)
    parts = {'Vest': [vest_part()], 'Hoodie': hoodie_parts(), 'Pants': [pants_part()], 'Boots': boot_parts(),
             'Body': body_parts(), 'Hair': [hair_part()]}
    objects = []
    total = 0
    for name, group in parts.items():
        count = sum(len(p.shape.triangles()) for p in group)
        total += count
        print(name, count, 'triangles')
        objects += [make(p, f'{name}{i}') for i, p in enumerate(group)]
    print('Suit total', total)
    bpy.ops.object.select_all(action='DESELECT')
    for ob in objects:
        ob.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    bpy.ops.object.join()
    body = objects[0]
    body.name = body.data.name = 'Suit'
    tri = body.modifiers.new('Tangent topology', 'TRIANGULATE')
    tri.keep_custom_normals = True
    bpy.ops.object.modifier_apply(modifier=tri.name)
    occlusion(body)
    rig(body)
    return body
