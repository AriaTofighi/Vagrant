"""Sculpting and cloth helpers for the player model.

Everything here works in Blender's frame, in metres: +X is the character's
right, +Y is forward and +Z is up. Solid forms are signed distance fields.
Garments start as offset surfaces and settle in Blender's cloth solver.
"""
import os
from pathlib import Path
import numpy as np
import bpy
import openvdb
from mathutils import Vector
from mathutils.bvhtree import BVHTree


def vec(*p):
    return np.array(p, dtype=np.float64)


def unit(v):
    v = np.asarray(v, dtype=np.float64)
    return v/np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-12)


def ease(t, a=0.0, b=1.0):
    t = np.clip((t-a)/(b-a), 0, 1)
    return t*t*(3-2*t)


def turn(axis, angle):
    x, y, z = unit(axis)
    k = np.array([[0,-z,y],[z,0,-x],[-y,x,0]])
    return np.eye(3)+np.sin(angle)*k+(1-np.cos(angle))*k@k


def arc(a, b):
    """The shortest rotation from a to b, as Godot's Quaternion(from, to)."""
    a, b = unit(a), unit(b)
    axis = np.cross(a, b)
    s = np.linalg.norm(axis)
    return np.eye(3) if s < 1e-9 else turn(axis/s, np.arctan2(s, a@b))


# Signed distance fields. Each function takes an (n, 3) array.
def ball(p, c, r):
    return np.linalg.norm(p-c, axis=1)-r


def egg(p, c, r, rot=None):
    q = p-c
    if rot is not None:
        q = q@rot
    r = np.asarray(r, dtype=np.float64)
    k = np.linalg.norm(q/r, axis=1)
    g = np.linalg.norm(q/(r*r), axis=1)
    return k*(k-1)/np.maximum(g, 1e-9)


def cone(p, a, b, ra, rb):
    """A capsule whose radius changes from ra to rb."""
    a, b = np.asarray(a), np.asarray(b)
    d = b-a
    t = np.clip((p-a)@d/(d@d), 0, 1)
    return np.linalg.norm(p-a-t[:,None]*d, axis=1)-(ra+(rb-ra)*t)


def box(p, c, half, r=0.0, rot=None):
    q = p-c
    if rot is not None:
        q = q@rot
    q = np.abs(q)-(np.asarray(half)-r)
    return np.linalg.norm(np.maximum(q, 0), axis=1)+np.minimum(q.max(axis=1), 0)-r


def join(a, b, k):
    h = np.maximum(k-np.abs(a-b), 0)/k
    return np.minimum(a, b)-h*h*k*.25


def carve(a, b, k):
    return -join(-a, b, k)


def chain(p, points, radii):
    out = None
    for a, b, ra, rb in zip(points, points[1:], radii, radii[1:]):
        d = cone(p, a, b, ra, rb)
        out = d if out is None else np.minimum(out, d)
    return out


class Noise:
    """Smooth value noise made from a few random waves."""
    def __init__(self, seed, scale, waves=14):
        rng = np.random.default_rng(seed)
        self.k = unit(rng.normal(size=(waves,3)))*rng.uniform(.55, 1.5, (waves,1))*2*np.pi/scale
        self.phase = rng.uniform(0, 2*np.pi, waves)

    def __call__(self, p):
        return np.sin(p@self.k.T+self.phase).sum(axis=1)/np.sqrt(len(self.phase)/2)


