"""blender -b -t 0 -P art/build_enemies.py -- [name ...] [--preview]

Names, such as skitterer weaver, build only those machines."""
from math import pi
from pathlib import Path
import sys

import bpy
from mathutils import Vector, Matrix

here = Path(__file__).resolve().parent
sys.path.insert(0, str(here))
bpy.ops.wm.read_factory_settings(use_empty=True)
from surfaces import (group, groups, pivots, build_mesh, bake, bind, material, xyz,
                      rings, loft, lathe, panel, pipe, rubber, plate, rim, shell,
                      ivory, glass, gold, cyan)

slate = material('Slate ceramic', '536185', .16, .41)
ink = material('Midnight ceramic', '252d49', .14, .45)
warning = material('Warning', 'ff3921', .06, .32, 1.7)
amber = material('Beacon', 'ffb52d', .08, .31, 1.35)
heart = material('Reactor', 'ffdc61', .03, .29, 1.82)

sides = [(-1, 'L'), (1, 'R')]
front = (0, 0, -1)
back = (0, 0, 1)
down = (0, -1, 0)


def visor(y, z, span, rise, depth, width, light):
    # Wrap a luminous aperture and gasket around the face shield.
    for scale, dz, mat in [(1.65,.014,rubber),(1,0,light)]:
        rows = []
        for i in range(25):
            t = i/12-1
            w = width*scale*(1-.5*t*t)
            rows.append([(span*t,y+rise*abs(t)**1.25+h,z+depth*t*t+dz+d)
                         for h,d in [(-w,.038),(-w,.006),(-.8*w,0),(.8*w,0),(w,.006),(w,.038)]])
        rings(rows,mat)


parents = {}


def joint(name, pivot, parent='Hull'):
    group(name,pivot)
    parents[name] = parent


def leaf(path, across, mat, arch=1.0):
    """A curved blade: shells, wings, horns and claws. Each step of the path is
    a point, a half width and a thickness."""
    a = Vector(across).normalized()
    rows = []
    for i,(p,w,t) in enumerate(path):
        along = Vector(path[min(i+1,len(path)-1)][0])-Vector(path[max(i-1,0)][0])
        side = (a-along*a.dot(along)/along.length_squared).normalized()
        n = along.cross(side).normalized()
        rows.append([Vector(p)+side*(w*x)+n*(t*y*arch) for x,y in
                     [(-1,0),(-.6,.7),(0,1),(.6,.7),(1,0),(.5,-.4),(-.5,-.4)]])
    rings(rows,mat)


def cell(p, axis, r):
    """The socket of a power cell. Its light goes in the Core group."""
    lathe(p,axis,[(-.16,r*1.32),(.03,r*1.36),(.09,r*1.2),(.05,r*1.02),(-.16,r*1.0)],ink,8,True)
    lathe(p,axis,[(.02,r*1.14),(.10,r*1.12),(.10,r*1.0),(.0,r*.98)],gold,8,True)


def light(p, axis, r):
    lathe(p,axis,[(-.12,r),(.04,r),(.12,r*.8)],amber,8)
    lathe(p,axis,[(.08,r*.68),(.17,r*.58),(.22,r*.3)],heart,8)


def segments(name, parent, path, radii, light_mat, dark_mat):
    """A jointed tail. Every piece hangs from the last, so it trails."""
    for i in range(len(path)-1):
        p,q = Vector(path[i]),Vector(path[i+1])
        joint('%s%d' % (name,i),tuple(p),parent)
        parent = '%s%d' % (name,i)
        axis = q-p
        d = axis.length
        r,e = radii[i],radii[i+1]
        lathe(p,axis,[(-.05*d,r*.6),(.2*d,r*.86),(.95*d,e*.9),(1.08*d,e*.5)],dark_mat,8)
        # A plate over the back of each piece.
        lift = Vector((0,1,0))
        leaf([(p+lift*r*.55,r*.75,r*.35),(p+axis*.45+lift*r*.75,r*1.02,r*.42),(q+axis*.12+lift*e*.7,e*.55,e*.2)],(1,0,0),light_mat)


