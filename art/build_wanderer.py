"""Build the Vagrant field suit and both weapons with Blender 5.2."""
from pathlib import Path
import sys
import bpy
from math import sin, cos, tau

here = Path(__file__).resolve().parent
sys.path.insert(0,str(here))
bpy.ops.wm.read_factory_settings(use_empty=True)
from surfaces import (bind, studio, bake, bake_tiles, build_mesh, group, groups, rings, loft, pipe, panel,
                      lathe, subdivide, hood, leather, trouser, fabric, material,
                      glass, cyan, rim, copper, shade)

# The suit has a darker finish than the carbine and the sentries.
plate = material('Gunmetal', '4a4c53', .48, .43)
shell = material('Field graphite', '404e63', .38, .4)
rubber = material('Suit seals', '101521', .02, .63)

scene = bpy.context.scene
output = here.parent/'godot'/'art'


def jacket():
    group('Spine',(0,.94,0))
    loft([(.961,.182,.137),(.973,.2,.144),(1.012,.193,.139),(1.019,.184,.134)],rubber,.72,28)
    # Overlapping ribs above the belt flex under the upper jacket.
    for i in range(3):
        y = 1.028 + i*.038
        panel([(-.074,y,.132-i*.004),(.074,y,.132-i*.004),
               (.062,y+.029,.13-i*.004),(-.062,y+.029,.13-i*.004)],shell,.012,.004)
    group('Torso',(0,1.15,0))
    loft([(.917,.157,.114),(.967,.183,.134),(1.024,.19,.13),(1.08,.174,.115),
          (1.127,.17,.12),(1.151,.175,.124),(1.186,.172,.121),(1.29,.208,.145),
          (1.365,.237,.148),(1.412,.243,.124),(1.45,.205,.099),(1.505,.099,.091)],
         leather,n=32,fold=.004,soft=True)
    # Scapular storm flap with a curved lower edge and a contrast welt.
    rows = []
    for h,a,b in [(1.286,.248,.164),(1.292,.254,.168),(1.39,.261,.163),(1.457,.199,.124)]:
        rows.append([(a*sin(u),h+(.085 if h<1.3 else .017)*abs(sin(u))**1.55,b*cos(u))
                     for u in [tau*i/40 for i in range(40)]])
    rings(rows,fabric)
    pipe(rows[1][-9:]+rows[1][:10],.004,plate)
    for s in (-1,1):
        pipe([(s*.126,1.012,.112),(s*.099,1.094,.108),(s*.11,1.2,.115),
              (s*.143,1.314,.126),(s*.168,1.343,.125)],.004,rubber)
        panel([(s*x,y,z) for x,y,z in [(.142,1.034,-.109),(.159,1.057,-.089),
              (.12,1.184,-.106),(.095,1.177,-.124)]],rubber)
        # Inset belt locks. Put the field insignia on a raised harness clasp.
        panel([(s*x,y,.143) for x,y in [(.024,.968),(.057,.968),(.065,1.018),(.028,1.018)]],plate,.012)
        panel([(s*x,y,.177-.15*x) for x,y in [(.006,1.304),(.104,1.346),
              (.117,1.413),(.006,1.39)]],rubber,.026,.006)
        panel([(s*x,y,.19-.15*x) for x,y in [(.006,1.312),(.098,1.352),
              (.104,1.402),(.006,1.382)]],shell,.014,.004)
        panel([(s*x,y,.199-.15*x) for x,y in [(.006,1.327),(.077,1.357),
              (.081,1.376),(.006,1.349)]],cyan,.006)
        lathe((s*.092,1.385,.18),(s*.15,0,1),[(0,.008),(.009,.008),(.011,.005)],rim,12)
        pipe([(s*.101,1.366,.157),(s*.152,1.388,.14),(s*.19,1.418,.097),
              (s*.19,1.443,.048),(s*.174,1.44,-.025)],.016,leather,12)
    pipe([(.044,.987,-.148),(.055,1.13,-.119),(.064,1.238,-.138),(.015,1.287,-.146)],.009,rubber)
    pipe([(.044,.987,-.155),(.055,1.13,-.126),(.064,1.238,-.145),(.015,1.287,-.153)],.003,rim)
    panel([(.057,1.199,-.149),(.074,1.2,-.149),(.071,1.245,-.151),(.055,1.245,-.151)],rim)
    # Webbing and tension buckle on the right hip.
    pipe([(.121,1.018,.116),(.172,1.002,.08),(.194,.982,.036),
          (.197,.962,-.018),(.165,.941,-.079)],.015,leather)
    panel([(.112,.965,.128),(.159,.964,.104),(.165,1.013,.104),(.121,1.019,.128)],plate,.013)
    panel([(.124,.977,.131),(.15,.977,.117),(.152,.999,.117),(.128,1.002,.131)],rubber,.008)
    # Broad cowl folds dip over the breastbone and gather at the left clavicle.
    for j in range(4):
        rows = []
        for dy,inflate in [(-.042,-.026),(-.031,.003),(-.017,.014),(.009,.017),(.031,.004),(.042,-.024)]:
            row = []
            for k in range(40):
                a = tau*k/40
                r = .202-.019*j+inflate+.006*sin(5*a+j)
                wave = .019*cos(3*a+j*.77)+.017*cos(a+j*.85)
                y = 1.448+j*.03+dy-.072*max(0,-sin(a))**4-.032*max(0,sin(a))**4+wave
                row.append((r*cos(a),y,(r*.84+.012)*sin(a)))
            rows.append(row)
        rings(rows,shade if j==1 else copper)
    loft([(1.404,.028,.019,.156),(1.431,.058,.041,.157),
          (1.468,.051,.042,.149),(1.491,.022,.018,.138)],copper,x=-.115,slope=.014)


