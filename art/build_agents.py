"""blender -b -t 0 -P art/build_agents.py -- [name ...]

The Agents. Every one has a body of its own, built from flat facets in matte
paint. They keep the joints and weak spots of the machine whose movement they
share. Joints called Swing hang loose and Spin joints turn; the game moves both.
"""
from math import cos, sin, pi, tau
from pathlib import Path
import sys

import bpy
from mathutils import Vector, Matrix

here = Path(__file__).resolve().parent
sys.path.insert(0, str(here))
bpy.ops.wm.read_factory_settings(use_empty=True)
import surfaces
from surfaces import (group, groups, pivots, build_mesh, bake, bind, material, xyz,
                      rings, loft, lathe, panel, pipe, store)

surfaces.crease = 24
sides = [(-1, 'L'), (1, 'R')]

# Matte paint in a few strong values. Coral only ever means danger.
soot = material('Soot', '1b1d27', .1, .82)
iron = material('Iron', '343a4a', .35, .62)
bone = material('Chalk paint', 'e6dcc4', 0, .8)
paper = material('Paper', 'f6efdd', 0, .9)
brass = material('Old brass', 'c98a2e', .45, .5)
navy = material('Uniform navy', '26386b', 0, .8)
navy_lit = material('Uniform blue', '3f5aa0', 0, .78)
umber = material('Coat umber', '6a4530', 0, .9)
umber_dark = material('Coat shadow', '43291f', 0, .92)
hazard = material('Hazard yellow', 'e2a51f', 0, .74)
mustard = material('Courier yellow', 'e8b02c', 0, .74)
scarlet = material('Scarlet cloth', 'd2452c', 0, .88)
violet = material('Night violet', '3b2a5e', 0, .82)
olive = material('Trench olive', '7b7650', 0, .9)
olive_dark = material('Trench shadow', '4c4933', 0, .92)
orange = material('High visibility', 'f0641e', 0, .72)
verdigris = material('Verdigris', '4f8a7a', .1, .76)
robe = material('Robe black', '25202e', 0, .92)
crimson = material('Robe crimson', '8f1f2e', 0, .88)
brick = material('Brick', '9a5240', 0, .9)
brick_dark = material('Brick shadow', '6e3830', 0, .92)
coat = material('Landlord coat', '2a2d49', 0, .86)
coat_lit = material('Landlord lining', '6b2138', 0, .84)
roof = material('Roof slate', '2b3040', .1, .7)
teal = material('Lock teal', '1f5a63', .15, .7)
danger = material('Warning', 'ff3921', .06, .32, 1.7)
amber = material('Beacon', 'ffb52d', .08, .31, 1.35)
heart = material('Reactor', 'ffdc61', .03, .29, 1.82)

parents = {}


def joint(name, pivot, parent='Hull'):
    group(name, pivot)
    parents[name] = parent


def glow(bone):
    """Coral parts that ride on a bone and brighten before an attack."""
    group('Edges_'+bone)


def box(c, half, mat, bevel=.03, taper=1.0, turn=(0,0,0)):
    """A chamfered block. Taper narrows the top."""
    m = (Matrix.Rotation(turn[1],3,'Y') @ Matrix.Rotation(turn[0],3,'X') @ Matrix.Rotation(turn[2],3,'Z'))
    v = []
    for y in (-1,1):
        t = taper if y > 0 else 1
        for x,z in ((-1,-1),(1,-1),(1,1),(-1,1)):
            v.append(Vector(c)+m @ Vector((x*half[0]*t,y*half[1],z*half[2]*t)))
    store(v,[[0,1,2,3],[4,5,6,7],[0,1,5,4],[1,2,6,5],[2,3,7,6],[3,0,4,7]],mat,bevel=bevel)


def beam(a, b, w, d, mat, end=1.0, bevel=.02, up=(0,0,1)):
    """A rectangular bar from a to b."""
    a, b = Vector(a), Vector(b)
    along = (b-a).normalized()
    x = along.cross(Vector(up)).normalized()
    z = x.cross(along)
    v = [p+x*(i*w*s)+z*(j*d*s) for p,s in ((a,1),(b,end)) for i,j in ((-1,-1),(1,-1),(1,1),(-1,1))]
    store(v,[[0,1,2,3],[4,5,6,7],[0,1,5,4],[1,2,6,5],[2,3,7,6],[3,0,4,7]],mat,bevel=bevel)


def tub(rows, mat, n=8, power=.45, x=0):
    """A squared-off loft with flat sides."""
    loft(rows,mat,power,n,x)


def limb(path, r, mat, n=6):
    pipe(path,r,mat,n)


def ball(p, r, mat, axis=(1,0,0), n=10):
    lathe(p,axis,[(-r*.85,r*.45),(-r*.4,r*.92),(r*.4,r*.92),(r*.85,r*.45)],mat,n)


def chain(a, b, mat, size=.07):
    """Links along a line, each turned a quarter from the last."""
    a, b = Vector(a), Vector(b)
    along = (b-a).normalized()
    u = along.orthogonal().normalized()
    w = along.cross(u)
    count = max(1,int((b-a).length/(size*1.7)))
    for i in range(count):
        p = a+(b-a)*((i+.5)/count)
        s = u if i % 2 else w
        loop = [p+along*size*1.25,p+s*size*.7,p-along*size*1.25,p-s*size*.7]
        for j in range(4):
            limb([loop[j],loop[(j+1)%4]],size*.27,mat,4)


def ribbon(name, parent, top, drop, width, mat, parts=3, thin=.025, point=True):
    """A strip of cloth in linked pieces, so it trails."""
    p = Vector(top)
    step = Vector(drop)/parts
    across = Vector((1,0,0)) if abs(step.x) < .7*step.length else Vector((0,0,1))
    for i in range(parts):
        joint('%s%d' % (name,i),tuple(p),parent)
        last = i == parts-1
        w = width*(1-.10*i)
        q = p+step*1.06
        end = [q+across*w*.94,q-across*w*.94]
        if last and point:
            end = [q+across*w*.8-step*.3,q+across*w*.1,q-across*w*.75-step*.12]
        panel([p-across*w,p+across*w]+end,mat,thin,.004)
        parent = '%s%d' % (name,i)
        p += step


def chest_core(depth=.5):
    """The power cell of a runner, front and back."""
    group('Core')
    for d in (-1,1):
        lathe((0,1.85,d*depth),(0,0,d),[(-.12,.3),(.0,.31),(.05,.25)],amber,8)
        lathe((0,1.85,d*depth),(0,0,d),[(.03,.22),(.08,.2),(.13,.1)],heart,8)


def eye_core(r=.47):
    group('Core')
    lathe((0,0,0),(0,0,-1),[(-r,.12),(-r*.75,r*.66),(-r*.2,r*.98),(r*.2,r*.98),(r*.62,r*.78),(r*.8,r*.5)],amber,14)
    lathe((0,0,0),(0,0,-1),[(r*.7,r*.62),(r*.9,r*.5),(r*1.0,r*.2)],heart,14)


