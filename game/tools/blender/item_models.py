"""The eight items. Each fits a slot about 0.16 m across, rests on its base
and faces its owner along +Z. Parts the game animates are separate nodes."""

import math

import palette
from shapes import arc, box, cylinder, empty, lathe, material, sphere, torus, tube


def build_oscilloscope():
    box("Body", (0.13, 0.1, 0.15), palette.cream_enamel(), rest_on_base=True, bevel=0.006)
    box("Bezel", (0.118, 0.086, 0.006), palette.bakelite(), position=(0, 0.05, 0.075), bevel=0.002)
    # The game draws the trace on this part, so it has a material of its own.
    screen = material("ScopeScreen", (0.02, 0.05, 0.03), roughness=0.15,
                      emission=(0.05, 0.25, 0.1), emission_strength=0.4)
    box("Screen", (0.072, 0.058, 0.003), screen, position=(-0.014, 0.052, 0.0785))
    for index in range(3):
        cylinder(f"Knob{index}", 0.0065, 0.008, palette.bakelite(), position=(0.04, 0.028 + index * 0.022, 0.082),
                 axis="z", sides=10)
    for slot in range(5):
        box(f"Vent{slot}", (0.07, 0.002, 0.005), palette.black_slot(), position=(0, 0.1, -0.05 + slot * 0.014))
    tube("Handle", arc((0, 0.1, 0), 0.05, 0, 180, 10, plane="xy"), 0.004, palette.chrome())


def build_monitor_log():
    """A ledger. Its top cover swings open about `CoverHinge`, on the spine."""
    box("BackCover", (0.15, 0.003, 0.19), palette.oxblood(), rest_on_base=True, bevel=0.001)
    box("Pages", (0.142, 0.022, 0.184), palette.paper(), position=(0.002, 0.003, 0), rest_on_base=True)
    box("Spine", (0.01, 0.028, 0.19), palette.oxblood(), position=(-0.073, 0, 0), rest_on_base=True, bevel=0.002)
    hinge = empty("CoverHinge", (-0.073, 0.025, 0))
    box("FrontCover", (0.15, 0.003, 0.19), palette.oxblood(), position=(0.075, 0, 0), parent=hinge,
        rest_on_base=True, bevel=0.001)
    box("Sticker", (0.07, 0.0008, 0.04), palette.paper(), position=(0.08, 0.003, -0.04), parent=hinge,
        rest_on_base=True)
    pencil = empty("Pencil", (0.0, 0.032, 0.04), rotation=(0, 18, 0))
    cylinder("PencilBody", 0.0045, 0.14, palette.hazard_yellow(), parent=pencil, axis="x", sides=6)
    cylinder("PencilTip", 0.0045, 0.018, material("Wood", (0.35, 0.22, 0.1), roughness=0.8), position=(0.079, 0, 0),
             parent=pencil, axis="x", sides=6, end_radius=0.0008)


def build_degausser():
    """A bulk tape eraser: a heavy coil with a handle."""
    body = [(0, 0), (0.064, 0), (0.068, 0.005), (0.068, 0.04), (0.062, 0.048), (0, 0.048)]
    lathe("Body", body, palette.navy_enamel(), sides=28)
    torus("Rim", 0.055, 0.004, palette.chrome(), position=(0, 0.048, 0))
    cylinder("Label", 0.04, 0.001, palette.paper(), position=(0, 0.048, 0), rest_on_base=True)
    tube("Handle", [(-0.045, 0.048, 0), (-0.04, 0.085, 0), (0.0, 0.1, 0), (0.04, 0.085, 0), (0.045, 0.048, 0)],
         0.009, palette.bakelite())
    cylinder("Button", 0.008, 0.008, palette.signal_red(), position=(0, 0.107, 0), sides=12)
    tube("Cord", [(0.0, 0.01, -0.066), (0.0, 0.006, -0.1), (0.05, 0.006, -0.12)], 0.004, palette.rubber())


def build_overwrite_head():
    """A recording head on a block, with a record key and its lamp."""
    box("Block", (0.12, 0.04, 0.09), palette.aluminium(), rest_on_base=True, bevel=0.004)
    box("HeadMount", (0.04, 0.012, 0.03), palette.bakelite(), position=(0, 0.04, 0.02), rest_on_base=True)
    box("Head", (0.03, 0.03, 0.02), palette.chrome(), position=(0, 0.052, 0.022), rest_on_base=True, bevel=0.006)
    box("HeadGap", (0.0015, 0.024, 0.001), palette.black_slot(), position=(0, 0.055, 0.0325), rest_on_base=True)
    for side in (-1, 1):
        cylinder(f"Guide{side}", 0.0045, 0.03, palette.chrome(), position=(side * 0.032, 0.04, 0.025),
                 rest_on_base=True, sides=10)
    cylinder("RecordKey", 0.011, 0.012, palette.signal_red(), position=(-0.035, 0.04, -0.022), rest_on_base=True,
             sides=14, bevel=0.002)
    sphere("RecordLamp", 0.006, material("RecordLampGlass", (0.3, 0.02, 0.02), roughness=0.2),
           position=(0.035, 0.042, -0.022))
    tube("Cable", [(0.06, 0.015, -0.03), (0.09, 0.008, -0.05), (0.1, 0.006, -0.09)], 0.004, palette.rubber())


