"""The body under the player's clothes: joints, solid forms, face and hands.

Works in Blender's frame. +X is the character's right, +Y is forward.
"""
import numpy as np
from sculpt import (vec, unit, arc, turn, ease, ball, egg, cone, box, join, carve, chain,
                    surface, relax, largest, Noise)

# Clothes fold best around a relaxed pose, so bind the arms partly bent. Each
# limb bone keeps the game's convention of pointing down its own axis.
UPPER, LOWER = .303, .286
THIGH, SHIN = .415, .402
SHOULDER = .205
HIP = .090
DOWN = vec(0,0,-1)


def joints(s):
    """Joint positions and limb directions on one side. s is -1 for the left."""
    shoulder = vec(s*SHOULDER, 0, 1.405)
    upper = unit(vec(s*.33, .10, -.94))
    fore = unit(vec(-s*.10, .74, -.66))
    elbow = shoulder+UPPER*upper
    hip = vec(s*HIP, 0, .92)
    thigh = unit(vec(s*.05, .10, -1))
    shin = unit(vec(0, -.10, -1))
    knee = hip+THIGH*thigh
    return {'shoulder': shoulder, 'elbow': elbow, 'wrist': elbow+LOWER*fore, 'hip': hip, 'knee': knee,
            'ankle': knee+SHIN*shin, 'upper': upper, 'fore': fore, 'thigh': thigh, 'shin': shin}


JOINTS = {s: joints(s) for s in (-1, 1)}
# Lift the whole bind pose so the bent legs still stand on the floor.
SOLE = min(JOINTS[s]['ankle'][2] for s in (-1,1))-.103


# An athletic build at about eight heads: 52 cm across the shoulders, 31 cm at
# the chest, 27 cm at the waist and 34 cm at the hips.
def torso(p):
    d = egg(p, vec(0,-.004,1.275), vec(.146,.106,.19))
    d = join(d, egg(p, vec(0,.004,1.09), vec(.128,.088,.17)), .08)
    d = join(d, egg(p, vec(0,-.004,.945), vec(.146,.096,.115)), .07)
    for s in (-1,1):
        d = join(d, egg(p, vec(s*.070,.062,1.325), vec(.078,.046,.062)), .05)
        d = join(d, egg(p, vec(s*.100,-.036,1.285), vec(.062,.068,.125)), .05)
        d = join(d, egg(p, vec(s*.062,-.060,.905), vec(.076,.070,.088)), .05)
        d = join(d, cone(p, vec(s*.02,-.02,1.475), vec(s*.165,-.006,1.412), .046, .040), .05)
    return d


def neck(p):
    return cone(p, vec(0,-.012,1.44), vec(0,.010,1.60), .058, .054)


def leg(p, s):
    j = JOINTS[s]
    d = cone(p, j['hip']+vec(-s*.006,0,0), j['knee'], .078, .050)
    d = join(d, egg(p, j['hip']+j['thigh']*.17+vec(s*.006,.020,0), vec(.062,.064,.16)), .04)
    d = join(d, cone(p, j['knee'], j['ankle'], .048, .035), .04)
    d = join(d, egg(p, j['knee']+j['shin']*.115+vec(s*.004,-.024,0), vec(.046,.045,.10)), .04)
    return join(d, egg(p, j['knee']+vec(0,.018,0), vec(.038,.035,.048)), .03)


def arm(p, s):
    j = JOINTS[s]
    d = cone(p, j['shoulder'], j['elbow'], .049, .036)
    d = join(d, egg(p, j['shoulder']+j['upper']*.028+vec(s*.002,0,0), vec(.054,.057,.066)), .04)
    d = join(d, egg(p, j['shoulder']+j['upper']*.165+vec(0,.010,0), vec(.041,.045,.085)), .03)
    d = join(d, cone(p, j['elbow'], j['wrist'], .036, .026), .03)
    return join(d, egg(p, j['elbow']+j['fore']*.075, vec(.040,.042,.055), arc(DOWN, j['fore'])), .03)


