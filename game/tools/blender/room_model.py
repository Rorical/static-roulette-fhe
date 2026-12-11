"""The listening room around the desk. Its origin is the middle of the desk
top, which puts the floor at y = -0.76."""

import math
import random

import palette
from shapes import box, cylinder, empty, faces, lathe, material, sphere, torus, tube

FLOOR = -0.76
CEILING = 1.9
HALF_WIDTH = 3.0
HALF_DEPTH = 3.0
FOAM_BOTTOM = 0.15
FOAM_TOP = 1.75
FOAM_CELL = 0.1
FOAM_DEPTH = 0.035
DOOR_CENTER_X = 2.05
DOOR_WIDTH = 0.9
DOOR_HEIGHT = 2.0


def build_room():
    _build_shell()
    _build_door()
    _build_tape_machine()
    _build_rack()
    _build_beacon()
    _build_clock()
    _build_fallen_chair()
    _build_cables()


def _build_shell():
    tile_light = material("TileLight", (0.07, 0.07, 0.065), roughness=0.6)
    tile_dark = material("TileDark", (0.025, 0.027, 0.03), roughness=0.6)
    light_tiles, dark_tiles = [], []
    tile = 0.5
    steps = int(2 * HALF_WIDTH / tile)
    for column in range(steps):
        for row in range(steps):
            x0, z0 = -HALF_WIDTH + column * tile, -HALF_DEPTH + row * tile
            x1, z1 = x0 + tile, z0 + tile
            square = [(x0, FLOOR, z1), (x1, FLOOR, z1), (x1, FLOOR, z0), (x0, FLOOR, z0)]
            (light_tiles if (column + row) % 2 == 0 else dark_tiles).append(square)
    faces("FloorLight", light_tiles, tile_light)
    faces("FloorDark", dark_tiles, tile_dark)

    plaster = material("Plaster", (0.11, 0.115, 0.1), roughness=0.9)
    height = CEILING - FLOOR
    middle = (CEILING + FLOOR) / 2
    box("BackWall", (2 * HALF_WIDTH, height, 0.1), plaster, position=(0, middle, -HALF_DEPTH - 0.05))
    box("FrontWall", (2 * HALF_WIDTH, height, 0.1), plaster, position=(0, middle, HALF_DEPTH + 0.05))
    box("LeftWall", (0.1, height, 2 * HALF_DEPTH), plaster, position=(-HALF_WIDTH - 0.05, middle, 0))
    box("RightWall", (0.1, height, 2 * HALF_DEPTH), plaster, position=(HALF_WIDTH + 0.05, middle, 0))
    box("Ceiling", (2 * HALF_WIDTH, 0.05, 2 * HALF_DEPTH), material("CeilingTiles", (0.06, 0.06, 0.06), roughness=0.95),
        position=(0, CEILING + 0.025, 0))

    wainscot_height = FOAM_BOTTOM - 0.05 - FLOOR
    wainscot_middle = FLOOR + wainscot_height / 2
    box("WainscotBack", (2 * HALF_WIDTH, wainscot_height, 0.03), palette.walnut(), position=(0, wainscot_middle, -HALF_DEPTH + 0.015))
    box("WainscotLeft", (0.03, wainscot_height, 2 * HALF_DEPTH), palette.walnut(), position=(-HALF_WIDTH + 0.015, wainscot_middle, 0))
    box("WainscotRight", (0.03, wainscot_height, 2 * HALF_DEPTH), palette.walnut(), position=(HALF_WIDTH - 0.015, wainscot_middle, 0))

    foam = material("Foam", (0.03, 0.035, 0.045), roughness=1.0)
    door_left = DOOR_CENTER_X - DOOR_WIDTH / 2 - 0.1
    door_right = DOOR_CENTER_X + DOOR_WIDTH / 2 + 0.1
    # The back wall's foam is laid in two runs, either side of the door.
    _foam_runs_back(foam, door_left, door_right)
    faces("FoamLeft", _foam(origin=(-HALF_WIDTH, FOAM_BOTTOM, HALF_DEPTH), along=(0, 0, -1), facing=(1, 0, 0),
                            length=2 * HALF_DEPTH), foam)
    faces("FoamRight", _foam(origin=(HALF_WIDTH, FOAM_BOTTOM, -HALF_DEPTH), along=(0, 0, 1), facing=(-1, 0, 0),
                             length=2 * HALF_DEPTH), foam)

    fixture = empty("CeilingFixture", (0, CEILING - 0.05, -0.4))
    box("FixtureHousing", (1.2, 0.05, 0.18), palette.grey_enamel(), parent=fixture, bevel=0.005)
    cylinder("FixtureTube", 0.016, 1.12, material("DeadTube", (0.3, 0.3, 0.28), roughness=0.3), position=(0, -0.04, 0),
             parent=fixture, axis="x", sides=10)
    for bar in range(7):
        box(f"FixtureCage{bar}", (0.006, 0.006, 0.2), palette.chrome(), position=(-0.54 + bar * 0.18, -0.07, 0), parent=fixture)


