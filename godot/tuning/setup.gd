extends Resource

@export_group("View")
@export var distance := 5.0
@export var shoulder := 0.78
@export var sensitivity := 0.105
@export var invert := false
@export var fov := 85.0
@export var speed_fov := 10.0
@export var bank := 4.0
@export_range(0.0, 1.0, 0.05) var shake := 0.8

@export_group("Carbine")
@export var rate := 9.0
@export var damage := 28
@export var weak_multiplier := 2.0

@export_group("Opposition")
@export var front_multiplier := 0.55
