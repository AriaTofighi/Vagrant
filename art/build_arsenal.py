"""Build the Locator and the Blaster with Blender 5.2.

blender --background --python art/build_arsenal.py -- [--preview]

Each gun is its own GLB so the suit never needs a rebuild. Both share the
carbine's shoulder mount, trigger grip and support-hand position, in mm.
"""
from math import cos, pi, sin, tau
from pathlib import Path
import sys
import bpy
from mathutils import Matrix, Vector

here = Path(__file__).resolve().parent
sys.path.insert(0, str(here))
bpy.ops.wm.read_factory_settings(use_empty=True)
from surfaces import (bake, build_mesh, cyan, glass, group, ivory, lathe, material,
                      pivots, rings, rubber, rust)
from weapons import alloy, black, brass, edge, pin, side, slab, steel, sweep, tube

plasma = material('Plasma', '9465ff', .1, .24, 2.0)
frost = material('Hot plasma', 'e2d3ff', .05, .2, 2.6)
output = here.parent / 'godot' / 'art'
AXIS = 14


def grip():
    side([(177,-23),(242,-31),(208,-154),(159,-148),(148,-137),(180,-62)], 45, rubber, 3)
    for i in range(7):
        d, h = 176-i*3, -64-i*11
        side([(d,h),(d+46,h-5),(d+44,h-10),(d-3,h-5)], 48, black, 1)
    sweep([(289,-47),(281,-81),(273,-90),(220,-90)], 5, alloy)
    sweep([(253,-32),(249,-49),(250,-63),(257,-71)], 3.5, edge)


def spoke(d0, d1, inner, outer, angle, width, mat, height=AXIS, bevel=.9):
    """A radial plate around the bore, from one radius to another."""
    out = Vector((cos(angle), sin(angle)))
    across = Vector((-out.y, out.x)) * width * .5
    rows = []
    for d in (d0, d1):
        rows.append([((out*r+across*s).x*.001, (height+(out*r+across*s).y)*.001, -d*.001)
                     for r, s in ((inner,-1),(outer,-1),(outer,1),(inner,1))])
    rings(rows, mat)


def hoop(d, radius, thick, deep, mat, n=48, height=AXIS):
    """A closed band around the bore with softened corners."""
    c = min(thick, deep)*.28
    section = [(d+c,radius-thick), (d+deep-c,radius-thick), (d+deep,radius-thick+c), (d+deep,radius-c),
               (d+deep-c,radius), (d+c,radius), (d,radius-c), (d,radius-thick+c)]
    tube(section, mat, height, n, hollow=True)