def tower_core(crown=3.3):
    """The reactor of a tower: a cell on the back and one on the crown."""
    group('Core')
    lathe((0,2.05,.95),(0,0,1),[(-.2,.6),(.1,.62),(.2,.5)],amber,8)
    lathe((0,2.05,.95),(0,0,1),[(.12,.44),(.27,.36),(.33,.18)],heart,8)
    lathe((0,crown,.2),(0,1,0),[(-.2,.6),(.06,.62),(.18,.5)],amber,8)
    lathe((0,crown,.2),(0,1,0),[(.1,.42),(.26,.34),(.32,.16)],heart,8)


def socket(p, axis, r, mat, deep=.1):
    lathe(p,axis,[(-deep,r*1.3),(deep*.55,r*1.28),(deep,r*1.1),(deep*.7,r),(-deep,r)],mat,8,True)


# --- Runners -------------------------------------------------------------------

def constable():
    # A riot bull. Nearly all shoulder and helmet, with a shield for a fist.
    joint('Hull',(0,0,0),None)
    tub([(.86,.36,.3),(1.02,.5,.4),(1.3,.52,.42)],soot)
    tub([(1.26,.56,.44),(1.55,.74,.5),(2.0,.92,.54),(2.3,.84,.46)],navy)
    for d in (-1,1):
        socket((0,1.85,d*.52),(0,0,d),.32,brass)
        for s,_ in sides:
            for i in range(2):
                ball((s*.27,1.42-.16*i,d*.47),.05,brass,(0,0,1),6)
    tub([(1.12,.55,.45),(1.24,.57,.47)],soot)
    box((0,1.18,-.46),(.13,.09,.05),brass,.015)

    joint('Upper',(0,2.15,0))
    tub([(2.18,.8,.48),(2.34,1.02,.54),(2.56,.94,.5,.04),(2.7,.5,.36,.02)],navy_lit)
    tub([(2.62,.3,.32,-.12),(2.98,.3,.33,-.14)],soot)
    # The tall helmet, brim first, with a badge and a ridge along the top.
    tub([(2.9,.42,.5,-.14),(2.98,.45,.55,-.16),(3.04,.38,.44,-.12)],soot,10,.8)
    tub([(3.02,.37,.42,-.1),(3.3,.37,.42,-.08),(3.62,.27,.32,-.03),(3.78,.12,.16,.02)],navy,10,.85)
    beam((0,3.28,-.5),(0,3.86,.0),.045,.05,brass,.8)
    beam((0,3.86,.0),(0,3.4,.36),.045,.05,brass,.7)
    lathe((0,3.24,-.5),(0,.1,-1),[(0,.15),(.05,.13),(.07,.05)],brass,6)
    tub([(2.6,.33,.2,-.32),(2.76,.36,.24,-.34)],navy)
    for s,_ in sides:
        # Shoulder slabs in white and blue checks.
        box((s*.98,2.62,0),(.36,.11,.46),bone,.03,.9,(0,0,-s*.2))
        for i in range(3):
            box((s*1.0,2.735,-.28+.28*i),(.33,.02,.07),navy,.006,1,(0,0,-s*.2))
    glow('Upper')
    box((0,2.86,-.5),(.25,.045,.05),danger,.01)

    for s,label in sides:
        x = s*.42
        joint('Hip'+label,(x,1.0,0))
        limb([(x,1.05,0),(x*1.05,.72,-.1),(x,.45,0)],(.24,.26,.18),soot)
        tub([(.55,.2,.22,-.06),(.82,.27,.3,-.08),(.98,.2,.22,-.02)],navy,x=x)
        joint('Knee'+label,(x,.46,0),'Hip'+label)
        ball((x,.46,-.04),.19,iron)
        tub([(.12,.19,.2,.02),(.4,.21,.24,.0)],soot,x=x)
        joint('Ankle'+label,(x,.1,0),'Knee'+label)
        tub([(0,.25,.36,-.08),(.12,.25,.36,-.08),(.24,.18,.22,0)],soot,x=x)
        box((x,.09,-.36),(.2,.08,.1),brass,.03)

        joint('Arm'+label,(s*1.08,2.38,0),'Upper')
        ball((s*1.1,2.36,0),.32,navy)
        limb([(s*1.12,2.3,0),(s*1.3,1.75,.14),(s*1.28,1.5,.06)],(.24,.27,.2),navy_lit)
        ball((s*1.29,1.5,.06),.2,iron)
        limb([(s*1.29,1.5,.06),(s*1.28,.96,-.22)],(.25,.32),soot)
        box((s*1.28,.8,-.28),(.26,.2,.25),iron,.06)
        if s < 0:
            # The riot shield, taller than the pilot.
            rows = []
            for y,w in [(.3,.42),(.42,.56),(1.9,.6),(2.12,.5)]:
                rows.append([(-1.3+w*a,y,-.66+.2*a*a+e) for a,e in
                             [(-1,0),(-.5,0),(0,0),(.5,0),(1,0),(1,.08),(.5,.08),(0,.08),(-.5,.08),(-1,.08)]])
            rings(rows,navy)
            for i in range(6):
                for j in range(2):
                    if (i+j) % 2 == 0:
                        a = -.83+.332*i
                        box((-1.3+.58*a,1.02+.17*j,-.68+.2*a*a),(.095,.08,.02),bone,.006,1,(0,-.35*a,0))
            box((-1.3,1.62,-.675),(.34,.14,.03),soot,.01)
            beam((-1.3,.5,-.68),(-1.3,.92,-.68),.05,.03,brass)
        else:
            # And a truncheon carried back over the wrist.
            limb([(1.28,.78,-.6),(1.28,.8,-.24),(1.28,1.02,.5),(1.28,1.24,1.02)],(.1,.075,.12,.15),soot,8)
            lathe((1.28,.78,-.6),(0,0,-1),[(0,.12),(.06,.11)],brass,8)
    glow('ArmL')
    box((-1.3,1.62,-.70),(.27,.035,.02),danger,.005)
    chest_core(.52)


