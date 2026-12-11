"""Building blocks for the model scripts.

Every position, size and rotation here is given in Godot's frame (Y up, +Z
toward the viewer) so the numbers read the same as in the game's scenes.
The conversion to Blender's frame (Z up) happens inside these helpers, and
the glTF exporter converts back on export.
"""

import math

import bmesh
import bpy
from mathutils import Matrix, Vector

# Edges sharper than this stay hard; gentler ones are shaded smooth.
SMOOTH_ANGLE = math.radians(35.0)

_materials = {}


def new_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    _materials.clear()


def to_blender(position):
    x, y, z = position
    return Vector((x, -z, y))


def godot_rotation(degrees):
    """Rotation matrix for Godot Euler angles in degrees, in Godot's YXZ order."""
    x, y, z = (math.radians(angle) for angle in degrees)
    # Godot's X, Y and Z axes expressed in Blender's frame.
    x_axis, y_axis, z_axis = Vector((1, 0, 0)), Vector((0, 0, 1)), Vector((0, -1, 0))
    return (
        Matrix.Rotation(y, 4, y_axis)
        @ Matrix.Rotation(x, 4, x_axis)
        @ Matrix.Rotation(z, 4, z_axis)
    )


def material(name, color, roughness=0.6, metallic=0.0, emission=None, emission_strength=1.0, alpha=1.0):
    """A material shared by name: asking twice for one name returns the first."""
    if name in _materials:
        return _materials[name]
    created = bpy.data.materials.new(name)
    shader = created.node_tree.nodes["Principled BSDF"]
    shader.inputs["Base Color"].default_value = (*color, 1.0)
    shader.inputs["Roughness"].default_value = roughness
    shader.inputs["Metallic"].default_value = metallic
    if emission is not None:
        shader.inputs["Emission Color"].default_value = (*emission, 1.0)
        shader.inputs["Emission Strength"].default_value = emission_strength
    if alpha < 1.0:
        shader.inputs["Alpha"].default_value = alpha
        created.surface_render_method = "BLENDED"
    _materials[name] = created
    return created


def empty(name, position=(0, 0, 0), rotation=(0, 0, 0), parent=None):
    """A bare node, used as a pivot the game rotates or as a marker it reads."""
    node = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(node)
    _place(node, position, rotation, parent)
    return node


def box(name, size, surface, position=(0, 0, 0), rotation=(0, 0, 0), parent=None, bevel=0.0, rest_on_base=False):
    """`size` is width, height, depth. With `rest_on_base` the origin is at
    the bottom face instead of the middle."""
    width, height, depth = size
    mesh = bmesh.new()
    bmesh.ops.create_cube(mesh, size=1.0)
    bmesh.ops.scale(mesh, vec=to_blender((width, height, -depth)), verts=mesh.verts)
    if rest_on_base:
        bmesh.ops.translate(mesh, vec=(0, 0, height / 2), verts=mesh.verts)
    _bevel_hard_edges(mesh, bevel)
    return _finish(name, mesh, surface, position, rotation, parent)


def cylinder(name, radius, length, surface, position=(0, 0, 0), rotation=(0, 0, 0), parent=None,
             axis="y", sides=24, end_radius=None, bevel=0.0, rest_on_base=False):
    """A cylinder or cone along `axis` ("x", "y" or "z"). `end_radius` is the
    radius at the +axis end; leave it out for a straight cylinder."""
    mesh = bmesh.new()
    bmesh.ops.create_cone(
        mesh, cap_ends=True, cap_tris=False, segments=sides,
        radius1=radius, radius2=radius if end_radius is None else end_radius, depth=length,
    )
    if rest_on_base:
        bmesh.ops.translate(mesh, vec=(0, 0, length / 2), verts=mesh.verts)
    _bevel_hard_edges(mesh, bevel)
    _turn_to_axis(mesh, axis)
    return _finish(name, mesh, surface, position, rotation, parent)


