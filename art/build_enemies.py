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


def hub(p, s, r):
    """Sealed cross shaft, stepped bearing race and inset brass fastener."""
    axis = (s,0,0)
    for mat, path, n in [
        (rubber, [(-.88,.79),(-.64,1),(.68,1),(.81,.89)], 24),
        (plate, [(.76,.82),(.95,.72),(.97,.57),(.92,.5)], 24),
        (ink, [(.9,.53),(1,.46),(1,.31)], 20),
        (gold, [(.96,.32),(1.05,.3),(1.08,.23)], 12)]:
        lathe(p,axis,[(t*r,a*r) for t,a in path],mat,n)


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


def diamond(p, axis, profile, mat, closed=True):
    # Clipped corners frame the gold power cell. Profiles run
    # along the outward normal, including the return into the recess.
    u = Vector((1,0,0))
    v = Vector(axis).cross(u)
    outline = [(1,.08),(.08,1),(-.08,1),(-1,.08),(-1,-.08),(-.08,-1),(.08,-1),(1,-.08)]
    rings([[Vector(p)+u*(a*w)+v*(b*h)+Vector(axis)*d for a,b in outline]
           for w,h,d in profile],mat,closed)


def strider():
    group('Hull')
    loft([(.927,.255,.211,.053),(1.04,.396,.295,.04),(1.17,.418,.293,.035),
          (1.32,.279,.226),(1.61,.322,.25)],rubber,.74,24)
    for i in range(3):
        y = 1.16+i*.114
        a = .326+.034*abs(i-1)
        loft([(y,a-.042,.246),(y+.086,a,.31),(y+.113,a-.01,.296)],shell,.69,24)
    loft([(1.34,.221,.265),(1.52,.369,.357),(1.83,.522,.421),
          (2.061,.575,.428),(2.18,.496,.319),(2.26,.26,.221)],ink,.68,32)
    for d in (-1,1):
        p = (0,1.85,d*.5)
        axis = (0,0,d)
        diamond(p,axis,[(.277,.28,-.2),(.371,.36,-.082),(.361,.354,-.013),
                        (.304,.306,.066),(.249,.249,.066),(.236,.236,-.127)],shell)
        diamond(p,axis,[(.298,.298,.046),(.284,.284,.077),(.261,.261,.08),
                        (.246,.246,.068),(.245,.245,.01)],gold)
        diamond(p,axis,[(.188,.188,.033),(.178,.178,.053),(.15,.15,.053),
                        (.141,.141,.032)],ink)
        for s,_ in sides:
            # Flaring rib plates bracket the cell without crossing the opening.
            for i,mat in enumerate([slate,plate]):
                y = 1.41+i*.164
                panel([(s*x,y+h,d*(.371-.37*(x-.15)+i*.043)) for x,h in
                       [(.09,0),(.384,.139),(.48,.32),(.415,.31),(.174,.151)]],mat,.081,.018)
            pipe([(s*.237,1.107,d*.15),(s*.363,1.249,d*.162),
                  (s*.443,1.536,d*.165),(s*.398,1.674,d*.167)],.034,rim)

    group('Upper',(0,2.15,0))
    loft([(2.127,.327,.265),(2.219,.552,.365),(2.303,.567,.351,-.033),
          (2.396,.278,.24,-.058)],slate,.75,24)
    loft([(2.31,.18,.188,-.112),(2.51,.201,.24,-.173),(2.66,.162,.22,-.148)],rubber)
    loft([(2.351,.102,.153,-.325),(2.457,.221,.279,-.309),(2.643,.272,.364,-.219),
          (2.764,.228,.327,-.136),(2.81,.133,.19,.014)],ink,.68,28)
    loft([(2.409,.093,.103,-.494),(2.49,.194,.158,-.482),
          (2.637,.251,.196,-.433),(2.695,.213,.152,-.403)],glass,.67,24)
    visor(2.509,-.658,.213,.076,.072,.025,warning)
    # Helmet brow rises into a swept central keel.
    loft([(2.602,.172,.213,-.382),(2.67,.271,.354,-.29),
          (2.749,.253,.384,-.157),(2.81,.169,.3,-.04),(2.838,.079,.193,.036)],slate,.72,24)
    panel([(0,y,z) for y,z in [(2.682,-.61),(2.783,-.435),(2.9,.263),
          (2.871,.356),(2.756,.182)]],ivory,.073,.022)
    for i in range(3):
        y = 2.229+i*.052
        z = .383-.031*i
        pipe([(-.166,y,z-.079),(0,y-.043,z),(.166,y,z-.079)],.017,rim)
    for s,_ in sides:
        hub((s*.226,2.618,-.26),s,.091)
        pipe([(s*.415,2.243,0),(s*.733,2.23,-.05)],.154,rubber,16)
        panel([(s*x,y,z) for x,y,z in [(.183,2.426,-.513),(.279,2.615,-.36),
              (.263,2.691,-.033),(.16,2.493,-.216)]],plate,.047,.013)

    for s,label in sides:
        x = s*.32
        group('Hip'+label,(x,1.02,0))
        hub((x,1.02,0),s,.165)
        loft([(.48,.092,.108),(.598,.119,.15,-.066),(.82,.158,.202,-.097),
              (.916,.143,.176,-.05),(1.03,.105,.117)],slate,.7,20,x)
        pipe([(x+s*.047,.48,.013),(x+s*.082,.724,.112),(x+s*.072,.972,.075)],.043,rim)
        loft([(.613,.053,.05,-.178),(.762,.117,.083,-.239),
              (.907,.131,.096,-.182),(.999,.077,.069,-.119)],plate,.66,16,x)
        pipe([(x-.093,.868,-.276),(x,.783,-.325),(x+.093,.868,-.276)],.016,ink)
        group('Knee'+label,(x,.47,0))
        hub((x,.47,0),s,.132)
        pipe([(x,.465,0),(x,.347,.146),(x,.291,.16),(x,.083,.007)],
             (.092,.108,.084,.061),rim,12)
        loft([(.21,.057,.069,.078),(.326,.116,.13,.138),(.431,.125,.187,.095),
              (.532,.076,.099,.066)],ink,.68,20,x)
        pipe([(x,.085,-.024),(x,.438,-.072)],.039,plate,12)
        group('Ankle'+label,(x,.06,0))
        loft([(0,.128,.212,-.054),(.024,.148,.243,-.06),(.083,.155,.23,-.048),
              (.152,.126,.155,-.019),(.199,.081,.103)],rubber,.67,20,x)
        for t in (-1,1):
            loft([(0,.064,.129,-.244),(.036,.073,.155,-.246),(.089,.07,.133,-.211),
                  (.143,.05,.083,-.135)],shell,.57,16,x+.079*t)
        hub((x,.092,0),s,.084)

        group('Arm'+label,(s*.74,2.23,-.05))
        hub((s*.74,2.23,-.05),s,.192)
        x = s*.878
        pipe([(s*.75,2.24,-.05),(s*.847,1.91,.123),(x,1.691,.104)],
             (.119,.115,.092),rubber,16)
        pipe([(s*.799,2.15,-.141),(x,1.68,.003)],.046,rim,12)
        loft([(2.029,.116,.176,-.093),(2.127,.217,.317,-.081),
              (2.22,.233,.369,-.047),(2.278,.188,.295,-.04)],
             ink,.69,24,s*.778,slope=-s*.083)
        loft([(2.193,.202,.314,-.061),(2.235,.24,.371,-.055),
              (2.367,.224,.373,-.045),(2.486,.168,.307,.071),
              (2.589,.068,.174,.224),(2.61,.027,.081,.311)],
             ivory,.69,24,s*.778,slope=-s*.083)
        lathe((s*.794,2.301,-.392),front,[(0,.058),(.042,.053),(.049,.04)],ink,16)
        lathe((s*.794,2.301,-.392),front,[(.047,.031),(.056,.026)],gold,12)
        for k in range(3):
            z = -.153+k*.088
            pipe([(s*.949,2.241,z),(s*.996,2.307,z+.018),
                  (s*.949,2.393,z+.062)],.017,ink)
        hub((x,1.691,.104),s,.156)
        loft([(1.25,.065,.133,-.104),(1.435,.143,.244,-.064),
              (1.626,.147,.224,.009),(1.754,.098,.116,.068)],slate,.69,20,x)
        loft([(1.315,.124,.221,-.08),(1.37,.152,.257,-.073),
              (1.41,.14,.246,-.065)],ink,.65,20,x)
        # Broad ceramic blade with a raised spine. The cutting edge is a
        # separate unskinned part, instanced once on each shoulder bone.
        rows = []
        for y,z,w,chord in blade:
            rows.append([(x+s*a*w,y,z+b*chord) for a,b in
                         [(-.39,0),(.39,0),(1,.39),(.25,1),(-.25,1),(-1,.39)]])
        rings(rows,ivory)
        pipe([(x+s*.109,1.416,-.065),(x+s*.113,1.177,-.149),
              (x+s*.093,.895,-.25),(x+s*.045,.659,-.416)],(.021,.026,.019,.006),shell)

    group('Edges')
    rings([[(a*w,y-1.69,z-.104+b*min(.07,chord)) for a,b in
            [(-.53,.33),(-.48,-.31),(-.24,-.62),(.24,-.62),(.48,-.31),(.53,.33)]]
           for y,z,w,chord in blade],warning)
    group('Core')
    for d in (-1,1):
        p = (0,1.85,d*.5)
        diamond(p,(0,0,d),[(.25,.25,-.05),(.25,.25,.028),(.22,.22,.042),
                           (.171,.171,.042),(.155,.155,.021),(.155,.155,-.05)],amber)
        diamond(p,(0,0,d),[(.157,.157,-.043),(.157,.157,.036),(.131,.131,.05)],heart,False)