def bailiff():
    # Repossessions. A hunched docker with a winch on its back and a crane
    # hook where its right hand was.
    joint('Hull',(0,0,0),None)
    tub([(.92,.3,.26),(1.1,.42,.34),(1.4,.46,.36)],umber_dark)
    tub([(1.36,.5,.4),(1.7,.62,.46),(2.1,.7,.5,.03),(2.3,.56,.42,.05)],umber)
    for d in (-1,1):
        socket((0,1.85,d*.5),(0,0,d),.32,iron)
    beam((-.5,2.2,-.42),(.42,1.3,-.44),.07,.03,hazard)
    tub([(1.18,.52,.42),(1.32,.54,.44)],soot)
    joint('Upper',(0,2.15,0))
    tub([(2.14,.6,.46,.04),(2.4,.76,.5,.1),(2.62,.6,.4,.16)],umber)
    # Collar, jaw and a flat cap pulled low.
    tub([(2.3,.34,.26,-.42),(2.5,.3,.3,-.42),(2.58,.24,.24,-.38)],iron)
    box((0,2.38,-.68),(.27,.1,.08),soot,.03)
    for i in range(3):
        box((-.14+.14*i,2.46,-.72),(.04,.06,.03),bone,.01)
    tub([(2.62,.36,.42,-.46),(2.7,.38,.46,-.48),(2.82,.28,.32,-.36),(2.86,.12,.16,-.32)],umber_dark,8,.7)
    box((0,2.64,-.86),(.3,.03,.14),umber_dark,.015)
    # The winch: two flanges, a drum of chain and a crank.
    for s,_ in sides:
        lathe((s*.46,2.86,.42),(s,0,0),[(0,.56),(.08,.56),(.1,.46),(.13,.2),(.2,.1)],hazard,10)
        beam((s*.42,2.3,.3),(s*.5,2.84,.42),.07,.09,iron)
    lathe((0,2.86,.42),(1,0,0),[(-.44,.36),(.44,.36)],soot,10)
    for i in range(6):
        lathe((-.36+.145*i,2.86,.42),(1,0,0),[(-.06,.38),(0,.45),(.06,.38)],iron,10)
    glow('Upper')
    for s,_ in sides:
        box((s*.13,2.6,-.74),(.07,.028,.04),danger,.008)
    for s,label in sides:
        x = s*.34
        joint('Hip'+label,(x,1.05,0))
        limb([(x,1.05,0),(x*1.15,.74,-.16),(x,.5,-.02)],(.19,.2,.14),umber_dark)
        joint('Knee'+label,(x,.5,0),'Hip'+label)
        ball((x,.5,-.03),.16,iron)
        limb([(x,.5,-.02),(x,.12,.06)],(.13,.12),soot)
        joint('Ankle'+label,(x,.1,0),'Knee'+label)
        tub([(0,.22,.32,-.1),(.13,.21,.3,-.09),(.22,.14,.16,.02)],soot,x=x)
    joint('ArmL',(-.76,2.3,.02),'Upper')
    ball((-.78,2.3,.02),.2,umber)
    limb([(-.78,2.28,.02),(-.92,1.75,.1),(-.8,1.4,-.32)],(.17,.17,.12),umber)
    box((-.78,1.36,-.42),(.1,.1,.12),iron,.03)
    # A clipboard of what is coming back with it.
    box((-.7,1.5,-.58),(.26,.34,.02),soot,.008,1,(-.35,.2,0))
    box((-.705,1.49,-.615),(.21,.28,.012),paper,.003,1,(-.35,.2,0))
    for i in range(4):
        box((-.71,1.62-.1*i,-.678+.036*i),(.15-.03*(i%2),.016,.01),scarlet if i == 3 else soot,.003,1,(-.35,.2,0))
    joint('ArmR',(.84,2.36,.02),'Upper')
    ball((.88,2.36,.02),.34,hazard)
    beam((.92,2.3,.02),(1.16,1.62,.1),.2,.22,hazard,.8,.04)
    ball((1.16,1.58,.08),.24,iron)
    beam((1.16,1.56,.08),(1.12,.98,-.34),.17,.2,hazard,.75,.04)
    for i in range(3):
        beam((1.02+.02*i,1.42-.16*i,-.12-.12*i),(1.27+.0*i,1.36-.16*i,-.1-.12*i),.04,.13,soot,1,.01)
    joint('SwingHook0',(1.12,.92,-.38),'ArmR')
    lathe((1.12,.84,-.38),(0,-1,0),[(-.1,.15),(.04,.17),(.12,.1)],iron,8)
    limb([(1.12,.76,-.38),(1.12,.52,-.36),(1.12,.3,-.5),(1.12,.32,-.78),(1.12,.56,-.9)],(.07,.1,.11,.09,.02),iron)
    for i,(x,z) in enumerate([(-.42,.4),(.0,.46),(.42,.4)]):
        ribbon('SwingTail%d' % i,'Hull',(x,1.3,z),(x*.12,-.85,.12),.2,umber if i != 1 else umber_dark,2)
    chest_core(.5)


def runner():
    # A courier on sprung legs, all shin and streamer.
    joint('Hull',(0,0,0),None)
    tub([(1.4,.2,.22),(1.55,.3,.3),(1.85,.38,.4),(2.12,.3,.32)],mustard)
    tub([(1.34,.22,.24),(1.46,.27,.29)],soot)
    for d in (-1,1):
        socket((0,1.85,d*.42),(0,0,d),.3,soot)
    beam((-.34,2.12,-.3),(.36,1.5,-.32),.06,.03,soot)
    joint('Upper',(0,2.12,0))
    tub([(2.08,.3,.3),(2.22,.42,.34,.02),(2.34,.24,.26,.0)],bone)
    limb([(0,2.26,.02),(0,2.5,-.12),(0,2.66,-.3)],(.13,.11,.12),soot)
    # A long beak of a helmet with a swept crest.
    rings([[(a*w,y+b*h,z) for a,b in [(-1,-.5),(-.6,.6),(0,1),(.6,.6),(1,-.5),(0,-1)]]
           for y,z,w,h in [(2.62,-1.02,.03,.03),(2.68,-.72,.15,.12),(2.76,-.4,.23,.2),(2.84,-.04,.2,.18),(2.94,.34,.1,.09),(3.02,.7,.02,.02)]],mustard)
    beam((0,2.9,-.3),(0,3.24,.62),.025,.1,scarlet,.5)
    for s,label in sides:
        x = s*.27
        joint('Hip'+label,(x,1.42,0))
        ball((x,1.42,0),.19,soot)
        beam((x,1.42,0),(x*1.12,.98,-.34),.12,.17,mustard,.75,.03)
        joint('Knee'+label,(x*1.12,.96,-.34),'Hip'+label)
        ball((x*1.12,.96,-.34),.13,iron)
        beam((x*1.12,.96,-.34),(x*1.12,.38,.3),.075,.1,bone,.8,.02)
        limb([(x*1.12,.9,-.2),(x*1.12,.46,.32)],.03,iron,5)
        joint('Ankle'+label,(x*1.12,.36,.3),'Knee'+label)
        ball((x*1.12,.36,.3),.1,soot)
        # A curved blade for a foot.
        rows = [[(x*1.12+a*w,y+b*.03,z+b*.02) for a,b in [(-1,-1),(1,-1),(1,1),(-1,1)]]
                for y,z,w in [(.36,.3,.05),(.16,.27,.075),(.04,.06,.09),(.03,-.22,.1),(.1,-.44,.07)]]
        rings(rows,iron)
        joint('Arm'+label,(s*.42,2.2,.04),'Upper')
        ball((s*.44,2.2,.04),.15,soot)
        # Swept fins where arms would be.
        rings([[(s*(x+a*.03),y+b*h,z+c*l) for a,b,c in [(-1,0,-1),(1,0,-1),(1,1,1),(-1,1,1)]]
               for x,y,z,h,l in [(.46,2.2,.0,.02,.14),(.72,2.12,.3,.05,.2),(.98,1.98,.76,.03,.05)]],mustard)
        beam((s*.5,2.16,-.02),(s*.8,1.9,-.14),.05,.06,bone,.8)
        beam((s*.8,1.9,-.14),(s*.76,1.62,-.46),.045,.055,soot,.6)
        ribbon('SwingScarf'+label,'Upper',(s*.12,2.42,.12),(s*.22,-.1,1.7),.11,scarlet,4,.02)
    # The post.
    joint('SwingBag0',(.36,1.62,.1))
    box((.5,1.32,.12),(.13,.26,.32),scarlet,.04)
    box((.6,1.4,.12),(.06,.16,.33),soot,.02)
    box((.44,1.6,.1),(.07,.08,.1),paper,.01,1,(0,0,.2))
    glow('Upper')
    rings([[(a*w,y+b*.022,z) for a,b in [(-1,-1),(1,-1),(1,1),(-1,1)]]
           for y,z,w in [(2.72,-.76,.1),(2.77,-.56,.19),(2.81,-.34,.235)]],danger)
    chest_core(.42)