def sphere(name, radius, surface, position=(0, 0, 0), rotation=(0, 0, 0), parent=None,
           scale=(1, 1, 1), segments=16):
    mesh = bmesh.new()
    bmesh.ops.create_uvsphere(mesh, u_segments=segments, v_segments=segments // 2, radius=radius)
    bmesh.ops.scale(mesh, vec=to_blender((scale[0], scale[1], -scale[2])), verts=mesh.verts)
    return _finish(name, mesh, surface, position, rotation, parent)


def lathe(name, profile, surface, position=(0, 0, 0), rotation=(0, 0, 0), parent=None, axis="y", sides=24,
          closed_loop=False):
    """Spins `profile`, a list of (radius, height) pairs, around `axis`.
    A point with radius 0 closes the shape there. With `closed_loop` the
    last point joins back to the first, which gives a shell with an inside
    and an outside, such as a horn."""
    mesh = bmesh.new()
    rings = []
    for radius, height in profile:
        if radius <= 0.0:
            rings.append([mesh.verts.new((0.0, 0.0, height))])
            continue
        rings.append([
            mesh.verts.new((radius * math.cos(angle), radius * math.sin(angle), height))
            for angle in (math.tau * side / sides for side in range(sides))
        ])
    ring_pairs = list(zip(rings, rings[1:]))
    if closed_loop:
        ring_pairs.append((rings[-1], rings[0]))
    for lower, upper in ring_pairs:
        for side in range(sides):
            corners = [
                lower[side % len(lower)], lower[(side + 1) % len(lower)],
                upper[(side + 1) % len(upper)], upper[side % len(upper)],
            ]
            # Where a ring has shrunk to a point the quad folds into a triangle.
            unique_corners = list(dict.fromkeys(corners))
            if len(unique_corners) >= 3:
                mesh.faces.new(unique_corners)
    bmesh.ops.recalc_face_normals(mesh, faces=mesh.faces)
    _turn_to_axis(mesh, axis)
    return _finish(name, mesh, surface, position, rotation, parent)


def torus(name, ring_radius, tube_radius, surface, position=(0, 0, 0), rotation=(0, 0, 0), parent=None,
          axis="y", ring_sides=24, tube_sides=10):
    """A ring lying flat around `axis`."""
    mesh = bmesh.new()
    grid = []
    for ring_step in range(ring_sides):
        ring_angle = math.tau * ring_step / ring_sides
        center = Vector((math.cos(ring_angle), math.sin(ring_angle), 0.0))
        grid.append([
            mesh.verts.new(center * (ring_radius + tube_radius * math.cos(tube_angle))
                           + Vector((0, 0, tube_radius * math.sin(tube_angle))))
            for tube_angle in (math.tau * tube_step / tube_sides for tube_step in range(tube_sides))
        ])
    for ring_step in range(ring_sides):
        current, following = grid[ring_step], grid[(ring_step + 1) % ring_sides]
        for tube_step in range(tube_sides):
            next_step = (tube_step + 1) % tube_sides
            mesh.faces.new([current[tube_step], following[tube_step], following[next_step], current[next_step]])
    _turn_to_axis(mesh, axis)
    return _finish(name, mesh, surface, position, rotation, parent)


def tube(name, points, radius, surface, parent=None, sides=8, end_radius=None):
    """A tube through `points`, tapering to `end_radius` if given. Used for
    cables, rods and bent arms."""
    path = [to_blender(point) for point in points]
    mesh = bmesh.new()
    rings = []
    tangent = (path[1] - path[0]).normalized()
    helper = Vector((0, 0, 1)) if abs(tangent.z) < 0.9 else Vector((1, 0, 0))
    normal = tangent.cross(helper).normalized()
    for index, point in enumerate(path):
        following = path[min(index + 1, len(path) - 1)]
        preceding = path[max(index - 1, 0)]
        next_tangent = (following - preceding).normalized()
        # Carry the frame along without twisting it.
        rotation_axis = tangent.cross(next_tangent)
        if rotation_axis.length > 1e-6:
            normal = Matrix.Rotation(tangent.angle(next_tangent), 3, rotation_axis.normalized()) @ normal
        tangent = next_tangent
        binormal = tangent.cross(normal)
        along = index / (len(path) - 1)
        ring_radius = radius if end_radius is None else radius + (end_radius - radius) * along
        rings.append([
            mesh.verts.new(point + (normal * math.cos(angle) + binormal * math.sin(angle)) * ring_radius)
            for angle in (math.tau * side / sides for side in range(sides))
        ])
    for current, following in zip(rings, rings[1:]):
        for side in range(sides):
            next_side = (side + 1) % sides
            mesh.faces.new([current[side], current[next_side], following[next_side], following[side]])
    mesh.faces.new(list(reversed(rings[0])))
    mesh.faces.new(rings[-1])
    return _finish(name, mesh, surface, (0, 0, 0), (0, 0, 0), parent)


def faces(name, polygons, surface, parent=None):
    """A mesh made of the given polygons, each a list of corner points listed
    counter-clockwise as seen from the side it faces."""
    mesh = bmesh.new()
    corners = {}
    for polygon in polygons:
        face_corners = []
        for point in polygon:
            key = tuple(round(coordinate, 6) for coordinate in point)
            if key not in corners:
                corners[key] = mesh.verts.new(to_blender(point))
            face_corners.append(corners[key])
        mesh.faces.new(face_corners)
    return _finish(name, mesh, surface, (0, 0, 0), (0, 0, 0), parent)


def arc(center, radius, start_degrees, end_degrees, steps, plane="xy"):
    """Points on a circular arc in the given Godot plane, for use with `tube`."""
    points = []
    for step in range(steps + 1):
        angle = math.radians(start_degrees + (end_degrees - start_degrees) * step / steps)
        first, second = radius * math.cos(angle), radius * math.sin(angle)
        offset = {"xy": (first, second, 0), "xz": (first, 0, second), "zy": (0, second, first)}[plane]
        points.append(tuple(c + o for c, o in zip(center, offset)))
    return points


def export(path):
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", export_apply=True, export_yup=True)


def _turn_to_axis(mesh, axis):
    """Primitives are built along Blender Z, which is Godot Y."""
    if axis == "x":
        bmesh.ops.rotate(mesh, cent=(0, 0, 0), matrix=Matrix.Rotation(math.radians(90), 3, "Y"), verts=mesh.verts)
    elif axis == "z":
        # Godot +Z is Blender -Y.
        bmesh.ops.rotate(mesh, cent=(0, 0, 0), matrix=Matrix.Rotation(math.radians(90), 3, "X"), verts=mesh.verts)


def _bevel_hard_edges(mesh, width):
    if width <= 0.0:
        return
    hard_edges = [
        edge for edge in mesh.edges
        if len(edge.link_faces) == 2 and edge.calc_face_angle(0.0) > math.radians(60)
    ]
    bmesh.ops.bevel(
        mesh, geom=hard_edges, offset=width, segments=3, profile=0.5,
        affect="EDGES", clamp_overlap=True,
    )


def _finish(name, mesh, surface, position, rotation, parent):
    data = bpy.data.meshes.new(name)
    mesh.to_mesh(data)
    mesh.free()
    data.materials.append(surface)
    data.shade_smooth()
    data.set_sharp_from_angle(angle=SMOOTH_ANGLE)
    node = bpy.data.objects.new(name, data)
    bpy.context.scene.collection.objects.link(node)
    _place(node, position, rotation, parent)
    return node


def _place(node, position, rotation, parent):
    node.parent = parent
    node.matrix_basis = Matrix.Translation(to_blender(position)) @ godot_rotation(rotation)
