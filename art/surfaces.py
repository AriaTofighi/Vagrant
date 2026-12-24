"""Blender mesh construction, in metres in Godot's Y-up frame."""
from math import cos, sin, pi, tau, copysign, radians, sqrt
import bpy
import bmesh
from mathutils import Vector
from mathutils.bvhtree import BVHTree

palette = {}
# Edges sharper than this many degrees stay hard. Agents use a low value, which
# gives them flat, faceted sides.
crease = 58
groups = {}
pivots = {}
# Faces on a rounded edge, by group. The guns wear through there first.
chamfers = {}


def xyz(v):
    return Vector((v[0], -v[2], v[1]))


def material(name, hexcode, metal=0.0, rough=.5, glow=0.0):
    col = tuple((x / 255.0) ** 2.2 for x in bytes.fromhex(hexcode)) + (1.0,)
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    m.diffuse_color = col
    shader = m.node_tree.nodes.get('Principled BSDF')
    for key, value in [('Base Color', col), ('Roughness', rough), ('Metallic', metal),
                       ('Emission Color', col), ('Emission Strength', glow)]:
        shader.inputs[key].default_value = value
    palette[name] = m
    return name


fabric = material('Storm weave', '242b3c', 0, .83)
rubber = material('Seals', '161a26', 0, .64)
shell = material('Blue graphite', '465774', .43, .4)
rim = material('Brushed titanium', 'a4b4c6', .78, .36)
ivory = material('Bone ceramic', 'ebdfc6', .12, .38)
rust = material('Rescue orange', 'e45323', .18, .39)
gold = material('Brass', 'efa437', .65, .33)
glass = material('Polar glass', '0c293a', .54, .16)
cyan = material('Ion', '34e8ff', .1, .24, 1.65)
leather = material('Smoked leather', '35363e', .08, .52)
trouser = material('Ripstop', '272931', 0, .82)
plate = material('Blackened metal', '687489', .55, .39)
hood = material('Waxed canvas', '393a40', .03, .77)
copper = material('Sienna', 'ce6029', 0, .8)
shade = material('Sienna shadow', '883a1e', 0, .82)


def use_gpu():
    """Bake and render on the graphics card when there is one."""
    prefs = bpy.context.preferences.addons['cycles'].preferences
    for kind in ('OPTIX', 'CUDA', 'HIP', 'METAL', 'ONEAPI'):
        try:
            prefs.compute_device_type = kind
        except TypeError:
            continue
        prefs.get_devices()
        if any(d.type == kind for d in prefs.devices):
            for d in prefs.devices:
                d.use = d.type == kind
            bpy.context.scene.cycles.device = 'GPU'
            return


def group(name, pivot=(0,0,0)):
    global current
    current = name
    groups[name] = ([], [], [], set(), set())
    chamfers[name] = set()
    pivots[name] = xyz(pivot)


def store(verts, faces, mat, bevel=0, soft=False):
    v, f, ids, deform, hard = groups[current]
    offset = len(v)
    if bevel:
        bm = bmesh.new()
        points = [bm.verts.new(xyz(p)) for p in verts]
        for face in faces:
            bm.faces.new([points[i] for i in face])
        bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=bevel, segments=2,
                        affect='EDGES', clamp_overlap=True, profile=.55)
        bm.verts.index_update()
        v.extend(p.co.copy() for p in bm.verts)
        faces = [[p.index for p in face.verts] for face in bm.faces]
        hard.update(range(offset,len(v)))
        bm.free()
    else:
        v.extend(xyz(p) for p in verts)
    if soft:
        deform.update(range(offset,len(v)))
    f.extend([i + offset for i in face] for face in faces)
    ids.extend([mat] * len(faces))


