extends Node3D

const Kit = preload("res://art/kit.gd")
const Cloud = preload("res://art/cloud.gdshader")
const LightField = preload("res://art/cloud_light.png")
const Flake = preload("res://art/fragment.gdshader")
const ROUTE_GATE := 4
const ORIGIN := Vector3(0,0,-53)
const AMBER := Color("ffb251")
const STONE := Color("d1c4bd")
const METAL := Color("373858")
const NIGHT := Color("232844")

var crossings: Array[Vector3] = []
var arena_offset := Vector3.ZERO
var rng := RandomNumberGenerator.new()
var rotor := Node3D.new()
var hoop := Node3D.new()
var groups := {}
var cloud := ShaderMaterial.new()

func _ready() -> void:
	rng.seed = 5711
	cloud.shader = Cloud
	cloud.set_shader_parameter("cloud_light",LightField)
	cloud_banks()
	orrery()
	spires()
	island_route()
	batch()
	fragments()

func _process(dt: float) -> void:
	rotor.rotate_z(dt * .011)
	hoop.rotate_z(-dt * .007)

func cloud_banks() -> void:
	# Stagger the cloud domes in world space so their edges move at different
	# speeds during a crossing. Keep the nearest bank below the landing line.
	for layer in range(3):
		var count: int = [19,15,13][layer]
		for i in range(count):
			var angle := (i + layer * .41) * TAU / count
			var axis := Vector3(sin(angle),0,-cos(angle))
			var radius: float = [292., 174., 112.][layer] + rng.randf_range(-10,12)
			var height: float = [4.,-10.,-23.][layer] + rng.randf_range(-5,6)
			var width := radius * rng.randf_range(.67,1.08)
			var depth: float = [.33,.15,.035][layer]
			var bank := MeshInstance3D.new()
			var mesh := PlaneMesh.new()
			mesh.orientation = PlaneMesh.FACE_Z
			mesh.subdivide_width = 6
			mesh.subdivide_depth = 3
			mesh.size = Vector2(width,width * rng.randf_range(.30,.48))
			bank.mesh = mesh
			bank.material_override = cloud
			bank.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			bank.position = ORIGIN + axis * radius + Vector3.UP * height
			# Keep the near cloud sheets behind the extended combat deck.
			bank.position += arena_offset * smoothstep(.38, .84, -axis.z)
			bank.rotation.y = -angle
			bank.rotation.x = -.18 * layer
			add_child(bank)
			bank.set_instance_shader_parameter("variant", float((i + layer) % 4))
			bank.set_instance_shader_parameter("depth_tint", depth)
			bank.set_instance_shader_parameter("phase", angle * 5.7 + layer)
			bank.set_instance_shader_parameter("opacity", .91 if layer < 2 else .84)

func piece(parent: Node3D, at: Vector3, dims: Vector3, tint: Color, frame := Basis.IDENTITY) -> void:
	if not groups.has(parent):
		groups[parent] = {}
	if not groups[parent].has(tint):
		groups[parent][tint] = []
	groups[parent][tint].append(Transform3D(frame.scaled_local(dims), at))

func batch() -> void:
	for parent: Node3D in groups:
		for color: Color in groups[parent]:
			var frames: Array = groups[parent][color]
			var unit := BoxMesh.new()
			unit.material = Kit.material(color, 2.4 if color == AMBER else 0.0)
			var data := MultiMesh.new()
			data.transform_format = MultiMesh.TRANSFORM_3D
			data.mesh = unit
			data.instance_count = frames.size()
			for i in frames.size():
				data.set_instance_transform(i, frames[i])
			var cluster := MultiMeshInstance3D.new()
			cluster.multimesh = data
			cluster.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			parent.add_child(cluster)
	groups.clear()