# --- Fliers ----------------------------------------------------------------------

def witness():
    # An eye that has seen you. The weak spot is the iris.
    joint('Hull',(0,0,0),None)
    def lid(sign, mat, r, low, high, inner):
        rows = []
        for j in range(4):
            a = low+(high-low)*j/3
            rows.append([(r*1.18*cos(a)*sin(tau*i/14),sign*r*sin(a),-r*cos(a)*cos(tau*i/14)) for i in range(14)])
        back = [[(x*inner,y*inner,z*inner) for x,y,z in row] for row in reversed(rows)]
        rings(rows+back,mat,True)
    lid(1,violet,.86,.42,1.42,.86)
    lid(-1,violet,.78,.5,1.4,.86)
    lid(1,bone,.93,.62,1.44,.9)
    lid(-1,bone,.84,.78,1.42,.9)
    for s,_ in sides:
        # Corners of the eye hold the lids apart.
        rings([[(s*x,b*h,a*w) for a,b in [(-1,0),(0,1),(1,0),(0,-1)]]
               for x,h,w in [(.72,.34,.42),(.98,.2,.24),(1.3,.03,.04)]],violet)
    # A brow over it, and a crown of lashes.
    for i in range(7):
        t = (i-3)/3
        a = Vector((.72*t,.72-.14*t*t,-.46+.12*t*t))
        b = Vector((1.15*t,1.5-.5*t*t,-.7+.3*t*t))
        beam(a,b,.075,.03,bone if i%2 else violet,.12,.008,(0,.4,1))
    for s,label in sides:
        joint('Wing'+label,(s*.86,.1,.1))
        for i in range(4):
            lift = .62-.42*i
            root = (s*.84,.12-.05*i,.12+.06*i)
            mid = (s*(1.5-.06*i),.12+lift*.55,.2+.12*i)
            tip = (s*(2.25-.2*i),.05+lift*1.05,.62+.2*i)
            rings([[Vector(p)+Vector((0,b*w,a*w)) for a,b in [(-1,-.18),(0,.28),(1,-.1),(0,-.28)]]
                   for p,w in [(root,.09),(mid,.2-.02*i),(tip,.01)]],bone if i%2==0 else violet)
    joint('Gimbal',(0,-.6,0))
    lathe((0,-.72,0),(0,-1,0),[(-.1,.12),(.0,.2),(.12,.16)],soot,8)
    ball((0,-.86,0),.13,danger,(0,1,0),8)
    lathe((0,0,-.47),(0,0,-1),[(0,.2),(.05,.17),(.07,.08)],soot,10)
    lathe((0,0,-.42),(0,0,-1),[(0,.36),(.06,.35),(.06,.29),(0,.29)],umber_dark,14,True)
    for i,x in enumerate([-.5,-.17,.17,.5]):
        ribbon('SwingVeil%d' % i,'Hull',(x,-.56+.12*abs(x),.3),(x*.35,-1.55+.5*abs(x),.5),.13,violet if i%3 else bone,4,.018)
    eye_core(.5)


def informant():
    # A trench coat with nobody in it. The ears hear everything.
    joint('Hull',(0,0,0),None)
    def collar(s):
        rings([[(s*x,y,z),(s*(x+.05),y+.01,z+.02),(s*(x+.05+f),t,z*1.05+.02),(s*(x+f),t+.02,z*1.05)]
               for x,y,z,t,f in [(.16,-.52,-.62,-.18,.05),(.44,-.42,-.5,.2,.14),(.62,-.32,-.12,.46,.18),(.58,-.3,.32,.5,.14),(.3,-.34,.58,.5,.06)]],olive)
    for s,_ in sides:
        collar(s)
        # Lapels
        panel([(s*.05,-1.02,-.5),(s*.2,-.5,-.66),(s*.5,-.42,-.54),(s*.36,-.78,-.6)],olive_dark,.05,.01)
        box((s*.62,-.42,.06),(.16,.05,.24),olive_dark,.015,1,(0,0,-s*.5))
    tub([(-1.12,.36,.3),(-.86,.44,.36),(-.56,.6,.46),(-.4,.5,.4)],olive,10,.7)
    tub([(-1.2,.39,.33),(-1.08,.4,.34)],soot,10,.7)
    box((.0,-1.14,-.36),(.08,.07,.03),brass,.01)
    for i in range(2):
        for s,_ in sides:
            ball((s*.14,-.72-.18*i,-.43+.03*i),.035,brass,(0,0,1),6)
    # The hat
    tub([(.56,.78,.82,-.04),(.6,.84,.9,-.05),(.66,.6,.62,0)],soot,12,.9)
    tub([(.62,.46,.5),(.86,.44,.48,.02),(1.06,.36,.42,.04),(1.0,.12,.3,.04)],soot,10,.8)
    tub([(.64,.475,.515),(.75,.47,.51)],scarlet,10,.8)
    lathe((0,.5,0),(0,1,0),[(0,.3),(.08,.36)],soot,10)
    for s,label in sides:
        joint('Wing'+label,(s*.6,.02,.06))
        limb([(s*.55,.0,.06),(s*.92,.12,.12)],(.07,.05),iron)
        p = (s*1.24,.18,.06)
        ax = (s*.34,.1,-1)
        lathe(p,ax,[(-.2,.1),(-.12,.3),(.04,.52),(.17,.64),(.2,.62),(.08,.48),(-.06,.26),(-.1,.06)],olive_dark if s < 0 else olive,12)
        lathe(p,ax,[(.15,.66),(.22,.67),(.22,.6),(.15,.6)],brass,12,True)
        limb([Vector(p)+Vector(ax)*-.05,Vector(p)+Vector(ax)*.34],(.03,.02),iron,5)
        ball(Vector(p)+Vector(ax)*.36,.06,danger,ax,6)
        # Empty sleeves
        ribbon('SwingSleeve'+label,'Hull',(s*.62,-.46,.02),(s*.24,-1.0,-.1),.15,olive,3,.11,False)
    joint('Gimbal',(0,-.6,0))
    box((0,-.62,-.56),(.17,.12,.13),soot,.03)
    lathe((0,-.62,-.68),(0,0,-1),[(0,.1),(.1,.11),(.12,.07)],iron,8)
    lathe((0,-.62,-.78),(0,0,-1),[(0,.07),(.03,.05)],danger,8)
    for i,(x,z) in enumerate([(-.3,-.14),(.3,-.14),(-.2,.26),(.2,.26)]):
        ribbon('SwingTail%d' % i,'Hull',(x,-1.14,z),(x*.9,-1.05,.24),.22,olive if i%3 else olive_dark,3,.03)
    eye_core(.44)


