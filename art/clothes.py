"""The player's clothes: a hoodie with the hood up, a puffy vest and work pants."""
import numpy as np
from figure import JOINTS, torso, neck, arm, leg, body, skull, UPPER, LOWER, THIGH, SHIN
from sculpt import (vec, unit, ease, ball, egg, cone, box, join, carve, surface, clip, relax, weave, largest,
                    Shape, Sim, Noise, cached)


def core(p):
    """Torso and neck under the hoodie, without the arms."""
    return join(torso(p), neck(p), .05)


def layer(p):
    """The hoodie as the vest sees it."""
    d = join(core(p), cone(p, vec(-.175,0,1.400), vec(.175,0,1.400), .046, .046), .05)
    return d-.010


def solid(field, low, high, step=.011):
    return surface(field, low, high, step, 'Solid')


def along(p, points):
    """Arc length along a bent limb, and the offset from its axis."""
    best, s, off = np.full(len(p), np.inf), np.zeros(len(p)), np.zeros_like(p)
    base = 0
    for i, (a, b) in enumerate(zip(points, points[1:])):
        d = b-a
        size = np.linalg.norm(d)
        t = (p-a)@d/size**2
        t = np.clip(t, None if i == 0 else 0, None if i == len(points)-2 else 1)
        q = p-a-t[:,None]*d
        far = np.linalg.norm(q, axis=1)
        near = far < best
        best[near], s[near], off[near] = far[near], base+t[near]*size, q[near]
        base += size
    return s, off


def longer(points, s, off, stretch, n=400):
    """The cut of a sleeve: the same limb with its length scaled by stretch(s)."""
    grid = np.linspace(min(s.min(), 0), s.max(), n)
    grown = grid[0]+np.concatenate([[0], np.cumsum((stretch(grid[1:])+stretch(grid[:-1]))/2*np.diff(grid))])
    size = np.linalg.norm(points[1]-points[0])
    bend = np.interp(size, grid, grown)
    first, last = unit(points[1]-points[0]), unit(points[2]-points[1])
    t = np.interp(s, grid, grown)
    before, after = np.minimum(t, bend), np.maximum(t-bend, 0)
    return points[0]+before[:,None]*first+after[:,None]*last+off


def creases(shape, lines, width, height):
    """Press folds into a garment along lines. Each has a crisp side and a soft one."""
    v, n = shape.v, shape.normals()
    lift = np.zeros(len(v))
    for line in lines:
        line = np.asarray(line, dtype=float)
        best = np.full(len(v), np.inf)
        value = np.zeros(len(v))
        total = np.linalg.norm(np.diff(line, axis=0), axis=1).sum()
        base = 0
        for a, b in zip(line, line[1:]):
            d = b-a
            size = np.linalg.norm(d)
            t = np.clip((v-a)@d/size**2, 0, 1)
            q = v-a-t[:,None]*d
            far = np.linalg.norm(q, axis=1)
            side = np.einsum('ij,ij->i', np.cross(np.broadcast_to(d/size, v.shape), n), q)
            along_line = (base+t*size)/total
            taper = np.sin(np.pi*np.clip(along_line, .02, .98))**.7
            w = np.where(side > 0, width*1.5, width*.8)
            shape_of = np.exp(-(far/w)**2)-.45*np.exp(-((side+width*1.6)/(width*.9))**2)*np.exp(-(far/(width*3))**2)
            near = far < best
            best[near], value[near] = far[near], (shape_of*taper)[near]
            base += size
        lift += value*height
    return Shape(v+n*lift[:,None], shape.f, list(shape.mats))