# The face is drawn at full size, then scaled about the top of the neck.
HEAD, CROWN = .945, vec(0,.004,1.560)


def skull(p):
    """The head without a face, for the hood and hair to rest on."""
    p = (p-CROWN)/HEAD+CROWN
    d = egg(p, vec(0,.012,1.680), vec(.079,.098,.100))
    return join(d, egg(p, vec(0,.048,1.612), vec(.058,.064,.070)), .05)*HEAD


def body(p):
    d = join(torso(p), neck(p), .05)
    for s in (-1,1):
        d = join(d, leg(p, s), .03)
        d = join(d, arm(p, s), .045)
    return join(d, skull(p), .03)


def face(p):
    q = p.copy()
    q[:,0] = np.abs(q[:,0])
    d = egg(q, vec(0,.012,1.680), vec(.077,.096,.099))
    d = join(d, egg(q, vec(0,.050,1.625), vec(.060,.062,.066)), .04)      # cheeks
    d = join(d, cone(q, vec(.050,.020,1.597), vec(.016,.088,1.571), .017, .017), .035)  # jaw
    d = join(d, egg(q, vec(0,.099,1.572), vec(.019,.014,.014)), .022)     # chin
    d = join(d, egg(q, vec(.044,.082,1.640), vec(.021,.018,.015)), .03)   # cheekbones
    d = carve(d, egg(q, vec(.031,.112,1.668), vec(.019,.017,.012)), .022) # eye sockets
    d = join(d, egg(q, vec(.031,.086,1.667), vec(.0135,.0135,.0125)), .006)
    d = join(d, cone(q, vec(.012,.102,1.688), vec(.044,.090,1.690), .008, .006), .016)  # brow
    # Nose: bridge, tip and wings.
    d = join(d, cone(q, vec(0,.103,1.680), vec(0,.123,1.640), .0065, .0085), .014)
    d = join(d, ball(q, vec(0,.124,1.636), .0092), .008)
    d = join(d, egg(q, vec(.0105,.113,1.632), vec(.0068,.0095,.0068)), .006)
    d = carve(d, egg(q, vec(.0062,.118,1.6255), vec(.0032,.0052,.0042)), .003)
    # Lips, with a shallow dip under the nose.
    d = join(d, egg(q, vec(0,.099,1.603), vec(.027,.016,.017)), .02)
    d = carve(d, cone(q, vec(0,.1185,1.623), vec(0,.1175,1.613), .0022, .0030), .004)
    d = join(d, cone(q, vec(.004,.1130,1.6075), vec(.0225,.1055,1.6040), .0050, .0026), .004)
    d = join(d, cone(q, vec(0,.1115,1.5965), vec(.0185,.1055,1.5995), .0062, .0032), .004)
    d = carve(d, cone(q, vec(0,.1205,1.6025), vec(.0255,.1080,1.6022), .0018, .0014), .002)
    # Ears.
    ear = egg(q, vec(.080,-.002,1.655), vec(.007,.017,.030), turn(vec(0,0,1),.35))
    ear = carve(ear, egg(q, vec(.087,.002,1.656), vec(.005,.010,.020)), .004)
    d = join(d, ear, .008)
    return join(d, neck(p), .03)


def head_mesh():
    s = relax(largest(surface(face, (-.10,-.10,1.47), (.10,.15,1.80), .0022, 'Skin')), 2)
    s.v = (s.v-CROWN)*HEAD+CROWN
    return s


# The hand hangs from the wrist along -Z with the palm facing the body and the
# thumb forward. It is built for the right hand and mirrored for the left.
def finger(q, root, lengths, radii, curl, spread, k=.004):
    """Three joints that curl toward the palm at -X."""
    at, out = np.asarray(root, dtype=float), None
    angle = 0
    points = [at]
    for length, bend in zip(lengths, curl):
        angle += bend
        step = vec(-np.sin(angle), spread*np.cos(angle), -np.cos(angle))
        at = at+length*unit(step)
        points.append(at)
    for i in range(3):
        d = cone(q, points[i], points[i+1], radii[i], radii[i+1])
        out = d if out is None else join(out, d, k)
        if i:
            out = join(out, ball(q, points[i], radii[i]*1.02), k)
    return out, points