def locator():
    group('Locator')
    # Open ceramic stock. One bent strut carries the butt plate.
    side([(0,-72),(5,36),(17,44),(15,-76)], 42, rubber, 2)
    for i in range(6):
        slab(9, 17, -62+i*16, -56+i*16, 44, steel, .8)
    side([(16,2),(18,44),(58,56),(150,51),(190,30),(186,2),(120,14),(58,8)], 50, ivory, 4)
    side([(44,42),(62,59),(142,54),(152,44)], 34, black, 1.5)
    sweep([(16,-62),(54,-54),(140,-20),(192,-12)], 8, alloy)
    # The ceramic shell floats over a dark lower frame.
    side([(176,-10),(478,-10),(456,-46),(394,-64),(282,-62),(268,-34),(190,-36)], 62, steel, 2)
    side([(170,-6),(180,38),(216,60),(424,60),(486,38),(502,4),(456,-14),(188,-16)], 78, ivory, 5)
    side([(300,58),(336,66),(446,56),(470,40),(330,40)], 58, black, 2)
    grip()
    for s in (-1, 1):
        side([(208,-2),(228,40),(300,40),(280,-2)], 4, black, 1, s*39)
        side([(292,-2),(312,40),(420,40),(456,20),(442,-4)], 4, black, 1, s*39)
        # Chevrons point down range and light up with the lock.
        for i in range(4):
            d = 318+i*29
            side([(d,2),(d+9,2),(d+20,19),(d+9,36),(d,36),(d+11,19)], 3, cyan, .5, s*41.5)
        for i in range(3):
            slab(226+i*16, 234+i*16, 6, 32, 3, edge, .6, s*41)
        slab(300, 388, -52, -22, 4, black, 1, s*32)
        slab(190, 198, -28, -18, 3, cyan, .4, s*32)
        for d, h, x in [(188,18,39), (470,18,38), (276,-26,31), (420,-30,31)]:
            pin(d, h, x, 4.5)
        # Swept receiver fins give the outline its forward lean.
        side([(182,50),(212,58),(170,96),(150,98)], 5, alloy, 1.2, s*23)
        side([(166,87),(176,87),(170,96),(150,98)], 6, cyan, .6, s*23)
    # Seeker eye. A recessed lens over the bore, not a telescopic sight.
    side([(238,60),(246,88),(268,100),(372,100),(398,92),(398,62)], 48, steel, 3)
    side([(262,98),(272,106),(352,106),(364,98)], 30, ivory, 2)
    tube([(388,21),(404,22),(410,20),(410,15.5),(396,15.5)], black, 80, 32, hollow=True)
    tube([(396,15.6),(400,14),(405,8),(406,1)], glass, 80, 32)
    tube([(398,16.6),(401,16.6),(401,14.6),(398,14.6)], cyan, 80, 32, hollow=True)
    tube([(404,6),(407.4,4),(408,.5)], cyan, 80, 20)
    for s in (-1, 1):
        for i in range(4):
            slab(284+i*18, 292+i*18, 70, 90, 3, black, .6, s*24)
    # Support-hand shroud, cut short to leave the ring turning in the open.
    side([(440,-14),(452,-44),(566,-40),(596,-22),(604,6),(590,34),(462,40),(440,20)], 60, ivory, 5)
    side([(452,-38),(462,-54),(556,-49),(574,-36)], 46, rubber, 2)
    for s in (-1, 1):
        for i in range(5):
            side([(468+i*22,-30),(478+i*22,-30),(488+i*22,-4),(478+i*22,-4)], 4, black, .8, s*31)
        slab(470, 578, 18, 25, 3, cyan, .6, s*31)
    # Twin needle barrels run through the ring to a shared emitter.
    tube([(596,31),(606,33),(620,33),(626,28)], steel)
    for s in (-1, 1):
        lathe((s*.0135,.014,-.60), (0,0,-1), [(0,.0105),(.296,.0085)], alloy, 24)
        for i in range(6):
            d = .125+i*.024
            lathe((s*.0135,.014,-.60), (0,0,-1), [(d,.0095),(d+.002,.0125),(d+.007,.0125),(d+.009,.0095)], black, 24)
        # Tines guide the rounds past the bore.
        side([(842,24),(866,34),(968,24),(992,14),(968,10),(866,12)], 7, ivory, 1.5, s*27)
        slab(884, 960, 17, 20, 2, cyan, .4, s*31)
    slab(728, 860, 24, 33, 9, steel, 1.5)
    slab(728, 860, -5, 4, 9, steel, 1.5)
    tube([(842,30),(850,33),(886,33),(896,27),(896,23),(846,23)], steel, hollow=True)
    hoop(858, 34.4, 3, 7, cyan)
    for s in (-1, 1):
        lathe((s*.0135,.014,-.894), (0,0,-1), [(-.03,.0118),(.018,.0118),(.022,.0105),(.022,.0068),(-.03,.0068)], black, 24, True)
        lathe((s*.0135,.014,-.894), (0,0,-1), [(-.008,.0066),(-.006,.001)], cyan, 16)

    # The ring spins up while the gun fires.
    group('Gyro', (0,AXIS*.001,-.676))
    hoop(661, 31, 5, 30, black)
    hoop(664, 57, 8, 24, ivory, 60)
    hoop(671, 57.8, 3, 10, cyan, 60)
    for i in range(3):
        a = tau*i/3 + pi/2
        spoke(668, 684, 29, 51, a, 9, alloy)
        spoke(657, 695, 48, 66, a, 20, steel)
        spoke(667, 685, 64, 67.5, a, 9, cyan)
    for i in range(12):
        a = tau*(i+.5)/12
        spoke(660, 665.5, 51, 55, a, 5, black)

    group('Magazine')
    side([(298,-40),(384,-38),(394,-118),(412,-196),(338,-216),(312,-136)], 44, steel, 2.5)
    side([(330,-196),(412,-176),(420,-200),(337,-224)], 52, ivory, 2.5)
    for s in (-1, 1):
        side([(312,-68),(374,-66),(382,-120),(394,-170),(346,-184),(326,-134)], 3, black, .8, s*22)
        for i in range(6):
            h = -80-i*17
            d = 322+max(0,i-1)*5.2
            side([(d,h),(d+50-i*1.2,h+2),(d+51-i*1.2,h-5),(d+1,h-7)], 3, cyan, .5, s*23.6)