def head():
    group('Helmet',(0,1.54,0))
    # Continuous wraparound face shield, with a downturned luminous aperture.
    loft([(1.51,.045,.064,-.041),(1.549,.071,.085,-.049),(1.63,.102,.117,-.043),
          (1.686,.107,.121,-.042),(1.744,.093,.111,-.029),(1.78,.048,.07)],
         glass,.86,40,soft=True)
    for y0,y1,span,depth,mat in [(1.643,1.689,.103,.168,rubber),(1.655,1.672,.097,.174,cyan)]:
        path = []
        for i in range(29):
            t = i/14-1
            y = .031*abs(t)**1.36
            z = -depth+.055*t*t
            path.append([(span*t,y+h,z+d) for h,d in [(y0,.007),(y0+.002,0),(y1,0),(y1,.007)]])
        rings(path,mat)
    loft([(1.518,.036,.028,-.099),(1.537,.051,.039,-.104),(1.595,.076,.05,-.108),
          (1.633,.089,.061,-.104),(1.643,.083,.06,-.104)],shell,.7,32,slope=0)
    for s in (-1,1):
        panel([(s*x,y,z) for x,y,z in [(.035,1.53,-.144),(.056,1.535,-.132),
              (.103,1.621,-.115),(.096,1.654,-.128),(.067,1.629,-.162)]],plate,.016,.003)
        for j in range(3):
            pipe([(s*(.01+j*.004),1.558+.017*j,-.151-.004*j),
                  (s*(.032+j*.008),1.568+.017*j,-.147-.004*j)],.003,rubber)
    # Rolled lip, inner return, crown and gathered back in one continuous shell.
    outline = [(0,1.84),(.052,1.829),(.097,1.793),(.123,1.744),(.136,1.679),
               (.155,1.602),(.153,1.563),(.12,1.532),(.065,1.517),(0,1.512)]
    outline = subdivide(outline+[(-x,y) for x,y in reversed(outline[1:-1])],True)
    sections = [(-.024,.72,-.024,.058),(-.089,.852,-.018,.109),(-.101,.904,-.013,.121),
                (-.104,.966,-.006,.12),(-.097,.993,0,.12),(-.072,1,.003,.104),
                (-.022,1.025,.007,.048),(.055,1.045,.008,.016),(.118,.97,-.002,0),
                (.162,.817,-.014,0),(.186,.606,-.021,0),(.195,.365,-.021,0),(.2,.105,-.023,0)]
    rows = []
    for j,(z,scale,offset,peak) in enumerate(subdivide(sections)):
        row = []
        for i,(x,y) in enumerate(outline):
            u = tau*i/len(outline)
            pleat = scale*.011*(sin(6*u+j*.38)+.46*cos(10*u-j*.33))*min(1,j/8)
            sag = max(0,(1.705-y)/.19)
            row.append((x*scale+pleat*sin(u),1.665+(y-1.665)*scale+offset+pleat*cos(u),
                        z-peak*max(0,(y-1.58)/.26)+sag*pleat*1.65))
        rows.append(row)
    rings(rows,hood)
    ids = groups['Helmet'][2]
    start = len(ids)-(len(rows)-1)*len(outline)-2
    ids[start:start+5*len(outline)] = [rubber]*(5*len(outline))
    pipe(rows[6][-12:]+rows[6][:13],.0037,leather)
    pipe([r[0] for r in rows[7:]]+[(0,1.64,.2)]+[r[18] for r in reversed(rows[14:])],.0026,rubber)
    for k in (8,-8):
        pipe([r[k] for r in rows[7:21]],.0025,fabric)