def surveyor():
    # A theodolite on the wing, with its stakes in racks.
    joint('Hull',(0,0,0),None)
    tub([(.52,.3,.3),(.66,.36,.36),(.78,.28,.3)],soot)
    lathe((0,.98,-.72),(0,0,1),[(0,.2),(.12,.21),(.2,.16),(.9,.14),(1.1,.19),(1.3,.18)],orange,10)
    lathe((0,.98,-.72),(0,0,-1),[(0,.15),(.02,.13)],danger,10)
    box((0,.8,.0),(.12,.12,.2),iron,.03)
    lathe((0,1.24,.0),(0,1,0),[(-.1,.05),(.04,.05),(.05,.09),(.12,.05)],brass,8)
    tub([(-.7,.26,.26),(-.56,.34,.34),(-.5,.28,.28)],soot)
    joint('SpinRing',(0,0,0))
    lathe((0,0,0),(1,0,0),[(-.07,.74),(-.05,.8),(.05,.8),(.07,.74),(.04,.68),(-.04,.68)],bone,24,True)
    for i in range(24):
        a = tau*i/24
        long = i % 6 == 0
        beam((0,.72*cos(a),.72*sin(a)),(0,(.9 if long else .82)*cos(a),(.9 if long else .82)*sin(a)),.05 if long else .03,.025,orange if long else soot,1,.004,(1,0,0))
    for s,label in sides:
        joint('Wing'+label,(s*.42,.56,.06))
        beam((s*.3,.62,.06),(s*.86,.68,.1),.08,.1,iron)
        # Three striped stakes fanned out as a wing.
        for i in range(3):
            base = Vector((s*(.6+.12*i),.7-.05*i,-.62+.34*i))
            tip = Vector((s*(2.1-.2*i),.98-.34*i,.36+.5*i))
            for j in range(6):
                beam(base+(tip-base)*(j/6),base+(tip-base)*((j+1)/6),.055,.055,orange if j%2 else bone,1,.008)
            beam(tip,tip+(tip-base).normalized()*.26,.055,.055,iron,.05,.004)
        # The flag at the end of the longest.
        ribbon('SwingFlag'+label,'Wing'+label,(s*1.95,.92,.3),(s*.1,-.12,.7),.14,scarlet,3,.018)
    joint('Gimbal',(0,-.6,0))
    lathe((0,-.7,0),(0,-1,0),[(-.06,.12),(.02,.2),(.14,.17)],orange,8)
    lathe((0,-.84,0),(0,-1,0),[(0,.12),(.05,.09)],danger,8)
    for i in range(3):
        a = tau*i/3
        out = Vector((sin(a),0,cos(a)))
        name = 'SwingLeg%d' % i
        joint(name,tuple(out*.28+Vector((0,-.58,0))))
        top = out*.28+Vector((0,-.56,0))
        mid = out*.62+Vector((0,-1.2,0))
        end = out*.86+Vector((0,-1.95,0))
        beam(top,mid,.055,.07,bone,1,.012,tuple(out.cross(Vector((0,1,0)))))
        beam(mid,end,.04,.05,orange,1,.01,tuple(out.cross(Vector((0,1,0)))))
        ball(mid,.08,iron,(0,1,0),6)
        beam(end,end+Vector((0,-.28,0))+out*.06,.045,.045,brass,.05,.004)
    eye_core(.46)


# --- Towers ----------------------------------------------------------------------

def turnkey():
    # A cell on legs, and it carries the keys.
    joint('Hull',(0,0,0),None)
    tub([(.92,.8,.62),(1.1,1.12,.78),(1.32,1.16,.8)],iron)
    tub([(2.92,1.1,.78),(3.06,1.18,.84),(3.14,.9,.66,.06)],iron)
    tub([(1.28,.86,.52,.05),(2.96,.86,.52,.05)],soot)
    for x,z in [(-1.02,-.66),(-1.02,0),(-1.02,.66),(1.02,-.66),(1.02,0),(1.02,.66),(-.76,.72),(.76,.72)]:
        limb([(x,1.26,z),(x*1.03,2.1,z*1.05),(x,2.96,z)],.06,verdigris)
    # Bars bend up into a cage over the crown.
    for i in range(8):
        a = tau*(i+.5)/8
        x,z = sin(a),cos(a)
        limb([(x*.86,3.08,.2+z*.6),(x*.92,3.5,.2+z*.7),(x*.6,3.92,.2+z*.46),(x*.12,4.06,.2+z*.1)],.05,verdigris,5)
    lathe((0,4.06,.2),(0,1,0),[(-.05,.2),(.05,.22),(.1,.1),(.2,.06)],verdigris,8)
    lathe((0,4.36,.2),(0,0,1),[(-.05,.16),(.05,.16),(.05,.09),(-.05,.09)],verdigris,10,True)
    # The door: riveted plate with a barred window and a hatch.
    box((0,2.02,-.86),(.84,.9,.1),verdigris,.05)
    box((0,2.02,-.96),(.7,.76,.03),iron,.02)
    box((0,2.42,-.985),(.42,.2,.03),soot,.01)
    for i in range(6):
        beam((-.35+.14*i,2.2,-1.04),(-.35+.14*i,2.64,-1.04),.02,.02,verdigris,1,.005)
    box((0,1.68,-1.0),(.3,.09,.04),verdigris,.02)
    lathe((.5,1.98,-1.0),(0,0,-1),[(0,.13),(.05,.12),(.07,.05)],brass,8)
    for sx in (-1,1):
        for y in (1.34,1.74,2.3,2.7):
            ball((sx*.76,y,-.97),.045,brass,(0,0,1),6)
    glow('Hull')
    for s,_ in sides:
        box((s*.18,2.44,-1.0),(.12,.075,.02),danger,.012,1,(0,0,s*.25))
    for s,label in sides:
        x = s*.66
        joint('Leg'+label,(x,1.1,.05))
        limb([(x,1.12,.05),(x*1.12,.6,0),(x*1.1,.3,.04)],(.3,.27,.24),soot)
        tub([(.34,.3,.32,.02),(.78,.34,.36,.02),(.96,.24,.26,.04)],iron,x=x*1.1)
        tub([(0,.4,.52,-.08),(.18,.4,.52,-.08),(.36,.28,.32,0)],verdigris,x=x*1.1)
        # A key as long as the pilot is tall, bow at the shoulder.
        joint('Arm'+label,(s*1.36,2.62,.0))
        ball((s*1.3,2.62,0),.32,iron)
        X = s*1.62
        lathe((X,2.6,0),(1,0,0),[(-.1,.5),(.1,.5),(.1,.3),(-.1,.3)],brass,10,True)
        limb([(X,2.14,0),(X,.62,-.12)],(.13,.12),brass,8)
        for y in (2.02,1.86):
            lathe((X,y,-.02),(0,1,0),[(-.05,.2),(.05,.2)],brass,8)
        for y,l in [(.92,.44),(.72,.3),(.56,.5)]:
            box((X,y,-.12-l*.5),(.09,.075,l*.5),brass,.02)
        limb([(s*1.3,2.5,0),(X*.96,1.9,-.02),(X*.98,1.46,-.04)],(.2,.18,.16),soot)
        box((X,1.36,-.05),(.2,.16,.22),iron,.05)
    joint('Mortar',(0,2.95,.62))
    lathe((0,2.95,.62),(0,.55,.84),[(-.1,.26),(.5,.24),(.55,.28),(.66,.28),(.66,.18),(.2,.18)],soot,8)
    # Everyone else's keys.
    joint('SwingKeys0',(-1.1,1.3,-.5))
    lathe((-1.16,1.08,-.55),(.3,0,1),[(-.03,.26),(.03,.26),(.03,.2),(-.03,.2)],iron,12,True)
    for i in range(3):
        joint('SwingKeys0%s' % 'ABC'[i],(-1.28+.12*i,.86,-.56),'SwingKeys0')
        q = Vector((-1.28+.12*i,.84,-.56))
        lathe(q+Vector((0,-.07,0)),(.2,0,1),[(-.025,.09),(.025,.09),(.025,.05),(-.025,.05)],brass,8,True)
        beam(q+Vector((0,-.15,0)),q+Vector((0,-.44-.06*(i%2),0)),.025,.025,brass,1,.004)
        box(q+Vector((.06,-.4,0)),(.05,.05,.02),brass,.006)
    tower_core()