# Height, leading edge, half thickness and chord in the forearm's cutting plane.
blade = [(1.616,-.197,.071,.274),(1.434,-.279,.099,.392),(1.19,-.324,.114,.462),
         (.91,-.38,.091,.346),(.672,-.48,.06,.218),(.49,-.605,.029,.091),(.38,-.714,.006,.012)]


def airfoil(s, sections, mat):
    # Swept leading edge, rounded nose and a sharp trailing edge.
    contour = [(0,-.18),(0,.22),(.05,.65),(.22,1),(.54,.84),(.95,.23),
               (1,.07),(1,-.22),(.51,-.82),(.19,-.85),(.047,-.57)]
    rings([[(s*x,y+h*v,z+u*chord) for u,v in contour] for x,y,z,chord,h in sections],mat)


def kestrel():
    group('Hull')
    # Keep the spars high, out of the lateral sight line to the cell.
    loft([(-.143,.139,.103,-.71),(-.077,.253,.176,-.748),
          (.124,.336,.195,-.755),(.215,.276,.166,-.727),
          (.269,.131,.084,-.673)],ink,.7,24)
    loft([(.086,.272,.152,-.759),(.143,.341,.177,-.742),
          (.232,.311,.154,-.719),(.294,.148,.082,-.669)],ivory,.69,24)
    visor(.012,-.946,.21,.061,.054,.021,warning)
    loft([(-.108,.14,.089,.726),(-.024,.296,.152,.724),
          (.163,.394,.149,.71),(.225,.315,.121,.702)],slate,.66,24)
    for s,_ in sides:
        for d in (-1,1):
            pipe([(s*.172,.076,d*.713),(s*.432,.15,d*.642),
                  (s*.585,.16,d*.441),(s*.614,.195,d*.225)],(.114,.105,.087,.069),shell,12)
            pipe([(s*.195,-.039,d*.685),(s*.414,.014,d*.553),
                  (s*.575,.116,d*.386)],.031,rim)
        pipe([(s*.611,.166,-.476),(s*.606,.206,0),(s*.611,.166,.476)],.067,rubber,12)
        hub((s*.637,.2,.023),s,.114)
        # Paired vector nozzles straddle the tail.
        p = (s*.209,.061,.742)
        lathe(p,back,[(0,.147),(.118,.151),(.198,.124),(.208,.095),
                      (.172,.077),(.055,.077)],ink,24,True)
        lathe(p,back,[(.162,.137),(.177,.14),(.188,.132),(.18,.123)],rim,24,True)
        lathe(p,back,[(.127,.084),(.181,.082),(.183,.065),(.12,.057)],cyan,20,True)
        lathe(p,back,[(.103,.07),(.166,.048),(.175,.029)],plate,16)
        # Cradle the optic fore and aft to leave the underside open.
        pipe([(0,-.081,s*.706),(0,-.312,s*.554),(0,-.576,s*.261),
              (0,-.589,s*.137)],(.043,.029,.021,.03),shell,12)
        lathe((0,0,0),(0,s,0),[(.423,.305),(.458,.301),(.475,.274),
                               (.475,.229),(.453,.207)],shell,16,True)

    for s,label in sides:
        group('Wing'+label,(s*.637,.2,.023))
        airfoil(s,[(.632,.186,-.433,.954,.079),(.717,.194,-.52,1.193,.117),
                   (.916,.196,-.365,1.077,.111),(1.266,.151,.011,.762,.072),
                   (1.506,.127,.302,.554,.045)],slate)
        # Ivory leading armor, separate trailing feathers and tip skid.
        airfoil(s,[(.644,.197,-.512,.576,.098),(.721,.221,-.586,.789,.144),
                   (.862,.227,-.472,.755,.148),(1.237,.189,-.081,.579,.105),
                   (1.443,.141,.182,.496,.07)],ivory)
        for i in range(3):
            x = .728+i*.149
            z = .199+i*.111
            airfoil(s,[(x,.204-i*.012,z,.519-i*.066,.122-i*.012),
                       (x+.109,.192-i*.012,z+.074,.531-i*.068,.113-i*.012),
                       (x+.155,.18-i*.012,z+.122,.468-i*.067,.072-i*.011)],shell)
        airfoil(s,[(1.277,.14,.047,.631,.069),(1.394,.127,.088,.781,.115),
                   (1.552,.095,.262,.653,.10),(1.60,.106,.379,.517,.052)],ink)
        airfoil(s,[(1.333,.164,.073,.629,.08),(1.378,.155,.122,.624,.085)],rim)
        loft([(.116,.074,.265,.578),(.214,.06,.257,.606,.026*s),
              (.444,.023,.116,.806,.101*s),(.475,.012,.071,.855,.119*s)],
             ink,.68,16,s*1.454)
        pipe([(s*1.486,.214,.352),(s*1.524,.331,.518),(s*1.552,.415,.644)],.015,cyan)
        # Ventral strakes and recessed lift fans.
        loft([(-.475,.018,.074,.756,s*.088),(-.441,.041,.127,.703,s*.081),
              (.075,.081,.273,.391),(.175,.068,.202,.391)],slate,.73,16,s*1.226)
        pipe([(s*1.223,.07,.146),(s*1.254,-.163,.314),
              (s*1.291,-.371,.519)],(.033,.026,.013),rim)
        p = (s*.932,.163,.107)
        lathe(p,down,[(0,.214),(.081,.248),(.153,.211),(.182,.19),
                      (.182,.164),(.136,.139),(.018,.128)],ink,24,True)
        lathe(p,down,[(.144,.159),(.16,.15),(.16,.125),(.132,.116)],cyan,24,True)
        lathe(p,down,[(.058,.13),(.122,.102),(.166,.06),(.166,.043)],plate,20)
        lathe(p,down,[(.161,.044),(.177,.036)],gold,12)
        for i in range(3):
            x = .77+.071*i
            pipe([(s*x,.357,-.303+i*.074),(s*(x+.014),.365,-.208+i*.074),
                  (s*(x+.046),.337,-.085+i*.074)],.016,ink)
        pipe([(s*.756,.249,-.551),(s*.9,.245,-.424),(s*1.05,.228,-.264)],.013,cyan)

    group('Gimbal',(0,-.6,0))
    p = (0,-.60,0)
    lathe(p,down,[(-.127,.096),(-.079,.166),(-.018,.198),(.053,.183),
                  (.081,.158),(.078,.12)],plate,28)
    lathe(p,down,[(.052,.157),(.094,.166),(.116,.149),(.116,.107),(.064,.095)],ink,28,True)
    lathe(p,down,[(.082,.116),(.117,.113),(.12,.102),(.098,.088)],gold,24,True)
    lathe(p,down,[(.066,.106),(.115,.099),(.125,.085),(.131,.051),(.132,.032)],warning,28)
    for s,_ in sides:
        hub((s*.158,-.584,0),s,.062)

    group('Core')
    # Double lantern with stepped amber shoulders and bright poles.
    for s in (-1,1):
        axis = (0,s,0)
        lathe((0,0,0),axis,[(.053,.461),(.137,.476),(.355,.385),
                             (.459,.256),(.466,.197)],heart,16)
        lathe((0,0,0),axis,[(.327,.386),(.356,.396),(.436,.325),
                             (.463,.248),(.463,.219),(.419,.214)],amber,16,True)
        lathe((0,0,0),axis,[(.441,.219),(.483,.217),(.51,.174)],heart,16)
    lathe((0,0,0),(0,1,0),[(-.107,.462),(-.064,.49),(.064,.49),(.107,.462)],amber,16)