def tread(x, z, width):
    # Split lugs leave a flex groove and expose the midsole at the arch.
    for side in (-1,1):
        panel([(x+side*a,.011,z+b) for a,b in [(.006,.006),(width-.01,.022),
              (width,.014),(width-.006,-.009),(.01,-.023)]],rubber,.022,.004)


def trouser_seat():
    group('Belt',(0,.94,0))
    # One continuous trouser shell, with a fuller rear and a shallow centre seam.
    # Height, half width, front depth, rear depth, centre inset.
    profile = [(.781,.130,.078,.092,.013),(.809,.186,.104,.144,.021),
               (.843,.212,.119,.177,.022),(.875,.218,.124,.187,.017),
               (.909,.208,.126,.175,.009),(.942,.191,.125,.149,.002),
               (.966,.176,.12,.129,0),(.985,.165,.113,.113,0)]
    rows = []
    for y,width,front,rear,inset in subdivide(profile):
        row = []
        for i in range(48):
            angle = tau*i/48
            u,v = cos(angle),sin(angle)
            x = width*u
            if v > 0:
                # The back yoke rises at the outside of each hip.
                z = rear*v**.65 - inset*v**32
                h = y - .017*v**3*max(0,1-abs(y-.942)/.055)
            else:
                z,h = front*v,y
            row.append((x,h,z))
        rows.append(row)
        if y == .942:
            pipe([(x,h,z+.001) for x,h,z in row[2:23]],.0025,leather)
    rings(rows,trouser,soft=True)
    pipe([(row[12][0],row[12][1],row[12][2]+.001) for row in rows[2:-2]],.002,trouser)


