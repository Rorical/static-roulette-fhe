"""The desk and the fixed equipment on it.

Origins sit on the surface the model rests on, and the side facing +Z is
the side that faces its owner. Empties mark points the game reads or turns.
"""

import math

import palette
from shapes import arc, box, cylinder, empty, lathe, material, sphere, torus, tube

# The tape lying in the deck's well, and the cells of the tape tray. The game
# reads these from the exported empties.
DECK_TAPE_SLOT = (0.04, 0.083, -0.035)
TRAY_COLUMNS = 4
TRAY_ROWS = 2
TRAY_CELL = (0.135, 0.09)
TRAY_DIVIDER = 0.008


def build_desk():
    box("Top", (2.3, 0.05, 1.6), palette.walnut(), position=(0, -0.029, 0), bevel=0.006)
    # Items rest on the felt, so its upper face is the game's y = 0.
    box("Mat", (1.7, 0.004, 1.15), palette.felt(), position=(0, -0.002, 0))
    box("FrontEdge", (2.3, 0.014, 0.012), palette.aluminium(), position=(0, -0.026, 0.806))
    for side in (-1, 1):
        box(f"Pedestal{'Left' if side < 0 else 'Right'}", (0.5, 0.7, 1.4), palette.green_enamel(),
            position=(side * 0.8, -0.054 - 0.35, 0), bevel=0.01)
    box("ModestyPanel", (1.1, 0.4, 0.02), palette.green_enamel(), position=(0, -0.3, -0.6))


def build_tape_deck():
    box("Body", (0.4, 0.075, 0.28), palette.cream_enamel(), rest_on_base=True, bevel=0.008)
    box("Plate", (0.38, 0.006, 0.26), palette.aluminium(), position=(0, 0.075, 0), rest_on_base=True, bevel=0.002)
    slot_x, slot_y, slot_z = DECK_TAPE_SLOT
    box("Well", (0.135, 0.002, 0.09), palette.black_slot(), position=(slot_x, 0.081, slot_z), rest_on_base=True)
    empty("TapeSlot", DECK_TAPE_SLOT)

    hinge = empty("LidHinge", (slot_x, 0.084, slot_z - 0.05))
    box("Lid", (0.145, 0.005, 0.1), palette.smoked_glass(), position=(0, 0.02, 0.05), parent=hinge, bevel=0.002)
    for side in (-1, 1):
        box(f"LidRail{side}", (0.006, 0.02, 0.1), palette.aluminium(), position=(side * 0.0725, 0.01, 0.05), parent=hinge)

    box("Grille", (0.13, 0.002, 0.09), palette.black_slot(), position=(-0.11, 0.081, slot_z), rest_on_base=True)
    for bar in range(7):
        box(f"GrilleBar{bar}", (0.122, 0.003, 0.004), palette.aluminium(),
            position=(-0.11, 0.0825, slot_z - 0.039 + bar * 0.013), rest_on_base=True)

    key_names = ["KeyRecord", "KeyRewind", "KeyPlay", "KeyForward", "KeyStop", "KeyEject"]
    for index, key_name in enumerate(key_names):
        key = empty(key_name, (-0.115 + index * 0.046, 0.072, 0.1075))
        surface = palette.signal_red() if key_name == "KeyRecord" else palette.bakelite()
        if key_name == "KeyEject":
            surface = palette.aluminium()
        box(f"{key_name}Cap", (0.042, 0.02, 0.075), surface, parent=key, rest_on_base=True, bevel=0.003)

    sphere("PowerLamp", 0.006, palette.amber_glow(), position=(-0.165, 0.084, 0.04))
    for index in range(2):
        cylinder(f"Knob{index}", 0.011, 0.014, palette.bakelite(), position=(-0.125 + index * 0.04, 0.081, 0.04),
                 rest_on_base=True, sides=12)


def build_cassette():
    """Lying flat, label up. Its label, reels and window are separate so the
    game can recolour the label and spin the reels."""
    box("Shell", (0.12, 0.016, 0.076), palette.dark_plastic(), rest_on_base=True, bevel=0.002)
    box("Label", (0.106, 0.0006, 0.05), material("CassetteLabel", (0.8, 0.78, 0.72), roughness=0.8),
        position=(0, 0.016, -0.008), rest_on_base=True)
    box("Window", (0.054, 0.0006, 0.018), palette.smoked_glass(), position=(0, 0.0167, -0.006), rest_on_base=True)
    for side, reel_name in ((-1, "ReelLeft"), (1, "ReelRight")):
        reel = empty(reel_name, (side * 0.0215, 0.0174, -0.006))
        cylinder(f"{reel_name}Hub", 0.0075, 0.0008, palette.paper(), parent=reel, sides=12)
        for tooth in range(3):
            angle = math.tau * tooth / 3
            box(f"{reel_name}Tooth{tooth}", (0.0025, 0.0009, 0.004), palette.black_slot(),
                position=(math.sin(angle) * 0.0035, 0.0002, math.cos(angle) * 0.0035), rotation=(0, math.degrees(angle), 0),
                parent=reel)
    box("TapeEdge", (0.06, 0.009, 0.001), palette.tape_brown(), position=(0, 0.0035, 0.0382), rest_on_base=True)
    for x, z in ((-0.054, -0.032), (0.054, -0.032), (-0.054, 0.032), (0.054, 0.032), (0, 0.03)):
        cylinder(f"Screw{x}{z}", 0.0018, 0.0006, palette.chrome(), position=(x, 0.016, z), rest_on_base=True, sides=8)