def _foam(origin, along, facing, length):
    """Egg-crate foam: a grid of shallow pyramids running `length` along a
    wall from `origin`, between the foam's bottom and top heights."""
    pyramids = []
    columns = int(round(length / FOAM_CELL))
    rows = int(round((FOAM_TOP - FOAM_BOTTOM) / FOAM_CELL))
    for column in range(columns):
        for row in range(rows):
            pyramids.extend(_pyramid(origin, along, facing, column * FOAM_CELL, row * FOAM_CELL))
    return pyramids


def _foam_runs_back(foam, door_left, door_right):
    left_run = door_left + HALF_WIDTH
    right_run = HALF_WIDTH - door_right
    faces("FoamBackLeft", _foam(origin=(-HALF_WIDTH, FOAM_BOTTOM, -HALF_DEPTH), along=(1, 0, 0), facing=(0, 0, 1),
                                length=left_run - left_run % FOAM_CELL), foam)
    faces("FoamBackRight", _foam(origin=(door_right, FOAM_BOTTOM, -HALF_DEPTH), along=(1, 0, 0), facing=(0, 0, 1),
                                 length=right_run - right_run % FOAM_CELL), foam)


def _pyramid(origin, along, facing, offset_along, offset_up):
    def point(u, v, out=0.0):
        return tuple(origin[axis] + along[axis] * u + (v if axis == 1 else 0.0) + facing[axis] * out for axis in range(3))

    u0, u1 = offset_along, offset_along + FOAM_CELL
    v0, v1 = offset_up, offset_up + FOAM_CELL
    base = [point(u0, v0), point(u1, v0), point(u1, v1), point(u0, v1)]
    apex = point((u0 + u1) / 2, (v0 + v1) / 2, FOAM_DEPTH)
    return [[base[index], base[(index + 1) % 4], apex] for index in range(4)]


def _build_door():
    wall = -HALF_DEPTH
    door = empty("Door", (DOOR_CENTER_X, FLOOR, wall))
    green = palette.green_enamel()
    for side in (-1, 1):
        box(f"DoorJamb{side}", (0.06, DOOR_HEIGHT + 0.06, 0.08), palette.grey_enamel(),
            position=(side * (DOOR_WIDTH / 2 + 0.03), (DOOR_HEIGHT + 0.06) / 2, 0.04), parent=door)
    box("DoorHead", (DOOR_WIDTH + 0.12, 0.06, 0.08), palette.grey_enamel(), position=(0, DOOR_HEIGHT + 0.03, 0.04), parent=door)
    box("DoorSlab", (DOOR_WIDTH, DOOR_HEIGHT, 0.04), green, position=(0, DOOR_HEIGHT / 2, 0.02), parent=door, bevel=0.004)
    # A dim cold light in the corridor beyond, seen through wired glass.
    corridor = material("CorridorGlow", (0.25, 0.3, 0.3), roughness=0.3, emission=(0.35, 0.45, 0.45), emission_strength=0.7)
    box("DoorWindow", (0.24, 0.3, 0.01), corridor, position=(0, 1.5, 0.041), parent=door)
    for wire in range(4):
        box(f"DoorWire{wire}", (0.24, 0.003, 0.003), palette.iron(), position=(0, 1.38 + wire * 0.08, 0.047), parent=door)
    cylinder("DoorHandle", 0.012, 0.12, palette.chrome(), position=(-0.33, 1.0, 0.08), parent=door, axis="x")
    box("DoorSign", (0.3, 0.1, 0.005), palette.paper(), position=(0, 1.15, 0.0425), parent=door)