def shield(s):
    # The two leaves meet at a prow. Cut a notch for the sensor and
    # separate the upper and lower ceramic slabs along the luminous seam.
    def leaf(points, mat, offset, thickness, bevel):
        panel([(s*x,y,-.76+.245*x-offset) for x,y in points],mat,thickness,bevel)

    outline = [(.024,.873),(.746,.959),(1.103,1.271),(1.225,2.721),
               (1.041,3.088),(.519,3.123),(.28,2.847),(.024,2.791)]
    leaf(outline,ink,-.09,.31,.057)
    leaf([(.045,1.021),(.687,1.103),(.997,1.344),(1.094,2.257),(.045,1.815)],
         ivory,.017,.162,.043)
    leaf([(.045,2.008),(1.113,2.438),(1.139,2.702),(.985,3.005),
          (.556,3.023),(.314,2.765),(.045,2.708)],ivory,.023,.179,.044)
    leaf([(.048,1.862),(1.111,2.304),(1.124,2.401),(.048,1.965)],cyan,.081,.059,.021)
    leaf([(.081,.908),(.724,.985),(1.069,1.29),(1.189,2.724),(1.024,3.055),
          (.543,3.083),(.587,3.018),(.978,2.99),(1.112,2.696),(1.004,1.327),
          (.694,1.056),(.081,.979)],cyan,.057,.057,.014)
    # Inset service hatches and fasteners at the outside corners.
    leaf([(.153,1.237),(.563,1.295),(.824,1.522),(.861,1.89),(.16,1.607)],
         shell,.104,.031,.012)
    for i in range(3):
        y = 1.344+.076*i
        leaf([(.25,y),(.536+.084*i,y+.071+i*.033),(.574+.084*i,y+.126+i*.033),
              (.25,y+.046)],rubber,.122,.022,.006)
    for x,y in [(.913,2.851),(.953,2.574),(.91,2.032),(.178,2.562)]:
        p = (s*x,y,-.862+.245*x)
        lathe(p,(s*.245,0,-1),[(-.019,.052),(.023,.049),(.03,.038)],ink,16)
        lathe(p,(s*.245,0,-1),[(.028,.026),(.034,.025)],rim,8)