def strider():
    # A mantis on two legs. Everything points forwards: the horn, the claws
    # and the long shell. It is built to go one way very fast.
    joint('Hull',(0,0,0),None)
    loft([(.98,.24,.24,.1),(1.2,.36,.33,.07),(1.65,.46,.42,.0),(2.02,.43,.37,-.03),(2.24,.27,.25,-.08)],ink,.7,14)
    for d in (-1,1):
        cell((0,1.85,d*.44),(0,0,d),.27)
    for i in range(3):
        y = 1.12+.13*i
        pipe([(-.33-.03*i,y,-.2),(0,y-.05,-.37-.02*i),(.33+.03*i,y,-.2)],.035,slate,6)
    for s,_ in sides:
        # Wing cases, held apart so the cell between them shows.
        leaf([((s*.30,2.28,.06),.13,.05),((s*.50,2.12,.30),.25,.09),((s*.60,1.72,.62),.25,.09),
              ((s*.60,1.26,.96),.15,.06),((s*.54,1.02,1.2),.02,.015)],(s*.35,.3,1),ivory)
        leaf([((s*.44,2.0,.24),.10,.05),((s*.56,1.5,.52),.17,.06),((s*.5,1.1,.72),.02,.015)],(s*.5,0,1),slate)
    segments('SwingTail','Hull',[(0,1.2,.28),(0,1.12,.62),(0,1.16,.95),(0,1.34,1.24)],[.27,.24,.18,.07],ivory,ink)

    joint('Upper',(0,2.15,0))
    pipe([(0,2.12,-.04),(0,2.42,-.20),(0,2.62,-.36)],(.23,.17,.19),ink,10)
    for s,_ in sides:
        leaf([((s*.08,2.30,.12),.12,.05),((s*.32,2.42,-.02),.19,.08),((s*.62,2.36,-.06),.13,.06),((s*.86,2.52,-.02),.015,.01)],(0,.2,1),ivory)
    # A narrow wedge of a head, with an eye on each corner.
    loft([(2.46,.09,.14,-.62),(2.58,.17,.27,-.56),(2.74,.29,.31,-.48),(2.86,.26,.25,-.42),(2.92,.12,.14,-.38)],slate,.7,12)
    leaf([((0,2.86,-.16),.15,.05),((0,2.98,-.42),.20,.07),((0,2.96,-.78),.12,.07),((0,3.10,-1.12),.06,.05),((0,3.36,-1.34),.01,.01)],(1,0,0),ivory)
    for s,_ in sides:
        leaf([((s*.05,2.96,-.84),.05,.04),((s*.18,3.06,-1.02),.045,.035),((s*.22,3.24,-1.10),.008,.008)],(s,0,1),ivory)
        # Jaws.
        leaf([((s*.10,2.52,-.72),.05,.04),((s*.15,2.42,-.90),.05,.035),((s*.03,2.34,-1.04),.008,.008)],(s,0,0),plate)
        joint('SwingFeeler'+('L' if s < 0 else 'R'),(s*.12,2.92,-.34),'Upper')
        pipe([(s*.12,2.92,-.34),(s*.26,3.26,-.12),(s*.40,3.36,.36),(s*.50,3.22,.78)],(.032,.026,.018,.006),ink,6)
    group('Edges_Upper')
    for s,_ in sides:
        leaf([((s*.27,2.66,-.72),.02,.02),((s*.30,2.72,-.58),.065,.035),((s*.30,2.82,-.36),.02,.02)],(0,1,0),warning)

    for s,label in sides:
        x = s*.30
        joint('Hip'+label,(x,1.12,.04))
        lathe((x,1.1,.04),(s,0,0),[(-.1,.17),(.12,.18),(.17,.11)],plate,10)
        pipe([(x,1.12,.04),(s*.42,.96,-.18),(s*.44,.72,-.34)],(.17,.17,.10),slate,8)
        leaf([((s*.40,1.26,-.02),.10,.04),((s*.52,1.02,-.24),.15,.06),((s*.52,.70,-.46),.05,.03)],(.2,0,1),ivory)
        joint('Knee'+label,(s*.44,.72,-.34),'Hip'+label)
        lathe((s*.44,.72,-.34),(s,0,0),[(-.1,.07),(-.08,.11),(.08,.11),(.1,.07)],gold,10)
        pipe([(s*.44,.72,-.34),(s*.46,.50,-.04),(s*.46,.28,.18)],(.09,.085,.055),ink,8)
        joint('Ankle'+label,(s*.46,.28,.18),'Knee'+label)
        lathe((s*.46,.28,.18),(s,0,0),[(-.075,.05),(-.06,.075),(.06,.075),(.075,.05)],plate,8)
        pipe([(s*.46,.28,.18),(s*.46,.11,-.02)],(.055,.07),ink,8)
        for turn in (-.32,.32):
            leaf([((s*.46,.10,.04),.05,.05),((s*.46+turn*.35,.09,-.18),.055,.05),((s*.46+turn*.7,.01,-.42),.008,.008)],(1,0,0),plate)
        leaf([((s*.46,.10,.0),.045,.04),((s*.46,.02,.24),.008,.008)],(1,0,0),plate)

        # Arms fold back at the elbow and end in a scythe.
        joint('Arm'+label,(s*.52,2.14,-.04),'Upper')
        lathe((s*.50,2.14,-.04),(s,0,0),[(-.08,.15),(.12,.16),(.17,.1)],plate,10)
        pipe([(s*.54,2.14,-.04),(s*.74,1.94,.22),(s*.80,1.70,.34)],(.12,.13,.085),slate,8)
        lathe((s*.80,1.70,.34),(s,0,0),[(-.1,.07),(-.08,.12),(.08,.12),(.1,.07)],gold,10)
        leaf([((s*.80,1.74,.38),.07,.05),((s*.83,1.52,.10),.19,.07),((s*.86,1.18,-.20),.17,.06),
              ((s*.86,.86,-.54),.10,.045),((s*.84,.72,-.98),.008,.008)],(0,.7,-1),ivory)
        group('Edges_Arm'+label)
        leaf([((s*.83,1.60,-.06),.012,.015),((s*.86,1.28,-.34),.03,.03),((s*.86,.96,-.62),.03,.03),((s*.84,.75,-.97),.008,.008)],(0,.7,-1),warning)
    group('Core')
    for d in (-1,1):
        light((0,1.85,d*.46),(0,0,d),.27)


