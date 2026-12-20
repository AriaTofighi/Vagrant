"""Build the Pursuer and sentry drone with the same finishes as the field suit."""
from pathlib import Path
from math import pi
import sys
import bpy
from mathutils import Vector

here = Path(__file__).resolve().parent
sys.path.insert(0,str(here))
bpy.ops.wm.read_factory_settings(use_empty=True)
from surfaces import (group, groups, build_mesh, bake, bind, studio, material, rings, loft,
                      panel, pipe, lathe, xyz, shell, rubber, plate, rust, rim, glass, gold)

slate = material('Slate ceramic','536185',.16,.41)
ink = material('Midnight ceramic','252d49',.14,.45)
warning = material('Warning','ff3921',.06,.32,1.7)
amber = material('Beacon','ffb52d',.08,.31,1.35)
heart = material('Reactor','ffdc61',.03,.29,1.82)


def diamond(profile, mat):
    # The corner flats and the inner bore follow the same swept profile.
    outline = [(1,.07),(.07,1),(-.07,1),(-1,.07),(-1,-.07),(-.07,-1),(.07,-1),(1,-.07)]
    rings([[(a*r,b*r,z) for a,b in outline] for r,z in profile],mat,closed=True)


def joint(x,y,z,side,r):
    p = (x,y,z)
    lathe(p,(side,0,0),[(-r*.72,r*.86),(-r*.53,r),(r*.63,r),(r*.8,r*.84)],rubber)
    lathe(p,(side,0,0),[(r*.74,r*.76),(r*.91,r*.69),(r*.94,r*.55),
                        (r*.89,r*.48),(r*.89,r*.29)],plate)
    lathe(p,(side,0,0),[(r*.88,r*.31),(r*.97,r*.29)],gold,12)