class Shape:
    """Vertices and polygons, with one material name per polygon."""
    def __init__(self, v, faces, mat=None):
        self.v = np.asarray(v, dtype=np.float64)
        self.f = [tuple(int(i) for i in f) for f in faces]
        self.mats = mat if isinstance(mat, list) else [mat]*len(self.f)

    def add(self, other):
        n = len(self.v)
        self.v = np.vstack([self.v, other.v]) if n else other.v.copy()
        self.f += [tuple(i+n for i in f) for f in other.f]
        self.mats += other.mats
        return self

    def moved(self, rot=np.eye(3), at=np.zeros(3)):
        return Shape(self.v@np.asarray(rot).T+at, self.f, list(self.mats))

    def mirrored(self):
        return Shape(self.v*vec(-1,1,1), [f[::-1] for f in self.f], list(self.mats))

    def triangles(self):
        return np.array([(f[0], f[i], f[i+1]) for f in self.f for i in range(1, len(f)-1)], dtype=np.int64)

    def normals(self):
        t = self.triangles()
        a, b, c = self.v[t[:,0]], self.v[t[:,1]], self.v[t[:,2]]
        n = np.cross(b-a, c-a)
        out = np.zeros_like(self.v)
        for i in range(3):
            np.add.at(out, t[:,i], n)
        return unit(out)

    def mesh(self, name='Part'):
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata(self.v.tolist(), [], self.f)
        mesh.update()
        return mesh

    def tree(self):
        return BVHTree.FromPolygons([Vector(p) for p in self.v], self.f)

    def edges(self):
        count = {}
        for f in self.f:
            for a, b in zip(f, f[1:]+f[:1]):
                count.setdefault((min(a,b), max(a,b)), []).append((a,b))
        return count

    def loops(self):
        """Ordered boundary loops."""
        nxt = {}
        for used in self.edges().values():
            if len(used) == 1:
                nxt[used[0][0]] = used[0][1]
        out = []
        while nxt:
            start, at = nxt.popitem()
            loop = [start]
            while at != start and at in nxt:
                loop.append(at)
                at = nxt.pop(at)
            out.append(loop)
        return sorted(out, key=len, reverse=True)


def link(name, mesh):
    ob = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(ob)
    return ob


def activate(ob):
    bpy.ops.object.select_all(action='DESELECT')
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob


def drop(ob):
    mesh = ob.data
    bpy.data.objects.remove(ob)
    bpy.data.meshes.remove(mesh)


def read(ob, mat=None):
    """The evaluated mesh of an object."""
    graph = bpy.context.evaluated_depsgraph_get()
    seen = ob.evaluated_get(graph)
    mesh = seen.to_mesh()
    v = np.empty(len(mesh.vertices)*3, dtype=np.float32)
    mesh.vertices.foreach_get('co', v)
    out = Shape(v.reshape(-1,3), [tuple(p.vertices) for p in mesh.polygons], mat)
    seen.to_mesh_clear()
    return out


def modify(shape, *steps):
    """Apply modifiers given as (type, settings) pairs."""
    ob = link('Work', shape.mesh())
    for kind, settings in steps:
        mod = ob.modifiers.new(kind, kind)
        for key, value in settings.items():
            setattr(mod, key, value)
    out = read(ob, shape.mats[0] if shape.mats else None)
    drop(ob)
    return out


def surface(field, low, high, step, mat=None, iso=0.0):
    """Polygonize a distance field over a box."""
    low, high = np.asarray(low, dtype=float), np.asarray(high, dtype=float)
    n = np.ceil((high-low)/step).astype(int)+1
    values = np.empty(n, dtype=np.float32)
    ys, zs = np.meshgrid(np.arange(n[1]), np.arange(n[2]), indexing='ij')
    flat = np.stack([np.zeros(ys.size), ys.ravel(), zs.ravel()], axis=1)*step+low
    for i in range(n[0]):
        flat[:,0] = low[0]+i*step
        values[i] = field(flat).reshape(n[1], n[2])
    grid = openvdb.FloatGrid(4*step)
    grid.copyFromArray(np.clip(values-iso, -4*step, 4*step).astype(np.float32))
    points, quads = grid.convertToQuads(isovalue=0.0)
    return outward(Shape(points.astype(np.float64)*step+low, quads.tolist(), mat), field)


def outward(shape, field):
    """Point the faces away from the inside of the field. Collisions rely on it."""
    pick = np.linspace(0, len(shape.f)-1, min(400, len(shape.f))).astype(int)
    quads = [shape.f[i][:3] for i in pick]
    a, b, c = (shape.v[[q[i] for q in quads]] for i in range(3))
    n = unit(np.cross(b-a, c-a))*.002
    mid = (a+b+c)/3
    if (field(mid+n)-field(mid-n)).sum() < 0:
        shape.f = [f[::-1] for f in shape.f]
    return shape