def _build_tape_machine():
    """A reel-to-reel recorder cabinet against the left wall, facing the room."""
    machine = empty("TapeMachine", (-HALF_WIDTH + 0.3, 0, -1.25), rotation=(0, 90, 0))
    box("Cabinet", (0.72, 1.5, 0.5), palette.grey_enamel(), position=(0, FLOOR, 0), parent=machine, rest_on_base=True, bevel=0.01)
    box("ReelPanel", (0.66, 0.62, 0.01), palette.aluminium(), position=(0, 0.42, 0.255), parent=machine)
    for side, reel_name in ((-1, "ReelA"), (1, "ReelB")):
        reel = empty(reel_name, (side * 0.17, 0.5, 0.275), parent=machine)
        cylinder(f"{reel_name}Flange", 0.14, 0.006, palette.aluminium(), parent=reel, axis="z", sides=32)
        cylinder(f"{reel_name}Pack", 0.095 if side < 0 else 0.065, 0.007, palette.tape_brown(), parent=reel, axis="z", sides=32)
        cylinder(f"{reel_name}Hub", 0.025, 0.02, palette.bakelite(), parent=reel, axis="z", sides=12)
        for spoke in range(3):
            angle = math.tau * spoke / 3
            box(f"{reel_name}Window{spoke}", (0.05, 0.07, 0.008), palette.black_slot(),
                position=(math.sin(angle) * 0.1, math.cos(angle) * 0.1, 0.0), rotation=(0, 0, -math.degrees(angle)),
                parent=reel)
    box("HeadBlock", (0.2, 0.06, 0.05), palette.chrome(), position=(0, 0.25, 0.28), parent=machine, bevel=0.006)
    box("TapePath", (0.34, 0.006, 0.006), palette.tape_brown(), position=(0, 0.26, 0.31), parent=machine)
    for index in range(2):
        box(f"VuFace{index}", (0.12, 0.07, 0.01), material("MeterFace", (0.75, 0.66, 0.45), roughness=0.7),
            position=(-0.09 + index * 0.18, 0.1, 0.26), parent=machine)
    for index in range(5):
        cylinder(f"Knob{index}", 0.016, 0.02, palette.bakelite(), position=(-0.2 + index * 0.1, -0.02, 0.26),
                 parent=machine, axis="z", sides=12)
    for slot in range(8):
        box(f"Vent{slot}", (0.5, 0.008, 0.01), palette.black_slot(), position=(0, -0.3 - slot * 0.03, 0.251), parent=machine)


def _build_rack():
    """A rack of receivers and filters on the right wall."""
    rack = empty("Rack", (HALF_WIDTH - 0.32, 0, -0.9), rotation=(0, -90, 0))
    box("RackFrame", (0.62, 2.0, 0.6), palette.bakelite(), position=(0, FLOOR, 0), parent=rack, rest_on_base=True, bevel=0.008)
    randomness = random.Random(7)
    unit_height = 0.2
    for unit in range(8):
        y = FLOOR + 0.25 + unit * (unit_height + 0.015)
        face = palette.cream_enamel() if unit % 3 == 1 else palette.grey_enamel()
        box(f"Unit{unit}", (0.56, unit_height, 0.02), face, position=(0, y + unit_height / 2, 0.3), parent=rack, bevel=0.003)
        x = -0.24
        while x < 0.24:
            feature = randomness.choice(["knob", "knob", "lamp", "meter", "switches"])
            row_y = y + unit_height / 2 + randomness.uniform(-0.04, 0.04)
            if feature == "knob":
                cylinder(f"Unit{unit}Knob{x:.2f}", 0.017, 0.022, palette.bakelite(), position=(x, row_y, 0.32),
                         parent=rack, axis="z", sides=12)
                x += 0.07
            elif feature == "lamp":
                glow = palette.amber_glow() if randomness.random() < 0.6 else palette.green_glow()
                sphere(f"Unit{unit}Lamp{x:.2f}", 0.008, glow, position=(x, row_y, 0.312), parent=rack)
                x += 0.05
            elif feature == "meter":
                box(f"Unit{unit}Meter{x:.2f}", (0.1, 0.07, 0.006), material("RackMeter", (0.6, 0.5, 0.3), roughness=0.7,
                    emission=(0.6, 0.45, 0.2), emission_strength=0.4), position=(x + 0.03, y + unit_height / 2, 0.312),
                    parent=rack)
                x += 0.14
            else:
                for switch in range(3):
                    cylinder(f"Unit{unit}Switch{x:.2f}{switch}", 0.003, 0.02, palette.chrome(),
                             position=(x + switch * 0.025, row_y, 0.32), parent=rack, axis="z", sides=6)
                x += 0.09


