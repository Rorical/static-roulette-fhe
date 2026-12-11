"""Run with Blender in background mode to rebuild the terminal beside this script."""

from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[1] / "tools" / "blender"))
sys.dont_write_bytecode = True

import palette
from shapes import box, cylinder, export, new_scene


def build_terminal():
    new_scene()
    chassis = palette.green_enamel()
    bezel = palette.bakelite()
    screw = palette.aluminium()
    box("Chassis", (1.35, 1.64, 0.30), chassis, bevel=0.028)
    box("Faceplate", (1.28, 1.59, 0.048), palette.grey_enamel(), (0, 0, 0.153), bevel=0.018)
    box("Bezel", (1.22, 1.56, 0.04), bezel, (0, 0, 0.175), bevel=0.014)
    # The two displays share one viewport. This crossbar covers the unused pixels between them.
    box("Crossbar", (1.23, 0.023, 0.012), chassis, (0, -0.164, 0.198), bevel=0.003)
    for x in (-0.621, 0.621):
        for y in (-0.763, 0.763):
            cylinder("Fastener", 0.009, 0.007, screw, (x, y, 0.18), axis="z", sides=8)
    for y in (-0.52, -0.55, -0.58, -0.61, -0.64):
        box("Vent", (0.017, 0.007, 0.17), bezel, (0.671, y, 0), bevel=0.002)
    export(str(HERE / "terminal.glb"))


build_terminal()