def relax(shape, rounds, amount=.5, hold=None):
    """Even out the spacing. Boundary points only slide along the boundary."""
    v = shape.v.copy()
    near = [[] for _ in v]
    rim = {}
    for (a,b), used in shape.edges().items():
        near[a].append(b)
        near[b].append(a)
        if len(used) == 1:
            rim.setdefault(a, []).append(b)
            rim.setdefault(b, []).append(a)
    for i, both in rim.items():
        near[i] = both
    size = np.array([max(1, len(n)) for n in near])
    index = np.concatenate([np.array(n if n else [i]) for i, n in enumerate(near)])
    owner = np.repeat(np.arange(len(v)), size)
    for _ in range(rounds):
        total = np.zeros_like(v)
        np.add.at(total, owner, v[index])
        step = (total/size[:,None]-v)*amount
        if hold is not None:
            step[hold] = 0
        v += step
    return Shape(v, shape.f, list(shape.mats))


def clip(shape, field):
    """Keep the part of the surface where field(points) is negative."""
    d = field(shape.v)
    d[np.abs(d) < 1e-7] = 1e-7
    verts, faces, cuts = list(shape.v), [], {}
    for f in shape.f:
        out = []
        for a, b in zip(f, f[1:]+f[:1]):
            if d[a] < 0:
                out.append(a)
            if (d[a] < 0) != (d[b] < 0):
                key = (min(a,b), max(a,b))
                if key not in cuts:
                    t = d[key[0]]/(d[key[0]]-d[key[1]])
                    cuts[key] = len(verts)
                    verts.append(shape.v[key[0]]*(1-t)+shape.v[key[1]]*t)
                out.append(cuts[key])
        if len(out) > 2:
            faces.append(tuple(out))
    used = sorted({i for f in faces for i in f})
    index = {old: new for new, old in enumerate(used)}
    return Shape(np.array([verts[i] for i in used]), [tuple(index[i] for i in f) for f in faces],
                 shape.mats[0] if shape.mats else None)


def largest(shape):
    """Drop loose scraps."""
    root = list(range(len(shape.v)))
    def find(i):
        while root[i] != i:
            root[i] = root[root[i]]
            i = root[i]
        return i
    for f in shape.f:
        for i in f[1:]:
            root[find(i)] = find(f[0])
    owner = np.array([find(i) for i in range(len(shape.v))])
    keep = np.bincount(owner).argmax()
    used = np.flatnonzero(owner == keep)
    index = {int(old): new for new, old in enumerate(used)}
    faces = [tuple(index[i] for i in f) for f in shape.f if owner[f[0]] == keep]
    return Shape(shape.v[used], faces, shape.mats[0])