def build_tape_tray():
    """A tray of cells the round's tapes lie in, in play order."""
    pitch_x = TRAY_CELL[0] + TRAY_DIVIDER
    pitch_z = TRAY_CELL[1] + TRAY_DIVIDER
    width = TRAY_COLUMNS * pitch_x + TRAY_DIVIDER
    depth = TRAY_ROWS * pitch_z + TRAY_DIVIDER
    box("Base", (width, 0.012, depth), palette.walnut(), rest_on_base=True, bevel=0.002)
    for column in range(TRAY_COLUMNS + 1):
        box(f"DividerX{column}", (TRAY_DIVIDER, 0.018, depth), palette.walnut(),
            position=(-width / 2 + TRAY_DIVIDER / 2 + column * pitch_x, 0.012, 0), rest_on_base=True)
    for row in range(TRAY_ROWS + 1):
        box(f"DividerZ{row}", (width, 0.018, TRAY_DIVIDER), palette.walnut(),
            position=(0, 0.012, -depth / 2 + TRAY_DIVIDER / 2 + row * pitch_z), rest_on_base=True)
    # Cell 0 is the front cell nearest the deck: the front row fills first,
    # starting from the left.
    for row in range(TRAY_ROWS):
        for column in range(TRAY_COLUMNS):
            x = -width / 2 + TRAY_DIVIDER + TRAY_CELL[0] / 2 + column * pitch_x
            z = depth / 2 - TRAY_DIVIDER - TRAY_CELL[1] / 2 - row * pitch_z
            empty(f"Cell{row * TRAY_COLUMNS + column}", (x, 0.012, z))


def build_sanity_meter():
    """A panel meter. The needle points straight up at rotation 0 and the
    game turns `NeedlePivot` about Z; the ticks match its scale."""
    box("Housing", (0.24, 0.17, 0.09), palette.bakelite(), rest_on_base=True, bevel=0.008)
    face_material = material("MeterFace", (0.75, 0.66, 0.45), roughness=0.7,
                             emission=(0.75, 0.6, 0.35), emission_strength=0.6)
    box("Face", (0.2, 0.12, 0.004), face_material, position=(0, 0.095, 0.045))
    for side in (-1, 1):
        box(f"BezelSide{side}", (0.008, 0.13, 0.006), palette.aluminium(), position=(side * 0.104, 0.095, 0.047))
        box(f"BezelEdge{side}", (0.216, 0.008, 0.006), palette.aluminium(), position=(0, 0.095 + side * 0.064, 0.047))

    pivot_position = (0, 0.045, 0.049)
    # One tick per sanity point and one between each; the overload zone is red.
    for half_step in range(11):
        sanity = half_step / 2
        angle = math.radians(55.0 - 110.0 * sanity / 5)
        is_major = half_step % 2 == 0
        length = 0.02 if is_major else 0.01
        radius = 0.085 + length / 2
        surface = palette.signal_red() if sanity <= 2 else palette.bakelite()
        box(f"Tick{half_step}", (0.004 if is_major else 0.0025, length, 0.001), surface,
            position=(pivot_position[0] - math.sin(angle) * radius, pivot_position[1] + math.cos(angle) * radius, 0.0475),
            rotation=(0, 0, math.degrees(angle)))
    box("RedBand", (0.05, 0.004, 0.001), palette.signal_red(), position=(-0.055, 0.115, 0.0475), rotation=(0, 0, 38))

    needle_pivot = empty("NeedlePivot", pivot_position)
    box("Needle", (0.003, 0.095, 0.001), palette.bakelite(), position=(0, 0.0475, 0), parent=needle_pivot)
    cylinder("NeedleHub", 0.008, 0.004, palette.bakelite(), parent=needle_pivot, axis="z", sides=12)
    box("Glass", (0.2, 0.12, 0.002), palette.clear_glass(), position=(0, 0.095, 0.052))
    box("NamePlate", (0.1, 0.014, 0.002), palette.aluminium(), position=(0, 0.02, 0.046))

    cylinder("LampBezel", 0.014, 0.008, palette.chrome(), position=(0, 0.17, 0.02), rest_on_base=True, sides=12)
    sphere("TurnLamp", 0.012, material("TurnLampGlass", (0.3, 0.12, 0.02), roughness=0.2),
           position=(0, 0.178, 0.02), scale=(1, 0.8, 1))