func orrery() -> void:
	# A tilted, incomplete transit gate. Leave a quiet opening over the runway.
	add_child(rotor)
	add_child(hoop)
	rotor.position = Vector3(103,12,-266)
	rotor.rotation = Vector3(.13,-.38,-.15)
	hoop.position = rotor.position + Vector3(0,0,-8)
	hoop.rotation = Vector3(-.34,-.63,.46)
	for i in 160:
		var frame := Basis(Vector3.BACK,TAU*i/160.)
		var axis := frame.y
		var section := i%40
		if section < 35:
			piece(rotor,axis*85,Vector3(3.27,4.5,7),METAL,frame)
			piece(rotor,axis*87.8+Vector3.BACK,Vector3(3.38,2.3,6),STONE,frame)
			piece(rotor,axis*82.5,Vector3(3.28,.47,7),AMBER,frame)
			if section % 5 == 0:
				piece(rotor,axis*86,Vector3(1.2,9,8),NIGHT,frame)
		if section == 2 or section == 31:
			piece(rotor,axis*79,Vector3(4.4,22,9),NIGHT,frame)
			piece(rotor,axis*78 + Vector3.BACK*4.4,Vector3(3.3,15,1),STONE,frame)
			piece(rotor,axis*68,Vector3(3.7,1,9.5),AMBER,frame)
		piece(hoop,axis*73,Vector3(2.94,.91,1.5),METAL,frame)
		if i%4==0:
			piece(hoop,axis*74,Vector3(.63,4,1.6),AMBER,frame)
		if i%20<16:
			piece(hoop,axis*93,Vector3(3.75,.83,1.2),STONE,frame)

func spires() -> void:
	# A few close floating foundations, then narrow silhouettes in the haze.
	for i in 30:
		var angle := (i + rng.randf_range(-.31,.31)) * TAU/30.0
		var axis := Vector3(sin(angle),0,-cos(angle))
		if (axis.z < -.80 and absf(axis.x) < .54) or i in [7,12,18,20]:
			continue
		var distance := rng.randf_range(139,266)
		var scale_factor := rng.randf_range(.42,1.26)
		var peak := ORIGIN+axis*distance + Vector3.UP * rng.randf_range(-12,18)
		if i%5==1:
			peak.y += 26
		island(peak, scale_factor, angle, i%4)
	island(Vector3(-90,9,-145),.76,-.59,1)
	island(Vector3(96,-4,-97),.64,1.24,2)
	island(Vector3(-78,-11,-30),.51,-1.86,3)
	for i in 23:
		var angle := i * TAU / 23
		var axis := Vector3(sin(angle),0,-cos(angle))
		if axis.z < -.65:
			continue
		var at := ORIGIN + axis * rng.randf_range(306,392)
		var h := rng.randf_range(45,186)
		piece(self,at+Vector3.UP*(h*.5-42),Vector3(4,h,5),METAL)
		piece(self,at+Vector3.UP*(h-39),Vector3(1,19,1),STONE)
		if i%3 != 0:
			var crown := at+Vector3.UP*(h-52)
			piece(self,crown,Vector3(8,18,8),STONE)
			piece(self,crown+Vector3.UP*4,Vector3(8.6,1.1,8.6),AMBER)
			piece(self,crown+Vector3(5,-21,0),Vector3(1.4,51,1.4),NIGHT)

func island_route() -> void:
	# Start behind the runway. Follow the twin towers around either side.
	# Keep adjacent crossings within grapple reach and leave the centre open.
	var state := rng.state
	var start := Vector3(0, 6, 43)
	island(start, .86, .38, ROUTE_GATE)
	var previous := start
	previous = route_island(previous, Vector3(-36, 11, 49), .74, 1.82)
	previous = route_island(previous, Vector3(-74, 5, 39), .82, 1.52)
	previous = route_island(previous, Vector3(-104, 12, 12), .70, .93)
	previous = route_island(previous, Vector3(-109, 6, -31), .88, .38)
	previous = route_island(previous, Vector3(-96, 13, -70), .76, .12)
	previous = route_island(previous, Vector3(-105, 4, -108), .86, .54)
	previous = start
	previous = route_island(previous, Vector3(38, 10, 46), .78, -1.12)
	previous = route_island(previous, Vector3(74, 5, 30), .86, -.52)
	previous = route_island(previous, Vector3(88, 12, -10), .72, .17)
	previous = route_island(previous, Vector3(74, 7, -51), .84, .55)
	previous = route_island(previous, Vector3(61, 11, -91), .76, .38)
	rng.state = state

func route_island(previous: Vector3, at: Vector3, k: float, angle: float) -> Vector3:
	crossings.append(previous.lerp(at, .5))
	island(at, k, angle, ROUTE_GATE)
	return at

func island_piece(body: StaticBody3D, at: Vector3, dims: Vector3, tint: Color, frame: Basis) -> void:
	# Keep the shared visual batches, with one compound collider per island.
	piece(self, at, dims, tint, frame)
	Kit.hull(body, at - body.position, dims).basis = frame