def kestrel():
    # A bird of prey made of blades, wrapped around the cell it cannot hide.
    joint('Hull',(0,0,0),None)
    # Two hoops hold the cell and leave it bare from above and below.
    lathe((0,0,0),(0,1,0),[(-.13,.60),(-.09,.70),(.09,.70),(.13,.60)],ink,18,True)
    for s,_ in sides:
        pipe([(s*.30,.08,-.60),(s*.42,.52,-.18),(s*.38,.54,.22),(s*.22,.10,.62)],(.06,.05,.05,.06),slate,8)
    # Neck, head and a hooked beak.
    pipe([(0,.02,-.58),(0,.14,-.86),(0,.20,-1.04)],(.24,.19,.20),ink,10)
    loft([(.06,.12,.20,-1.10),(.18,.22,.30,-1.10),(.34,.21,.28,-1.06),(.44,.10,.17,-1.00)],slate,.75,12)
    leaf([((0,.42,-.74),.14,.05),((0,.50,-1.02),.21,.07),((0,.40,-1.34),.12,.07),((0,.20,-1.56),.05,.05),((0,.0,-1.60),.006,.01)],(1,0,0),ivory)
    for s,_ in sides:
        leaf([((s*.16,.40,-.92),.05,.03),((s*.30,.52,-.66),.06,.03),((s*.40,.68,-.34),.008,.008)],(0,1,.2),ivory)
    group('Edges_Hull')
    for s,_ in sides:
        leaf([((s*.17,.25,-1.38),.012,.02),((s*.225,.29,-1.22),.04,.03),((s*.22,.36,-1.04),.012,.02)],(0,1,0),warning)
    segments('SwingTail','Hull',[(0,.0,.60),(0,.02,.90),(0,.0,1.18)],[.27,.21,.14],ivory,ink)
    # A fan of tail blades on the last piece.
    for a in (-.55,0,.55):
        leaf([((a*.12,.02,1.12),.05,.03),((a*.55,.0,1.42),.13,.035),((a*1.05,-.05,1.80),.01,.01)],(1,0,-a),ivory if a else slate)

    for s,label in sides:
        joint('Wing'+label,(s*.62,.04,0))
        lathe((s*.62,.04,-.06),(0,0,1),[(-.26,.09),(-.2,.15),(.2,.15),(.26,.09)],plate,10)
        pipe([(s*.62,.05,-.08),(s*1.10,.24,-.30),(s*1.62,.22,-.16)],(.11,.095,.06),slate,8)
        lathe((s*1.10,.24,-.30),(0,1,0),[(-.1,.06),(-.08,.11),(.08,.11),(.1,.06)],gold,10)
        # Long feathers fan back from the arm. The outer ones reach furthest.
        for i,(x,z,tx,tz,w) in enumerate([(.78,-.02,1.10,1.02,.15),(1.04,-.14,1.70,1.10,.17),(1.30,-.20,2.36,.96,.17),(1.56,-.16,2.94,.52,.16)]):
            leaf([((s*x,.13+.02*i,z-.06),.08,.035),((s*(x*.55+tx*.45),.17,z*.55+tz*.45),w,.045),
                  ((s*tx,.02+.05*i,tz),.008,.008)],(1,0,-s*.5),ivory if i % 2 else slate)
        leaf([((s*.66,.20,-.20),.10,.04),((s*1.08,.36,-.34),.15,.05),((s*1.66,.30,-.18),.02,.02)],(0,.1,1),ivory)
        # Talons, tucked up.
        for d in (-.10,.10):
            leaf([((s*.46,-.12,.36+d),.045,.04),((s*.50,-.42,.30+d),.045,.035),((s*.42,-.60,.10+d),.008,.008)],(0,0,1),plate)

    joint('Gimbal',(0,-.42,0))
    for s,_ in sides:
        pipe([(s*.56,-.10,-.10),(s*.40,-.46,-.05),(0,-.60,0)],(.05,.045,.05),plate,8)
    lathe((0,-.60,0),(0,-1,0),[(-.05,.13),(.03,.19),(.12,.17),(.20,.10),(.20,.06)],ink,12)
    group('Edges_Gimbal')
    lathe((0,-.60,0),(0,-1,0),[(.15,.075),(.21,.07),(.24,.03)],warning,10)

    group('Core')
    lathe((0,0,0),(0,1,0),[(-.54,.16),(-.40,.40),(-.14,.56),(.14,.56),(.40,.40),(.54,.16)],amber,12)
    for d in (-1,1):
        lathe((0,0,0),(0,d,0),[(.44,.27),(.55,.24),(.60,.12)],heart,10)