def warden_leg(s, label):
    x = s*.82
    group('Leg'+label,(x,1.15,.05))
    hub((x,1.15,.05),s,.318)
    loft([(.216,.197,.263,.054),(.41,.238,.27,.11),
          (.897,.282,.342,.069),(1.194,.26,.274,.061)],rubber,.65,20,x)
    for t in (-1,1):
        p = (x+.214*t,1.03,.28)
        axis = (0,-1,.093)
        lathe(p,axis,[(.048,.114),(.396,.117),(.459,.103)],plate,16)
        lathe(p,axis,[(.391,.121),(.452,.12),(.478,.097)],gold,16)
        lathe(p,axis,[(.444,.078),(.828,.078)],rim,16)
        lathe(p,axis,[(.692,.091),(.724,.117),(.829,.119)],ink,16)
    loft([(.458,.223,.149,-.165),(.571,.321,.193,-.181),(.93,.327,.24,-.145),
          (1.129,.2,.183,-.149)],slate,.63,20,x)
    for i in range(2):
        y = .636+i*.104
        pipe([(x-.201,y,-.345),(x,y-.057,-.387),(x+.201,y,-.345)],.023,ink)
    loft([(0,.352,.502,-.069),(.042,.399,.554,-.069),(.139,.407,.554,-.069),
          (.221,.392,.516,-.062),(.316,.329,.41,-.006),(.391,.239,.307,.033)],
         rubber,.48,24,x)
    loft([(.096,.39,.555,-.072),(.13,.412,.571,-.072),(.179,.408,.565,-.072),
          (.211,.388,.542,-.072)],shell,.51,24,x)
    loft([(.176,.376,.269,-.376),(.224,.393,.285,-.376),
          (.353,.35,.241,-.323),(.427,.244,.186,-.229)],slate,.57,20,x)
    for i in (-1,0,1):
        a = x+i*.185
        panel([(a+u,y,-.683+.4*(y-.2)) for u,y in
               [(-.076,.183),(.076,.183),(.064,.291),(-.064,.291)]],plate,.052,.017)
    hub((x+s*.291,.337,.032),s,.147)