def sleeve(s):
    j = JOINTS[s]
    path = [j['shoulder'], j['elbow'], j['wrist']]
    end = UPPER+LOWER-.030

    def form(p):
        t, off = along(p, path)
        r = np.interp(t, [0,.10,UPPER,UPPER+.12,end-.05,end+.02], [.046,.050,.047,.046,.041,.035])
        d = np.where(t < 0, 1.0, np.linalg.norm(off, axis=1)-r)
        return join(join(arm(p, s), torso(p), .05)-.0065, d, .02)

    lo, hi = np.min(path, 0)-.13, np.max(path, 0)+.13
    cloth = surface(form, lo, hi, .0065, 'Hoodie')
    cloth = clip(cloth, lambda p: along(p, path)[0]-end)
    # The vest covers the seam where the sleeve meets the body.
    cloth = clip(cloth, lambda p: .098+.25*np.maximum(1.36-p[:,2], 0)-p[:,0]*s)
    cloth = weave(relax(largest(cloth), 3), .0068)
    t, off = along(cloth.v, path)
    inside = unit(j['fore']-j['upper'])
    turned = np.clip(off@inside/np.maximum(np.linalg.norm(off, axis=1), 1e-6), -1, 1)
    # Cloth gathers inside the elbow and above the cuff. The outside stays smooth.
    cut = longer(path, t, off, lambda x: 1.0+.030*ease(x, .05, .14)+.10*ease(x, UPPER+.12, end-.03))
    cut += unit(path[-1]-path[0])*((.030*ease(t, UPPER-.07, UPPER+.07)-.017)*ease(turned, -.2, 1))[:,None]*ease(t, .02, .12)[:,None]
    pins = np.where((s*cloth.v[:,0] < .135) | (t > end-.010), 1.0, 0.0)
    limb = solid(lambda p: join(arm(p, s), torso(p), .05)-.003, lo, hi, .008)
    sim = Sim([limb], frames=36, mass=.3, stretch=35, bend=3.0, gravity=.25, quality=7, self_gap=.004, grip=30)
    worn = sim.run(cloth, pins, cut)
    x = unit(np.cross(j['upper'], vec(0,1,0)))*s        # Away from the body.
    y = unit(np.cross(x, j['upper']))
    y = y*np.sign(y[1])
    def on(t, a, r=.055):
        # A point around the limb: 0 is outside, 90 is the front.
        a = np.radians(a)
        axis = path[0]+j['upper']*t if t < UPPER else path[1]+j['fore']*(t-UPPER)
        return axis+(x*np.cos(a)+y*np.sin(a))*r
    lines = [
        # Drags from the armpit across the front and back of the upper arm.
        [on(.115,150), on(.090,100), on(.050,55)], [on(.150,155), on(.140,105), on(.110,60)],
        [on(.120,-150), on(.100,-100), on(.062,-55)], [on(.165,-150), on(.160,-105), on(.138,-65)],
        # The elbow bends toward the front, so folds fan out from there.
        [on(UPPER-.050,20), on(UPPER-.026,70), on(UPPER-.020,120), on(UPPER-.044,165)],
        [on(UPPER-.012,5), on(UPPER-.004,60), on(UPPER-.002,120), on(UPPER-.010,175)],
        [on(UPPER+.040,15), on(UPPER+.020,70), on(UPPER+.018,120), on(UPPER+.036,170)],
        # The forearm twists, then stacks above the cuff.
        [on(UPPER+.085,-20,.05), on(UPPER+.105,40,.05), on(UPPER+.140,100,.05)],
        [on(end-.075,130,.045), on(end-.062,60,.045), on(end-.070,-10,.045), on(end-.055,-80,.045)],
        [on(end-.045,-140,.045), on(end-.034,-60,.045), on(end-.040,20,.045), on(end-.028,90,.045)],
        [on(end-.018,170,.045), on(end-.014,90,.045), on(end-.020,10,.045), on(end-.012,-70,.045)]]
    return cloth, creases(worn, lines, .0075, .0048)


def pants_form(p):
    d = torso(p)-.009
    out = np.where(p[:,2] > 1.06, 1.0, d)
    for s in (-1,1):
        j = JOINTS[s]
        t, off = along(p, [j['hip'], j['knee'], j['ankle']])
        r = np.interp(t, [-.14,-.07,0,.12,.30,THIGH,THIGH+.14,THIGH+.30,THIGH+SHIN], [-.06,.052,.080,.083,.076,.068,.067,.066,.068])
        out = join(out, np.linalg.norm(off, axis=1)-r, .03)
        out = join(out, leg(p, s)-.007, .02)
    return out