def warden():
    # A horned beetle, reared up behind its own face. The front is all plate.
    # The cell shows on the back and crown, where the shell splits.
    joint('Hull',(0,0,0),None)
    loft([(.72,.62,.52,.05),(1.05,1.0,.72,.05),(1.7,1.16,.80,.03),(2.4,1.10,.78,.05),(2.86,.84,.66,.12),(3.06,.66,.54,.2)],ink,.7,18)
    cell((0,2.05,.88),(0,0,1),.54)
    lathe((0,3.1,.2),(0,1,0),[(-.1,.78),(.06,.76),(.13,.68),(.1,.57),(-.1,.57)],gold,12,True)
    for i in range(3):
        y = .92+.17*i
        pipe([(-.7-.08*i,y,.46),(0,y-.06,.80+.04*i),(.7+.08*i,y,.46)],.05,slate,6)
    for s,_ in sides:
        # Wing cases as thick as doors.
        leaf([((s*.70,3.16,.12),.30,.09),((s*1.10,2.86,.22),.56,.15),((s*1.34,2.15,.34),.66,.17),
              ((s*1.32,1.40,.54),.50,.14),((s*1.18,.86,.84),.05,.03)],(0,.15,1),ivory)
        leaf([((s*.86,2.60,.72),.14,.05),((s*1.02,1.95,.92),.20,.07),((s*.94,1.25,1.02),.02,.02)],(1,0,-s*.6),slate)
    # The face: a broad frill that runs from the knees to the crown.
    rows = []
    for y,w,z in [(.74,.34,-.92),(.98,.78,-.94),(1.5,1.06,-1.02),(2.1,1.18,-1.04),(2.66,1.12,-.98),(3.06,.86,-.90),(3.3,.42,-.84)]:
        rows.append([(w*t,y+.10*abs(t)**3,z+.34*t*t+d) for t,d in
                     [(-1,0),(-.6,0),(-.2,-.03),(.2,-.03),(.6,0),(1,0),(1,.12),(.5,.14),(-.5,.14),(-1,.12)]])
    rings(rows,ivory)
    for s,_ in sides:
        # Points along the edge, a cyan seam and a cheek guard.
        for y,x,z,h in [(1.28,.98,-.80,.0),(1.90,1.16,-.76,.10),(2.52,1.16,-.72,.20),(3.02,.92,-.70,.30)]:
            leaf([((s*(x-.10),y,z),.16,.06),((s*(x+.12),y+h*.5+.02,z+.02),.09,.04),((s*(x+.30),y+h+.06,z+.08),.008,.008)],(0,1,0),ivory)
        pipe([(s*.30,3.16,-.90),(s*.66,2.86,-.91),(s*.80,2.20,-.94),(s*.70,1.50,-.95),(s*.32,1.04,-.98)],.032,cyan,6)
        leaf([((s*.30,1.92,-1.08),.10,.05),((s*.52,1.62,-1.12),.17,.07),((s*.36,1.22,-1.20),.02,.02)],(1,0,0),slate)
        # Dark panels let into the plate, so it reads as a face.
        leaf([((s*.40,2.98,-.93),.10,.03),((s*.55,2.60,-1.03),.19,.045),((s*.52,2.20,-1.06),.03,.02)],(1,0,0),ink)
        leaf([((s*.98,2.30,-.80),.05,.03),((s*.99,1.80,-.84),.10,.05),((s*.86,1.36,-.88),.03,.02)],(1,0,0),slate)
        # Jaws.
        leaf([((s*.20,1.14,-1.06),.08,.06),((s*.30,.94,-1.28),.08,.05),((s*.06,.86,-1.48),.01,.01)],(0,1,0),plate)
    # One great horn that splits at the end.
    leaf([((0,1.80,-1.02),.30,.16),((0,2.16,-1.36),.22,.16),((0,2.66,-1.60),.15,.13),((0,3.22,-1.66),.10,.09)],(1,0,0),slate)
    for s,_ in sides:
        leaf([((0,3.10,-1.66),.09,.08),((s*.22,3.46,-1.66),.09,.07),((s*.30,3.86,-1.52),.01,.01)],(1,0,0),ivory)
    group('Edges_Hull')
    for s,_ in sides:
        leaf([((s*.16,1.62,-1.13),.015,.02),((s*.32,1.70,-1.17),.065,.04),((s*.52,1.84,-1.12),.015,.02)],(0,1,0),warning)

    for s,label in sides:
        # Two pairs of legs. Each pair crosses the other.
        for d,name in [(-1,'Leg'+label),(1,'LegB'+label)]:
            hip = (s*.72,1.06,d*.34)
            joint(name,hip)
            lathe(hip,(s,-.1,d*.2),[(-.1,.24),(.12,.26),(.2,.16)],plate,10)
            pipe([hip,(s*1.12,1.10,d*.50),(s*1.34,.84,d*.58)],(.22,.22,.15),slate,8)
            lathe((s*1.34,.84,d*.58),(0,0,1),[(-.17,.10),(-.14,.18),(.14,.18),(.17,.10)],gold,10)
            pipe([(s*1.34,.84,d*.58),(s*1.40,.42,d*.62),(s*1.36,.06,d*.64)],(.15,.17,.24),ink,8)
            leaf([((s*1.42,.92,d*.58),.10,.05),((s*1.58,.52,d*.62),.20,.07),((s*1.54,.10,d*.64),.14,.05)],(0,0,1),ivory)

        # Pincers. They swing up over the head and come down together.
        joint('Arm'+label,(s*1.18,2.42,-.14))
        lathe((s*1.16,2.42,-.14),(s,0,0),[(-.1,.28),(.2,.30),(.3,.18)],plate,10)
        pipe([(s*1.30,2.42,-.14),(s*1.72,2.06,-.10),(s*1.78,1.70,-.24)],(.22,.23,.17),slate,8)
        lathe((s*1.78,1.68,-.26),(s,0,0),[(-.2,.12),(-.17,.21),(.17,.21),(.2,.12)],gold,10)
        leaf([((s*1.78,1.78,-.18),.18,.14),((s*1.84,1.36,-.30),.36,.22),((s*1.80,.94,-.52),.28,.18),
              ((s*1.64,.56,-.92),.10,.09),((s*1.50,.50,-1.22),.01,.01)],(0,.4,-1),ivory)
        leaf([((s*1.66,1.42,-.50),.12,.09),((s*1.48,1.12,-.78),.15,.10),((s*1.44,.78,-1.14),.01,.01)],(0,.5,-1),slate)
        group('Edges_Arm'+label)
        leaf([((s*1.70,1.14,-.66),.02,.02),((s*1.66,.90,-.86),.045,.04),((s*1.52,.62,-1.14),.012,.015)],(0,.4,-1),warning)

    # The mortar rides on one shoulder, like a gland.
    joint('Mortar',(1.02,2.98,.42))
    lathe((1.02,2.98,.42),(1,0,0),[(-.2,.14),(-.16,.24),(.16,.24),(.2,.14)],plate,10)
    lathe((1.02,3.02,.46),(0,.45,-1),[(-.36,.12),(-.24,.27),(.10,.30),(.44,.20),(.60,.25),(.64,.2),(.50,.15)],slate,12)
    group('Edges_Mortar')
    lathe((1.02,3.02,.46),(0,.45,-1),[(.48,.145),(.60,.17),(.62,.08)],warning,10)

    group('Core')
    light((0,2.05,.93),(0,0,1),.54)
    light((0,3.18,.2),(0,1,0),.56)


