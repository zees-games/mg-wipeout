extends GSPlayerFigure

## What somebody ELSE looks like: the family's default other player ([GSPlayerFigure]) at its stock side tint, with
## the weapon they hold drawn in the right hand. Client side only; top level, placed by the client every frame.

## The weapon this figure is drawn holding, by id; empty for empty hands. Read by the suite.
var holding: StringName = &""

## The gun in the hand. Built the first time this figure holds anything; see [method hold].
var held: ZeeWorldModel = null

## Whether this figure is drawn carrying something in both hands: a prop on the gravity gun.
## Read by the suite. Drawn as the person's held-gun arms, out in front: with the arms at
## their sides a carried prop read as a crate following somebody about.
var carrying: bool = false:
	set(value):
		carrying = value
		_set_hold_kind()


func _init() -> void:
	channel = "wo.figure"


## The gun hung off the old person's hand and went with it; [method hold] builds it again on the next frame, from
## [member holding], which outlives a rebuild.
func _built(_look_used: GSHumanoidLook) -> void:
	held = null


## Draws [param id] in the right hand, or nothing for an empty id. [param switching] hides it mid-switch, as
## [ZeeWorldModel] does. Asked every frame and cheap: the model is only re-equipped when the id differs.
func hold(id: StringName, switching: bool) -> void:
	holding = id

	if id == &"":
		if held != null:
			held.visible = false
		_set_hold_kind()
		return

	if held == null:
		held = ZeeWorldModel.new()
		held.name = "Held"
		# This game has its own sound for somebody else's shot, by kind, played from the
		# counter (`WoAudio.on_weapon`); the hand draws the flash and the tracer. By name,
		# for a shell older than the property: see its own note.
		held.set(&"sounds", false)

		if not held.attach_to(self):
			held.free()
			held = null
			return

	if held.equipped() != id:
		var art: Variant = ZeeWeaponArtTable.table().get(id)

		if art is ZeeWeaponArt:
			var _drawn := held.equip(art as ZeeWeaponArt)
		else:
			held.clear()

	held.visible = true
	held.on_switching(switching)
	_set_hold_kind()


## The arms the person holds this weapon with: a gun's (the kit's gun clips), a melee weapon's
## (ordinary arms, a slash to swing) or empty hands.
func _set_hold_kind() -> void:
	if person == null:
		return
	if carrying:
		person.set_hold(GSHumanoidFigure.Hold.GUN)
		return
	if holding == &"" or held == null or not held.visible:
		person.set_hold(GSHumanoidFigure.Hold.NONE)
		return
	var art: Variant = ZeeWeaponArtTable.table().get(holding)
	var grip: StringName = (art as ZeeWeaponArt).pose if art is ZeeWeaponArt else ZeeWeaponArtTable.POSE_RIFLE
	if grip == ZeeWeaponArtTable.POSE_MELEE:
		person.set_hold(GSHumanoidFigure.Hold.MELEE)
	elif grip == ZeeWeaponArtTable.POSE_THROWN:
		person.set_hold(GSHumanoidFigure.Hold.NONE)
	else:
		person.set_hold(GSHumanoidFigure.Hold.GUN)


## The weapon in this figure's hand was used [param times] times, as a [ZeeWeaponNet] kind.
## One kick however many, as `ZeeWeaponNet.apply` does: a burst's recoil in one frame reads
## as the gun jumping out of the hand.
func fired(times: int, kind: int) -> void:
	if times <= 0 or held == null or not held.visible:
		return

	held.on_fired(WATCHED_RECOIL.get(kind, Vector2(0.6, 0.1)), kind)

	# [b]A swing is the arm, not a kick[/b]: the person's slash, over whatever the legs do.
	if kind == ZeeWeaponNet.KIND_SWING and person != null:
		person.swing(GSHumanoidClips.SLASH)



## How far a watched gun kicks per kind of use, in the recoil's own degrees. The real
## recoil is on an outcome that does not travel, so a watcher's is approximate on purpose;
## game-fatal-contact's numbers.
const WATCHED_RECOIL := {
	ZeeWeaponNet.KIND_SWING: Vector2(1.2, 0.0),
	ZeeWeaponNet.KIND_SPAWN: Vector2(2.0, 0.0),
	ZeeWeaponNet.KIND_THROW: Vector2(2.0, 0.0),
	ZeeWeaponNet.KIND_BEAM: Vector2(0.05, 0.0),
}


func describe() -> Dictionary:
	var out := super()
	out["holding"] = String(holding)
	out["swinging"] = person != null and person.overlay != &""
	out["carrying"] = carrying
	return out
