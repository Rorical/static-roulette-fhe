"""Build the wall counter and cutoff housing with Blender's background Python."""

import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "tools" / "blender"))

import palette
from shapes import box, cylinder, empty, export, new_scene, tube


def build_counter():
    case = palette.green_enamel()
    hardware = palette.aluminium()
    box("Casting", (0.72, 0.258, 0.135), case, bevel=0.014)
    box("Faceplate", (0.684, 0.217, 0.015), hardware, position=(0, 0, 0.074), bevel=0.009)
    box("ScreenBezel", (0.595, 0.185, 0.017), palette.bakelite(), position=(0, 0, 0.085), bevel=0.009)
    box("Screen", (0.544, 0.145, 0.006), palette.black_slot(), position=(0, 0, 0.095), bevel=0.006)
    for side in (-1, 1):
        for height in (-0.069, 0.069):
            cylinder(f"CaseScrew{side}_{height}", 0.011, 0.01, palette.chrome(),
                     axis="z", position=(side * 0.327, height, 0.081), sides=8)
    tube("Conduit", [(0.33, -0.07, -0.03), (0.42, -0.07, -0.035), (0.45, -0.10, -0.045),
                     (0.45, -0.50, -0.045)], 0.014, palette.rubber(), sides=8)


def build_cutoff():
    body = palette.green_enamel()
    hardware = palette.aluminium()
    box("Casting", (0.31, 0.092, 0.173), body, position=(0, 0.048, 0), bevel=0.013)
    box("Faceplate", (0.285, 0.010, 0.15), hardware, position=(0, 0.094, 0), bevel=0.006)
    box("Legend", (0.238, 0.007, 0.050), palette.bakelite(), position=(0, 0.102, 0.052),
        rotation=(39, 0, 0), bevel=0.003)
    cylinder("Collar", 0.060, 0.018, palette.bakelite(), position=(0, 0.103, -0.027), bevel=0.003)
    plunger = empty("Plunger", position=(0, 0.116, -0.027))
    cylinder("ButtonCap", 0.045, 0.026, body, position=(0, 0.009, 0), bevel=0.005, parent=plunger)
    for side in (-1, 1):
        cylinder(f"Screw{side}", 0.009, 0.008, palette.chrome(), position=(side * 0.124, 0.102, -0.050), sides=8)
    tube("Lead", [(0.16, 0.035, 0.025), (0.185, 0.018, 0.025), (0.225, 0.005, 0.027),
                  (0.36, 0.005, 0.061), (0.47, 0.005, 0.072), (0.59, -0.08, 0.072)],
         0.007, palette.rubber(), sides=8)


for builder, path in [(build_counter, HERE / "clock_counter.glb"),
                      (build_cutoff, HERE.parent / "desk" / "timeout_switch.glb")]:
    new_scene()
    builder()
    export(str(path))