def panel(points, mat, depth=.006, edge=.002):
    p = [Vector(v) for v in points]
    normal = (p[1]-p[0]).cross(p[2]-p[0]).normalized()
    n = len(p)
    verts = [v+normal*d for d in (-depth/2,depth/2) for v in p]
    faces = [list(range(n)),list(range(n,2*n))]
    faces += [[i,(i+1)%n,(i+1)%n+n,i+n] for i in range(n)]
    store(verts,faces,mat,bevel=min(edge,.43*depth))


def rings(rows, mat, closed=False, soft=False):
    n = len(rows[0])
    verts = [v for row in rows for v in row]
    faces = []
    for j in range(len(rows) if closed else len(rows)-1):
        lo, hi = j*n, ((j+1)%len(rows))*n
        for i in range(n):
            k = (i+1)%n
            faces.append([lo+i,lo+k,hi+k,hi+i])
    if not closed:
        faces.extend([list(range(n)),list(range(len(verts)-n,len(verts)))])
    store(verts,faces,mat,soft=soft)


def curve(x, power):
    return copysign(abs(x)**power,x)


def subdivide(rows, cyclic=False):
    # Interpolate only the chosen organic profiles. Preserve the control points.
    out = []
    for i in range(len(rows) if cyclic else len(rows)-1):
        a = rows[i-1] if i or cyclic else rows[0]
        b, c = rows[i], rows[(i+1)%len(rows)]
        d = rows[(i+2)%len(rows)] if cyclic else rows[min(i+2,len(rows)-1)]
        out.extend([b, tuple((9*(y+z)-x-w)/16 for x,y,z,w in zip(a,b,c,d))])
    if not cyclic:
        out.append(rows[-1])
    return out


def loft(profile, mat, power=.8, n=20, x=0, fold=0, slope=0, soft=False):
    # (height, half-width, half-depth, depth offset, lateral offset)
    profile = [(*row,0,0)[:5] for row in profile]
    rows = []
    for y,a,b,z,dx in subdivide(profile) if soft else profile:
        row = []
        for i in range(n):
            u = tau*i/n
            wrinkle = fold*(sin(3*u+y*34)+.52*sin(6*u-y*22))
            bias = fold*(1.8*sin(2*u+y*27)+.7*cos(3*u-y*19))
            row.append((x+dx+(a+wrinkle)*curve(cos(u),power),
                        y+bias+slope*cos(u),z+(b+wrinkle)*curve(sin(u),power)))
        rows.append(row)
    rings(rows,mat,soft=soft)


def lathe(p, axis, profile, mat, n=24, closed=False):
    axis = Vector(axis).normalized()
    u = axis.orthogonal().normalized()
    v = axis.cross(u)
    circle = [u*cos(tau*i/n)+v*sin(tau*i/n) for i in range(n)]
    rings([[Vector(p)+axis*t+r*d for d in circle] for t,r in profile],mat,closed)


def pipe(path, r, mat, n=8):
    # A continuous sweep. Transport the transverse axis through each bend.
    points = list(map(Vector,path))
    u = (points[1]-points[0]).orthogonal()
    rows = []
    for i,p in enumerate(points):
        tangent = (points[min(i+1,len(points)-1)]-points[max(i-1,0)]).normalized()
        v = tangent.cross(u).normalized()
        u = v.cross(tangent)
        radius = r[i] if isinstance(r,tuple) else r
        rows.append([p+radius*(u*cos(tau*j/n)+v*sin(tau*j/n)) for j in range(n)])
    rings(rows,mat)