HEM = .180


def pants():
    cloth = surface(pants_form, (-.30,-.26,HEM-.06), (.30,.26,1.10), .0085, 'Canvas')
    cloth = clip(cloth, lambda p: p[:,2]-1.015)
    def hem(p):
        # The hem breaks over the front of the boot and drops at the heel.
        return HEM+.012*ease(p[:,1], -.06, .05)-p[:,2]
    cloth = clip(cloth, hem)
    cloth = weave(relax(largest(cloth), 3), .0088)
    v = cloth.v
    z = np.linspace(HEM-.02, 1.02, 300)
    knee = JOINTS[1]['knee'][2]
    # Smooth thighs, a break above the boots, and spare length behind the knee.
    g = 1.018+.13*(1-ease(z, HEM+.02, HEM+.17))+.03*np.exp(-((z-knee)/.07)**2)
    drop = np.concatenate([[0], np.cumsum((g[1:]+g[:-1])/2*np.diff(z))])
    cut = v.copy()
    cut[:,2] = np.interp(v[:,2], z, drop-drop[-1]+z[-1])
    back = ease(-v[:,1], -.02, .05)
    cut[:,2] += .030*back*(ease(v[:,2], knee-.09, knee+.09)-1)
    # A little slack across the seat and at the inner thigh.
    cut[:,2] += .014*ease(.09-np.abs(v[:,0]), 0, .06)*(ease(v[:,2], .76, .88)-1)
    for s in (-1,1):
        j = JOINTS[s]
        mine = (np.sign(v[:,0]) == s) & (v[:,2] < .86)
        f = np.clip((j['hip'][2]-v[:,2])/(j['hip'][2]-j['ankle'][2]), 0, 1)
        axis = j['hip'][None]*(1-f[:,None])+j['ankle'][None]*f[:,None]
        w = 1+.015*ease(v[:,2], .86, .78)
        cut[mine,0] = (axis[:,0]+(v[:,0]-axis[:,0])*w)[mine]
        cut[mine,1] = (axis[:,1]+(v[:,1]-axis[:,1])*w)[mine]
    pins = np.where(v[:,2] > .985, 1.0, 0.0)
    low = hem(v) > -.010
    pins[low] = .35
    legs = solid(lambda p: join(join(leg(p,-1), leg(p,1), .02), torso(p), .035)-.002, (-.27,-.24,.06), (.27,.24,1.08), .010)
    shafts = solid(lambda p: np.minimum(*[cone(p, JOINTS[s]['ankle']+vec(0,-.004,-.02), JOINTS[s]['ankle']+vec(0,.004,.125), .058, .060)
                                          for s in (-1,1)]), (-.25,-.12,.0), (.25,.12,.34), .010)
    sim = Sim([legs, shafts], frames=40, mass=.4, stretch=45, bend=16, gravity=.3, quality=7, self_gap=.005, grip=30)
    worn = sim.run(cloth, pins, cut)
    lines = []
    for s, wave in ((-1, 0), (1, .012)):
        j = JOINTS[s]
        k = j['knee']
        # Whiskers pull from the crotch toward the hip.
        for h, rise, reach in ((.835,.052,.118), (.812,.030,.108), (.790,.002,.094)):
            lines.append([(s*x, .10, h+wave*.6+rise*t) for t, x in ((0,.022), (.5,.022+reach*.5), (1,.022+reach))])
        # The seat drapes into the back of the thigh.
        for h, drop in ((.800,.030), (.768,.052)):
            lines.append([(s*x, -.10, h-wave-drop*t) for t, x in ((0,.030), (.5,.078), (1,.128))])
        # Behind the knee, and the two drags that wrap to the front from it.
        for h, w in ((.036,.050), (.006,.054), (-.030,.048)):
            lines.append([(k[0]+x, -.10+.02*abs(x)/.05, k[2]+h+wave+.10*abs(x)*(1 if h > 0 else -1)*.6) for x in (-w,-w/2,0,w/2,w)])
        lines.append([(k[0]+s*.062, k[1]-.03, k[2]+.012), (k[0]+s*.052, k[1]+.036, k[2]+.044), (k[0]+s*.012, k[1]+.062, k[2]+.066)])
        lines.append([(k[0]-s*.062, k[1]-.03, k[2]-.012), (k[0]-s*.048, k[1]+.038, k[2]-.048), (k[0], k[1]+.060, k[2]-.066)])
    return cloth, creases(worn, lines, .0085, .0062)


