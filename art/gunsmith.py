"""Surface finishes for the guns, baked to one set of maps per gun.

Each part keeps its own recipe: phosphate steel, moulded polymer, oiled walnut
or chipped paint. Cycles works out where edges wear through and where dirt
collects, then bakes colour, shine and relief into three textures. Godot adds
the textures on load, in finishes.gd.
"""
from pathlib import Path
import time
import bpy
from surfaces import palette

SIZE = 2048
MAPS = ('albedo', 'surface', 'normal')


def rgb(code):
    return tuple((int(code[i:i+2], 16)/255)**2.2 for i in (0, 2, 4))+(1.0,)


# Finish: colour, metal, roughness, relief, then how far the edges wear and
# what shows through: colour, metal, roughness.
BARE = ('8d8c88', 1.0, .36)
PRIMER = ('35332f', .55, .58)
RECIPES = {
    'Parkerized steel': ('2b2d2f', .35, .64, 'phosphate', .55, BARE),
    'Oxide': ('17181a', .15, .70, 'phosphate', .46, BARE),
    'Forged alloy': ('46484a', .55, .55, 'phosphate', .52, BARE),
    'Honed steel': ('7d7d7a', 1.0, .40, 'brushed', .30, ('a09f9a', 1.0, .30)),
    'Antique brass': ('7d6643', 1.0, .46, 'brushed', .50, ('b09a6c', 1.0, .32)),
    'Seals': ('1a1a1b', 0.0, .84, 'stipple', .22, ('343434', 0.0, .70)),
    'Oiled walnut': ('38211a', 0.0, .54, 'walnut', .34, ('6d4c36', 0.0, .68)),
    'Heartwood': ('301b12', 0.0, .66, 'checkered', .34, ('5b3a26', 0.0, .70)),
    'Oxide red': ('7c2418', 0.0, .56, 'paint', .34, PRIMER),
    'Bone ceramic': ('b5ab98', 0.0, .58, 'paint', .56, PRIMER),
    'Rescue orange': ('a23d1e', 0.0, .60, 'paint', .56, PRIMER),
}
DUST = '5d554a'
SOOT = '0d0c0b'


class Graph:
    """Shorthand for wiring shader nodes."""
    def __init__(self, tree):
        self.tree = tree
        tree.nodes.clear()

    def node(self, kind, inputs=(), out=0, **props):
        n = self.tree.nodes.new('ShaderNode'+kind)
        for key, value in props.items():
            setattr(n, key, value)
        for key, value in dict(inputs).items():
            self.put(n.inputs[key], value)
        return n.outputs[out]

    def put(self, socket, value):
        if isinstance(value, bpy.types.NodeSocket):
            self.tree.links.new(value, socket)
        else:
            if socket.type == 'VECTOR':
                value = value[:3]
            socket.default_value = value

    def math(self, op, a, b=0.0, c=0.0, clamp=False):
        return self.node('Math', {0: a, 1: b, 2: c}, operation=op, use_clamp=clamp)

    def add(self, *terms):
        total = terms[0]
        for t in terms[1:]:
            total = self.math('ADD', total, t)
        return total

    def times(self, a, b):
        return self.math('MULTIPLY', a, b)

    def step(self, x, low, high):
        return self.node('MapRange', {'Value': x, 'From Min': low, 'From Max': high}, interpolation_type='SMOOTHSTEP')

    def mix(self, a, b, t):
        return self.node('Mix', {0: t, 6: a, 7: b}, 2, data_type='RGBA')

    def blend(self, a, b, t):
        return self.node('Mix', {0: t, 2: a, 3: b}, 0, data_type='FLOAT')

    def noise(self, at, scale, detail=4.0, stretch=None, warp=0.0):
        if stretch:
            at = self.node('VectorMath', {0: at, 1: stretch}, operation='MULTIPLY')
        return self.node('TexNoise', {'Vector': at, 'Scale': scale, 'Detail': detail, 'Roughness': .6, 'Distortion': warp})

    def centred(self, x, amount):
        return self.math('MULTIPLY_ADD', x, amount, -.5*amount)