def build_horn_speaker():
    """A public-address horn on a turntable. The horn faces +Z at rest and
    the game turns `Swivel` about Y to aim it."""
    lathe("Base", [(0, 0), (0.09, 0), (0.09, 0.012), (0.07, 0.025), (0.03, 0.03), (0, 0.03)], palette.grey_enamel())
    swivel = empty("Swivel", (0, 0.03, 0))
    cylinder("Post", 0.012, 0.08, palette.grey_enamel(), parent=swivel, rest_on_base=True, sides=12)
    tube("Yoke", arc((0, 0.14, 0), 0.075, 180, 360, 12), 0.008, palette.grey_enamel(), parent=swivel)
    cylinder("Driver", 0.045, 0.09, palette.grey_enamel(), position=(0, 0.14, -0.06), parent=swivel, axis="z", bevel=0.006)
    flare = [(0.028, 0.0), (0.033, 0.05), (0.044, 0.1), (0.066, 0.15), (0.105, 0.19), (0.11, 0.196),
             (0.1, 0.19), (0.062, 0.15), (0.038, 0.1), (0.027, 0.05), (0.02, 0.0)]
    lathe("Horn", flare, palette.cream_enamel(), position=(0, 0.14, -0.015), parent=swivel, axis="z", sides=28,
          closed_loop=True)
    cylinder("Throat", 0.021, 0.002, palette.black_slot(), position=(0, 0.14, -0.014), parent=swivel, axis="z")
    sphere("AmpLamp", 0.013, material("AmpLampGlass", (0.3, 0.05, 0.02), roughness=0.2),
           position=(0, 0.19, -0.07), parent=swivel)


def build_headphones():
    """Standing on their cups, band up."""
    for side in (-1, 1):
        cylinder(f"Cup{side}", 0.045, 0.035, palette.bakelite(), position=(side * 0.085, 0.05, 0), axis="x", bevel=0.006)
        torus(f"Cushion{side}", 0.031, 0.012, palette.leather(), position=(side * 0.062, 0.05, 0), axis="x")
        cylinder(f"Grille{side}", 0.03, 0.002, palette.aluminium(), position=(side * 0.1035, 0.05, 0), axis="x")
        tube(f"Fork{side}", [(side * 0.085, 0.09, 0), (side * 0.087, 0.105, 0)], 0.004, palette.chrome())
    tube("Band", arc((0, 0.105, 0), 0.087, 0, 180, 16), 0.0035, palette.chrome())
    tube("Padding", arc((0, 0.105, 0), 0.093, 35, 145, 10), 0.008, palette.leather())
    tube("Cable", [(-0.09, 0.02, -0.03), (-0.13, 0.008, -0.08), (-0.1, 0.006, -0.15), (0.0, 0.006, -0.17),
                   (0.12, 0.006, -0.2)], 0.004, palette.rubber())


def build_desk_lamp():
    """An architect's lamp. It reaches toward +X+Z from its base; the game
    hangs its light on `LightAnchor`, inside the shade."""
    lathe("Base", [(0, 0), (0.085, 0), (0.085, 0.015), (0.06, 0.03), (0.02, 0.035), (0, 0.035)], palette.bakelite())
    elbow = (0.08, 0.43, 0.08)
    head = (0.36, 0.52, 0.36)
    for offset in (-0.012, 0.012):
        tube(f"LowerArm{offset}", [(offset, 0.035, -offset), (elbow[0] + offset, elbow[1], elbow[2] - offset)],
             0.005, palette.chrome())
        tube(f"UpperArm{offset}", [(elbow[0] + offset, elbow[1], elbow[2] - offset), (head[0] + offset, head[1], head[2] - offset)],
             0.005, palette.chrome())
    cylinder("Elbow", 0.016, 0.04, palette.bakelite(), position=elbow, rotation=(0, 45, 0), axis="x", sides=12)
    tube("Spring", [(0.0, 0.08, 0.0), (0.06, 0.32, 0.06)], 0.008, palette.chrome(), sides=6)
    shade = [(0, 0.06), (0.03, 0.06), (0.04, 0.045), (0.09, -0.04), (0.095, -0.05), (0.085, -0.045), (0.035, 0.04), (0, 0.045)]
    # Tilted only slightly off vertical, so from the player's chair the shade
    # hides the bulb.
    lathe("Shade", shade, palette.cream_enamel(), position=head, rotation=(0, -45, 14))
    sphere("Bulb", 0.03, palette.lamp_bulb(), position=(head[0] + 0.001, head[1] - 0.005, head[2] + 0.001))
    empty("LightAnchor", (head[0] + 0.007, head[1] - 0.039, head[2] + 0.007))


BUILDERS = {
    "desk": build_desk,
    "tape_deck": build_tape_deck,
    "cassette": build_cassette,
    "tape_tray": build_tape_tray,
    "sanity_meter": build_sanity_meter,
    "horn_speaker": build_horn_speaker,
    "headphones": build_headphones,
    "desk_lamp": build_desk_lamp,
}