def pursuer():
    group('Hull')
    loft([(1.01,.43,.31),(1.09,.562,.384),(1.26,.59,.405),
          (1.41,.496,.364),(1.63,.56,.44)],rubber,.74,28)
    loft([(1.25,.36,.38),(1.34,.533,.469),(1.67,.641,.544),(2.104,.782,.565),
          (2.29,.74,.504),(2.41,.575,.398),(2.44,.354,.329)],slate,.74,32)
    loft([(1.467,.31,.21,-.324),(1.571,.439,.239,-.364),(1.951,.642,.272,-.405),
          (2.206,.68,.251,-.36),(2.309,.548,.184,-.297)],ink,.71,28)
    # A low, forward head sits between two independent mantles.
    loft([(2.24,.269,.308,-.274),(2.365,.372,.389,-.286),(2.655,.418,.455,-.261),
          (2.768,.39,.413,-.236),(2.852,.295,.351,-.193),(2.879,.159,.249,-.16)],plate,.7,28)
    loft([(2.328,.202,.132,-.506),(2.403,.315,.205,-.52),(2.621,.363,.22,-.536),
          (2.696,.324,.211,-.526),(2.721,.232,.148,-.506)],glass,.64,24)
    for dy,depth,mat in [(.065,.775,rubber),(.034,.791,warning)]:
        rows = []
        for i in range(19):
            u = i/9-1
            w = dy*(1-.47*u*u)
            rows.append([(.295*u,2.526+.079*abs(u)**1.28+y,.055*u*u-depth+z)
                         for y,z in [(-w,.044),(-w,0),(w,0),(w,.044)]])
        rings(rows,mat)
    for side in (-1,1):
        def shield(points,mat,depth):
            panel([(side*x,y,z) for x,y,z in points],mat,depth,.019)
        shield([(.016,1.869,-.682),(.579,2.093,-.594),(.61,2.249,-.546),
                (.411,2.259,-.599),(.016,2.114,-.681)],shell,.086)
        shield([(.002,1.727,-.68),(.538,1.968,-.605),(.59,2.084,-.6),
                (.49,2.052,-.635),(.002,1.851,-.688)],amber,.057)
        for k in range(2):
            y = 1.398+.096*k
            shield([(.09,y,-.495),(.369,y+.074,-.444),(.367,y+.12,-.452),(.09,y+.05,-.506)],ink,.054)
        joint(side*.754,2.118,.01,side,.337)
        # Multi-layer domes and exposed heat exchangers.
        x = side*1.018
        for h,m in [(1.841,ink),(1.957,rust)]:
            loft([(h,.351,.495),(h+.043,.407,.574),(h+.117,.415,.58),
                  (h+.461,.375,.555),(h+.582,.294,.465),(h+.682,.184,.312),(h+.709,.081,.183)],
                 m,.73,28,x,slope=-side*.122)
        for z in (-1,1):
            shield([(.947,2.159,z*.606),(1.202,2.09,z*.564),
                    (1.219,2.151,z*.562),(.947,2.235,z*.606)],amber,.06)
        for k in range(3):
            z = -.187+k*.183
            pipe([(side*.873,2.653,z),(side,2.656,z),(side*1.127,2.566,z),
                  (side*1.265,2.415,z)],.034,ink)
        lathe((side*.356,2.569,-.26),(side,0,0),[(0,.147),(.067,.143),(.082,.118)],ink)
        lathe((side*.432,2.569,-.26),(side,0,0),[(0,.087),(.016,.089),(.027,.061)],gold)
        for z in (-1,1):
            lathe((side*1.241,2.283,z*.491),(side*.47,0,z),[(0,.041),(.031,.04),(.042,.031)],ink,16)
            lathe((side*1.241,2.283,z*.491),(side*.47,0,z),[(.04,.022),(.048,.021)],rim,16)

    lathe((0,1.88,.416),(0,0,1),[(0,.484),(.119,.632),(.169,.625),(.225,.517)],rubber,32)
    for s,label in [(-1,'L'),(1,'R')]:
        x = s*1.065
        group('Gauntlet'+label,(x,1.674,0))
        joint(x,1.693,-.005,s,.244)
        loft([(.92,.139,.18,-.25),(1.097,.181,.225,-.21),(1.44,.172,.195,-.097),
              (1.74,.143,.177)],rubber,.74,20,x)
        loft([(.998,.193,.23,-.296),(1.092,.261,.312,-.293),(1.461,.295,.365,-.192),
              (1.598,.256,.31,-.175),(1.651,.192,.246,-.13)],slate,.67,24,x,slope=.067*s)
        loft([(1.113,.084,.054,-.552),(1.181,.144,.081,-.54),
              (1.49,.168,.079,-.498),(1.549,.127,.053,-.456)],shell,.6,16,x,slope=.038*s)
        for i in range(3):
            y = 1.22+i*.08
            pipe([(x-.093,y,-.615+.011*i),(x,y-.018,-.626+.011*i),
                  (x+.093,y,-.615+.011*i)],.016,ink)
        lathe((x+s*.25,1.381,-.196),(s,0,0),[(0,.152),(.054,.135),(.062,.12),(.067,.094)],ink)
        lathe((x+s*.31,1.381,-.196),(s,0,0),[(0,.075),(.02,.066)],gold,16)
        for i in (-1,0,1):
            a = x+i*.129
            loft([(.747,.038,.067,-.402),(.78,.058,.134,-.354),
                  (.94,.063,.166,-.339),(1.019,.051,.139,-.285)],ink,.65,16,a)
        pipe([(x-s*.153,.968,-.304),(x-s*.205,.907,-.436),(x-s*.156,.832,-.471)],.059,rubber)
        x = s*.546
        group('Strut'+label,(s*.437,1.181,0))
        loft([(.628,.129,.186,-.051),(.787,.187,.214,-.037),(.987,.23,.291,0,-s*.064),
              (1.152,.225,.274,0,-s*.113),(1.257,.169,.204,0,-s*.123)],shell,.74,20,x)
        pipe([(x+s*.128,.661,.061),(x+s*.154,.996,.101),(x+.062*s,1.198,.11)],.052,rim)
        joint(x,.677,-.044,s,.244)
        loft([(.142,.168,.191,.042),(.262,.212,.248,.051),(.479,.248,.28,.032),
              (.569,.23,.249,.017),(.636,.149,.192)],ink,.71,20,x)
        loft([(.287,.128,.056,-.236),(.433,.227,.127,-.236),(.693,.242,.15,-.223),
              (.805,.168,.107,-.208),(.835,.09,.062,-.201)],plate,.74,20,x)
        loft([(.012,.25,.408,-.105),(.047,.3,.469,-.105),(.107,.31,.476,-.107),
              (.166,.287,.423,-.112),(.26,.246,.31,-.045),(.332,.165,.218)],rubber,.63,24,x)
        loft([(.09,.256,.186,-.38),(.121,.298,.203,-.38),(.235,.271,.173,-.331),
              (.303,.178,.091,-.26)],slate,.6,20,x)
        for sign in (-1,1):
            pipe([(x+sign*.17,.72,-.337),(x+sign*.11,.59,-.363),(x,.52,-.371)],.017,ink)
        loft([(.031,.262,.43,-.106),(.042,.304,.473,-.106),
              (.07,.309,.475,-.106),(.078,.301,.471,-.106)],shell,.63,24,x)
        pipe([(x-.182,.167,-.555),(x,.154,-.577),(x+.182,.167,-.555)],.025,rust)
    group('Light')
    diamond([(.621,-.273),(.709,-.176),(.696,-.058),(.621,.032),(.531,.032),(.501,-.209)],ink)
    diamond([(.585,.002),(.599,.042),(.564,.085),(.506,.083),(.491,.008)],gold)
    diamond([(.524,-.139),(.517,.107),(.476,.139),(.336,.139),(.31,.084),(.31,-.125)],amber)
    diamond([(.331,.025),(.314,.112),(.284,.128),(.219,.128),(.208,.064)],shell)
    panel([(0,.239,.113),(.239,0,.113),(0,-.239,.113),(-.239,0,.113)],heart,.132,.028)