def relief(g, kind, at, colour):
    """Height in metres, and the colour with any figure of its own."""
    split = g.tree.nodes.new('ShaderNodeSeparateXYZ')
    g.put(split.inputs[0], at)
    if kind == 'stipple':
        cells = g.node('TexVoronoi', {'Vector': at, 'Scale': 430.0}, feature='SMOOTH_F1')
        return g.times(g.step(cells, .10, .55), -.00022), colour
    if kind == 'brushed':
        return g.times(g.noise(at, 90.0, 3, (9, .5, 9)), .00003), colour
    if kind == 'walnut':
        # Growth rings, drawn out along the stock, with open pores.
        bend = g.noise(at, 7.0, 3, (1, .35, 1))
        rings = g.node('TexWave', {'Vector': g.node('VectorMath', {0: at, 1: (1, .10, 1)}, operation='MULTIPLY'),
            'Scale': 24.0, 'Distortion': 9.0, 'Detail': 4.0, 'Detail Scale': 1.6, 'Phase Offset': g.times(bend, 9.0)}, 1,
            bands_direction='DIAGONAL')
        pores = g.step(g.noise(at, 520.0, 2, (1, .05, 1)), .56, .72)
        colour = g.mix(colour, rgb('553626'), g.times(rings, .55))
        colour = g.mix(colour, rgb('23120b'), g.add(g.times(pores, .55), g.times(g.step(bend, .5, .72), .35)))
        return g.times(pores, -.00010), colour
    if kind == 'checkered':
        lines = []
        for sign in (1, -1):
            run = g.math('MULTIPLY_ADD', split.outputs[1], 1.0, g.times(split.outputs[2], 1.6*sign))
            lines.append(g.math('PINGPONG', g.times(run, 260.0), 1.0))
        return g.times(g.math('MINIMUM', *lines), .00045), colour
    if kind == 'paint':
        return g.times(g.noise(at, 260.0, 2), .00004), colour
    return g.times(g.noise(at, 640.0, 3), .00016), colour


def recipe(name):
    """Build one finish. Returns the three sockets to bake, by map."""
    colour, metal, rough, kind, worn, (under, under_metal, under_rough) = RECIPES[name]
    material = palette[name]
    g = Graph(material.node_tree)
    at = g.node('NewGeometry')
    facing = g.node('NewGeometry', out=1)
    broad, middle, fine = g.noise(at, 14.0, 5), g.noise(at, 85.0, 5), g.noise(at, 420.0, 4)
    # Edges: the chamfers themselves, plus the flats just beside them.
    chamfer = g.node('Attribute', out=2, attribute_name='Edge')
    rounded = g.node('Bevel', {'Radius': .0016}, samples=6)
    beside = g.math('SUBTRACT', 1.0, g.node('VectorMath', {0: rounded, 1: facing}, 1, operation='DOT_PRODUCT'))
    edge = g.math('MAXIMUM', g.times(chamfer, .72), g.math('MULTIPLY', beside, 7.0, clamp=True))
    near = g.node('AmbientOcclusion', {'Distance': .005}, 1, samples=6)
    wide = g.node('AmbientOcclusion', {'Distance': .040}, 1, samples=6)
    edge = g.times(edge, g.step(near, .45, .85))
    # It gathers in patches where hands and slings rub, never along a whole edge.
    handled = g.step(g.noise(at, 6.5, 3), .40, .64)
    patchy = g.add(g.times(edge, g.blend(.45, 1.0, handled)), g.centred(broad, 1.1), g.centred(middle, 1.9), g.centred(fine, .8))
    wear = g.times(g.step(patchy, 1.10-worn, 1.36-worn), g.step(edge, .05, .40))
    # Fine scratches, mostly along the gun, in the handled areas only.
    lines = g.step(g.noise(at, 210.0, 2, (1, .05, 1), .4), .70, .74)
    scratch = g.times(g.times(lines, g.step(broad, .50, .66)), .55 if metal or kind == 'paint' else .2)
    shown = g.math('MAXIMUM', wear, scratch)
    height, tone = relief(g, kind, at, rgb(colour))
    if kind == 'paint':
        # Sun and hands bleach paint unevenly.
        tone = g.mix(tone, rgb('8f8478'), g.times(g.step(g.add(broad, g.centred(middle, .7)), .46, .78), .26))
    # The colour drifts with handling, oil and dust. Nothing is one flat tone.
    drift = g.add(1.0, g.centred(broad, .75), g.centred(middle, .65), g.centred(fine, .50))
    tone = g.node('VectorMath', {0: tone, 'Scale': drift}, operation='SCALE')
    tone = g.mix(tone, rgb(under), shown)
    hollow = g.math('SUBTRACT', 1.0, wide)
    grime = g.times(g.step(g.add(hollow, g.centred(middle, .5)), .22, .80), .72)
    dust = g.times(g.step(g.add(hollow, g.centred(broad, .9)), .12, .50), .22)
    tone = g.mix(g.mix(tone, rgb(DUST), dust), rgb(SOOT), grime)
    shine = g.add(g.blend(rough, under_rough, shown), g.centred(broad, .42), g.centred(middle, .34), g.centred(fine, .16), g.times(grime, .25), g.times(dust, .3))
    shine = g.math('MINIMUM', g.math('MAXIMUM', shine, .24), .95)
    conduct = g.times(g.blend(metal, under_metal, shown), g.math('SUBTRACT', 1.0, g.math('MAXIMUM', grime, dust)))
    packed = g.node('CombineColor', {0: g.math('MULTIPLY_ADD', wide, .7, .3), 1: shine, 2: conduct})
    height = g.add(height, g.times(shown, -.00012 if kind == 'paint' else -.00004))
    bump = g.node('Bump', {'Height': height, 'Distance': 1.0, 'Strength': 1.0, 'Normal': g.node('Bevel', {'Radius': .0007}, samples=6)})
    solid = g.node('BsdfDiffuse', {'Normal': bump})
    g.tree.nodes.new('ShaderNodeOutputMaterial')
    return {'albedo': g.node('Emission', {0: tone}), 'surface': g.node('Emission', {0: packed}), 'normal': solid}