def build_jammer():
    """A transmitter box with two telescopic aerials."""
    box("Body", (0.11, 0.07, 0.09), palette.bakelite(), rest_on_base=True, bevel=0.005)
    box("Stripe", (0.112, 0.012, 0.092), palette.hazard_yellow(), position=(0, 0.052, 0), rest_on_base=True)
    for slot in range(4):
        box(f"Grille{slot}", (0.05, 0.003, 0.002), palette.black_slot(), position=(-0.02, 0.018 + slot * 0.008, 0.0455))
    cylinder("Toggle", 0.004, 0.018, palette.chrome(), position=(0.03, 0.03, 0.05), rotation=(30, 0, 0), axis="z")
    sphere("Lamp", 0.006, material("JammerLampGlass", (0.3, 0.15, 0.02), roughness=0.2), position=(0.03, 0.055, 0.046))
    for side in (-1, 1):
        root = (side * 0.04, 0.07, -0.025)
        tip = (side * 0.1, 0.25, -0.05)
        tube(f"Aerial{side}", [root, tip], 0.0035, palette.chrome(), end_radius=0.0015)
        sphere(f"AerialTip{side}", 0.005, palette.chrome(), position=tip)


def build_grapple_hook():
    """A grapnel standing on its coil of rope."""
    for loop in range(3):
        torus(f"Coil{loop}", 0.052 - loop * 0.004, 0.009, palette.rope(), position=(0.004 * loop, 0.009 + loop * 0.016, 0))
    tube("Shank", [(0, 0.07, 0), (0, 0.22, 0)], 0.006, palette.iron())
    torus("Eye", 0.014, 0.004, palette.iron(), position=(0, 0.236, 0), axis="z")
    for prong in range(3):
        heading = math.tau * prong / 3 + math.pi / 6
        direction = (math.sin(heading), 0.0, math.cos(heading))
        center = (direction[0] * 0.04, 0.07, direction[2] * 0.04)
        points = []
        for step in range(13):
            angle = math.radians(180 + 220 * step / 12)
            outward = 0.04 * math.cos(angle)
            points.append((center[0] + direction[0] * outward, center[1] + 0.04 * math.sin(angle),
                           center[2] + direction[2] * outward))
        tube(f"Prong{prong}", points, 0.006, palette.iron(), end_radius=0.0015)
    tube("RopeEnd", [(0, 0.236, 0.014), (0.03, 0.2, 0.03), (0.05, 0.1, 0.035), (0.05, 0.05, 0.03)], 0.006,
         palette.rope())


def build_amp_knob():
    """A big gain knob on a dial plate. `KnobPivot` at rotation 0 points the
    index at the bottom of the scale; turning it -270 degrees about Y reaches
    the top."""
    box("Plate", (0.12, 0.008, 0.12), palette.aluminium(), rest_on_base=True, bevel=0.003)
    for step in range(11):
        angle = math.radians(-135 + 27 * step)
        direction = (math.sin(angle), 0, -math.cos(angle))
        surface = palette.signal_red() if step >= 8 else palette.bakelite()
        box(f"Tick{step}", (0.003, 0.0008, 0.012), surface,
            position=(direction[0] * 0.05, 0.008, direction[2] * 0.05), rotation=(0, -math.degrees(angle), 0),
            rest_on_base=True)
    pivot = empty("KnobPivot", (0, 0.008, 0))
    cylinder("Skirt", 0.04, 0.006, palette.aluminium(), parent=pivot, rest_on_base=True, sides=24)
    cylinder("Grip", 0.032, 0.04, palette.bakelite(), position=(0, 0.006, 0), parent=pivot, rest_on_base=True,
             sides=10, end_radius=0.029)
    cylinder("Cap", 0.026, 0.003, palette.aluminium(), position=(0, 0.046, 0), parent=pivot, rest_on_base=True)
    index_angle = math.radians(-135)
    box("Index", (0.004, 0.0012, 0.02), palette.paper(), parent=pivot,
        position=(math.sin(index_angle) * 0.013, 0.049, -math.cos(index_angle) * 0.013),
        rotation=(0, -math.degrees(index_angle), 0), rest_on_base=True)


def build_earplugs():
    """An open tin of foam earplugs, its lid propped against it."""
    cylinder("Tin", 0.045, 0.022, palette.aluminium(), rest_on_base=True, bevel=0.002, sides=28)
    cylinder("Inside", 0.041, 0.001, palette.black_slot(), position=(0, 0.0215, 0), rest_on_base=True, sides=28)
    lid = empty("Lid", (0, 0.004, -0.055), rotation=(-68, 0, 0))
    cylinder("LidShell", 0.047, 0.008, palette.aluminium(), parent=lid, rest_on_base=True, sides=28)
    cylinder("LidLabel", 0.032, 0.001, palette.foam_orange(), position=(0, 0.008, 0), parent=lid, rest_on_base=True)
    for index, (x, z, turn) in enumerate(((-0.014, 0.004, 20), (0.016, -0.01, -35))):
        plug = empty(f"Plug{index}", (x, 0.031, z), rotation=(0, turn, 90))
        cylinder(f"PlugFoam{index}", 0.009, 0.02, palette.foam_orange(), parent=plug, sides=12, bevel=0.004)


BUILDERS = {
    "oscilloscope": build_oscilloscope,
    "monitor_log": build_monitor_log,
    "degausser": build_degausser,
    "overwrite_head": build_overwrite_head,
    "jammer": build_jammer,
    "grapple_hook": build_grapple_hook,
    "amp_knob": build_amp_knob,
    "earplugs": build_earplugs,
}