def skitterer():
    # A pack animal, seen in dozens. Few segments, one strong outline: a low
    # split carapace with the cell showing between the halves.
    group('Hull')
    loft([(.31,.25,.35),(.42,.4,.51,.01),(.56,.45,.56,.03),(.63,.4,.5,.05)],rubber,.7,16)
    loft([(.47,.44,.55,.04),(.55,.51,.62,.05),(.68,.5,.6,.08),
          (.77,.39,.49,.12),(.8,.3,.4,.13)],ink,.66,20)
    loft([(.38,.15,.13,-.6),(.5,.3,.22,-.6),(.63,.33,.23,-.58),
          (.73,.23,.19,-.53),(.77,.11,.11,-.47)],slate,.66,18)
    visor(.6,-.85,.24,.045,.085,.034,warning)
    for s,_ in sides:
        # Each half flares outward and ends in a raised tail point.
        rings([[(s*(x+w*a),y+h*b,z) for a,b in
                [(-1,-.35),(-.5,-.9),(.6,-1),(1,-.45),(.55,.35),(-.35,1),(-.9,.55)]]
               for x,y,z,w,h in [(.25,.7,-.42,.06,.05),(.33,.78,-.26,.14,.12),(.36,.83,.06,.17,.15),
                                (.35,.87,.4,.15,.13),(.31,.94,.68,.08,.07),(.28,1.02,.86,.015,.012)]],ivory)
        panel([(s*x,y,z) for x,y,z in [(.505,.55,-.32),(.545,.67,-.2),(.545,.69,.3),(.5,.56,.42)]],shell,.05,.015)
        pipe([(s*.17,.5,-.76),(s*.29,.43,-.79),(s*.31,.42,-.86)],(.06,.055,.05),plate,8)
        for i in range(2):
            pipe([(s*.12,.62+.07*i,.62-.05*i),(s*.27,.61+.07*i,.6-.05*i)],.017,rim,6)
    for s,_ in sides:
        for d,row in [(-1,'F'),(1,'B')]:
            hip = (s*.42,.52,d*.34)
            knee = (s*.82,.76,d*.5)
            foot = (s*1.03,.03,d*.64)
            group('Leg'+row+('L' if s < 0 else 'R'),hip)
            lathe(hip,(s,.1,d*.3),[(-.05,.11),(.07,.12),(.1,.08)],plate,12)
            pipe([hip,((hip[0]+knee[0])/2,.7,d*.43),knee],(.075,.085,.06),slate,8)
            pipe([knee,(s*.96,.42,d*.58),foot],(.075,.055,.014),ink,8)
            lathe(knee,(0,0,1),[(-.075,.05),(-.06,.075),(.06,.075),(.075,.05)],gold,10)
            panel([(s*.5,.68,d*.29),(s*.8,.86,d*.42),(s*.83,.84,d*.57),(s*.52,.68,d*.47)],ivory,.05,.014)

    # One mandible about its root. The game places a pair.
    group('Edges')
    pipe([(0,0,.18),(0,.03,.02),(0,.01,-.15),(0,-.05,-.31)],(.045,.075,.055,.006),warning,8)

    group('Core')
    loft([(.7,.15,.36,.1),(.88,.2,.42,.1),(.97,.17,.36,.12),(1.03,.08,.22,.14)],amber,.7,14)
    for i in range(3):
        z = -.12+.2*i
        lathe((0,.99-.005*i,z+.02),(0,1,0),[(-.05,.085),(.045,.085),(.075,.05)],heart,12)