def weave(shape, size):
    """Rebuild a surface as even quads about `size` across."""
    t = shape.triangles()
    a, b, c = (shape.v[t[:,i]] for i in range(3))
    area = np.linalg.norm(np.cross(b-a, c-a), axis=1).sum()/2
    ob = link('Weave', shape.mesh())
    activate(ob)
    bpy.ops.object.mode_set(mode='EDIT')
    bpy.ops.mesh.select_all(action='SELECT')
    bpy.ops.mesh.remove_doubles(threshold=size*.12)
    bpy.ops.object.mode_set(mode='OBJECT')
    bpy.ops.object.quadriflow_remesh(use_mesh_symmetry=False, use_preserve_boundary=True,
        use_preserve_sharp=False, smooth_normals=False, mode='FACES', target_faces=int(area/size**2), seed=1)
    out = read(ob, shape.mats[0])
    drop(ob)
    # Quadriflow can turn the faces around.
    tree = shape.tree()
    same = sum(unit(np.cross(out.v[f[1]]-out.v[f[0]], out.v[f[2]]-out.v[f[0]]))
               @ np.array(tree.find_nearest(Vector(out.v[list(f)].mean(axis=0)))[1]) for f in out.f[::max(1,len(out.f)//300)])
    if same < 0:
        out.f = [f[::-1] for f in out.f]
    return out


class Sim:
    """One garment in Blender's cloth solver, over fixed colliders."""
    def __init__(self, colliders, frames=60, **settings):
        self.colliders, self.frames, self.settings = colliders, frames, settings

    def run(self, shape, pins=None, rest=None):
        """`pins` holds vertices in place. `rest` is the shape the cloth was cut to."""
        scene = bpy.context.scene
        solids = []
        for body in self.colliders:
            ob = link('Solid', body.mesh())
            ob.modifiers.new('Collision', 'COLLISION')
            ob.collision.thickness_outer = .003
            ob.collision.thickness_inner = .02
            ob.collision.cloth_friction = self.settings.get('grip', 12)
            solids.append(ob)
        ob = link('Garment', shape.mesh())
        mod = ob.modifiers.new('Cloth', 'CLOTH')
        c, hit = mod.settings, mod.collision_settings
        c.quality = self.settings.get('quality', 8)
        c.mass = self.settings.get('mass', .25)
        stiff = self.settings.get('stretch', 25)
        c.tension_stiffness = c.compression_stiffness = stiff
        c.shear_stiffness = self.settings.get('shear', 8)
        c.bending_stiffness = self.settings.get('bend', .6)
        c.tension_damping = c.compression_damping = c.shear_damping = 12
        c.bending_damping = .8
        c.air_damping = self.settings.get('air', 3)
        # A negative shrink cuts the cloth larger than the form, so it folds.
        c.shrink_min = c.shrink_max = -self.settings.get('extra', 0)
        c.effector_weights.gravity = self.settings.get('gravity', 1)
        if 'pressure' in self.settings:
            c.use_pressure = True
            c.uniform_pressure_force = self.settings['pressure']
            c.pressure_factor = 1
        hit.collision_quality = 3
        hit.distance_min = self.settings.get('gap', .004)
        hit.use_self_collision = self.settings.get('self', True)
        hit.self_distance_min = self.settings.get('self_gap', .003)
        hit.self_friction = 5
        if pins is not None:
            group = ob.vertex_groups.new(name='Pin')
            for w in np.unique(pins[pins > 0]):
                group.add(np.flatnonzero(pins == w).tolist(), float(w), 'REPLACE')
            c.vertex_group_mass = 'Pin'
            c.pin_stiffness = self.settings.get('pin', 3)
        if rest is not None:
            ob.shape_key_add(name='Worn')
            key = ob.shape_key_add(name='Cut')
            key.data.foreach_set('co', np.asarray(rest, dtype=np.float32).ravel())
            # Only the rest lengths come from the cut. Blender turns new keys on.
            key.value = 0
            c.rest_shape_key = key
        scene.frame_start, scene.frame_end = 1, self.frames
        mod.point_cache.frame_start, mod.point_cache.frame_end = 1, self.frames
        for frame in range(1, self.frames+1):
            scene.frame_set(frame)
        out = read(ob, shape.mats[0])
        scene.frame_set(1)
        for each in [ob]+solids:
            drop(each)
        return out


class Pattern:
    """Lines drawn on a garment before it is simulated, then carried with it."""
    def __init__(self, flat, worn):
        self.tris = flat.triangles()
        self.tree = BVHTree.FromPolygons([Vector(p) for p in flat.v], self.tris.tolist())
        self.flat, self.worn = flat, worn
        self.normal = worn.normals()

    def place(self, points, lift=0.0):
        out, normals = [], []
        for p in np.atleast_2d(points):
            at, _, face, _ = self.tree.find_nearest(Vector(p))
            tri = self.tris[face]
            a, b, c = self.flat.v[tri]
            m = np.stack([b-a, c-a], axis=1)
            u, w = np.linalg.lstsq(m, np.array(at)-a, rcond=None)[0]
            bary = np.array([1-u-w, u, w])
            n = unit(bary@self.normal[tri])
            out.append(bary@self.worn.v[tri]+n*lift)
            normals.append(n)
        return np.array(out), np.array(normals)


def resample(points, step, closed=False):
    p = np.asarray(points, dtype=float)
    if closed:
        p = np.vstack([p, p[:1]])
    s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(p, axis=0), axis=1))])
    n = max(3, int(round(s[-1]/step))+1)
    at = np.linspace(0, s[-1], n)
    out = np.stack([np.interp(at, s, p[:,i]) for i in range(p.shape[1])], axis=1)
    return out[:-1] if closed else out


def smooth_path(points, rounds=2, closed=False):
    p = np.asarray(points, dtype=float).copy()
    for _ in range(rounds):
        if closed:
            p = .25*np.roll(p, 1, 0)+.5*p+.25*np.roll(p, -1, 0)
        else:
            p[1:-1] = .25*p[:-2]+.5*p[1:-1]+.25*p[2:]
    return p


