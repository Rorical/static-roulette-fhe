"""Build the wall archive using the room's Blender primitives and palette."""

import sys
from pathlib import Path

DIRECTORY = Path(__file__).resolve().parent
sys.path.insert(0, str(DIRECTORY.parents[1] / "tools" / "blender"))

import palette  # noqa: E402
from shapes import box, cylinder, empty, export, material, new_scene  # noqa: E402


def build_rack(columns):
    walnut = palette.walnut()
    iron = palette.iron()
    felt = palette.felt()
    brass = material("ArchiveBrass", (0.31, 0.20, 0.075), roughness=0.52, metallic=0.3)
    compact = columns == 3
    width, height = (0.86, 1.34) if compact else (1.10, 1.06)
    rows = 12 // columns
    top = height / 2
    header_y = top - 0.102
    first_bay_y = top - 0.280
    row_pitch = 0.166 if compact else 0.146
    slot_height = 0.146 if compact else 0.124
    last_bay_y = first_bay_y - (rows - 1) * row_pitch
    reader_top, reader_bottom = last_bay_y - 0.093, -top + 0.032
    reader_y = (reader_top + reader_bottom) / 2
    reader_height = reader_top - reader_bottom
    face_width = width - 0.086

    for side in (-1, 1):
        box(f"WallCleat{side}", (0.068, height - 0.16, 0.242), iron,
            (side * width * 0.34, 0, -0.184), bevel=0.004)
        for y in (-top + 0.028, top - 0.028):
            cylinder(f"Mount{side}{y}", 0.008, 0.006, brass, (side * (width / 2 - 0.027), y, 0.043),
                     axis="z", sides=8)
            box(f"ScrewSlot{side}{y}", (0.008, 0.0016, 0.002), palette.black_slot(),
                (side * (width / 2 - 0.027), y, 0.047), rotation=(0, 0, 25))

    box("Cabinet", (width, height, 0.097), walnut, (0, 0, -0.024), bevel=0.009)
    box("Faceplate", (width - 0.042, height - 0.042, 0.020), iron, (0, 0, 0.026), bevel=0.006)
    box("HeaderBezel", (face_width, 0.162, 0.014), brass, (0, header_y, 0.040), bevel=0.004)
    box("Header", (face_width - 0.026, 0.138, 0.007), palette.bakelite(), (0, header_y, 0.049), bevel=0.003)
    box("SignalHousing", (0.152, 0.073, 0.112), iron, (-width * 0.32, top + 0.022, 0.043), bevel=0.004)
    box("SignalLens", (0.115, 0.043, 0.016), palette.signal_red(), (-width * 0.32, top + 0.022, 0.104), bevel=0.003)
    box("ReaderBezel", (face_width, reader_height, 0.025), brass, (0, reader_y, 0.043), bevel=0.006)
    box("ReaderGlass", (face_width - 0.035, reader_height - 0.028, 0.009), felt,
        (0, reader_y, 0.057), bevel=0.006)
    bay_height = first_bay_y - last_bay_y + slot_height + 0.019
    box("BayLiner", (face_width, bay_height, 0.012), palette.black_slot(),
        (0, (first_bay_y + last_bay_y) / 2, 0.040), bevel=0.003)

    column_pitch = (face_width - 0.014) / columns
    for row in range(rows):
        y = first_bay_y - row * row_pitch
        rail_y = y - slot_height / 2 - 0.004
        box(f"Rail{row}", (face_width, 0.014, 0.055), brass, (0, rail_y, 0.062), bevel=0.002)
        for column in range(columns):
            slot = row * columns + column + 1
            x = (column - (columns - 1) / 2) * column_pitch
            box(f"Bay{slot}", (column_pitch - 0.013, slot_height, 0.012), palette.bakelite(),
                (x, y, 0.048), bevel=0.002)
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
    for name, columns in (("archive_rack", 4), ("archive_rack_compact", 3)):
        new_scene()
        build_rack(columns)
        export(str(DIRECTORY / f"{name}.glb"))
    new_scene()
    build_tape()
    export(str(DIRECTORY / "archive_tape.glb"))