def weaver():
    # An open square frame around a floating cell. The game hangs it on a corner.
    def turn(k, p):
        x,y,z = p
        for _ in range(k):
            x,y = -y,x
        return (x,y,z)

    def bar(k, sections, mat):
        # (along, distance from the middle, half height, half depth)
        rings([[turn(k,(x,y+h*a,d*b)) for a,b in
                [(-1,-.5),(-1,.5),(-.4,1),(.55,.8),(1,.3),(1,-.3),(.55,-.8),(-.4,-1)]]
               for x,y,h,d in sections],mat)

    group('Hull')
    for k in range(4):
        bar(k,[(-.86,.9,.07,.13),(-.6,.9,.1,.19),(.6,.9,.1,.19),(.86,.9,.07,.13)],ink)
        bar(k,[(-.62,.99,.03,.12),(-.44,1.0,.1,.24),(0,1.03,.12,.27),(.44,1.0,.1,.24),(.62,.99,.03,.12)],
            ivory if k%2 == 0 else slate)
        for d in (-1,1):
            pipe([turn(k,(x,.83,d*.17)) for x in (-.5,0,.5)],.02,cyan,6)
        # Thin struts carry the cell and leave the opening clear.
        pipe([turn(k,(0,.84,0)),turn(k,(0,.62,.05)),turn(k,(0,.46,0))],(.05,.028,.045),rim,8)
        corner = turn(k,(.9,.9,0))
        for d in (-1,1):
            axis = (0,0,d)
            lathe(corner,axis,[(0,.2),(.17,.2),(.23,.15),(.23,.1)],plate,14)
            lathe(corner,axis,[(.2,.09),(.26,.08),(.28,.05)],gold,10)
        # Swept vanes give each corner a point.
        rings([[turn(k,(r*.7071-w*a*.7071,r*.7071+w*a*.7071,z+t*b)) for a,b in [(1,0),(0,1),(-1,0),(0,-1)]]
               for r,w,t,z in [(1.3,.17,.09,.02),(1.52,.12,.06,.1),(1.78,.03,.015,.26)]],shell)

    # One emitter prong about its middle. The game spins three.
    group('Edges')
    pipe([(0,0,.3),(0,0,.12),(0,0,-.08),(0,0,-.4)],(.04,.11,.1,.008),warning,8)

    group('Core')
    for s in (-1,1):
        axis = (0,0,s)
        lathe((0,0,0),axis,[(.06,.44),(.18,.43),(.33,.31),(.43,.17),(.46,.06)],heart,16)
        lathe((0,0,0),axis,[(.27,.35),(.31,.37),(.38,.29),(.35,.25)],amber,16,True)
    lathe((0,0,0),(0,0,1),[(-.07,.44),(-.045,.49),(.045,.49),(.07,.44)],amber,16)


