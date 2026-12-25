"""Rigid weapon meshes. Dimensions in mm from the shared shoulder mount."""
from math import sin, cos, tan, pi, tau
import bpy
from mathutils import Matrix, Vector
import surfaces
from surfaces import (group, lathe, pipe, rings, curve, store, material, chamfers,
                      rubber, build_mesh, pivots)
from gunsmith import finish, dress

steel = material('Parkerized steel', '333b43', .72, .37)
black = material('Oxide', '191f26', .55, .43)
edge = material('Honed steel', '89939a', .85, .28)
alloy = material('Forged alloy', '515962', .73, .33)
brass = material('Antique brass', 'c28a48', .8, .31)
wood = material('Oiled walnut', '68311c', 0, .46)
grain = material('Heartwood', '49251a', 0, .45)
red = material('Oxide red', '9b3021', .26, .48)
dot = material('Tritium', 'ffb553', .12, .24, 1.3)


def rounded(points, radius, arc):
    """Round the corners of an outline, less where its edges are short."""
    out = []
    for i,p in enumerate(points):
        a, b = points[i-1]-p, points[(i+1)%len(points)]-p
        turn = pi-a.angle(b)
        if turn < .22:
            out.append(p)
            continue
        cut = min(radius*tan(min(turn,2.4)/2), .32*a.length, .32*b.length)
        p0, p1 = p+a.normalized()*cut, p+b.normalized()*cut
        steps = max(1, round(arc*turn/1.6))
        for j in range(steps+1):
            t = j/steps
            out.append(p0*(1-t)**2+p*2*t*(1-t)+p1*t*t)
    return out


def side(points, width, mat, bevel=1.2, x=0):
    """A machined plate: a rounded outline with rounded rims on both faces."""
    points = [Vector((d,h)) for d,h in points]
    n = len(points)
    if sum(p.cross(points[(i+1)%n]) for i,p in enumerate(points)) < 0:
        points.reverse()
    low = [min(p[k] for p in points) for k in (0,1)]
    high = [max(p[k] for p in points) for k in (0,1)]
    small = min(high[0]-low[0], high[1]-low[1])
    shortest = min((p-points[i-1]).length for i,p in enumerate(points))
    bevel = min(bevel, .24*width, .24*small, .45*shortest)
    # Small fittings need fewer steps to look round.
    fine = max(high[0]-low[0], high[1]-low[1]) > 34
    outline = rounded(points, max(1.2*bevel, min(4.5, .10*small)), 4 if fine else 2)
    n = len(outline)
    steps = 3 if fine else 2
    inward = []
    for i,p in enumerate(outline):
        e, f = (p-outline[i-1]).normalized(), (outline[(i+1)%n]-p).normalized()
        e, f = Vector((-e.y,e.x)), Vector((-f.y,f.x))
        inward.append((e+f)/max(.4,1+e.dot(f)))
    rows = []
    for s in (-1,1):
        for j in range(steps+1):
            a = pi/2*(j if s < 0 else steps-j)/steps
            rows.append([((x+s*(width/2-bevel*(1-cos(a))))*.001, q.y*.001, -q.x*.001)
                         for q in (p+m*bevel*(1-sin(a)) for p,m in zip(outline,inward))])
    # Ordered from one face to the other. The band in the middle is the wall.
    verts = [v for row in rows for v in row]
    faces = [list(range(n)), list(range(len(verts)-n,len(verts)))]
    for r in range(len(rows)-1):
        faces += [[r*n+i, r*n+(i+1)%n, (r+1)*n+(i+1)%n, (r+1)*n+i] for i in range(n)]
    first, start = len(surfaces.groups[surfaces.current][1]), len(surfaces.groups[surfaces.current][0])
    store(verts, faces, mat)
    rims = [r for r in range(len(rows)-1) if r != steps]
    chamfers[surfaces.current].update(first+2+r*n+i for r in rims for i in range(n))
    surfaces.groups[surfaces.current][4].update(range(start,start+len(verts)))


def slab(a, b, bottom, top, width, mat, bevel=1.2, x=0):
    side([(a,bottom),(b,bottom),(b,top),(a,top)],width,mat,bevel,x)


def tube(rows, mat, height=14, n=56, hollow=False):
    lathe((0,height*.001,0),(0,0,-1),[(d*.001,r*.001) for d,r in rows],mat,n,hollow)