def leg(s, suffix):
    x = s*.108
    group('Thigh'+suffix,(x,.92,0))
    loft([(.473,.054,.061),(.505,.076,.076),(.547,.077,.084),(.57,.084,.096,-.002),
          (.591,.08,.089),(.625,.087,.097,-.003),(.72,.103,.117,-.009),
          (.803,.105,.124),(.862,.098,.118,.006),(.92,.088,.092)],trouser,x=x,fold=.004,soft=True)
    loft([(.624,.092,.113),(.635,.102,.119),(.661,.104,.122),(.666,.098,.116)],rubber,x=x)
    if s>0:
        loft([(.62,.021,.048),(.633,.032,.069),(.735,.033,.076),(.777,.028,.062)],
             leather,.54,16,x+.097,slope=.008)
        loft([(.718,.035,.079),(.727,.039,.081),(.759,.037,.079),(.776,.029,.069)],
             fabric,.58,16,x+.099,slope=.006)
        lathe((x+.134,.738,0),(1,0,0),[(0,.012),(.007,.011),(.009,.008)],plate,16)
    else:
        pipe([(x-.062,.599,.068),(x-.066,.69,.097),(x-.06,.8,.112),(x-.041,.876,.113)],.004,leather)
    for off in (-1,1):
        pipe([(x+s*.052,.666,off*.104),(x+s*.047,.719,off*.115-.009),
              (x+s*.044,.803,off*.119),(x+s*.033,.856,off*.115)],.003,fabric)
    group('Shin'+suffix,(x,.505,0))
    loft([(.149,.049,.054),(.232,.055,.061),(.265,.06,.067,.006),(.308,.071,.079,.014),
          (.374,.081,.092,.02),(.413,.079,.086,.014),(.449,.066,.067),
          (.502,.072,.071),(.54,.055,.055)],trouser,x=x,fold=.003,soft=True)
    for y in (.186,.221):
        loft([(y,.061,.067),(y+.006,.064,.07),(y+.026,.064,.071),(y+.032,.061,.068)],rubber,x=x)
    for y,a,b,m in [(.347,.067,.066,shell),(.486,.075,.079,plate)]:
        loft([(y-b,.033,.013,-.076),(y-b*.65,a*.86,.027,-.074),
              (y+b*.29,a,.035,-.071),(y+b*.77,a*.85,.029,-.069),(y+b,.034,.016,-.067)],
             m,.68,20,x)
    pipe([(x-.05,.487,-.1),(x,.466,-.107),(x+.05,.487,-.1)],.003,rim)
    # Sculpted outsole, heel counter and reinforced toe.
    group('Boot'+suffix,(x,.103,0))
    loft([(.009,.072,.145,-.051),(.022,.08,.158,-.055),(.046,.081,.159,-.055),
          (.061,.076,.154,-.054),(.086,.074,.141,-.048),(.108,.07,.12,-.033),
          (.143,.067,.086,-.009),(.193,.068,.077),(.207,.065,.072)],rubber,.64,24,x)
    loft([(.045,.069,.042,.052),(.062,.078,.053,.052),(.123,.074,.046,.048),
          (.159,.06,.034,.053)],shell,.65,20,x)
    for y,z in [(.123,-.112),(.159,-.09)]:
        pipe([(x+.061,y-.025,z+.042),(x+.036,y,z),(x,y+.005,z-.009),
              (x-.036,y,z),(x-.061,y-.025,z+.042)],.013,leather)
    p = (x+s*.058,.115,.009)
    lathe(p,(s,0,0),[(0,.039),(.017,.046),(.025,.042),(.026,.031),(.023,.027)],plate)
    lathe(p,(s,0,0),[(.02,.025),(.028,.024),(.03,.015)],rubber,16)
    panel([(x+a,y,.102) for a,y in [(-.042,.072),(.042,.072),(.034,.091),(-.034,.091)]],plate)
    pipe([(x-.035,.078,.105),(x,.073,.106),(x+.035,.078,.105)],.003,cyan)
    pipe([(x-.032,.157,.079),(x-.026,.178,.084),(x+.026,.178,.084),(x+.032,.157,.079)],.006,plate)
    for z in (.056,.011,-.069):
        tread(x,z,.069)
    panel([(x+a,.008,z) for a,z in [(-.053,-.028),(0,-.043),(.053,-.028),
          (.05,-.012),(0,-.026),(-.05,-.012)]],shell,.009)
    pipe([(x-.044,.041,.103),(x,.041,.111),(x+.044,.041,.103)],.006,copper)
    group('Toe'+suffix,(x,.049,-.113))
    loft([(.046,.073,.058,-.152),(.055,.08,.067,-.152),(.077,.078,.063,-.151),
          (.098,.069,.055,-.141),(.112,.056,.033,-.121)],plate,.68,24,x)
    for z in (-.119,-.164):
        tread(x,z,.064)