func island(at: Vector3, k: float, angle: float, style: int) -> void:
	var body := StaticBody3D.new()
	body.position = at
	add_child(body)
	var frame := Basis(Vector3.UP, -angle + .38)
	var radius := rng.randf_range(10,18)
	# Suspended terraces on stepped keels. Offset the districts along the
	# local axes to keep a distinctive profile as the camera turns.
	for i in 6:
		var r := radius * pow(.78, i)
		var center := at - Vector3.UP*k*(1.5+3.5*i)
		island_piece(body, center, Vector3(r*2,3.6,r*1.36)*k,STONE if i==0 else NIGHT, frame)
		if i==1:
			island_piece(body, center,Vector3(r*2.03,.52,r*1.4)*k,AMBER,frame)
	for i in 7:
		var x := (i-3)*radius*.22
		var h := (1.-.217*absf(i-3))*rng.randf_range(20,31)
		island_piece(body, at+frame*Vector3(x,-6-h*.5,2)*k,Vector3(2.1,h,4)*k,METAL,frame)
	if style == 1 or style == 2:
		# Broken guide rail suspended around the principal citadels.
		for i in 48:
			if i%16 > 12:
				continue
			var track := frame * Basis(Vector3.FORWARD,.18) * Basis(Vector3.UP,i*TAU/48.)
			var pos := at + (track.x*radius*1.43 - Vector3.UP*8.)*k
			island_piece(body, pos,Vector3(.53,.58,radius*.18)*k,STONE,track)
			if i%16 == 6:
				island_piece(body, pos,Vector3(.92,3.6,1.36)*k,AMBER,track)
	if style == 0:
		# Narrow relay with a separate counterweight.
		spire(body, at, frame, k, 4., rng.randf_range(21,49))
		island_piece(body, at+frame.x*15*k, Vector3(31,1.1,2)*k, METAL, frame)
		island_piece(body, at+frame*Vector3(29,-2,0)*k, Vector3(5,8,6)*k, STONE, frame)
	elif style == 2 or style == ROUTE_GATE:
		for side in [-1.,1.]:
			spire(body, at+frame.x*radius*.5*side*k,frame,k,4.5,22)
		var beam := at + Vector3.UP * 16 * k
		island_piece(body, beam, Vector3(radius * 1.3, 3, 3) * k, STONE, frame)
		if style == ROUTE_GATE:
			island_piece(body, beam - Vector3.UP * k, Vector3(radius * 1.32, .65, 3.1) * k, AMBER, frame)
	else:
		for i in 8:
			var x := (i%4-1.5)*radius*.43
			var z := radius*(-.28 if i<4 else .29)
			var height := rng.randf_range(2,11)
			if i < 4:
				height *= 1.43
			if i == 1:
				height += 21 if style == 1 else 6
			spire(body, at+frame*Vector3(x,0,z)*k,frame,k,radius*.32,height)

func spire(body: StaticBody3D, base: Vector3, frame: Basis, k: float, w: float, h: float) -> void:
	var top := base+Vector3.UP*h*k
	island_piece(body, base+Vector3.UP*h*k*.5,Vector3(w,h,w)*k,METAL,frame)
	island_piece(body, base+frame*Vector3(-.34*w,h*.49,.5*w)*k,Vector3(w*.28,h*.98,w*.26)*k,STONE,frame)
	island_piece(body, top,Vector3(w*1.05,.4,w*1.05)*k,AMBER,frame)
	if h>16:
		island_piece(body, top+Vector3.UP*1.2*k,Vector3(w*.73,2,w*.7)*k,STONE,frame)
		island_piece(body, top+Vector3.UP*5*k,Vector3(.39,9,.39)*k,NIGHT,frame)

func fragments() -> void:
	var data := MultiMesh.new()
	var sliver := BoxMesh.new()
	sliver.size = Vector3(.086,.16,.013)
	var finish := ShaderMaterial.new()
	finish.shader = Flake
	sliver.material = finish
	data.mesh = sliver
	data.transform_format = MultiMesh.TRANSFORM_3D
	data.use_colors = true
	data.instance_count = 184
	for i in data.instance_count:
		var point := Vector3(rng.randf_range(7,47)*(-1 if i%2 else 1),rng.randf_range(-9,21),rng.randf_range(-128,26))
		data.set_instance_transform(i,Transform3D(Basis.IDENTITY,point))
		data.set_instance_color(i,Color(rng.randf(),0,0))
	var node := MultiMeshInstance3D.new()
	node.multimesh = data
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
