"""Writes src/client/ModelData.luau from the sizes Blender exported. Run after the build scripts."""

import json
from pathlib import Path

ART = Path(__file__).resolve().parent
rows = {}


def add(name, mesh):
    rows[name] = {
        "size": mesh["size"],
        "centre": mesh.get("centre") or mesh.get("center"),
        "pivot": mesh.get("hipPivot"),
        "muzzle": mesh.get("muzzle"),
    }


for character in json.loads((ART / "characters/characters.json").read_text()).values():
    for name, mesh in character["meshes"].items():
        add(name, mesh)
for name, mesh in json.loads((ART / "props/props.json").read_text()).items():
    add(name, mesh)

lines = [
    "--!strict",
    "-- Written by art/make_model_data.py. Sizes and positions of the Blender models, in studs.",
    "",
    "export type Entry = { size: Vector3, centre: Vector3, pivot: Vector3, muzzle: Vector3 }",
    "",
    "local ModelData: { [string]: Entry } = {",
]
for name, row in rows.items():
    fields = ", ".join(
        f"{key} = Vector3.new({', '.join(f'{number:g}' for number in value or [0, 0, 0])})" for key, value in row.items()
    )
    lines.append(f"\t{name} = {{ {fields} }},")
lines += ["}", "", "return ModelData", ""]
(ART.parent / "src/client/ModelData.luau").write_text("\n".join(lines))
