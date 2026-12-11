"""Build the wall archive using the room's Blender primitives and palette."""

import sys
from pathlib import Path

DIRECTORY = Path(__file__).resolve().parent
sys.path.insert(0, str(DIRECTORY.parents[1] / "tools" / "blender"))

import palette  # noqa: E402
from shapes import box, cylinder, empty, export, material, new_scene  # noqa: E402


def build_rack():
    walnut = palette.walnut()
    iron = palette.iron()
    felt = palette.felt()
    black = palette.black_slot()
    brass = material("ArchiveBrass", (0.31, 0.20, 0.075), roughness=0.52, metallic=0.3)

    for side in (-1, 1):
        box(f"WallCleat{side}", (0.068, 0.76, 0.242), iron, (side * 0.37, -0.060, -0.184),
            bevel=0.004)
    box("Cabinet", (1.10, 0.92, 0.097), walnut, (0, -0.06, -0.024), bevel=0.009)
    box("Faceplate", (1.058, 0.878, 0.020), iron, (0, -0.06, 0.026), bevel=0.006)
    box("Header", (1.014, 0.102, 0.014), brass, (0, 0.311, 0.040), bevel=0.004)
    box("SignalHousing", (0.106, 0.062, 0.065), iron, (-0.38, 0.420, 0.019), bevel=0.004)
    box("SignalLens", (0.071, 0.028, 0.008), palette.signal_red(), (-0.38, 0.420, 0.054), bevel=0.003)
    box("CounterGlass", (0.151, 0.063, 0.005), black, (0.306, 0.311, 0.049), bevel=0.002)
    box("ReaderBezel", (1.014, 0.308, 0.025), brass, (0, -0.330, 0.043), bevel=0.006)
    box("ReaderGlass", (0.980, 0.277, 0.009), felt, (0, -0.330, 0.057), bevel=0.006)
    box("BayLiner", (1.014, 0.422, 0.012), black, (0, 0.043, 0.040), bevel=0.003)

    for side in (-1, 1):
        for height in (-0.493, 0.373):
            cylinder(f"Mount{side}{height}", 0.008, 0.006, brass, (side * 0.523, height, 0.042),
                     axis="z", sides=8)
            box(f"ScrewSlot{side}{height}", (0.008, 0.0016, 0.002), black,
                (side * 0.523, height, 0.046), rotation=(0, 0, 25))

    for row in range(3):
        y = 0.184 - row * 0.140
        box(f"Rail{row}", (1.014, 0.014, 0.055), brass, (0, y - 0.066, 0.062), bevel=0.002)
        for column in range(4):
            slot = row * 4 + column + 1
            x = (column - 1.5) * 0.25
            box(f"Bay{slot}", (0.237, 0.124, 0.012), palette.bakelite(), (x, y, 0.048), bevel=0.002)
            if slot <= 11:
                empty(f"Slot{slot}", (x, y, 0.058))
            else:
                for vent in range(6):
                    box(f"Vent{vent}", (0.142, 0.004, 0.004), iron, (x, y + 0.037 - vent * 0.015, 0.058))


def build_tape():
    shell = palette.dark_plastic()
    black = palette.black_slot()
    paper = palette.paper()

    box("Shell", (0.221, 0.113, 0.033), shell, (0, 0, 0.013), bevel=0.004)
    box("Paper", (0.203, 0.075, 0.003), paper, (0, 0.016, 0.031), bevel=0.001)
    box("Stripe", (0.203, 0.004, 0.003), palette.cream_enamel(), (0, 0.051, 0.033))
    box("Window", (0.100, 0.022, 0.004), black, (0, -0.034, 0.033), bevel=0.004)
    for side in (-1, 1):
        cylinder(f"Reel{side}", 0.010, 0.002, paper, (side * 0.034, -0.034, 0.036), axis="z", sides=12)
        cylinder(f"Hub{side}", 0.004, 0.002, black, (side * 0.034, -0.034, 0.038), axis="z", sides=6)
        cylinder(f"Screw{side}", 0.0027, 0.002, palette.iron(), (side * 0.102, -0.047, 0.030),
                 axis="z", sides=8)
    box("TapeLip", (0.094, 0.009, 0.007), palette.bakelite(), (0, -0.049, 0.033), bevel=0.001)
    box("Lamp", (0.012, 0.010, 0.004), palette.signal_red(), (0.078, -0.034, 0.033), bevel=0.001)


if __name__ == "__main__":
    for name, build in (("archive_rack", build_rack), ("archive_tape", build_tape)):
        new_scene()
        build()
        export(str(DIRECTORY / f"{name}.glb"))