def build_mesh(name):
    verts, faces, ids, deform, hard = groups[name]
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts,[],faces)
    mats = list(dict.fromkeys(ids))
    for m in mats:
        mesh.materials.append(palette[m])
    if chamfers[name]:
        mesh.attributes.new('Edge','FLOAT','FACE').data.foreach_set(
            'value',[float(i in chamfers[name]) for i in range(len(faces))])
    for face, key in zip(mesh.polygons,ids):
        face.material_index = mats.index(key)
    bm = bmesh.new()
    bm.from_mesh(mesh)
    bmesh.ops.recalc_face_normals(bm,faces=list(bm.faces))
    bm.normal_update()
    for e in bm.edges:
        e.smooth = e.calc_face_angle(0) < radians(crease)
    for f in bm.faces:
        f.smooth = True
    bm.to_mesh(mesh)
    bm.free()
    mesh.update()
    ob = bpy.data.objects.new(name,mesh)
    bpy.context.scene.collection.objects.link(ob)
    if hard:
        # Limit face-area weighting to chamfers so it cannot flatten cloth.
        mask = ob.vertex_groups.new(name='Bevels')
        mask.add(list(hard),1,'REPLACE')
        mod = ob.modifiers.new('Panel normals','WEIGHTED_NORMAL')
        mod.vertex_group = mask.name
        mod.keep_sharp = True
        mod.weight = 40
        bpy.context.view_layer.objects.active = ob
        bpy.ops.object.modifier_apply(modifier=mod.name)
        ob.vertex_groups.remove(ob.vertex_groups['Bevels'])
    # Blender's glTF tangent exporter requires tris/quads. Keep the authored
    # loop normals across each new diagonal.
    tri = ob.modifiers.new('Tangent topology','TRIANGULATE')
    tri.keep_custom_normals = True
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.modifier_apply(modifier=tri.name)
    # Blender's glTF tangent exporter requires tris/quads. Keep the authored
    # loop normals across each new diagonal.
    tri = ob.modifiers.new('Tangent topology','TRIANGULATE')
    tri.keep_custom_normals = True
    bpy.context.view_layer.objects.active = ob
    bpy.ops.object.modifier_apply(modifier=tri.name)
    return ob


def bake(objects, distance):
    # Cosine-weighted hemisphere visibility in bind space. Do not cast
    # character shadows onto the separately posed carbine or target lights.
    points, faces = [], []
    for ob in objects:
        base = len(points)
        points.extend(v.co.copy() for v in ob.data.vertices)
        faces.extend([base+i for i in p.vertices] for p in ob.data.polygons)
    tree = BVHTree.FromPolygons(points,faces)
    samples = []
    for i in range(24):
        t = (i+.5)/24
        samples.append((sqrt(t)*cos(i*2.39996),sqrt(t)*sin(i*2.39996),sqrt(1-t)))
    for ob in objects:
        mesh = ob.data
        colors = mesh.color_attributes.new(name='Occlusion',type='BYTE_COLOR',domain='POINT')
        for v in mesh.vertices:
            normal = v.normal
            start = v.co+normal*.0006
            u = normal.orthogonal().normalized()
            w = normal.cross(u)
            dark = 0
            for x,y,z in samples:
                d = tree.ray_cast(start,u*x+w*y+normal*z,distance)[3]
                if d is not None:
                    dark += 1-d/distance
            value = (.91+.09*normal.z)*(1-.55*dark/len(samples))
            colors.data[v.index].color = (value,value,value,1)
        # Metric projection on the dominant face plane for the microdetail tile.
        uv = mesh.uv_layers.new(name='Surface')
        for f in mesh.polygons:
            axis = max(range(3),key=lambda i:abs(f.normal[i]))
            for li in f.loop_indices:
                p = mesh.vertices[mesh.loops[li].vertex_index].co
                uv.data[li].uv = (p[(axis+1)%3]*6,p[(axis+2)%3]*6)
        mesh.calc_loop_triangles()
        print(ob.name,len(mesh.loop_triangles),'triangles')



