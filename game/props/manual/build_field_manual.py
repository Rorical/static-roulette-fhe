"""Blender entry point for regenerating field_manual.glb."""
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[1] / "tools" / "blender"))

import shapes  # noqa: E402

shapes.new_scene()
cover = shapes.material("OxbloodCanvas", (0.23, 0.065, 0.036), roughness=0.94)
pages = shapes.material("ManilaPaper", (0.68, 0.54, 0.33), roughness=0.91)
spine = shapes.material("SpineTape", (0.075, 0.045, 0.032), roughness=0.86)
ink = shapes.material("StampInk", (0.38, 0.11, 0.055), roughness=0.83)
shapes.box("Back", (0.30, 0.008, 0.23), cover, (0, 0.004, 0), bevel=0.003)
shapes.box("Folio", (0.286, 0.019, 0.217), pages, (-0.002, 0.016, 0), bevel=0.002)
shapes.box("Front", (0.30, 0.008, 0.23), cover, (0, 0.029, 0), bevel=0.003)
shapes.box("Spine", (0.020, 0.033, 0.23), spine, (-0.139, 0.017, 0), bevel=0.004)
shapes.box("Label", (0.158, 0.001, 0.079), pages, (0.013, 0.033, -0.038), bevel=0.001)
for x in (-0.022, 0.013, 0.048):
    shapes.box("Stamp", (0.021, 0.001, 0.007), ink, (x, 0.034, 0.068))
shapes.export(str(HERE / "field_manual.glb"))