def warden_arm(s, label):
    group('Arm'+label,(s*1.38,2.72,-.05))
    # Keep the shoulder race and everything below it outside the shield
    # and the mortar's pitch arc throughout the 2.5 radian slam.
    hub((s*1.52,2.72,-.05),s,.314)
    x = s*1.655
    loft([(1.611,.216,.225,-.064),(1.889,.25,.264,.005),
          (2.412,.229,.272,.037),(2.73,.189,.202,-.05,-s*.093)],rubber,.7,20,x)
    for d in (-1,1):
        pipe([(x+s*.144,1.721,d*.179),(x+s*.154,2.279,d*.21),
              (x+s*.059,2.629,d*.186)],.062,rim,12)
    loft([(1.983,.212,.249,.016),(2.051,.268,.304,.016),
          (2.215,.25,.286,.029),(2.273,.204,.263,.035)],shell,.69,20,x)
    loft([(2.347,.254,.32,-.033),(2.46,.29,.416,-.033),
          (2.789,.274,.418,-.044),(2.984,.194,.281,-.037)],ink,.66,24,x)
    loft([(2.543,.281,.363,-.044),(2.608,.318,.445,-.044),
          (2.844,.303,.451,-.038),(3.023,.222,.361,-.034),
          (3.093,.132,.229)],slate,.68,24,x,slope=-s*.07)
    for i in (-1,0,1):
        z = .172*i-.053
        pipe([(x+s*.009,3.072,z),(x+s*.167,3.045,z),
              (x+s*.264,2.926,z),(x+s*.309,2.808,z)],.028,plate)
    for d in (-1,1):
        panel([(x+s*u,y,d*.437-.044) for u,y in
               [(-.151,2.777),(.158,2.675),(.158,2.742),(-.151,2.851)]],ivory,.057,.019)
    hub((x,1.896,0),s,.259)
    loft([(.854,.299,.306,-.327),(1.017,.389,.425,-.271),(1.521,.399,.453,-.129),
          (1.761,.345,.394,-.064),(1.804,.22,.303,-.034)],ink,.65,24,x)
    # Split impact cuff over a bank of four blunt knuckles.
    loft([(1.051,.295,.158,-.528),(1.14,.366,.208,-.503),
          (1.622,.363,.203,-.375),(1.74,.254,.167,-.299)],slate,.57,20,x)
    panel([(x+u,y,-.707+.25*(y-1.12)) for u,y in
           [(-.241,1.181),(0,1.094),(.241,1.181),(.208,1.553),(-.208,1.553)]],
          plate,.099,.029)
    for i in range(3):
        y = 1.226+.092*i
        z = -.761+.25*(y-1.12)
        pipe([(x-.144,y,z),(x,y-.039,z-.013),(x+.144,y,z)],.022,ink)
    hub((x+s*.319,1.365,-.145),s,.195)
    for k in range(4):
        a = x+(k-1.5)*.181
        loft([(.632,.061,.134,-.413),(.685,.086,.201,-.437),
              (.92,.086,.21,-.451),(1.048,.076,.171,-.397)],shell,.54,16,a)
        loft([(.599,.064,.143,-.443),(.625,.087,.178,-.443),
              (.734,.087,.185,-.455),(.773,.076,.17,-.46)],plate,.53,16,a)
    pipe([(x-s*.261,1.031,-.114),(x-s*.253,.825,-.164),
          (x-s*.187,.775,-.306)],.119,rubber,12)


