"""Build the player character and both weapons with Blender 5.2.

The clothes are simulated, so a full build takes about five minutes. Set
VAGRANT_CACHE to a folder to keep finished garments between builds, and delete
a garment's file there after changing its shape.
"""
from pathlib import Path
import sys
import bpy

here = Path(__file__).resolve().parent
sys.path.insert(0,str(here))
bpy.ops.wm.read_factory_settings(use_empty=True)
import outfit
from surfaces import bake_tiles, use_gpu

output = here.parent/'godot'/'art'


def portrait(body, path):
    """Front, back and close-up studio views."""
    import numpy as np
    from mathutils import Vector
    scene = bpy.context.scene
    outfit.dress(output)
    for ob in scene.objects:
        ob.hide_render = ob != body
    scene.world.use_nodes = True
    sky = scene.world.node_tree.nodes['Background']
    sky.inputs['Color'].default_value = (.50,.53,.58,1)
    sky.inputs['Strength'].default_value = .55
    scene.render.engine = 'CYCLES'
    scene.cycles.samples, scene.cycles.use_denoising = 96, True
    scene.render.resolution_x, scene.render.resolution_y = 700, 1300
    scene.view_settings.view_transform = 'AgX'
    scene.view_settings.look = 'AgX - Medium High Contrast'
    for at, power, size in [((-2.5,3.5,3.5),300,1.3), ((3,1.5,2.2),70,2), ((1.5,-3.5,3.2),300,1.3), ((-3,-2,1.5),60,2)]:
        bpy.ops.object.light_add(type='AREA', location=at)
        light = bpy.context.object
        light.data.energy, light.data.size = power, size
        light.rotation_euler = (Vector((0,0,1.1))-light.location).to_track_quat('-Z','Y').to_euler()
    bpy.ops.object.camera_add()
    camera = scene.camera = bpy.context.object
    camera.data.type = 'ORTHO'
    shots = []
    for target, yaw, scale in [((0,.03,.90),28,1.96), ((0,.03,.90),205,1.96), ((0,.05,1.47),14,.86)]:
        away = Vector((np.sin(np.radians(yaw)), np.cos(np.radians(yaw)), .06)).normalized()
        camera.location = Vector(target)+away*4
        camera.rotation_euler = (-away).to_track_quat('-Z','Y').to_euler()
        camera.data.ortho_scale = scale
        scene.render.filepath = str(path)
        bpy.ops.render.render(write_still=True)
        image = bpy.data.images.load(str(path))
        w, h = image.size
        pixels = np.empty(w*h*4, np.float32)
        image.pixels.foreach_get(pixels)
        bpy.data.images.remove(image)
        shots.append(pixels.reshape(h,w,4))
    sheet = np.concatenate(shots, axis=1)
    image = bpy.data.images.new('Sheet', sheet.shape[1], sheet.shape[0])
    image.pixels.foreach_set(sheet.ravel())
    image.filepath_raw, image.file_format = str(path), 'PNG'
    image.save()


use_gpu()
bake_tiles(output)
body = outfit.build(output)
from weapons import build_weapons
rifle, shotgun = build_weapons(output)
bpy.ops.export_scene.gltf(filepath=str(output/'wanderer.glb'),export_format='GLB',
                          export_animations=False,export_tangents=True,
                          export_vertex_color='ACTIVE',export_all_vertex_colors=True)

if '--preview' in sys.argv or '--suit-preview' in sys.argv:
    portrait(body, here/'wanderer.png')
if '--preview' in sys.argv or '--weapons-preview' in sys.argv:
    from weapons import preview
    preview(rifle, shotgun, here)