def arm(s,suffix):
    x = s*.255
    group('Arm'+suffix,(x,1.405,0))
    loft([(1.067,.05,.054),(1.103,.067,.072),(1.142,.075,.078),(1.173,.067,.075),
          (1.196,.076,.082),(1.268,.079,.094),(1.336,.085,.099),(1.383,.068,.077),
          (1.414,.047,.056),(1.434,.019,.028)],leather,x=x,fold=.004,soft=True)
    if s<0:
        loft([(1.204,.081,.092),(1.212,.086,.098),(1.248,.086,.1),(1.254,.079,.093)],
             rubber,x=x,slope=.008)
    else:
        for i in range(2):
            pipe([(x+s*.099,1.32+i*.022,0),(x+s*.091,1.33+i*.022,.052),
                  (x+s*.072,1.342+i*.022,.092),(x+s*.05,1.35+i*.022,.103)],.004,leather)
    # The collar and pauldron travel with the clavicle, clear of elbow rotation.
    group('Clavicle'+suffix,(s*.106,1.39,0))
    for h,m in [(1.313,rubber),(1.335,plate)]:
        loft([(h,.09,.105),(h+.006,.101,.115),(h+.017,.104,.117),
              (h+.061,.097,.112),(h+.093,.078,.095),(h+.118,.045,.062),
              (h+.123,.021,.041)],m,.81,24,x,slope=-s*.038)
    for sign in (-1,1):
        lathe((x+s*.022,1.363,sign*.108),(0,0,sign),[(0,.011),(.01,.011),(.013,.008)],rim,16)
    pipe([(x+s*.076,1.366,.075),(x+s*.092,1.362,.038),
          (x+s*.096,1.361,0),(x+s*.092,1.362,-.038)],.006,copper)
    group('Forearm'+suffix,(x,1.102,0))
    loft([(.799,.041,.042),(.852,.047,.052),(.928,.057,.065),
          (1.021,.072,.079),(1.06,.075,.08),(1.105,.065,.068),(1.134,.044,.046)],
         fabric,x=x,fold=.002,soft=True)
    for h,r in [(.831,.057),(.889,.06),(.975,.072),(1.016,.078)]:
        loft([(h-.016,r-.005,r),(h-.011,r,r+.004),(h+.011,r+.002,r+.006),
              (h+.017,r-.003,r+.001)],rubber,.8,16,x)
    loft([(.833,.018,.034,0,s*.05),(.867,.025,.052,0,s*.051),
          (1.008,.026,.077,0,s*.065),(1.051,.016,.051,0,s*.071)],shell,.63,20,x)
    if s>0:
        for i in range(3):
            h = .897+i*.031
            panel([(x+.085+(y-.9)*.08,y,z) for y,z in
                   [(h,-.029),(h+.01,-.024),(h+.022,.034),(h+.01,.03)]],plate,.009)
    if s<0:
        # Fixed winch cage and cable guide. Drum uses its own spinning bone.
        p = (x-.074,.981,0)
        lathe(p,(-1,0,0),[(0,.07),(.009,.083),(.016,.084),(.02,.076),
                          (.034,.076),(.038,.084),(.044,.084),(.048,.076)],rubber,32)
        for i in range(3):
            a = .019+i*.005
            lathe(p,(-1,0,0),[(a,.076),(a+.002,.079),(a+.004,.076)],rim,24)
        lathe((x-.074,.763,-.06),(0,1,0),[(0,.017),(.004,.025),(.023,.025),
            (.027,.021),(.105,.022),(.112,.028),(.164,.028),(.172,.021)],plate)
        lathe((x-.074,.79,-.06),(0,1,0),[(0,.022),(.014,.022)],cyan)
        pipe([(x-.098,.96,.051),(x-.096,.91,.04),(x-.081,.854,-.026),(x-.074,.85,-.051)],.011,plate)
        group('Drum',(x-.114,.981,0))
        lathe(p,(-1,0,0),[(.045,.069),(.051,.073),(.057,.067),(.06,.051),(.056,.046)],plate,32)
        lathe(p,(-1,0,0),[(.056,.048),(.059,.048),(.059,.04),(.056,.04)],cyan,32,True)
        lathe(p,(-1,0,0),[(.053,.04),(.063,.035),(.063,.022),(.069,.017)],shell)
        for k in range(5):
            a = tau*k/5
            pipe([(x-.134,.981+r*sin(a),r*cos(a)) for r in (.022,.035)],.004,rubber)
        lathe(p,(-1,0,0),[(.065,.015),(.072,.014),(.074,.011)],rim,12)
    group('Glove'+suffix,(x,.816,0))
    loft([(.718,.025,.037),(.733,.037,.05),(.762,.041,.051),
          (.794,.04,.042),(.823,.037,.036)],rubber,.77,16,x)
    loft([(.736,.009,.034),(.749,.015,.046),(.779,.012,.042),(.79,.007,.031)],shell,.67,16,x+s*.034)
    for k in range(4):
        z = .034-k*.023
        h = .693+.004*abs(k-1.6)
        pipe([(x+s*a,y,z) for a,y in [(.019,.748),(.027,.731),(.025,.717),
              (.018,h+.009),(.006,h),(-.013,h+.001),(-.026,h+.011),(-.029,h+.019)]],
             (.012,.012,.01,.011,.01,.009,.009,.006),leather,10)
        pipe([(x+s*.036,.736,z),(x+s*.04,.728,z),(x+s*.036,.72,z)],.008,plate)
    pipe([(x-s*.023,.786,-.024),(x-s*.04,.765,-.04),(x-s*.043,.744,-.047),
          (x-s*.032,.725,-.044),(x-s*.017,.718,-.038)],(.018,.017,.014,.013,.009),leather,10)