def magistrate():
    # The bench, and the wig. A robe that drags along the floor.
    joint('Hull',(0,0,0),None)
    tub([(1.0,1.0,.8,.02),(1.7,.96,.74),(2.4,1.06,.72),(2.74,.94,.6),(2.9,.5,.42)],robe,10,.7)
    for d,mat in ((-.02,crimson),):
        panel([(-.36,2.76,-.62),(-.16,1.0,-.86),(-.48,1.0,-.84),(-.72,2.7,-.56)],mat,.07,.02)
        panel([(.36,2.76,-.62),(.72,2.7,-.56),(.48,1.0,-.84),(.16,1.0,-.86)],mat,.07,.02)
    # Jabot
    for i in range(3):
        panel([(-.12-.05*i,2.72-.24*i,-.68-.03*i),(.12+.05*i,2.72-.24*i,-.68-.03*i),
               (.18+.05*i,2.42-.24*i,-.74-.03*i),(0,2.34-.24*i,-.8-.03*i),(-.18-.05*i,2.42-.24*i,-.74-.03*i)],paper,.05,.012)
    socket((0,2.05,.84),(0,0,1),.62,crimson,.16)
    # A head of nothing between two falls of curls.
    tub([(2.76,.4,.36,-.24),(3.0,.46,.44,-.24),(3.2,.4,.4,-.16)],soot,10,.8)
    for s,_ in sides:
        for i in range(5):
            y = 3.16-.27*i
            x = s*(.6+.075*i)
            r = .19+.012*i
            lathe((x,y,-.24+.02*i),(0,0,1),[(-.4,r*.55),(-.36,r),(.3,r),(.34,r*.55)],bone if i%2 else paper,8)
            lathe((x,y,-.65+.02*i),(0,0,-1),[(-.02,r*.5),(.03,r*.36)],umber_dark,8)
        limb([(s*.12,3.42,-.62),(s*.5,3.42,-.5),(s*.7,3.3,-.1),(s*.66,3.2,.5)],(.12,.17,.19,.14),paper,8)
    for i in range(3):
        lathe((0,3.12-.24*i,.62+.05*i),(1,0,0),[(-.5,.08),(-.46,.16),(.46,.16),(.5,.08)],paper if i%2 else bone,8)
    glow('Hull')
    for s,_ in sides:
        beam((s*.09,2.97,-.7),(s*.3,3.06,-.66),.035,.03,danger,.5,.006,(0,0,1))
    for s,label in sides:
        x = s*.5
        joint('Leg'+label,(x,1.15,.05))
        rings([[(s*(.02+a*.92*f),y,b*.8*f+.02) for a,b in
                [(0,-1),(.55,-.94),(.94,-.5),(1,.1),(.8,.72),(.3,1),(0,1),(0,.0)]]
               for y,f in [(.1,1.24),(.5,1.14),(1.14,1.0)]],robe)
        rings([[(s*(.02+a*.94*f),y,b*.82*f+.02) for a,b in
                [(0,-1),(.55,-.94),(.94,-.5),(1,.1),(.8,.72),(.3,1),(0,1),(0,.0)]]
               for y,f in [(.03,1.27),(.16,1.24)]],crimson)
        joint('Arm'+label,(s*1.08,2.5,0))
        ball((s*1.08,2.48,0),.34,robe)
        rings([[(s*x+a*w,y+b*.1*0,z+b*d) for a,b in [(-1,-1),(1,-1),(1,1),(-1,1)]]
               for x,y,z,w,d in [(1.1,2.52,0,.2,.24),(1.34,1.92,-.05,.24,.3),(1.4,1.42,-.3,.3,.42),(1.4,1.36,-.32,.22,.32)]],robe)
        rings([[(s*x+a*w,y,z+b*d) for a,b in [(-1,-1),(1,-1),(1,1),(-1,1)]]
               for x,y,z,w,d in [(1.395,1.5,-.28,.31,.42),(1.4,1.38,-.31,.33,.45)]],crimson)
        box((s*1.4,1.24,-.42),(.14,.16,.16),bone,.04)
        if s > 0:
            limb([(1.4,1.5,-.3),(1.4,1.24,-.44),(1.4,.62,-.92)],(.08,.08,.075),umber,6)
            lathe((1.4,.56,-.96),(0,.62,-.8),[(-.52,.3),(-.46,.34),(-.34,.34),(-.3,.27),(.3,.27),(.34,.34),(.46,.34),(.52,.3)],umber,10)
            for t in (-.4,.4):
                lathe(Vector((1.4,.56,-.96))+Vector((0,.62,-.8))*t,(0,.62,-.8),[(-.045,.36),(.045,.36)],brass,10)
        else:
            # The sentence, unrolled.
            lathe((-1.4,1.22,-.5),(1,0,0),[(-.36,.05),(-.3,.12),(.3,.12),(.36,.05)],umber,8)
            ribbon('SwingScroll','ArmL',(-1.4,1.18,-.58),(0,-.95,-.06),.27,paper,3,.02,False)
    joint('Mortar',(0,2.7,.7))
    for s,_ in sides:
        lathe((s*.62,2.62,.72),(s*.12,.8,.6),[(-.3,.2),(.5,.17),(.54,.23),(.68,.23),(.68,.14),(.2,.13)],iron,8)
    tower_core(3.36)