def bake_tiles(folder):
    """Bake a periodic twill height field and brushed finish in linear space."""
    size = 128
    def height(u,v):
        warp = cos(u*24+sin(v*8))
        weft = cos(v*24+sin(u*8))
        return (warp+weft+.65*(warp-weft)*sin(8*(u+v)))*.081

    normals, finish = [], []
    step = tau/size
    for j in range(size):
        for i in range(size):
            u,v = i*step,j*step
            x = height(u-step,v)-height(u+step,v)
            y = height(u,v-step)-height(u,v+step)
            normal = Vector((x,y,1)).normalized()
            normals.extend([.5+.5*c for c in normal]+[1])
            r = .91+.035*cos(29*v+sin(2*u))+.03*sin(41*v+sin(3*u))+.019*cos(4*v+3*u)
            finish.extend([r,r,r,1])
    for name,data in [('twill_normal',normals),('brushed_roughness',finish)]:
        image = bpy.data.images.new(name,width=size,height=size,alpha=False,is_data=True)
        image.pixels.foreach_set(data)
        image.filepath_raw = str(folder/(name+'.png'))
        image.file_format = 'PNG'
        image.save()



def bind(objects, parents, model_name):
    """Join the skinned parts so each finish costs one surface for the whole rig."""
    scene = bpy.context.scene
    suit = [objects[key] for key in parents]
    arm = bpy.data.armatures.new(model_name+'Rig')
    rig = bpy.data.objects.new(model_name+'Rig',arm)
    scene.collection.objects.link(rig)
    bpy.context.view_layer.objects.active=rig
    bpy.ops.object.mode_set(mode='EDIT')
    for name, parent in parents.items():
        bone = arm.edit_bones.new(name)
        bone.head = pivots[name]
        bone.tail = bone.head + Vector((0,0,.09))
        if parent:
            bone.parent = arm.edit_bones[parent]
    bpy.ops.object.mode_set(mode='OBJECT')


    # Blend only the continuous garment loops. Rigid fittings keep a single bone.
    for name,parent in parents.items():
        ob = objects[name]
        ob.parent = rig
        primary = ob.vertex_groups.new(name=name)
        primary.add(list(range(len(ob.data.vertices))),1,'REPLACE')
        if parent and groups[name][3]:
            blend = ob.vertex_groups.new(name=parent)
            width = .093 if name.startswith(('Thigh','Arm')) else .063
            for index in groups[name][3]:
                delta = ob.data.vertices[index].co.z-pivots[name].z
                if name=='Torso':
                    delta = -delta
                t = min(1,max(0,.5+delta/(2*width)))
                fraction = t*t*(3-2*t)
                if fraction:
                    primary.add([index],1-fraction,'REPLACE')
                    blend.add([index],fraction,'REPLACE')
        ob.modifiers.new('Deformation','ARMATURE').object = rig

    bpy.ops.object.select_all(action='DESELECT')
    for ob in suit:
        ob.select_set(True)
    bpy.context.view_layer.objects.active = suit[0]
    bpy.ops.object.join()
    suit[0].name = model_name
    return suit[0]


def studio(path):
    scene = bpy.context.scene
    scene.world = bpy.data.worlds.new("Studio")
    scene.world.use_nodes=True
    scene.world.node_tree.nodes.get('Background').inputs['Color'].default_value=(.64,.71,.77,1)
    scene.render.engine = 'CYCLES'
    scene.cycles.samples = 10
    scene.render.resolution_x = 1180
    scene.render.resolution_y = 940
    scene.render.resolution_percentage = 100
    for point, strength, size in [((-3,-3,4),315,3),((2,1,3),320,2),((3,-2,1),65,2)]:
        bpy.ops.object.light_add(type='AREA',location=point)
        light = bpy.context.object
        light.data.energy, light.data.size = strength,size
        light.rotation_euler = (Vector((0,0,1))-light.location).to_track_quat('-Z','Y').to_euler()
    bpy.ops.object.camera_add(location=(0,-6,1.24))
    scene.camera = bpy.context.object
    scene.camera.data.type = 'ORTHO'
    scene.camera.data.ortho_scale = 2.63
    scene.camera.rotation_euler = (Vector((0,0,.92))-scene.camera.location).to_track_quat('-Z','Y').to_euler()
    scene.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)
