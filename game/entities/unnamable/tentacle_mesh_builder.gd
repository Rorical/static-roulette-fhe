class_name TentacleMeshBuilder
extends RefCounted
## Sweeps tubes along paths and merges them into one mesh, so the whole
## tentacle mass costs a single draw call.
##
## Vertex layout read by tentacle.gdshader:
##   UV.x    position around the tube, 0..1
##   UV.y    position along the tube, counted in engraving stripes
##   UV2.x   tube radius at this ring
##   UV2.y   position along the tube, 0..1
##   COLOR.r random phase, one value per tube
##   COLOR.g 1 on tubes whose tips hold on to something and must stay put

const RADIAL_SEGMENTS := 10
const STRIPES_PER_UNIT := 20.0

var _vertices := PackedVector3Array()
var _normals := PackedVector3Array()
var _uvs := PackedVector2Array()
var _uv2s := PackedVector2Array()
var _colors := PackedColorArray()
var _indices := PackedInt32Array()
var _path_points := PackedVector3Array()
var _path_radii := PackedFloat32Array()


## `radii` holds one tube radius per path point.
func add_tube(
	path: PackedVector3Array, radii: PackedFloat32Array, is_closed: bool, phase: float,
	is_anchored := false
) -> void:
	_path_points.append_array(path)
	_path_radii.append_array(radii)
	var point_count := path.size()
	var ring_count := point_count + 1 if is_closed else point_count
	var path_length := _path_length(path, is_closed)
	var stripe_count := path_length * STRIPES_PER_UNIT
	if is_closed:
		# A whole number of stripes keeps the pattern continuous where the loop joins.
		stripe_count = roundf(stripe_count)

	var first_vertex := _vertices.size()
	var tangent := _tangent_at(path, 0, is_closed)
	var frame_normal := _any_perpendicular(tangent)
	var travelled := 0.0

	for ring in ring_count:
		var point_index := ring % point_count
		if ring > 0:
			var previous_index := (ring - 1) % point_count
			travelled += path[previous_index].distance_to(path[point_index])
			var next_tangent := _tangent_at(path, point_index, is_closed)
			frame_normal = _transport(frame_normal, tangent, next_tangent)
			tangent = next_tangent

		var along := travelled / path_length
		var frame_binormal := tangent.cross(frame_normal)
		for segment in RADIAL_SEGMENTS + 1:
			var around := float(segment) / RADIAL_SEGMENTS
			var angle := around * TAU
			var outward := frame_normal * cos(angle) + frame_binormal * sin(angle)
			_vertices.append(path[point_index] + outward * radii[point_index])
			_normals.append(outward)
			_uvs.append(Vector2(around, along * stripe_count))
			_uv2s.append(Vector2(radii[point_index], along))
			_colors.append(Color(phase, 1.0 if is_anchored else 0.0, 0.0))

	var ring_stride := RADIAL_SEGMENTS + 1
	for ring in ring_count - 1:
		for segment in RADIAL_SEGMENTS:
			var corner := first_vertex + ring * ring_stride + segment
			var next_ring_corner := corner + ring_stride
			_indices.append_array([
				corner, next_ring_corner, corner + 1,
				corner + 1, next_ring_corner, next_ring_corner + 1,
			])


## How far the tubes added so far reach from the origin along `direction`,
## counting only the parts that pass within `footprint_radius` of that axis.
func reach_along(direction: Vector3, footprint_radius: float) -> float:
	var reach := 0.0
	for index in _path_points.size():
		var point := _path_points[index]
		var tube_radius := _path_radii[index]
		var depth := point.dot(direction)
		var distance_off_axis := (point - direction * depth).length()
		if distance_off_axis < footprint_radius + tube_radius:
			reach = maxf(reach, depth + tube_radius)
	return reach


func build() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _vertices
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_TEX_UV] = _uvs
	arrays[Mesh.ARRAY_TEX_UV2] = _uv2s
	arrays[Mesh.ARRAY_COLOR] = _colors
	arrays[Mesh.ARRAY_INDEX] = _indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func _path_length(path: PackedVector3Array, is_closed: bool) -> float:
	var length := 0.0
	for index in path.size() - 1:
		length += path[index].distance_to(path[index + 1])
	if is_closed:
		length += path[path.size() - 1].distance_to(path[0])
	return length


static func _tangent_at(path: PackedVector3Array, index: int, is_closed: bool) -> Vector3:
	var last := path.size() - 1
	var before := index - 1
	var after := index + 1
	if is_closed:
		before = posmod(before, path.size())
		after = posmod(after, path.size())
	else:
		before = maxi(before, 0)
		after = mini(after, last)
	return (path[after] - path[before]).normalized()


static func _any_perpendicular(direction: Vector3) -> Vector3:
	var helper := Vector3.UP if absf(direction.y) < 0.9 else Vector3.RIGHT
	return direction.cross(helper).normalized()


## Parallel transport: carries the frame along the path without adding twist,
## which a fixed up-vector would do wherever the path turns vertical.
static func _transport(frame_normal: Vector3, from: Vector3, to: Vector3) -> Vector3:
	var axis := from.cross(to)
	if axis.length_squared() < 1e-10:
		return frame_normal
	return frame_normal.rotated(axis.normalized(), from.angle_to(to))