def export(make):
    groups.clear()
    pivots.clear()
    parents.clear()
    make()
    objects = {name:build_mesh(name) for name in groups}
    lights = [objects.pop('Core')]
    if 'Edges' in objects:
        lights.append(objects.pop('Edges'))
    # Coral parts that ride on a joint and brighten before an attack.
    riding = {name[6:]:objects.pop(name) for name in list(objects) if name.startswith('Edges_')}
    bake(list(objects.values()),.21)
    for ob in [*lights,*riding.values()]:
        bake([ob],.131)

    body = bind(objects,{name:parents.get(name,None if name == 'Hull' else 'Hull') for name in objects},'Armor')
    body.data.name = 'Armor'
    rig = body.parent
    for name,ob in riding.items():
        ob.parent = rig
        ob.parent_type = 'BONE'
        ob.parent_bone = name
        bone = rig.data.bones[name]
        # Blender parents at the tail, while the glTF joint is at the head.
        ob.matrix_basis = (bone.matrix_local @ Matrix.Translation((0,bone.length,0))).inverted()
        lights.append(ob)
    bpy.context.view_layer.update()
    bpy.ops.object.select_all(action='DESELECT')
    for ob in [body,rig,*lights]:
        ob.select_set(True)
    dest = here.parent/'godot'/'art'/(make.__name__+'.glb')
    bpy.ops.export_scene.gltf(filepath=str(dest),export_format='GLB',use_selection=True,
                              export_tangents=True,export_animations=False,
                              export_vertex_color='ACTIVE',export_all_vertex_colors=True)
    # Free the canonical names for the next asset. Keep a static copy
    # of each part in bind space for the optional contact sheet.
    body.modifiers.clear()
    parts = [body,*lights]
    for ob in [rig,*parts]:
        world = ob.matrix_world.copy()
        ob.parent = None
        ob.matrix_world = world
        ob.name = make.__name__+'_'+ob.name
        ob.data.name = ob.name
    return parts