def locksmith():
    # A padlock that picks you.
    joint('Hull',(0,0,0),None)
    tub([(.98,.86,.52),(1.16,1.14,.7),(2.5,1.2,.74),(2.74,1.02,.6)],teal,8,.4)
    tub([(1.06,1.08,.66),(1.3,1.18,.76)],brass,8,.4)
    tub([(2.4,1.22,.77),(2.6,1.12,.7)],brass,8,.4)
    # The shackle, over the crown.
    path = [(-.78,2.6,.2)]+[(-.78*cos(pi*i/8),3.3+.92*sin(pi*i/8),.2) for i in range(9)]+[(.78,2.6,.2)]
    limb(path,.17,iron,8)
    for s,_ in sides:
        lathe((s*.78,2.72,.2),(0,1,0),[(-.06,.27),(.08,.27),(.12,.2)],brass,8)
    socket((0,2.05,.82),(0,0,1),.62,brass,.16)
    # The plate and the keyhole.
    lathe((0,1.92,-.74),(0,0,-1),[(0,.86),(.08,.86),(.12,.78)],iron,16)
    glow('Hull')
    lathe((0,2.04,-1.0),(0,0,-1),[(0,.17),(.03,.15)],danger,10)
    panel([(-.07,2.0,-1.015),(.07,2.0,-1.015),(.14,1.62,-1.015),(-.14,1.62,-1.015)],danger,.04,.008)
    joint('SpinDial',(0,1.92,-.86))
    lathe((0,1.92,-.86),(0,0,-1),[(0,.74),(.1,.74),(.14,.64),(.14,.42),(0,.42)],brass,16,True)
    for i in range(16):
        a = tau*i/16
        o = Vector((sin(a),cos(a),0))
        beam(Vector((0,1.92,-1.0))+o*.5,Vector((0,1.92,-1.0))+o*(.7 if i%4==0 else .6),.03 if i%4 else .05,.02,soot,1,.004,(0,0,1))
    for i in range(8):
        a = tau*(i+.5)/8
        o = Vector((sin(a),cos(a),0))
        box(Vector((0,1.92,-.92))+o*.77,(.07,.05,.06),iron,.015,1,(0,0,-a))
    for s,label in sides:
        x = s*.7
        joint('Leg'+label,(x,1.12,.05))
        ball((x,1.1,.05),.28,iron)
        beam((x,1.1,.05),(x*1.5,.72,-.1),.18,.2,teal,.85,.04)
        ball((x*1.5,.7,-.1),.2,brass)
        beam((x*1.5,.7,-.1),(x*1.42,.1,.12),.13,.16,iron,.9,.03)
        tub([(0,.3,.44,-.08),(.14,.3,.44,-.08),(.26,.17,.2,.06)],soot,x=x*1.42)
        # Picks: one hooked, one with a wave in it.
        joint('Arm'+label,(s*1.26,2.44,0))
        ball((s*1.28,2.44,0),.29,brass)
        beam((s*1.32,2.42,0),(s*1.66,1.86,.22),.13,.15,iron,.8,.03)
        ball((s*1.66,1.84,.22),.17,brass)
        if s < 0:
            limb([(-1.66,1.84,.22),(-1.72,1.3,-.2),(-1.7,.92,-.6),(-1.66,.86,-.94),(-1.62,1.08,-1.2),(-1.6,1.26,-1.16)],(.09,.075,.07,.06,.05,.03),iron)
        else:
            limb([(1.66,1.84,.22),(1.72,1.42,-.1),(1.7,1.22,-.36),(1.7,1.0,-.42),(1.68,.94,-.7),(1.66,.72,-.8),(1.64,.66,-1.12)],(.09,.08,.07,.07,.06,.05,.02),iron)
        limb([(s*1.4,2.3,.12),(s*1.74,1.9,.34)],.03,brass,5)
    joint('Mortar',(0,2.7,.6))
    box((0,2.86,.62),(.3,.12,.18),iron,.04)
    tower_core(3.24)


# --- The Landlord ----------------------------------------------------------------