# Quilt lines on the vest, as heights at the centre back. They dip a little
# toward the front and sides, so the channels wrap the body.
QUILT = [1.020, 1.088, 1.156, 1.224, 1.292, 1.360, 1.425, 1.488]
VEST_LOW, COLLAR = .962, 1.548


def level(p):
    """The quilt coordinate: height, before the channels were bent around the body."""
    return p[:,2]+.010*np.cos(p[:,0]/.19*np.pi)*(1-ease(p[:,2], 1.36, 1.44))-.012*ease(p[:,2], 1.33, 1.47)*ease(-p[:,1], -.02, .10)


def vest_form(p):
    # Close to the body, straight from the ribs to the hem.
    d = join(layer(p), egg(p, vec(0,.002,1.02), vec(.150,.108,.17)), .06)-.007
    d = join(d, np.where(p[:,2] > .92, pants_form(p)-.011, 1.0), .03)
    # A funnel collar stands off the neck.
    return join(d, cone(p, vec(0,-.014,1.40), vec(0,.006,1.58), .090, .092), .05)


def armhole(p, s):
    """A slanted oval through each side."""
    q = p-vec(s*.150,-.002,1.330)
    x = q[:,0]*s
    a = np.sqrt((q[:,1]/.080)**2+(q[:,2]/.102)**2)
    return np.minimum((1-a)*.09, x+.022)


def vest():
    cloth = surface(vest_form, (-.36,-.30,.86), (.36,.30,1.66), .0085, 'Nylon')
    cloth = clip(cloth, lambda p: VEST_LOW-.018*ease(-p[:,1], .0, .12)-p[:,2])
    cloth = clip(cloth, lambda p: p[:,2]-COLLAR+.045*ease(p[:,1], .0, .10))
    for s in (-1,1):
        # The strap narrows into the armhole without a corner.
        cloth = clip(cloth, lambda p: -join(-armhole(p, s), np.where(p[:,2] > 1.28, .186-p[:,0]*s, 1.0), .03))
    cloth = weave(relax(largest(cloth), 4), .0075)
    v = cloth.v
    h = level(v)
    seam = np.zeros(len(v), dtype=bool)
    # Move the nearest vertices exactly onto each quilt line.
    for q in QUILT:
        near = np.abs(h-q) < .0040
        v[near,2] -= (h-q)[near]
        seam |= near
    front = (np.abs(v[:,0]) < .011) & (v[:,1] > 0)
    side = (np.abs(v[:,1]+.012) < .0042) & (v[:,2] < 1.27)
    rim = np.zeros(len(v), dtype=bool)
    for loop in cloth.loops():
        rim[loop] = True
    pins = np.where(seam | front | rim | side, 1.0, 0.0)
    # Stitching pulls the shell in toward the body.
    v[seam | side] -= cloth.normals()[seam | side]*.006
    # Fill the channels. Each one is a soft tube between its two seams.
    lines = np.array([VEST_LOW-.020]+QUILT+[COLLAR+.004])
    i = np.clip(np.searchsorted(lines, h)-1, 0, len(lines)-2)
    t = np.clip((h-lines[i])/(lines[i+1]-lines[i]), 0, 1)
    edge = np.full(len(v), np.inf)
    for loop in cloth.loops():
        for q in v[loop]:
            edge = np.minimum(edge, np.linalg.norm(v-q, axis=1))
    flat = np.where(v[:,1] > 0, np.abs(v[:,0])-.009, 1)
    flat = np.minimum(flat, np.where(v[:,2] < 1.27, np.abs(v[:,1]+.012), 1))
    fill = np.sin(np.pi*t)**.62*(.25+.75*ease(edge, 0, .030))*(.10+.90*ease(flat, 0, .026))
    # Down settles unevenly, and the seams pinch the shell into short tucks.
    lumps, tucks = Noise(31, .055), Noise(32, .016)
    fill *= .0165*(1+.16*lumps(v))
    fill += .0016*tucks(v*vec(1,1,.25))*np.exp(-(np.minimum(t, 1-t)/.24)**2)*ease(flat, 0, .02)
    full = Shape(v+cloth.normals()*np.where(pins > 0, 0, fill)[:,None], cloth.f, list(cloth.mats))
    under = solid(lambda p: vest_form(p)+.010, (-.34,-.28,.84), (.34,.28,1.62), .011)
    sim = Sim([under], frames=30, mass=.15, stretch=18, shear=8, bend=1.6, gravity=.05, pressure=11, extra=.045,
              quality=8, air=6, self_gap=.003)
    return cloth, relax(sim.run(full, pins), 2, .4)