def _build_beacon():
    """A rotating warning light high on the back wall. The game spins
    `BeaconPivot` and the light it carries."""
    beacon = empty("Beacon", (-1.5, 1.45, -HALF_DEPTH + 0.02))
    box("BeaconBracket", (0.12, 0.04, 0.16), palette.grey_enamel(), position=(0, -0.02, 0.08), parent=beacon)
    cylinder("BeaconBase", 0.07, 0.04, palette.bakelite(), position=(0, 0.0, 0.1), parent=beacon, rest_on_base=True)
    dome = material("BeaconGlass", (0.35, 0.02, 0.01), roughness=0.2, alpha=0.75)
    sphere("BeaconDome", 0.065, dome, position=(0, 0.04, 0.1), parent=beacon, scale=(1, 1.3, 1))
    pivot = empty("BeaconPivot", (0, 0.07, 0.1), parent=beacon)
    box("BeaconMirror", (0.06, 0.05, 0.004), palette.chrome(), position=(0, 0, -0.015), parent=pivot)
    sphere("BeaconBulb", 0.012, material("BeaconBulbGlass", (0.4, 0.05, 0.02)), parent=pivot)
    for bar in range(4):
        angle = math.tau * bar / 4
        box(f"BeaconCage{bar}", (0.004, 0.11, 0.004), palette.iron(),
            position=(math.sin(angle) * 0.07, 0.075, 0.1 + math.cos(angle) * 0.07), parent=beacon)


def _build_clock():
    """A wall clock. It stopped at 3:17 and the game leaves it there."""
    clock = empty("Clock", (0.9, 1.3, -HALF_DEPTH + 0.04))
    lathe("ClockRim", [(0, 0.0), (0.17, 0.0), (0.17, 0.04), (0.155, 0.05), (0.15, 0.03), (0, 0.03)], palette.bakelite(),
          parent=clock, axis="z", sides=32)
    cylinder("ClockFace", 0.15, 0.002, palette.paper(), position=(0, 0, 0.031), parent=clock, axis="z", sides=32)
    for hour in range(12):
        angle = math.tau * hour / 12
        box(f"ClockTick{hour}", (0.006 if hour % 3 == 0 else 0.003, 0.02, 0.002), palette.bakelite(),
            position=(math.sin(angle) * 0.125, math.cos(angle) * 0.125, 0.033), rotation=(0, 0, -math.degrees(angle)),
            parent=clock)
    for hand_name, turn, length, width in (("HourHand", 360 * (3 + 17 / 60) / 12, 0.07, 0.008),
                                           ("MinuteHand", 360 * 17 / 60, 0.11, 0.005)):
        hand = empty(hand_name, (0, 0, 0.036), rotation=(0, 0, -turn), parent=clock)
        box(f"{hand_name}Blade", (width, length, 0.002), palette.bakelite(), position=(0, length / 2 - 0.01, 0), parent=hand)
    cylinder("ClockGlass", 0.15, 0.004, palette.clear_glass(), position=(0, 0, 0.042), parent=clock, axis="z", sides=32)


def _build_fallen_chair():
    """A chair knocked over on the entity's side of the room."""
    chair = empty("FallenChair", (0.95, FLOOR + 0.225, -1.85), rotation=(0, 25, 90))
    wood = palette.walnut()
    box("Seat", (0.42, 0.03, 0.42), wood, position=(0, 0.45, 0), parent=chair, bevel=0.004)
    for x in (-0.18, 0.18):
        for z in (-0.18, 0.18):
            box(f"Leg{x}{z}", (0.035, 0.45, 0.035), wood, position=(x, 0.225, z), parent=chair)
        box(f"BackPost{x}", (0.035, 0.48, 0.035), wood, position=(x, 0.69, -0.18), parent=chair)
    for slat in range(3):
        box(f"BackSlat{slat}", (0.36, 0.05, 0.02), wood, position=(0, 0.58 + slat * 0.12, -0.18), parent=chair)


def _build_cables():
    floor = FLOOR + 0.008
    tube("CableRackToDesk", [(2.6, floor, -0.9), (2.0, floor, -0.7), (1.2, floor, -0.4), (0.6, floor, -0.45),
                             (0.3, floor, -0.62)], 0.012, palette.rubber())
    tube("CableMachineToDesk", [(-2.6, floor, -1.1), (-1.8, floor, -0.8), (-1.0, floor, -0.9), (-0.5, floor, -0.6)],
         0.01, palette.rubber())
    torus("CableCoil", 0.18, 0.012, palette.rubber(), position=(-1.6, floor, 0.6))


BUILDERS = {"room": build_room}