def landlord():
    # The house itself, in its good coat. Built at full size.
    joint('Hull',(0,0,0),None)
    # Waistcoat down the middle, coat flaring out around it.
    tub([(2.4,1.7,1.3,-.2),(5.2,2.1,1.7,-.2),(8.6,2.5,1.75,-.15),(11.0,2.2,1.5,-.1)],coat_lit,8,.55)
    for i in range(5):
        lathe((0,9.2-1.25*i,-2.0+.04*i),(0,0,-1),[(0,.26),(.12,.22),(.16,.08)],brass,8)
    pipe([(-1.0,6.6,-1.85),(-.5,5.9,-2.1),(.1,5.8,-2.1),(.8,6.4,-1.9)],.09,brass,5)
    for s,_ in sides:
        # Each half of the coat, open at the front.
        rows = []
        for y,w,d,g in [(.9,4.3,3.5,1.5),(3.2,3.6,3.0,1.15),(6.4,2.75,2.25,.72),(8.8,2.9,2.15,.95),(10.8,3.3,2.0,1.35)]:
            rows.append([(s*g,y,-d*.92),(s*w*.72,y,-d*.86),(s*w,y,-d*.4),(s*w,y,d*.4),(s*w*.7,y,d*.9),(0,y,d),
                         (0,y,d*.8),(s*w*.62,y,d*.74),(s*w*.86,y,d*.3),(s*w*.86,y,-d*.3),(s*w*.62,y,-d*.7),(s*g,y,-d*.78)])
        rings(rows,coat)
        # Lapels, turned out to show the lining.
        panel([(s*.95,8.0,-2.25),(s*1.45,11.1,-2.0),(s*2.9,10.9,-1.95),(s*2.6,9.7,-2.2),(s*2.9,9.4,-2.2)],coat_lit,.22,.05)
        panel([(s*.8,1.0,-3.35),(s*1.25,1.0,-3.4),(s*.98,6.3,-2.25),(s*.72,6.3,-2.2)],coat_lit,.16,.04)
        # Shoulders like a shop awning, and cuffs with nothing in them.
        tub([(10.2,1.5,1.9,0),(11.2,1.9,2.2,0),(11.9,1.1,1.7,0)],coat,8,.5,s*2.9)
        for i in range(4):
            box((s*(3.0+.45*i),11.25-.16*i,0),(.12,.62-.1*i,2.1-.15*i),coat_lit if i%2 else bone,.05,1,(0,0,-s*.5))
        beam((s*2.35,5.4,-2.0),(s*3.2,5.1,-1.5),.5,.12,coat_lit)
    # Fur at the neck
    for i in range(9):
        a = -2.35+4.7*i/8
        ball((2.0*sin(a),11.7+.2*cos(a),-1.55*cos(a)+.1),.75,bone if i%2 else paper,(cos(a),.2,sin(a)),7)
    tub([(11.4,1.0,.95),(12.6,.85,.8)],soot,8,.6)

    joint('Head',(0,12.3,0))
    y = 12.55
    tub([(y,1.75,1.5),(y+.35,2.0,1.7),(y+.5,1.9,1.6)],brick_dark,8,.28)
    tub([(y+.45,1.8,1.55),(y+3.3,2.12,1.72),(y+3.6,2.2,1.8)],brick,8,.28)
    # Loose bricks catch the light.
    for i in range(16):
        r = (i*37 % 16)/16
        a = 1 if i%2 else -1
        box((a*(1.86+.09*(i//4)*.5),y+.8+.62*(i//4)+.16*(i%3),-1.0+2.0*r),(.08,.12,.27),brick_dark,.02)
        box((-1.6+3.2*((i*7%16)/15),y+.75 if i<8 else y+3.25,(-1.64 if i%2 else 1.64)),(.25,.1,.06),brick_dark,.02)
    # A steep roof with a lean to it.
    tub([(y+3.5,2.65,2.3),(y+3.75,2.7,2.35),(y+5.1,1.5,1.2,0,.18),(y+5.3,1.55,1.25,0,.2),(y+6.7,.3,.25,0,.6)],roof,8,.3)
    for i in range(3):
        tub([(y+3.95+.42*i,2.5-.36*i,2.16-.34*i,0,.05*i),(y+4.08+.42*i,2.5-.36*i,2.16-.34*i,0,.05*i)],iron,8,.3)
    limb([(.6,y+6.6,0),(.62,y+7.5,0)],.05,brass,5)
    box((.72,y+7.3,0),(.42,.12,.03),brass,.01)
    # The chimney goes where it likes.
    tub([(y+3.8,.45,.45,.5,1.35),(y+5.4,.42,.42,.55,1.5),(y+6.5,.4,.4,.5,1.75)],brick,8,.25)
    tub([(y+6.4,.55,.55,.5,1.75),(y+6.7,.55,.55,.5,1.78)],bone,8,.25)
    for j in (-.18,.18):
        lathe((1.78+j,y+6.7,.5),(0,1,0),[(0,.14),(.45,.17),(.5,.12)],umber,6)
    for d in (-1,1):
        for s,_ in sides:
            x = s*1.0
            # Window frames, with hoods that slope into a scowl.
            beam((x-s*.72,14.95,d*1.76),(x+s*.78,15.5,d*1.76),.2,.34,bone,1,.04)
            box((x,13.62,d*1.78),(.78,.1,.2),bone,.03)
            for k in (-1,1):
                box((x+k*.68,14.35,d*1.72),(.09,.75,.12),bone,.02)
            box((x,14.4,d*1.86),(.05,.72,.05),roof,.01)
            box((x,14.4,d*1.86),(.62,.045,.05),roof,.01)
    # The front door, half open, with teeth for a doorstep.
    box((0,13.28,-1.72),(.95,.5,.12),soot,.03)
    for i in range(6):
        box((-.75+.3*i,13.62-.03*abs(i-2.5),-1.84),(.11,.13,.05),paper,.02)
        box((-.75+.3*i,12.95,-1.84),(.11,.11,.05),paper,.02)
    glow('Head')
    box((0,13.27,-1.82),(.82,.09,.04),danger,.02)
    # Every key to every room, on a hoop at the hip.
    joint('SwingKeys0',(3.3,5.6,-.6))
    lathe((3.95,4.7,-.6),(1,0,.2),[(-.08,.85),(.08,.85),(.08,.68),(-.08,.68)],brass,12,True)
    for i in range(5):
        a = -1.1+.55*i
        p = Vector((3.95,4.7-.8*cos(a),-.6+.8*sin(a)))
        joint('SwingKeys0%s' % 'ABCDE'[i],tuple(p),'SwingKeys0')
        lathe(p+Vector((0,-.25,0)),(1,0,.2),[(-.05,.28),(.05,.28),(.05,.15),(-.05,.15)],brass,8,True)
        beam(p+Vector((0,-.45,0)),p+Vector((0,-1.5-.25*(i%2),0)),.075,.075,brass,1,.015)
        box(p+Vector((0,-1.35,-.17)),(.07,.09,.16),brass,.02)
        box(p+Vector((0,-1.1,-.13)),(.07,.07,.12),brass,.02)
    for i,(x,z,w) in enumerate([(-2.6,2.6,1.3),(0,3.2,1.4),(2.6,2.6,1.3),(-3.9,.2,1.0),(3.9,.2,1.0)]):
        ribbon('SwingTail%d' % i,'Hull',(x,2.6,z),(x*.22,-2.9,.5 if z > 1 else .1),w,coat if i%2 else coat_lit,3,.12)
    group('Core')
    for d in (-1,1):
        for s,_ in sides:
            box((s*1.0,14.42,d*1.77),(.64,.74,.07),heart,.02)


def landlord_hand():
    # The left glove. The game mirrors it for the right.
    joint('Hull',(0,0,0),None)
    tub([(1.25,1.35,1.1),(1.5,1.55,1.25),(2.9,1.3,1.05,.0,0)],coat,8,.5)
    tub([(1.0,1.2,.95),(1.35,1.28,1.02)],brass,8,.5)
    tub([(-.95,1.36,.62,-.05),(-.2,1.5,.78),(.7,1.25,.72),(1.1,.95,.68)],paper,8,.4)
    for i in range(4):
        x = -1.05+.7*i
        long = [.86,1.08,1.0,.78][i]
        beam((x,-.8,-.05),(x*1.04,-.8-long,-.42),.31,.33,paper,.95,.09)
        beam((x*1.04,-.72-long,-.38),(x*1.0,-1.1-long*1.55,-.2),.29,.3,bone,.7,.09)
    beam((1.2,.45,-.2),(2.0,-.25,-.62),.36,.38,paper,.9,.1)
    beam((1.95,-.2,-.6),(1.95,-1.0,-.95),.31,.33,bone,.75,.1)
    for i in range(3):
        beam((-.7+.7*i,.55,.76),(-.76+.76*i,-.35,.82),.05,.05,soot,1,.01)
    glow('Hull')
    lathe((0,.2,.8),(0,0,1),[(0,.26),(.06,.22),(.09,.1)],danger,8)
    group('Core')
    box((0,1.18,0),(.02,.02,.02),brass,.002)


# --- Building --------------------------------------------------------------------

def shade(ob):
    """Darken towards the feet, so the paint never looks like one flat plastic."""
    low = min(v.co.z for v in ob.data.vertices)
    high = max(v.co.z for v in ob.data.vertices)
    colours = ob.data.color_attributes['Occlusion']
    for v in ob.data.vertices:
        t = (v.co.z-low)/max(.001,high-low)
        f = .58+.42*min(1,t*1.35)
        c = colours.data[v.index].color
        colours.data[v.index].color = (c[0]*f,c[1]*f*.99,c[2]*(f*.92+.08),1)


def export(make):
    groups.clear()
    pivots.clear()
    parents.clear()
    make()
    objects = {name:build_mesh(name) for name in groups}
    core = objects.pop('Core')
    lights = {name:objects.pop(name) for name in list(objects) if name.startswith('Edges_')}
    bake(list(objects.values()),2.4 if make.__name__.startswith("landlord") else .45)
    for ob in [core,*lights.values()]:
        bake([ob],.131)
    body = bind(objects,parents,'Armor')
    body.data.name = 'Armor'
    shade(body)
    rig = body.parent
    for name,ob in lights.items():
        ob.parent = rig
        ob.parent_type = 'BONE'
        ob.parent_bone = name[6:]
        joint_bone = rig.data.bones[ob.parent_bone]
        # Blender parents at the tail, while the glTF joint is at the head.
        ob.matrix_basis = (joint_bone.matrix_local @ Matrix.Translation((0,joint_bone.length,0))).inverted()
    bpy.context.view_layer.update()
    bpy.ops.object.select_all(action='DESELECT')
    made = [body,rig,core,*lights.values()]
    for ob in made:
        ob.select_set(True)
    dest = here.parent/'godot'/'art'/(make.__name__+'.glb')
    bpy.ops.export_scene.gltf(filepath=str(dest),export_format='GLB',use_selection=True,
                              export_tangents=True,export_animations=False,
                              export_vertex_color='ACTIVE',export_all_vertex_colors=True)
    print('BUILT',make.__name__,sum(len(ob.data.polygons) for ob in made if ob.type == 'MESH'))
    for ob in made:
        bpy.data.objects.remove(ob)
    for mesh in list(bpy.data.meshes):
        bpy.data.meshes.remove(mesh)
    for arm in list(bpy.data.armatures):
        bpy.data.armatures.remove(arm)


asked = sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else []
agents = (constable,bailiff,runner,witness,informant,surveyor,turnkey,magistrate,locksmith,landlord,landlord_hand)
for make in [each for each in agents if each.__name__ in asked] or agents:
    export(make)