def drone():
    group('Hull')
    loft([(-.47,.191,.269),(-.389,.373,.38),(-.199,.511,.501),
          (.164,.58,.543),(.352,.48,.453),(.449,.264,.317)],slate,.74,24)
    loft([(-.301,.303,.094,.355),(-.211,.442,.17,.37),(.171,.481,.174,.388),
          (.282,.39,.129,.379)],glass,.67,20)
    # Aft heat sink, intake vanes and lower chin plate.
    lathe((0,.008,0),(0,0,-1),[(.396,.266),(.493,.279),(.555,.221),
                                  (.571,.198),(.56,.15)],ink,28)
    for i in range(-2,3):
        w = .167-.015*i*i
        pipe([(-w,i*.06,-.568),(0,i*.06,-.585),(w,i*.06,-.568)],.018,plate)
    loft([(-.474,.129,.153,.069),(-.42,.278,.27,.121),(-.349,.361,.311,.123),
          (-.312,.348,.282,.127)],ink,.72,16)
    for s,label in [(-1,'L'),(1,'R')]:
        panel([(s*x,y,z) for x,y,z in [(.046,.456,.304),(.186,.35,.48),(.51,.3,.316),
              (.539,.357,-.147),(.276,.507,-.169),(.089,.508,.052)]],rust,.145,.036)
        pipe([(s*.4,.04,-.111),(s*.706,.035,-.039),(s*.906,.124,0)],.095,rubber,12)
        pipe([(s*.417,-.123,.103),(s*.713,-.073,.086),(s*.949,.048,.103)],.051,rim)
    for s,label in [(-1,'L'),(1,'R')]:
        x = s*1.022
        group('Pod'+label,(x,.077,0))
        lathe((x,.077,0),(0,0,-1),[(.315,.143),(.451,.128),(.468,.087),(.423,.059)],plate,20)
        lathe((x,.077,0),(0,0,-1),[(.42,.062),(.446,.056)],amber,16)
        # Ring duct, recessed turbine and a forward running light.
        lathe((x,.077,0),(0,0,1),[(-.467,.191),(-.398,.257),(.286,.286),(.444,.228),
              (.463,.169),(.397,.137),(-.432,.126)],ink,20,True)
        lathe((x,.077,0),(0,0,1),[(.374,.142),(.415,.147),(.417,.114),(.377,.107)],amber,16,True)
        lathe((x,.077,0),(0,0,1),[(.282,.126),(.355,.096),(.402,.044)],plate,16)
        lathe((x,.077,0),(0,0,1),[(.365,.071),(.414,.067),(.433,.041)],rubber,16)
        lathe((x,.077,0),(0,0,1),[(.425,.034),(.437,.029)],rim,16)
        for i in (-1,0,1):
            z = i*.111
            pipe([(x-s*.117,.31,z+.04),(x,.362,z),(x+s*.119,.32,z-.04)],.018,plate)
        loft([(-.339,.043,.204,0,-s*.109),(-.194,.131,.427,-.032,-s*.022),
              (.223,.149,.523,-.012,s*.033),(.396,.119,.462,-.063,s*.105),
              (.52,.034,.219,-.143,s*.198)],rust,.74,16,x+s*.265)
        pipe([(x+s*.163,.211,.377),(x+s*.121,.33,.264),(x+s*.089,.348,.041)],.031,plate)
    group('Light')
    rows = []
    for i in range(13):
        t = i/6-1
        rows.append([(.395*t,.038*t*t+y*(1-.53*t*t),z-.063*t*t)
                     for y,z in [(-.102,-.051),(-.102,.021),(-.079,.045),
                                 (.081,.045),(.102,.02),(.102,-.051)]])
    rings(rows,warning)


def export(make,offset):
    groups.clear()
    make()
    objects = {key:build_mesh(key) for key in groups}
    light = objects.pop('Light')
    bake(list(objects.values()),.21)
    bake([light],.131)
    names = {name:None if name=='Hull' else 'Hull' for name in objects}
    body = bind(objects,names,'Armor')
    bpy.ops.object.select_all(action='DESELECT')
    for ob in (body,body.parent,light):
        ob.select_set(True)
    dest = here.parent/'godot'/'art'/(make.__name__+'.glb')
    bpy.ops.export_scene.gltf(filepath=str(dest),export_format='GLB',use_selection=True,
                              export_tangents=True,export_animations=False,
                              export_vertex_color='ACTIVE',export_all_vertex_colors=True)
    body.modifiers.clear()
    body.parent = None
    light.location = xyz(offset)
    return body,light


beast = export(pursuer,(0,1.88,.81))
scout = export(drone,(0,0,.56))
if '--preview' in sys.argv:
    for parts,scale,h,angle in [(beast,.415,.155,.41),(scout,.315,1.674,2.784)]:
        for ob in parts:
            offset = ob.location.copy()
            for i in range(2):
                part = ob if not i else ob.copy()
                if i:
                    bpy.context.scene.collection.objects.link(part)
                part.scale = (scale,)*3
                part.rotation_euler.z = angle+i*pi
                part.location = Vector((1.34*i-.67,0,h))+part.rotation_euler.to_matrix() @ (offset*scale)
    studio(here/'targets.png')
