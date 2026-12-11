"""Build the lobby props with Blender's background mode and --python."""

import sys
from pathlib import Path

DIRECTORY = Path(__file__).resolve().parent
sys.path.insert(0, str(DIRECTORY.parents[1] / "tools" / "blender"))

import palette
import shapes
from shapes import box, cylinder, empty, material, torus, tube


def build_phone():
    shell = palette.oxblood()
    handset = palette.bakelite()
    dark = palette.black_slot()
    nickel = palette.aluminium()
    box("Base", (0.39, 0.084, 0.29), shell, rest_on_base=True, bevel=0.012)
    box("Bottom", (0.37, 0.015, 0.27), handset, (0, 0.009, 0), bevel=0.006)
    box("DialPlate", (0.26, 0.012, 0.135), handset, (0, 0.086, 0.05), bevel=0.006)
    cylinder("Dial", 0.060, 0.014, nickel, (-0.044, 0.095, 0.055), bevel=0.002)
    torus("DialRim", 0.052, 0.005, dark, (-0.044, 0.102, 0.055))
    cylinder("DialCentre", 0.026, 0.004, palette.paper(), (-0.044, 0.104, 0.055))
    cylinder("LampBezel", 0.019, 0.008, nickel, (0.094, 0.095, 0.060), bevel=0.002)
    cylinder("LineLamp", 0.014, 0.009, palette.signal_red(), (0.094, 0.100, 0.060), bevel=0.003)

    receiver = empty("Receiver", (0, 0.12, -0.065))
    box("Grip", (0.30, 0.036, 0.047), handset, (0, 0.022, 0), parent=receiver, bevel=0.009)
    for side in (-1, 1):
        box("Cradle", (0.059, 0.035, 0.080), shell, (side * 0.127, 0.095, -0.065), bevel=0.006)
        cylinder("ReceiverCup", 0.048, 0.045, handset, (side * 0.132, 0.013, 0),
                 parent=receiver, bevel=0.009)
    tube("Cord", [(-0.16, 0.123, -0.065), (-0.23, 0.09, -0.10), (-0.24, 0.025, -0.14),
                  (-0.19, 0.012, -0.19), (-0.12, 0.018, -0.18), (-0.11, 0.03, -0.14)],
         0.008, handset)


def build_chips():
    brass = material("ChipBrass", (0.54, 0.32, 0.075), roughness=0.46, metallic=0.44)
    oxide = material("ChipOxide", (0.22, 0.12, 0.045), roughness=0.74)
    for stack, (x, z, count) in enumerate([(-0.042, 0.004, 4), (0.049, -0.013, 3), (0.020, 0.072, 1)]):
        for layer in range(count):
            y = 0.004 + layer * 0.009
            name = f"Chip{stack}_{layer}"
            cylinder(name, 0.037, 0.008, brass, (x, y, z), sides=16, bevel=0.001)
            torus(f"{name}Ring", 0.027, 0.002, oxide, (x, y + 0.004, z), ring_sides=16)
            box(f"{name}Stamp", (0.022, 0.001, 0.005), oxide, (x, y + 0.004, z))


for name, build in {"line_phone": build_phone, "payout_chips": build_chips}.items():
    shapes.new_scene()
    build()
    shapes.export(str(DIRECTORY / f"{name}.glb"))