FINGERS = [
    # root, segment lengths, radii, curl, spread
    ((.000, .034,-.090), (.044,.026,.021), (.0100,.0092,.0084,.0072), (.66,.92,.50),  .10),
    ((.002, .012,-.095), (.049,.030,.022), (.0102,.0095,.0086,.0074), (.74,.96,.52),  .02),
    ((.001,-.010,-.092), (.045,.028,.022), (.0098,.0090,.0082,.0071), (.82,.98,.54), -.05),
    ((-.002,-.031,-.085), (.035,.021,.019), (.0088,.0080,.0072,.0062), (.92,.98,.54), -.13),
]


def hand(q):
    # Wrist, palm and the heel of the hand.
    d = cone(q, vec(0,0,.03), vec(0,.002,-.012), .0270, .0255)
    d = np.minimum(d, egg(q, vec(0,.001,0), vec(.0215,.030,.035)))
    palm = box(q, vec(-.001,.003,-.052), vec(.0125,.040,.042), .012)
    d = join(d, palm, .022)
    d = join(d, egg(q, vec(-.012,.026,-.034), vec(.015,.017,.030)), .014)
    d = join(d, egg(q, vec(-.010,-.027,-.045), vec(.012,.013,.032)), .012)
    d = carve(d, egg(q, vec(-.022,.000,-.058), vec(.010,.017,.026)), .014)
    for i, (root, lengths, radii, curl, spread) in enumerate(FINGERS):
        f, points = finger(q, root, lengths, radii, curl, spread)
        d = join(d, f, .007)
        d = join(d, ball(q, np.asarray(root)+vec(.0045,0,.002), .0088), .008)   # knuckle
        # A tendon runs back across the hand.
        d = join(d, cone(q, np.asarray(root)+vec(.0070,0,.006), vec(.0125,.010-.007*i,-.022), .0036, .0022), .007)
    thumb = [vec(-.006,.030,-.020), vec(-.018,.052,-.050), vec(-.034,.054,-.078), vec(-.050,.046,-.098)]
    t = join(cone(q, thumb[0], thumb[1], .0150, .0122), cone(q, thumb[1], thumb[2], .0118, .0104), .005)
    t = join(t, cone(q, thumb[2], thumb[3], .0104, .0082), .004)
    d = join(d, t, .012)
    return d


def hand_mesh():
    s = largest(surface(hand, (-.095,-.075,-.155), (.045,.085,.045), .0017, 'Skin'))
    s = relax(s, 2)
    for root, lengths, radii, curl, spread in FINGERS:
        s.add(nail(root, lengths, radii, curl, spread))
    return s


def nail(root, lengths, radii, curl, spread):
    from sculpt import Shape
    at = np.asarray(root, dtype=float)
    angle = 0
    for length, bend in zip(lengths, curl):
        angle += bend
        d = unit(vec(-np.sin(angle), spread*np.cos(angle), -np.cos(angle)))
        base, at = at, at+length*d
    back = unit(np.cross(d, vec(0,1,0)))
    back = back if back[0]*np.cos(angle)-back[2]*np.sin(angle) > 0 else -back
    side = np.cross(d, back)
    r = radii[3]
    v, f = [], []
    for i in range(6):
        for j in range(7):
            u, w = i/5, j/6*2-1
            wide = .82*r*(1-.35*max(0,(u-.6)/.4)**2)
            curve = np.sqrt(max(0, 1-(.80*w)**2))
            v.append(at+d*(-.0065+.0125*u)+side*wide*w+back*r*(curve*.98+.05-.10*u*u))
            if i and j:
                a = i*7+j
                f.append((a-8, a-7, a, a-1))
    return Shape(np.array(v), f, 'Nails')


def hand_at(s, mesh):
    """Hang a hand mesh from the bind-pose wrist."""
    j = JOINTS[s]
    part = mesh if s > 0 else mesh.mirrored()
    return part.moved(arc(DOWN, j['fore']), j['wrist'])