bake_tiles(output)
jacket()
head()
trouser_seat()
for side,label in [(-1,'L'),(1,'R')]:
    leg(side,label)
    arm(side,label)
    # Shape the quads and hamstrings together with the straps and pocket.
    # Keep the inside leg clear and leave the knee joint at its original width.
    for p in groups['Thigh'+label][0]:
        fullness = max(0,1-((p.z-.754)/.213)**2)**2
        p.x += side*.014*fullness*min(1,max(0,(side*p.x-.032)/.15))
        p.y *= 1 + (.115 if p.y > 0 else .14)*fullness

# Carry the chest panel and front fastening out with the jacket. Blender +Y is forward.
for p in groups['Torso'][0]:
    chest = max(0,1-((p.z-1.34)/.177)**2)**2
    p.y += .013*chest*min(1,max(0,p.y/.12))

objects = {name:build_mesh(name) for name in groups}
suit = list(objects.values())
bake(suit,.115)
print('Suit total',sum(len(o.data.loop_triangles) for o in suit))

parents = {'Belt':None, 'Spine':'Belt', 'Torso':'Spine', 'Helmet':'Torso'}
for side in ('L','R'):
    for child,parent in [('Thigh','Belt'),('Shin','Thigh'),('Boot','Shin'),('Toe','Boot'),
                         ('Clavicle','Torso'),('Arm','Clavicle'),('Forearm','Arm'),('Glove','Forearm')]:
        parents[child+side] = parent if parent in ('Torso','Belt') else parent+side