def unwrap(objects):
    """Lay every part of one gun out on a shared sheet."""
    bpy.ops.object.select_all(action='DESELECT')
    for ob in objects:
        uv = ob.data.uv_layers.new(name='Surface')
        ob.data.uv_layers.active = uv
        ob.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    bpy.ops.object.mode_set(mode='EDIT')
    bpy.ops.mesh.select_all(action='SELECT')
    bpy.ops.uv.smart_project(angle_limit=1.13, island_margin=.0014, area_weight=.3, correct_aspect=True, scale_to_bounds=False)
    bpy.ops.object.mode_set(mode='OBJECT')


def finish(title, objects, folder, size=SIZE):
    """Bake the maps for one gun, then give its parts a single shared material."""
    folder = Path(folder)
    begun = time.time()
    unwrap(objects)
    print(title, 'unwrap', round(time.time()-begun, 1), 's')
    scene = bpy.context.scene
    hidden = [ob for ob in scene.objects if ob not in objects and not ob.hide_render]
    for ob in hidden:
        ob.hide_render = True
    engine, samples = scene.render.engine, scene.cycles.samples
    scene.render.engine = 'CYCLES'
    used = {m.name for ob in objects for m in ob.data.materials}
    coats = {name: recipe(name) for name in used if name in RECIPES}
    blank = bpy.data.images.new('Unused', 8, 8)
    # Glowing parts and glass keep their own materials. Bake them to nowhere.
    spare = []
    for name in used-set(coats):
        node = palette[name].node_tree.nodes.new('ShaderNodeTexImage')
        node.image = blank
        palette[name].node_tree.nodes.active = node
        spare.append((palette[name].node_tree, node))
    for kind in MAPS:
        image = bpy.data.images.new(f'{title} {kind}', size, size, alpha=False, is_data=kind != 'albedo')
        for name, sockets in coats.items():
            tree = palette[name].node_tree
            out = next(n for n in tree.nodes if n.type == 'OUTPUT_MATERIAL')
            tree.links.new(sockets[kind], out.inputs[0])
            target = tree.nodes.get('Target') or tree.nodes.new('ShaderNodeTexImage')
            target.name, target.image = 'Target', image
            tree.nodes.active = target
        scene.cycles.samples = 8 if kind == 'normal' else 12
        begun = time.time()
        bpy.ops.object.bake(type='NORMAL' if kind == 'normal' else 'EMIT', margin=6, use_clear=False)
        print(title, kind, round(time.time()-begun, 1), 's')
        image.filepath_raw = str(folder/f'{title.lower()}_{kind}.webp')
        image.file_format = 'WEBP'
        image.save(quality=94)
    for tree, node in spare:
        tree.nodes.remove(node)
    shared = bpy.data.materials.new(title+' finish')
    shared.use_nodes = True
    for ob in objects:
        mesh = ob.data
        old = [m.name for m in mesh.materials]
        keep = [shared]+[palette[name] for name in old if name not in RECIPES]
        slots = [0 if name in RECIPES else keep.index(palette[name]) for name in old]
        faces = [slots[p.material_index] for p in mesh.polygons]
        mesh.materials.clear()
        for m in keep:
            mesh.materials.append(m)
        mesh.polygons.foreach_set('material_index', faces)
        if 'Edge' in mesh.attributes:
            mesh.attributes.remove(mesh.attributes['Edge'])
        mesh.calc_loop_triangles()
        print(ob.name, len(mesh.loop_triangles), 'triangles')
    scene.render.engine, scene.cycles.samples = engine, samples
    for ob in hidden:
        ob.hide_render = False
    return shared


def dress(folder):
    """Give the shared materials the maps that Godot adds on load, for renders."""
    for m in bpy.data.materials:
        if not m.name.split('.')[0].endswith(' finish') or 'Dressed' in m.node_tree.nodes:
            continue
        title = m.name.split(' ')[0].lower()
        nodes, links = m.node_tree.nodes, m.node_tree.links
        shader = next(n for n in nodes if n.type == 'BSDF_PRINCIPLED')
        shader.name = 'Dressed'
        maps = {}
        for kind in MAPS:
            node = maps[kind] = nodes.new('ShaderNodeTexImage')
            node.image = bpy.data.images.load(str(Path(folder)/f'{title}_{kind}.webp'), check_existing=True)
            node.image.colorspace_settings.name = 'sRGB' if kind == 'albedo' else 'Non-Color'
        split, bump = nodes.new('ShaderNodeSeparateColor'), nodes.new('ShaderNodeNormalMap')
        links.new(maps['albedo'].outputs[0], shader.inputs['Base Color'])
        links.new(maps['surface'].outputs[0], split.inputs[0])
        links.new(split.outputs[1], shader.inputs['Roughness'])
        links.new(split.outputs[2], shader.inputs['Metallic'])
        links.new(maps['normal'].outputs[0], bump.inputs['Color'])
        links.new(bump.outputs[0], shader.inputs['Normal'])