BORE = 18


def blaster():
    group('Blaster')
    # Broad padded stock with an orange cheek rest.
    side([(0,-98),(5,30),(20,40),(24,-104)], 56, rubber, 3)
    for i in range(6):
        slab(4, 12, -86+i*20, -78+i*20, 58, steel, 1)
    side([(20,-98),(18,36),(56,48),(154,44),(196,18),(188,-22),(112,-34),(50,-92)], 52, steel, 4)
    side([(44,34),(60,56),(146,52),(166,36)], 44, rust, 3)
    side([(44,-66),(46,14),(138,12),(150,-8),(108,-14),(64,-58)], 57, black, 2)
    for i in range(3):
        side([(60+i*26,-18+i*4),(70+i*26,-16+i*4),(80+i*26,6),(70+i*26,6)], 60, alloy, 1)
    # A block receiver around the capacitor.
    side([(168,-18),(178,42),(208,68),(326,74),(376,58),(376,-44),(334,-62),(262,-60),(250,-32),(190,-36)], 84, steel, 4)
    grip()
    for s in (-1, 1):
        side([(196,-10),(206,36),(226,52),(318,56),(352,44),(352,-28),(322,-44),(276,-42),(258,-14)], 7, alloy, 2, s*41)
        side([(214,4),(222,34),(236,42),(262,42),(262,4)], 4, black, 1, s*45)
        for i in range(3):
            slab(222+i*13, 229+i*13, 10, 36, 4, plasma, .7, s*45.5)
        side([(276,46),(326,46),(338,36),(276,36)], 4, rust, .8, s*45)
        # Warning slashes ahead of the chamber.
        for i in range(4):
            d = 278+i*15
            side([(d,-32),(d+7,-32),(d+15,-12),(d+8,-12)], 3, rust, .5, s*45)
        for d, h in [(206,-4), (342,-22), (342,32), (270,20)]:
            pin(d, h, 44, 5)
    # Heat sink and low open sight along the backbone.
    side([(236,66),(250,86),(556,88),(606,72),(612,60),(590,72),(380,74)], 40, black, 2.5)
    side([(372,84),(386,98),(540,98),(566,84)], 34, rust, 2.5)
    for i in range(7):
        slab(254+i*15, 262+i*15, 82, 95, 32, alloy, 1)
    for s in (-1, 1):
        side([(536,94),(560,94),(556,112),(544,112)], 5, black, 1, s*12)
        slab(546, 553, 105, 110, 2, plasma, .3, s*9)
        sweep([(376,60),(420,72),(560,72),(596,54)], 4.5, alloy, s*24)
    # Exposed plasma column. It pinches where the magnets grip it.
    column = []
    for i in range(41):
        t = i/40
        column.append((372+t*190, 21+5.5*sin(t*pi*6-pi*.5)))
    tube(column, plasma, BORE, 32)
    for i in range(3):
        d = 397+i*63
        tube([(d,27),(d+6,29.4),(d+12,27)], frost, BORE, 32)
    hoop(370, 52, 26, 12, black, 48, BORE)
    hoop(552, 52, 26, 14, black, 48, BORE)
    # Support-hand grip under the chamber.
    side([(376,-38),(566,-38),(572,-52),(548,-74),(470,-80),(404,-74),(376,-58)], 54, rubber, 3)
    for i in range(7):
        slab(412+i*20, 422+i*20, -72, -46, 57, black, 1)
    side([(560,-34),(600,-20),(604,-34),(570,-62)], 46, steel, 2)
    # Fixed inner barrel and the collar that takes the recoil.
    tube([(560,46),(566,50),(598,50),(606,44),(606,30),(560,30)], steel, BORE, 12, hollow=True)
    hoop(577, 51.5, 4, 8, plasma, 48, BORE)
    tube([(596,35),(806,35),(806,27),(596,27)], black, BORE, 40, hollow=True)
    for i in range(5):
        tube([(612+i*7,35.6),(613+i*7,37),(616+i*7,37),(617+i*7,35.6)], alloy, BORE, 40)

    # Magnets turn one station after each shot.
    group('Rotor', (0,BORE*.001,-.462))
    for d in (386, 526):
        hoop(d, 47, 10, 14, steel, 48, BORE)
        hoop(d+4, 47.8, 2, 6, brass, 48, BORE)
    for i in range(6):
        a = tau*(i+.5)/6
        spoke(392, 534, 37, 46, a, 11, alloy, BORE)
        spoke(432, 494, 35, 49, a, 15, black, BORE)
        spoke(456, 470, 48, 50.4, a, 8, rust, BORE)

    # The heavy outer barrel kicks back over the inner one.
    group('Sleeve', (0,BORE*.001,-.75))
    tube([(652,45),(660,51),(708,51),(716,47),(782,47),(792,54),(832,57),(842,54),(842,43),(826,38),(652,38)],
         steel, BORE, 48, hollow=True)
    hoop(664, 52.6, 5, 34, rust, 48, BORE)
    for d in (722, 740, 758):
        hoop(d, 48.6, 4, 8, black, 48, BORE)
    hoop(774, 48.2, 4, 5, plasma, 48, BORE)
    for i in range(4):
        a = tau*(i+.5)/4
        spoke(700, 800, 46, 59, a, 10, alloy, BORE)
    for i in range(3):
        # Claws hold the orb in front of the bore while it forms.
        a = tau*i/3 + pi/2
        for d0, d1, r0, r1, w in [(806,862,50,62,24), (856,898,46,58,18), (892,918,40,51,12)]:
            spoke(d0, d1, r0, r1, a, w, steel if d0 < 850 else black, BORE)
        spoke(822, 856, 61, 63.5, a, 10, rust, BORE)
        spoke(862, 908, 43, 46.5, a, 6, plasma, BORE)
    hoop(834, 44, 4, 5, frost, 48, BORE)

    group('Cell')
    side([(290,-50),(374,-50),(380,-166),(296,-172)], 58, steel, 4)
    side([(290,-160),(382,-154),(384,-182),(294,-188)], 66, rust, 3)
    for s in (-1, 1):
        side([(306,-70),(362,-70),(366,-146),(311,-150)], 4, black, 1, s*29)
        for i in range(4):
            slab(314+i*.8, 357+i*.8, -87-i*17, -77-i*17, 3, plasma, .7, s*31)
        slab(326, 344, -181, -164, 3, black, .7, s*33)


locator()
blaster()
names = {'Locator': ('Gyro','Magazine'), 'Blaster': ('Rotor','Sleeve','Cell')}
guns = {}
for root, children in names.items():
    frame = build_mesh(root)
    parts = [build_mesh(name) for name in children]
    bake([frame, *parts], .05)
    for part in parts:
        part.parent = frame
        part.location = pivots[part.name]
        part.data.transform(Matrix.Translation(-part.location))
    guns[root] = frame

for root, frame in guns.items():
    bpy.ops.object.select_all(action='DESELECT')
    for part in [frame, *frame.children]:
        part.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(output/(root.lower()+'.glb')), export_format='GLB', use_selection=True,
                              export_animations=False, export_tangents=True,
                              export_vertex_color='ACTIVE', export_all_vertex_colors=True)

if '--preview' in sys.argv:
    from weapons import preview
    preview(guns['Locator'], guns['Blaster'], here, 'arsenal.png')