def pin(d, h, x, r, mat=edge):
    # Domed heads with a recessed hex socket on either side.
    for s in (-1,1):
        origin = (s*x*.001,h*.001,-d*.001)
        radius = .001*r
        lathe(origin,(s,0,0),[(0,1.12*radius),(.0005,1.12*radius),(.0007,radius),(.0015,.97*radius),(.0021,.86*radius),(.0023,.62*radius)],mat,28)
        lathe(origin,(s,0,0),[(.0021,radius*.50),(.00245,radius*.50)],black,6)


def bent(points, rounds=2):
    """Ease the corners of a path, as a bent rod or a cast bow would have."""
    points = [Vector(p) for p in points]
    if len(points) < 3:
        return points
    for _ in range(rounds):
        cut = [points[0]]
        for a,b in zip(points,points[1:]):
            cut += [a.lerp(b,.25), a.lerp(b,.75)]
        points = cut+[points[-1]]
    return points


def sweep(points, radius, mat, x=0, n=14):
    pipe([(x*.001,h*.001,-d*.001) for d,h in bent(points)],radius*.001,mat,n)


def grip():
    """A moulded pistol grip with a palm swell, finger relief and ribbed sides."""
    back = [(0,(172,-20)),(.16,(175,-42)),(.34,(176,-66)),(.68,(162,-104)),(1,(150,-139))]
    front = [(0,(242,-28)),(.30,(233,-66)),(1,(208,-155))]
    def at(knots, t):
        for (a,p),(b,q) in zip(knots,knots[1:]):
            if t <= b:
                return Vector(p).lerp(Vector(q),(t-a)/(b-a))
    rows = []
    count = 72
    for i in range(count+5):
        t = min(1,i/count)
        r, f = at(back,t), at(front,t)
        # The heel closes over a small radius.
        close = max(0,i-count)/4
        shrink = 1-.20*(1-cos(close*pi/2))
        f = f+Vector((-1.6*(.5-.5*cos(tau*3*max(0,t-.22)/.78))*(t > .22),0))
        middle, reach = (r+f)/2, (f-r)/2
        drop = Vector((-.25,-1)).normalized()*5*sin(close*pi/2)
        ribs = .75*max(0,sin(tau*(t-.34)*16))**.6 if .34 < t < .90 and close == 0 else 0
        half = (21.0+2.4*sin(pi*min(1,t*1.15))+ribs)*shrink
        row = []
        for j in range(44):
            a = tau*j/44
            q = middle+drop+reach*shrink*curve(cos(a),.80)
            row.append((half*curve(sin(a),.86)*.001, q.y*.001, -q.x*.001))
        rows.append(row)
    rings(rows, rubber)
    sweep([(289,-44),(284,-76),(274,-90),(226,-90)], 4.4, alloy)
    sweep([(253,-32),(248,-46),(249,-62),(257,-72)], 3.3, edge)


