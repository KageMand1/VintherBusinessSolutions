"""Puts every model the game uses into art/red_rush_models.glb, so one import into Studio is enough.

Run with Blender's Python: python art/combine.py
"""

from pathlib import Path

import bpy

ART = Path(__file__).resolve().parent
FILES = sorted((ART / "characters").glob("*.glb"))
FILES += [ART / f"props/gun{tier}.glb" for tier in range(1, 7)] + [ART / "props/crate.glb"]

bpy.ops.wm.read_factory_settings(use_empty=True)
for file in FILES:
    bpy.ops.import_scene.gltf(filepath=str(file))
for item in list(bpy.data.objects):
    if item.type != "MESH":
        bpy.data.objects.remove(item)
bpy.ops.export_scene.gltf(filepath=str(ART / "red_rush_models.glb"), export_format="GLB")
print(sorted(item.name for item in bpy.data.objects))
