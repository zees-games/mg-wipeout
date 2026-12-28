extends Node3D

## What the weather looks like: rain (a GSWeather) round the camera on a stormy course, and each
## lightning strike drawn on the tick it lands. Client side, drawing only; what the weather
## DOES is [WoCourse.wind] and [WoCourse.strike], which every machine computes from the tick.

const WoCourse := preload("wo_course.gd")

var stage: WoCourse = null
var camera: Camera3D = null

## The game's tick, as a Callable, so this reads the same clock the simulation does.
var tick_fn: Callable = Callable()

## gs-weather draws the rain round the camera; the strikes below stay this view's own, because
## they are gameplay (WoCourse.strike_at) and must land on the tick the simulation says.
var _weather: GSWeather = null
var _stormy: bool = false
var _last_tick: int = -1
var _bolts: Array[_Bolt] = []


## One strike on screen: its column, its flash (null when the light budget refused) and its age.
class _Bolt:
	var mesh: MeshInstance3D
	var light: OmniLight3D
	var age: float = 0.0

	func _init(column: MeshInstance3D, flash: OmniLight3D) -> void:
		mesh = column
		light = flash

## Reuse the bolt's column and light from a gs-fx pool ([GSFxMeshPool], [GSFxLightPool], which
## also keeps the flash under [GSFxLightBudget]'s cap). Off: build and free both per strike, the
## old path. Set from [member WoConfig.bolt_pool] before the view enters the tree.
var pooled: bool = true

## A strike's flash lasts this long; the pooled light is held a little longer so its timer never
## hands it to the next bolt while this one still fades it.
const FLASH_SECONDS := 0.35
const LIGHT_HOLD := 0.1
const LIGHT_ENERGY := 16.0
const LIGHT_RANGE := 30.0
const LIGHT_COLOUR := Color(0.85, 0.9, 1.0)

var _lights: GSFxLightPool = null
var _columns: GSFxMeshPool = null
static var _column_mesh: CylinderMesh = null

## The game's time of day and brightness, which the same node draws; null draws the course's own light.
var sky_rules: GSSkyRules = null


func _init(rules: GSSkyRules = null) -> void:
	sky_rules = rules


func _ready() -> void:
	_weather = GSWeather.new()
	_weather.name = "Rain"
	add_child(_weather)
	if sky_rules != null:
		sky_rules.drive(_weather, _seconds)
	if pooled:
		# top_level: the pools place their nodes by local position, so keep that the world's.
		_lights = GSFxLightPool.new()
		_lights.name = "BoltLights"
		_lights.top_level = true
		add_child(_lights)
		_columns = GSFxMeshPool.new()
		_columns.name = "BoltColumns"
		_columns.top_level = true
		add_child(_columns)


## The document that draws a stormy course: heavy rain, leaning with the course's gusts.
## The push itself is [WoCourse.wind], which no picture reproduces gust for gust.
static func doc_for(course: WoCourse) -> Dictionary:
	if course == null or not course.is_stormy():
		return {}
	var doc := {"precipitation": {"kind": "rain", "density": 2.0, "colour": Color(0.78, 0.84, 0.95, 0.6).to_html(true)}}
	var lean := Vector2.ZERO
	for gust in course.gusts:
		lean += (gust["dir"] as Vector2) * float(gust["strength"])
	if lean.length() > 0.01:
		var dir := lean.normalized()
		doc["wind"] = {"vector": [dir.x * 3.0, 0.0, dir.y * 3.0], "gust": 0.8, "gust_period": 7.0}
	return doc


func _process(delta: float) -> void:
	if stage == null or not is_instance_valid(stage):
		return

	var stormy := stage.is_stormy()
	if stormy != _stormy:
		_stormy = stormy
		if stormy:
			var make := doc_for  # once per storm start, not per frame
			_weather.apply(make.call(stage))
		else:
			_weather.clear()
	if stormy and camera != null:
		_weather.advance(delta, camera.global_position)

	# Fade the old bolts before drawing new ones, so a pooled node handed back this frame is
	# never touched again by the bolt that had it.
	_fade(delta)

	var now := int(tick_fn.call()) if tick_fn.is_valid() else -1
	if now > _last_tick and _last_tick >= 0 and now - _last_tick < 64:
		for tick in range(_last_tick + 1, now + 1):
			var bolt := stage.strike_at(tick)
			if not bolt.is_empty():
				_draw_bolt(bolt["at"])
	_last_tick = now


# hot-script: hook the match clock GSSkyRules asks for when a setting changes
func _seconds() -> float:
	return float(tick_fn.call()) / float(maxi(stage.tick_rate, 1)) if tick_fn.is_valid() and stage != null else 0.0  # perf-lint: allow dynamic_call when a setting changes


func _fade(delta: float) -> void:
	for index in range(_bolts.size() - 1, -1, -1):
		var bolt: _Bolt = _bolts[index]
		bolt.age += delta
		var fade := 1.0 - clampf(bolt.age / FLASH_SECONDS, 0.0, 1.0)
		var light := bolt.light
		var column := bolt.mesh
		if fade <= 0.0:
			_end_bolt(light, column)
			_bolts.remove_at(index)
			continue
		if light != null:
			light.light_energy = LIGHT_ENERGY * fade
		column.visible = fade > 0.4


func _end_bolt(light: OmniLight3D, column: MeshInstance3D) -> void:
	if _columns != null:
		# The light pool takes its light back on its own timer.
		_columns.release(column)
		if light != null:
			light.light_energy = 0.0
		return
	if light != null:
		light.queue_free()
	column.queue_free()


## A bolt: a white column from the sky to the spot, and a flash of light round it.
## Pooled, the column and light come from the gs-fx pools and the light may be null when
## [GSFxLightBudget] is full (the column is still drawn).
func _draw_bolt(at: Vector3) -> void:
	var top := at + Vector3(0.0, 20.0, 0.0)
	var flash_at := at + Vector3(0.0, 3.0, 0.0)
	if _columns != null:
		var pooled_column := _columns.acquire(bolt_mesh(), Transform3D(Basis.IDENTITY, top))
		var pooled_light := _lights.flash(flash_at, LIGHT_COLOUR, LIGHT_ENERGY, LIGHT_RANGE, FLASH_SECONDS + LIGHT_HOLD)
		_bolts.append(_Bolt.new(pooled_column, pooled_light))
		return

	var column := MeshInstance3D.new()
	column.mesh = _new_bolt_mesh()
	add_child(column)
	column.global_position = top

	var light := OmniLight3D.new()
	light.omni_range = LIGHT_RANGE
	light.light_energy = LIGHT_ENERGY
	light.light_color = LIGHT_COLOUR
	add_child(light)
	light.global_position = flash_at

	_bolts.append(_Bolt.new(column, light))


## The column every pooled bolt shares, built once.
static func bolt_mesh() -> CylinderMesh:
	if _column_mesh == null:
		_column_mesh = _new_bolt_mesh()
	return _column_mesh


static func _new_bolt_mesh() -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.08
	mesh.bottom_radius = 0.2
	mesh.height = 40.0
	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color(0.9, 0.93, 1.0)
	glow.emission_enabled = true
	glow.emission = Color(0.85, 0.9, 1.0)
	glow.emission_energy_multiplier = 6.0
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mesh.material = glow
	return mesh


func bolt_count() -> int:
	return _bolts.size()


## Columns the pool has built so far (0 when not pooled).
func columns_built() -> int:
	return _columns.built() if _columns != null else 0


## Lights the pool has built so far (0 when not pooled).
func lights_built() -> int:
	return _lights.built() if _lights != null else 0