def carbine():
    group('Carbine')
    # A cheek comb over an open stock, with a split sling lug and ribbed pad.
    side([(0,-78),(6,38),(28,51),(42,-42),(27,-80)],37,black,2)
    side([(0,-78),(6,38),(14,42),(10,-80)],43,rubber,2)
    for i in range(7):
        slab(9,16,-67+i*14,-62+i*14,45,steel,.8)
    side([(20,11),(21,48),(130,53),(181,30),(177,0),(52,2)],57,steel,2)
    side([(18,38),(27,52),(119,57),(143,44),(133,33),(35,30)],61,black,1.6)
    side([(22,-73),(31,-48),(146,-6),(158,-16),(54,-64)],27,alloy,1.5)
    slab(126,214,-14,29,42,black)
    for d in (149,158,167):
        slab(d,d+4,-11,22,45,steel,.7)
    pin(36,-41,19,6)
    pin(103,17,28,4)
    # Faceted lower, magwell, grip and trigger.
    side([(171,30),(185,44),(437,42),(454,16),(420,-48),(395,-67),
          (286,-64),(272,-36),(191,-39),(168,-18)],72,steel,2)
    grip()
    for s in (-1,1):
        side([(287,-16),(395,-12),(403,-63),(293,-69)],7,black,1.5,s*37)
        for j in range(3):
            slab(311+9*j,316+9*j,-51,-30,2,edge,.4,s*41)
    # Top rail and recessed bolt track.
    side([(163,6),(174,43),(211,58),(456,57),(474,44),(455,9),(391,-5),(183,-6)],85,alloy,2)
    slab(183,472,51,60,47,black)
    for i in range(18):
        slab(187+16*i,198+16*i,59,66,57,steel,1)
    for s in (-1,1):
        side([(197,13),(215,32),(372,32),(358,13)],4,black,1,s*43)
        slab(272,349,17,29,3,edge,.8,s*45)
        slab(258,269,14,35,21,black,1,s*53)
        for i in range(3):
            slab(255,265,16+i*6,18+i*6,4,alloy,.4,s*63)
        side([(205,-10),(222,-13),(239,-25),(230,-30),(204,-20)],8,black,1,s*39)
        slab(186,193,-18,-10,3,red,.4,s*37)
        for i in range(3):
            d = 388+i*11
            side([(d,15),(d+6,15),(d+13,37),(d+7,37)],3,black,.5,s*43)
    for d,h,x in [(182,20,42),(208,-15,42),(276,-18,36),(435,25,42)]:
        pin(d,h,x,5)
    # A low, open reflex hood. The central aperture is real negative space.
    slab(243,372,64,81,67,black,2)
    slab(277,351,78,87,55,alloy,1)
    for s in (-1,1):
        side([(281,80),(329,80),(347,131),(315,131)],9,steel,1.4,s*31)
        slab(253,272,70,78,7,edge,.8,s*34)
        slab(294,300,88,95,2,dot,.5,s*36)
    side([(313,127),(346,127),(349,138),(316,138)],70,black,2)
    pin(347,72,33,6)
    # Separated rails expose the barrel through the slanted cooling slots.
    tube([(421,26),(493,26),(511,18),(700,17),(714,15),(917,15)],black)
    side([(436,30),(455,54),(724,48),(766,33),(756,23),(472,23)],65,steel,2)
    side([(407,-26),(454,-43),(723,-30),(764,-14),(755,-6),(422,-8)],66,black,2)
    for s in (-1,1):
        for i in range(8):
            d = 447+37*i
            side([(d,34),(d+16,34),(d+39,-18),(d+22,-21)],11,alloy,1.1,s*30)
        slab(473,716,30,39,5,edge,.6,s*34)
        for i in range(8):
            d = 454+i*19
            slab(d,d+11,-43+i*.8,-24,7,rubber,1,s*33)
    pin(459,29,36,4)
    pin(710,30,36,4)
    tube([(742,32),(747,37),(765,37),(773,23),(783,23),(787,17)],steel)
    tube([(787,18),(791,18)],brass)
    slab(735,759,40,63,21,black)
    slab(741,752,60,83,7,edge)
    # Open cage over the recessed bore, with two narrow retaining collars.
    tube([(856,16),(867,23),(895,23),(901,27),(912,27),(912,13),(858,13)],steel,hollow=True)
    tube([(874,24),(879,24)],edge)
    tube([(910,15),(986,15),(986,11),(910,11)],black,hollow=True)
    for i in range(6):
        a = tau*i/6
        x,h = 22*cos(a),14+22*sin(a)
        sweep([(908,h),(987,h)],5,alloy,x,8)
    tube([(979,26),(993,26),(1000,22),(1000,13),(979,13)],steel,hollow=True)
    tube([(989,26.4),(992,26.4)],edge)
    group('Magazine')
    side([(284,-38),(392,-36),(406,-117),(438,-206),(337,-230),(306,-146)],59,alloy,2.5)
    side([(330,-215),(438,-192),(445,-211),(337,-238)],66,black,1.8)
    for s in (-1,1):
        for d in (304,325,346,367):
            side([(d,-73),(d+10,-73),(d+24,-141),(d+46,-196),(d+36,-198),(d+15,-141)],
                 4,steel,1,s*30)


def walnut(rows):
    # Cross sections follow the drop and taper of the stock. Interpolate
    # along its length to give the baked grain room to follow the contour.
    profile = []
    for a,b in zip(rows,rows[1:]):
        steps = max(1,round((b[0]-a[0])/9))
        for i in range(steps):
            profile.append(tuple(x+(y-x)*i/steps for x,y in zip(a,b)))
    profile.append(rows[-1])
    rings([[(w*curve(cos(tau*i/64),.78)*.001, (y+h*curve(sin(tau*i/64),.78))*.001,
             -d*.001) for i in range(64)] for d,y,w,h in profile],wood)


