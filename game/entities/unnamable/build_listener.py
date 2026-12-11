"""Build the seated transmission mesh with Blender's background Python."""

import math
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[1] / "tools" / "blender"))

from shapes import empty, export, faces, material, new_scene, sphere, tube


def profile(name, rings, surface, parent):
    """Loft elliptical sections, with a slight crease down the garment."""
    vertices = []
    for height, depth, width, thickness, nose in rings:
        ring = []
        for index in range(28):
            angle = math.tau * index / 28
            front = math.cos(angle)
            crease = max(front, 0.0) ** 18
            ring.append((width * math.sin(angle), height, depth + thickness * front + nose * crease))
        vertices.append(ring)

    polygons = [vertices[0][::-1], vertices[-1]]
    for lower, upper in zip(vertices, vertices[1:]):
        for index in range(28):
            following = (index + 1) % 28
            polygons.append([lower[index], lower[following], upper[following], upper[index]])
    return faces(name, polygons, surface, parent)


def build_listener():
    jacket = material("Field Jacket", (0.20, 0.19, 0.16), roughness=0.91)
    seams = material("Cuffs and Collar", (0.10, 0.11, 0.10), roughness=0.87)
    skin = material("Face", (0.26, 0.22, 0.18), roughness=0.84)
    shade = material("Facial Shadow", (0.065, 0.067, 0.061), roughness=0.97)

    chest = empty("Chest")
    profile("Jacket", [
        (-0.77, -0.05, 0.18, 0.12, 0.00),
        (-0.50, -0.015, 0.197, 0.115, 0.005),
        (-0.36, 0.02, 0.204, 0.118, 0.011),
        (-0.255, 0.045, 0.219, 0.117, 0.017),
        (-0.205, 0.045, 0.191, 0.101, 0.012),
        (-0.165, 0.035, 0.112, 0.082, 0.0),
        (-0.14, 0.045, 0.060, 0.053, 0.0),
    ], jacket, chest)
    tube("Fastener", [
        (0.015, -0.66, 0.075), (0.01, -0.49, 0.106), (-0.007, -0.34, 0.154),
        (-0.012, -0.26, 0.177), (-0.007, -0.208, 0.151),
    ], 0.006, seams, chest)

    # One palm rests past the table edge, the other hovers nearer the deck.
    for side, reach, inset in [(-1, 0.84, 0.23), (1, 0.79, 0.16)]:
        elbow = (side * 0.29, -0.49, 0.36)
        wrist = (side * inset, -0.555, reach)
        tube(f"Sleeve{side}", [
            (side * 0.169, -0.23, 0.052),
            (side * 0.229, -0.265, 0.12),
            (side * 0.266, -0.36, 0.22),
            elbow, (side * 0.286, -0.54, 0.48),
            (side * (inset + 0.03), -0.555, reach * 0.86), wrist,
        ], 0.082, jacket, end_radius=0.045, sides=14)
        tube(f"Cuff{side}", [(wrist[0], wrist[1], reach - 0.029), wrist], 0.046, seams, sides=14)
        sphere(f"Hand{side}", 0.051, skin, (wrist[0], wrist[1] - 0.01, reach + 0.025),
               rotation=(0, side * -12, 0), scale=(0.73, 0.52, 1.22))
        sphere(f"Thumb{side}", 0.023, skin, (wrist[0] - side * 0.032, wrist[1] - 0.015, reach + 0.026),
               rotation=(0, side * -45, 0), scale=(0.62, 0.59, 1.24))

    head = empty("Head", position=(0.026, -0.128, 0.148), rotation=(0, -11, 5), parent=chest)
    sphere("Neck", 0.057, skin, (0, -0.027, -0.014), parent=head, scale=(0.90, 1.33, 0.88))
    profile("Face", [
        (0.008, 0.005, 0.023, 0.044, 0.018),
        (0.025, 0.003, 0.046, 0.064, 0.020),
        (0.05, -0.006, 0.062, 0.079, 0.016),
        (0.079, -0.006, 0.073, 0.085, 0.012),
        (0.097, -0.010, 0.079, 0.080, 0.042),
        (0.115, -0.012, 0.077, 0.084, 0.030),
        (0.132, -0.012, 0.074, 0.084, 0.019),
        (0.148, -0.012, 0.074, 0.091, 0.009),
        (0.184, -0.017, 0.070, 0.083, 0.009),
        (0.212, -0.024, 0.048, 0.054, 0.008),
        (0.223, -0.027, 0.016, 0.024, 0),
    ], skin, head)
    for side in [-1, 1]:
        sphere(f"EyeShadow{side}", 0.024, shade, (side * 0.035, 0.126, 0.066),
               rotation=(0, side * 29, side * -5), parent=head, scale=(0.95, 0.32, 0.33))
    tube("MouthShadow", [(-0.021, 0.061, 0.072), (0.002, 0.059, 0.086), (0.020, 0.061, 0.073)],
         0.0024, shade, head)


new_scene()
build_listener()
export(str(HERE / "listener.glb"))