def preview(models):
    # Same lights and neutral backdrop as surfaces.studio, with a wider
    # orthographic frame and steeper views into the two aerial openings.
    scene = bpy.context.scene
    scene.world = bpy.data.worlds.new('Studio')
    scene.world.use_nodes = True
    scene.world.node_tree.nodes['Background'].inputs['Color'].default_value = (.64,.71,.77,1)
    scene.render.engine = 'CYCLES'
    scene.cycles.samples = 12
    scene.render.resolution_x = 2440
    scene.render.resolution_y = 1600
    scene.render.resolution_percentage = 100
    for point,strength,size in [((-3,-3,3),315,3),((2,1,2),320,2),((3,-2,0),65,2)]:
        bpy.ops.object.light_add(type='AREA',location=point)
        light = bpy.context.object
        light.data.energy,light.data.size = strength,size
        light.rotation_euler = (-light.location).to_track_quat('-Z','Y').to_euler()
    bpy.ops.object.camera_add(location=(0,-6,0))
    scene.camera = bpy.context.object
    scene.camera.data.type = 'ORTHO'
    scene.camera.data.ortho_scale = 3.36
    scene.camera.rotation_euler.x = pi/2

    # For each column, front above rear. Present the gimbal to the player.
    layout = [(-1.228,1.45,.314,[(pi+.43,.11),(-.77,.13)]),
              (-.193,0,.325,[(pi+.21,-.97),(-.24,.93)]),
              (1.036,1.76,.258,[(pi-.32,.185),(.37,.43)])]
    for parts,(x,h,scale,views) in zip(models,layout):
        for ob in parts:
            world = ob.matrix_world.copy()
            for i,(yaw,pitch) in enumerate(views):
                part = ob
                if i:
                    part = ob.copy()
                    scene.collection.objects.link(part)
                part.matrix_world = (Matrix.Translation((x,0,.536-i*1.072)) @
                                     Matrix.Rotation(pitch,4,'X') @ Matrix.Rotation(yaw,4,'Z') @
                                     Matrix.Scale(scale,4) @ Matrix.Translation((0,0,-h)) @ world)
    scene.render.filepath = str(here/'enemies.png')
    bpy.ops.render.render(write_still=True)


asked = sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else []
machines = (strider,kestrel,warden,skitterer,weaver)
named = [make for make in machines if make.__name__ in asked]
models = [export(make) for make in named or machines]
# The contact sheet shows the three large machines.
if '--preview' in sys.argv and not named:
    preview(models[:3])