def shotgun():
    group('Shotgun')
    # Rounded walnut comb, flared heel and worn steel butt plate.
    walnut([(13,-53,28,63),(24,-53,32,68),(84,-40,34,61),(119,-34,33,55),
            (140,-39,29,44),(172,-45,24,31),(195,-44,23,28),(230,-33,25,31),
            (260,-19,31,39),(277,-12,32,38)])
    side([(0,8),(10,13),(21,8),(16,-116),(6,-122),(0,-118)],62,black,3)
    side([(14,11),(20,11),(22,-116),(13,-118)],63,brass,1)
    side([(122,18),(150,0),(180,-9),(225,-2),(266,7),(268,-9),(176,-20),(143,0)],13,steel,2)
    # Side saddle with three separate hulls and rolled brass heads.
    side([(29,-66),(40,-5),(129,0),(119,-60)],10,grain,2,-32)
    for i in range(3):
        start = (-.045,.005+i*.003,-.001*(41+i*30))
        axis = (0,-1,-.18)
        lathe(start,axis,[(0,.012),(.004,.012),(.004,.011),(.069,.011),(.072,.009)],red,24)
        lathe(start,axis,[(-.002,.0125),(.001,.0125),(.002,.0115),(.015,.0115)],brass,24)
        lathe(start,axis,[(-.0026,.004),(-.002,.004)],edge,16)
        lathe(start,axis,[(.029,.0125),(.052,.0125)],grain,24)
    # Blued receiver, loading gate, hammer, pins and thin border inlays.
    side([(216,-18),(232,20),(261,43),(391,43),(427,26),(421,-43),
          (391,-61),(284,-61),(257,-47)],68,steel,3)
    side([(209,4),(216,17),(244,26),(242,43),(228,49),(225,60),(238,63),
          (260,39),(264,6)],19,black,1.7)
    slab(224,241,56,63,25,alloy,1)
    for s in (-1,1):
        side([(245,13),(265,32),(386,32),(403,18),(399,-32),
              (378,-46),(298,-46),(259,-32)],5,alloy,1.6,s*34)
        sweep([(254,10),(269,26),(383,26),(397,15),(393,-29),
               (376,-40),(304,-40),(265,-27)],1.1,brass,s*36.6,8)
        for i in range(3):
            d = 276+i*10
            side([(d,0),(d+16,14),(d+12,3),(d+2,-6)],1.4,brass,.35,s*37)
        if s == 1:
            side([(307,-8),(317,13),(378,13),(387,2),(380,-16),(322,-16)],3,black,1,s*37)
            side([(316,-6),(322,7),(374,7),(380,-4),(372,-12),(330,-12)],3,edge,1,s*38)
        else:
            sweep([(310,-19),(335,6),(363,13),(380,3),(372,-9),(358,-8),(357,-2)],
                  1.5,brass,s*37,8)
            sweep([(307,-23),(339,-12),(350,-18),(344,-24),(337,-21)],1.1,brass,s*37,8)
        slab(245,409,36,54,9,black,1.5,s*28)
    for d,h,r in [(268,1,6),(324,-34,5),(389,11,4),(385,-26,4)]:
        pin(d,h,36,r)
    sweep([(290,-58),(286,-68),(276,-82),(275,-91),(281,-97)],4,brass)
    # Two independent tubes with a hollow crown and a bead sight.
    tube([(395,29),(437,29),(456,25),(669,22),(975,21),(994,22),
          (1000,20),(1000,15),(995,14),(397,14)],steel,n=48,hollow=True)
    tube([(418,15),(902,15),(906,16),(915,16),(919,12)],black,-28)
    tube([(900,16),(906,16)],brass,-28)
    tube([(983,21.8),(991,22.6),(994,22.6)],edge)
    tube([(950,14.2),(996,14.2),(996,13.8),(950,13.8)],black,hollow=True)
    side([(916,33),(973,33),(973,43),(955,47)],12,black)
    tube([(953,3),(957,4),(963,3)],dot,48,16)
    slab(469,508,38,49,44,black)
    for s in (-1,1):
        slab(478,495,45,60,12,alloy,1,s*15)
        slab(476,479,51,55,5,brass,.6,s*15)
    walnut([(419,-29,31,27),(434,-27,38,36),(485,-28,39,37),
            (606,-24,36,32),(654,-23,32,26),(663,-22,26,23)])
    for s in (-1,1):
        side([(441,-23),(464,-13),(611,-13),(635,-23),(612,-37),(461,-41)],
             9,grain,1.2,s*35.5)
        for i in range(15):
            d = 456+i*10
            sweep([(d,-33),(d+13,-17)],1.25,wood,s*40,8)
    for d in (420,660,857):
        tube([(d-6,24),(d-4,27),(d+5,27),(d+7,24)],black)
        if d < 700:
            side([(d-7,16),(d+7,16),(d+7,-49),(d-7,-49)],66,steel,2)
            pin(d,-30,33,4,brass)
        else:
            tube([(d-6,17),(d-4,19),(d+5,19),(d+7,17)],steel,-28)
            slab(d-6,d+6,-31,8,33,alloy)
            pin(d,-10,16,4)
    # Bake closed, then move the mesh origins to their mechanical pivots.
    group('Bolt',(0,.047,-.326))
    slab(249,403,39,56,48,edge,2)
    slab(264,385,54,58,29,steel,1)
    for i in range(6):
        slab(269+i*6,272+i*6,57,59,26,black,.4)
    group('Lever',(0,-.039,-.324))
    side([(305,-38),(330,-34),(336,-53),(323,-80),(309,-84),(300,-61)],24,alloy,2)
    pin(321,-50,12,7,brass)
    sweep([(322,-71),(314,-93),(302,-107),(286,-112),(264,-112),(254,-103),
           (250,-85),(246,-71),(237,-66),(191,-72),(166,-78),(155,-88),
           (154,-100),(162,-115),(176,-123),(196,-125),(232,-121),(266,-111)],7,steel,n=20)
    sweep([(173,-121),(194,-125),(229,-121),(248,-116)],8.4,grain,n=16)
    for d,h in [(173,-121),(241,-118)]:
        sweep([(d-2,h),(d+2,h)],9,brass,n=16)