parents['Drum']='ForearmL'
# First-person reloads use rigid copies of the suit arms, pivoted at the wrists.
from mathutils import Matrix
from surfaces import pivots
for label, parts in [('ReloadArm', ('GloveL','ForearmL','Drum')),
                     ('LeverArm', ('GloveR','ForearmR','ArmR'))]:
    bpy.ops.object.select_all(action='DESELECT')
    for name in parts:
        part = objects[name].copy()
        part.data = objects[name].data.copy()
        scene.collection.objects.link(part)
        part.select_set(True)
    bpy.context.view_layer.objects.active = part
    bpy.ops.object.join()
    part.name = label
    part.data.transform(Matrix.Translation(-pivots[parts[0]]))
    part.hide_render = True
body = bind(objects,parents,'Suit')
# Blend the boot across its hinge and keep jacket fittings on the same
# bend as the cloth. Blender +Y points toward the front of the boot.
for v in body.data.vertices:
    for weight in v.groups:
        name = body.vertex_groups[weight.group].name
        if name == 'Belt' and len(v.groups) == 1 and v.co.y < 0 and v.co.z < .92:
            # Let each side follow its thigh, tapering to zero at the centre seam.
            lower = 'ThighL' if v.co.x < 0 else 'ThighR'
            t = min(1,(.92-v.co.z)/.14)*min(1,abs(v.co.x)/.085)*min(1,-v.co.y/.07)*.68
        elif name == 'Torso':
            lower, t = 'Spine', (1.245-v.co.z)/.19
        elif name in ('BootL','BootR'):
            lower, t = 'Toe'+name[-1], (v.co.y-.082)/.062
        else:
            continue
        t = max(0,min(1,t))
        t = t*t*(3-2*t)
        body.vertex_groups[name].add([v.index],1-t,'REPLACE')
        body.vertex_groups[lower].add([v.index],t,'REPLACE')
        break
from weapons import build_weapons
rifle, shotgun = build_weapons()
objects = {'Suit':body,'Carbine':rifle}
bpy.ops.export_scene.gltf(filepath=str(output/'wanderer.glb'),export_format='GLB',
                          export_animations=False,export_tangents=True,
                          export_vertex_color='ACTIVE',export_all_vertex_colors=True)

# Optional front and rear studio views of the exported parts.
if '--preview' in sys.argv or '--suit-preview' in sys.argv:
    for part in [shotgun, *shotgun.children]:
        part.hide_render = True
    from mathutils import Vector
    from surfaces import xyz, palette
    # Show the neutral tailored silhouette with the scarf hanging at rest.
    for i in range(2):
        verts,faces = [],[]
        for k in range(29):
            f=k/28
            for j in range(7):
                u=j/6
                verts.append((-.115+.017*i+(.113-.03*f)*(u-.5)+f*(-.19+.24*i)+.025*sin(f*7+i),
                              1.47-f*(.765-i*.125)+.06*f**5*(u-.5),
                              .172+.026*i+.125*f+.025*sin(9*f+u)+.012*cos(u*5+f*4)))
                v=k*7+j
                if k and j:
                    faces.append([v-8,v-7,v,v-1])
        mesh=bpy.data.meshes.new('Tail')
        mesh.from_pydata([xyz(v) for v in verts],[],faces)
        mesh.materials.append(palette[copper if i else shade])
        tail=bpy.data.objects.new('Tail',mesh)
        scene.collection.objects.link(tail)
        objects[tail.name]=tail
    for ob in objects.values():
        ob.parent=None
        ob.modifiers.clear()
    for name, ob in objects.items():
        if name == 'Carbine':
            ob.location = (0,.1,1)
            ob.rotation_euler.x = -1.35
            ob.rotation_euler.z = 1.1
            continue
        for i, angle in enumerate([2.96,-.38]):
            part = ob if not i else ob.copy()
            if i:
                scene.collection.objects.link(part)
            part.rotation_euler.z = angle
            part.location = Vector((1.35*i-.675,0,0))
    studio(here/'wanderer.png')
if '--preview' in sys.argv or '--weapons-preview' in sys.argv:
    from weapons import preview
    preview(rifle, shotgun, here)