def hood_form(p):
    d = egg(p, vec(0,-.006,1.682), vec(.117,.142,.133))
    d = join(d, egg(p, vec(0,-.092,1.648), vec(.099,.084,.116)), .06)
    d = join(d, egg(p, vec(0,-.112,1.576), vec(.086,.060,.066)), .05)
    # The neck of the hood drops inside the vest collar.
    d = join(d, cone(p, vec(0,-.018,1.42), vec(0,.002,1.59), .076, .094), .06)
    return join(d, egg(p, vec(0,.092,1.680), vec(.104,.066,.122)), .05)


def opening(p):
    """Negative outside the face opening."""
    lean = p[:,1]-.100-.026*ease(p[:,2], 1.64, 1.77)+.012*ease(1.59-p[:,2], 0, .06)
    return np.maximum(lean, -egg(p, vec(0,.16,1.654), vec(.091,.15,.132)))


def hood():
    cloth = surface(hood_form, (-.21,-.27,1.36), (.21,.25,1.92), .0068, 'Hoodie')
    cloth = clip(cloth, lambda p: 1.435-p[:,2])
    cloth = clip(cloth, opening)
    cloth = weave(relax(largest(cloth), 4), .0066)
    v = cloth.v
    pins = np.where(v[:,2] < 1.475, 1.0, 0.0)
    rim = [i for i in cloth.loops()[0]] if len(cloth.loops()) else []
    front = np.zeros(len(v), dtype=bool)
    for loop in cloth.loops():
        if v[loop,2].max() > 1.6:
            front[loop] = True
    pins[front] = .5
    cut = v.copy()
    # Cut the hood taller and deeper than the head, so it slouches at the nape.
    cut[:,2] = 1.44+(v[:,2]-1.44)*1.075
    cut[:,1] = v[:,1]*1.065
    cut[:,0] = v[:,0]*1.050
    head = solid(lambda p: join(skull(p)-.016, neck(p)-.008, .03), (-.15,-.18,1.38), (.15,.18,1.86), .009)
    sim = Sim([head], frames=45, mass=.35, stretch=30, bend=2.2, gravity=1.0, quality=7, self_gap=.004, grip=20)
    worn = relax(sim.run(cloth, pins, cut), 2, .4)
    # Below the collar the hood stays inside the vest.
    x, y, z = worn.v.T
    r = np.hypot(x, y+.012)
    room = .076+.13*ease(z, 1.520, 1.590)
    worn.v[:,:2] *= np.minimum(1, room/np.maximum(r, 1e-6))[:,None]
    return cloth, worn


def lining():
    """The hoodie's body. It shows in the armholes when an arm swings forward."""
    cloth = surface(lambda p: layer(p)+.004, (-.28,-.20,.93), (.28,.20,1.50), .011, 'Hoodie')
    cloth = clip(cloth, lambda p: .965-p[:,2])
    cloth = clip(cloth, lambda p: p[:,2]-1.455)
    return relax(largest(cloth), 3)


BUILD = {'sleeveL': lambda: sleeve(-1), 'sleeveR': lambda: sleeve(1), 'pants': pants, 'vest': vest, 'hood': hood}


def garment(name):
    return cached(name, BUILD[name])