def build_weapons(folder):
    carbine()
    shotgun()
    rifle, frame, bolt, lever = [build_mesh(k) for k in ('Carbine','Shotgun','Bolt','Lever')]
    magazine = build_mesh('Magazine')
    finish('Carbine',[rifle,magazine],folder)
    magazine.parent = rifle
    finish('Shotgun',[frame,bolt,lever],folder)
    for part in (bolt,lever):
        part.parent = frame
        part.location = pivots[part.name]
        part.data.transform(Matrix.Translation(-part.location))
    return rifle, frame


def preview(rifle, shotgun, folder, name='weapons.png'):
    scene = bpy.context.scene
    # Show the baked maps in the studio as well as in Godot.
    dress(folder.parent/'godot'/'art')
    for ob in scene.objects:
        ob.hide_render = True
    scene.world = bpy.data.worlds.new('Armory')
    scene.world.color = (.047,.059,.078)
    scene.render.engine = 'CYCLES'
    scene.cycles.samples = 16
    scene.render.resolution_x, scene.render.resolution_y = 1600, 1000
    scene.render.resolution_percentage = 100
    scene.view_settings.look = 'AgX - Medium High Contrast'
    for pos,power,w,h,color in [
            ((-.5,-1,1.6),85,1.6,.55,(1,.91,.8)), ((.3,.65,.7),65,1.5,.30,(.76,.87,1)),
            ((0,-1,-.7),26,1.8,.35,(.72,.82,1)), ((1.2,-.5,.3),37,.35,.9,(1,.73,.49))]:
        bpy.ops.object.light_add(type='AREA',location=pos)
        light = bpy.context.object
        light.data.shape = 'RECTANGLE'
        light.data.energy,light.data.size,light.data.size_y,light.data.color = power,w,h,color
        light.rotation_euler = (-light.location).to_track_quat('-Z','Y').to_euler()
    bpy.ops.object.camera_add(location=(0,-3,0))
    scene.camera = bpy.context.object
    scene.camera.data.type = 'ORTHO'
    scene.camera.data.ortho_scale = 1.16
    scene.camera.rotation_euler = (1.5707963,0,0)
    for gun in filter(None, (rifle,shotgun)):
        for part in [gun,*gun.children]:
            part.hide_render = False
        gun.rotation_euler = (.06, .17 if gun == rifle else -.14, -1.86 if gun == rifle else 1.22)
        gun.location = Vector((0,0,.204 if gun == rifle else -.144))-gun.rotation_euler.to_matrix() @ Vector((0,.5,0))
    scene.render.filepath = str(folder/name)
    bpy.ops.render.render(write_still=True)