def mortar():
    p = (1.02,3.18,.45)
    group('Mortar',p)
    lathe(p,front,[(-.45,.129),(-.379,.197),(.182,.194),(.237,.158),
                   (.674,.153),(.7,.129),(.671,.109),(.351,.109)],plate,28)
    lathe(p,front,[(-.328,.195),(-.277,.218),(.068,.218),(.117,.198)],slate,24)
    lathe(p,front,[(-.464,.079),(-.44,.149),(-.369,.163)],ink,24)
    for i in range(4):
        t = .227+i*.066
        lathe(p,front,[(t,.153),(t+.009,.18),(t+.037,.18),(t+.045,.151)],ink,24,True)
    lathe(p,front,[(.507,.159),(.542,.218),(.69,.224),(.732,.207),
                   (.73,.142),(.685,.128),(.563,.129)],ink,28,True)
    lathe(p,front,[(.671,.219),(.688,.228),(.748,.215),(.773,.191),
                   (.773,.146),(.747,.14),(.711,.14)],warning,28,True)
    lathe(p,front,[(.374,.114),(.39,.111)],rubber,24)
    hub((1.185,3.18,.45),1,.099)


def warden():
    group('Hull')
    loft([(.894,.674,.446,.073),(.989,.969,.568,.071),(1.25,.996,.574,.063),
          (1.532,.81,.553,.048)],plate,.59,28)
    loft([(1.143,.704,.508,.119),(1.452,1.029,.629,.105),
          (2.347,1.141,.705,.066),(2.77,1.117,.679,.064),
          (3.017,.979,.603,.053),(3.137,.679,.529,.034)],ink,.63,32)
    # The raised sensor sits in the valley between the shield leaves.
    loft([(2.712,.247,.201,-.547),(2.799,.394,.295,-.53),
          (3.049,.421,.298,-.531),(3.195,.305,.234,-.476),
          (3.222,.196,.168,-.449)],slate,.64,24)
    loft([(2.846,.211,.121,-.706),(2.906,.333,.172,-.702),
          (3.062,.356,.166,-.69),(3.103,.286,.124,-.68)],glass,.59,24)
    visor(2.956,-.895,.278,.049,.049,.036,cyan)
    panel([(x,y,-.59) for x,y in [(-.585,.836),(-.388,.549),(.388,.549),
          (.585,.836),(.493,1.09),(-.493,1.09)]],ivory,.154,.038)
    pipe([(-.491,.798,-.671),(0,.736,-.679),(.491,.798,-.671)],.03,cyan)
    for s,_ in sides:
        shield(s)
        pipe([(s*.836,2.72,-.05),(s*1.425,2.72,-.05)],.241,rubber,20)
        # Rear radiator banks and feed lines hug the sides of the reactor.
        loft([(1.407,.131,.172,.431),(1.636,.224,.272,.487),
              (2.549,.243,.263,.482),(2.848,.172,.205,.401)],
             slate,.66,20,s*.87)
        for i in range(5):
            y = 1.782+i*.139
            panel([(s*x,y+h,.766-.25*(x-.79)) for x,h in
                   [(.788,0),(1.058,.056),(1.04,.139),(.788,.09)]],plate,.094,.02)
        pipe([(s*.552,1.22,.489),(s*.79,1.346,.608),(s*.893,1.572,.644),
              (s*.913,1.81,.607)],.063,ink,12)
        pipe([(s*.446,2.391,.71),(s*.589,2.654,.811),
              (s*.511,2.957,.742),(s*.443,3.149,.522)],.098,rim,12)
    for i in range(3):
        y = 2.693+i*.103
        pipe([(-.395,y,.728),(0,y-.026,.791),(.395,y,.728)],.032,shell)
    # Mortar trunnion and rear cell socket.
    loft([(2.759,.168,.219,.322),(2.916,.235,.275,.393),
          (3.075,.226,.237,.442),(3.173,.165,.173,.45)],shell,.64,20,1.02)
    p = (0,2.05,.95)
    diamond(p,back,[(.618,.592,-.46),(.77,.74,-.211),(.754,.721,.071),
                    (.679,.65,.195),(.571,.551,.195),(.559,.54,-.293)],ink)
    diamond(p,back,[(.69,.658,.17),(.651,.626,.215),(.611,.587,.215),
                    (.574,.55,.164),(.566,.541,-.145)],gold)
    diamond(p,back,[(.364,.352,.192),(.35,.339,.244),(.295,.286,.244),
                    (.277,.265,.195)],shell)
    loft([(2.904,.579,.469,.153),(3.069,.722,.63,.2),
          (3.232,.702,.616,.2),(3.293,.589,.513,.2)],shell,.6,28)
    loft([(3.214,.687,.603,.2),(3.259,.69,.606,.2),
          (3.3,.626,.548,.2)],gold,.6,28)
    diamond((0,3.3,.2),(0,1,0),[(.488,.439,.112),(.456,.41,.168),
                                 (.379,.341,.168),(.368,.329,.117)],ink)
    for s,label in sides:
        warden_leg(s,label)
        warden_arm(s,label)
    mortar()
    group('Core')
    diamond(p,back,[(.573,.546,-.25),(.6,.575,-.13),(.6,.575,.171),
                    (.547,.523,.216),(.35,.336,.216),(.334,.319,.122)],amber)
    diamond(p,back,[(.314,.303,.11),(.3,.286,.227),(.269,.255,.25)],heart,False)
    loft([(3.075,.55,.475,.2),(3.171,.625,.55,.2),(3.355,.625,.55,.2),
          (3.441,.56,.492,.2)],amber,.62,32)
    diamond((0,3.3,.2),(0,1,0),[(.393,.358,.12),(.378,.34,.179),
                                 (.328,.295,.225)],heart,False)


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
    make()
    objects = {name:build_mesh(name) for name in groups}
    lights = [objects.pop('Core')]
    if 'Edges' in objects:
        lights.append(objects.pop('Edges'))
    bake(list(objects.values()),.21)
    for ob in lights:
        bake([ob],.131)

    parents = {name:'Hull' for name in objects}
    parents['Hull'] = None
    if make == strider:
        for _,side in sides:
            parents['Arm'+side] = 'Upper'
            parents['Knee'+side] = 'Hip'+side
            parents['Ankle'+side] = 'Knee'+side
    body = bind(objects,parents,'Armor')
    body.data.name = 'Armor'
    rig = body.parent
    if make == strider:
        # Share a single luminous strip. Bone parenting keeps the two
        # unskinned instances rigid without adding joints to the skeleton.
        left = lights[1].copy()
        left.name = 'EdgesL'
        bpy.context.scene.collection.objects.link(left)
        lights.append(left)
        for (s,side),edge in zip(sides,(left,lights[1])):
            edge.parent = rig
            edge.parent_type = 'BONE'
            edge.parent_bone = 'Arm'+side
            bone = rig.data.bones[edge.parent_bone]
            # Blender parents at the tail, while the glTF joint is at the head.
            mount = bone.matrix_local @ Matrix.Translation((0,bone.length,0))
            edge.matrix_basis = mount.inverted() @ Matrix.Translation(xyz((s*.878,1.69,.104)))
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