def spline(points, n):
    """A Catmull-Rom curve through the points."""
    p = np.asarray(points, dtype=float)
    q = np.vstack([2*p[0]-p[1], p, 2*p[-1]-p[-2]])
    out = []
    for t in np.linspace(0, len(p)-1, n):
        i = min(int(t), len(p)-2)
        u = t-i
        a, b, c, d = q[i:i+4]
        out.append(.5*(2*b+(c-a)*u+(2*a-5*b+4*c-d)*u*u+(3*b-a-3*c+d)*u**3))
    return np.array(out)


def sweep(path, radius, mat, n=8, up=None, flat=1.0, closed=False, caps=True):
    """A tube along a path. `up` orients the flattened axis at every point."""
    p = np.asarray(path, dtype=float)
    m = len(p)
    tangent = np.roll(p, -1, 0)-np.roll(p, 1, 0)
    if not closed:
        tangent[0], tangent[-1] = p[1]-p[0], p[-1]-p[-2]
    tangent = unit(tangent)
    r = np.broadcast_to(np.asarray(radius, dtype=float), (m,))
    if up is None:
        side = np.cross(tangent[0], vec(0,0,1) if abs(tangent[0][2]) < .9 else vec(1,0,0))
        sides = []
        for t in tangent:
            side = unit(side-t*(side@t))
            sides.append(side)
        sides = np.array(sides)
    else:
        up = np.broadcast_to(np.asarray(up, dtype=float), p.shape)
        sides = unit(np.cross(tangent, up))
    ups = np.cross(sides, tangent)
    angle = 2*np.pi*np.arange(n)/n
    v = (p[:,None]+r[:,None,None]*(np.cos(angle)[None,:,None]*sides[:,None]
         +flat*np.sin(angle)[None,:,None]*ups[:,None])).reshape(-1,3)
    faces = []
    for j in range(m if closed else m-1):
        a, b = j*n, ((j+1)%m)*n
        for i in range(n):
            k = (i+1)%n
            faces.append((a+i, b+i, b+k, a+k))
    if not closed and caps:
        faces += [tuple(range(n)), tuple(range((m-1)*n, m*n))[::-1]]
    return Shape(v, faces, mat)


def settle(points, tree, lift=0.0):
    """Drop points onto a finished mesh."""
    hits = [tree.find_nearest(Vector(p)) for p in points]
    n = np.array([h[1] for h in hits])
    return np.array([h[0] for h in hits])+n*lift, n


def stitches(points, normals, mat, length=.0050, gap=.0020, r=.0006):
    """A row of short threads lying on the surface."""
    s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(points, axis=0), axis=1))])
    out = Shape(np.zeros((0,3)), [])
    if s[-1] < length:
        return out
    v, f = [], []
    for at in np.arange(0, s[-1]-length, length+gap):
        ends = [np.array([np.interp(at+d, s, points[:,i]) for i in range(3)]) for d in (0, length)]
        n = unit(np.array([np.interp(at+length/2, s, normals[:,i]) for i in range(3)]))
        along = unit(ends[1]-ends[0])
        side = np.cross(along, n)
        base = len(v)
        mid = (ends[0]+ends[1])/2+n*r*1.2
        v += [ends[0]-n*r, mid+side*r, mid-side*r, ends[1]-n*r]
        f += [(base, base+2, base+1), (base+1, base+2, base+3)]
        v += [ends[0]-side*r-n*r, ends[1]-side*r-n*r, ends[0]+side*r-n*r, ends[1]+side*r-n*r]
        f += [(base+4, base+5, base+2), (base+6, base+1, base+7)]
    return Shape(np.array(v), f, mat)


def slim(shape, triangles):
    """Reduce to a triangle budget, keeping points where the surface bends."""
    count = sum(len(f)-2 for f in shape.f)
    if count <= triangles:
        return modify(shape, ('TRIANGULATE', {}))
    return modify(shape, ('TRIANGULATE', {}), ('DECIMATE', {'ratio': triangles/count}))


def cached(name, build):
    """Keep finished sims between runs when VAGRANT_CACHE names a folder."""
    folder = os.environ.get('VAGRANT_CACHE')
    if not folder:
        return build()
    import pickle
    path = Path(folder)/(name+'.pickle')
    if path.exists():
        return pickle.loads(path.read_bytes())
    out = build()
    path.write_bytes(pickle.dumps(out))
    return out
