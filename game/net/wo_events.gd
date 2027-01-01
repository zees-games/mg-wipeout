extends RefCounted

const WoGame := preload("../wo_game.gd")

## The longest part of a round the clock carries, seconds, and its bits.
const CLOCK_MAX := 1800.0
const CLOCK_BITS := 15

## The wire format for everything that is not a snapshot or an input. Nothing checks that encoders and decoders are
## inverses, so `headless_net` round-trips every one. `STAGE` carries the normalised course document whole, deflated
## (see [WoCourseDoc]); nothing on a course is replicated after that, since obstacles are a function of the tick.

enum Kind {
	## Who you are, how fast the server ticks, and how long each part of a round is.
	HELLO,
	## The course or the arena, as a document. Build it from this.
	STAGE,
	## A player is in the world: net id, name, side, face.
	JOIN,
	LEAVE,
	## A player changed sides.
	TEAM,
	## A prop now exists, what it is, and which net id moves it.
	PROP,
	## A prop is gone.
	PROP_GONE,
	## The round clock and the numbers a client cannot count for itself.
	CLOCK,
	## A round began or ended, and who won.
	ROUND,
	## The round moved on: countdown, course, handover, final death.
	PHASE,
	## Somebody is out of the final death, and what did it.
	DEATH,
	## A barrel went off.
	BLAST,
	## Somebody was given, or picked up, a weapon.
	ARMED,
	## Text for one player.
	NOTICE,
	## One routed chat line.
	CHAT,
	## What this one player's camera is on now that they are out. To its owner only.
	SPECTATE,
	## Somebody fell in, crossed a checkpoint, or finished. What the HUD and the feed say.
	PROGRESS,
	## A weapon is lying in the arena.
	PICKUP,
	## A weapon was picked up, or cleared away.
	PICKUP_GONE,
	## Your shot landed: where, whether it killed, whether to the head. To the shooter only.
	HIT,
	## The stage's toys: their net ids in toy order, then the stage's id (both ends build the toys
	## in the same order from the document). After STAGE, and to a joiner after theirs.
	TOYS,
	## A map's own state (an io course): a door, a button, a hidden brush. Deflated JSON, appended.
	WORLD_IO,
	## A prop broke: where and what it was made of, for the splinters. Appended last: kinds are wire numbers.
	SHATTER,
	## A gun hit the floor: its id, weapon, ammunition, pose, velocity, life left and whether it already rests.
	WEAPON_DROP,
	## A dropped gun came to rest where it lies.
	WEAPON_SETTLED,
	## A dropped gun is gone: taken, timed out or cleared.
	WEAPON_GONE,
	## A fighter's gun left their hands (thrown or dropped dead): who and which. Encoded as ARMED is.
	WEAPON_LOST,
}

enum Ask {
	## I have built my world and can receive. Tell me everything in it.
	READY,
	## I typed a line. The server decides what channel it lands on and who hears it.
	SAY,
	## Put me on that side.
	TEAM,
	## I am out: show me the next person, the previous one, or the other camera.
	SPECTATE,
	## I am out: take me into the free camera, or back onto a player from it.
	ROAM,
	## Switch my flashlight.
	FLASHLIGHT,
	## Throw the gun in my hand.
	DROP_WEAPON,
}

## What a `PROGRESS` event says happened.
enum Progress {
	FELL,
	CHECKPOINT,
	FINISHED,
}

## Every decoder returns an `ok` beside its fields, and every caller checks it: a reader past its end returns
## plausible zeros, so a truncated packet decodes as a valid message about nothing.
const NAME_BYTES := 64
const ID_BYTES := 64

## The largest stage a reader accepts: [WoCourseDoc.WIRE_LIMIT] and its header.
const STAGE_BYTES := 65536 + 16

## The most an avatar document may take in a JOIN. One slot is about eighty bytes; the rest
## is room for slots this game does not have yet, and a cap that a hostile document cannot
## talk its way past.
const AVATAR_BYTES := 1024

## Where a body may be, in metres, on the wire. Read from [WoGame], not written here: a quantised position is decoded
## against this range, so two numbers in two files put the thing somewhere else.
const WORLD_EXTENT := WoGame.NET_WORLD_EXTENT
const POS_BITS := 24

## A team count, like a side, is a varint wherever it is sent: one byte up to 127, and any
## count past that still goes. With no teams a side is a player's own, numbered from 100.

## Phases, three bits: five of them and room for three more.
const PHASE_BITS := 3


static func kind_name(kind: int) -> String:
	var names := Kind.keys()
	return String(names[kind]) if kind >= 0 and kind < names.size() else "?"


static func ask_name(ask: int) -> String:
	var names := Ask.keys()
	return String(names[ask]) if ask >= 0 and ask < names.size() else "?"


static func _w() -> GSNetWriter:
	return GSNetWriter.new()


# hot-script: rules runs on an event: join, leave, prop or map change. Per-tick work here: WRITE IT IN RUST.
static func write_hello(
	player_id: int,
	tick_rate: int,
	server_tick: int,
	team_count: int,
	countdown_seconds: float,
	course_seconds: float,
	handover_seconds: float,
	finale_seconds: float
) -> PackedByteArray:
	var w := _w()
	w.write_varint(player_id)
	w.write_uint(tick_rate, 9)
	w.write_varint(server_tick)
	w.write_varint(maxi(team_count, 0))
	# Fourteen bits over two minutes is seven milliseconds: the countdown is shown to the tenth
	# and a client's must end on the server's tick, not a tenth of a second either side.
	w.write_float_range(countdown_seconds, 0.0, 120.0, 14)
	w.write_float_range(course_seconds, 0.0, CLOCK_MAX, CLOCK_BITS)
	w.write_float_range(handover_seconds, 0.0, 120.0, 14)
	w.write_float_range(finale_seconds, 0.0, CLOCK_MAX, CLOCK_BITS)
	return w.to_bytes()


static func read_hello(r: GSNetReader) -> Dictionary:
	var player_id := r.read_varint()
	var tick_rate := r.read_uint(9)
	var server_tick := r.read_varint()
	var team_count := r.read_varint()
	var countdown := r.read_float_range(0.0, 120.0, 14)
	var course := r.read_float_range(0.0, CLOCK_MAX, CLOCK_BITS)
	var handover := r.read_float_range(0.0, 120.0, 14)
	var finale := r.read_float_range(0.0, CLOCK_MAX, CLOCK_BITS)
	return {
		"player_id": player_id,
		"tick_rate": tick_rate,
		"server_tick": server_tick,
		"team_count": team_count,
		"countdown_seconds": countdown,
		"course_seconds": course,
		"handover_seconds": handover,
		"finale_seconds": finale,
		"ok": r.ok(),
	}


## The course or the arena: [WoCourseDoc.encode]'s bytes as they are. Opaque here and validated at the other end, so a
## document this build cannot read is refused with a sentence rather than half built.
static func write_stage(encoded: PackedByteArray) -> PackedByteArray:
	var w := _w()
	w.write_bytes(encoded)
	return w.to_bytes()


static func read_stage(r: GSNetReader) -> Dictionary:
	var encoded := r.read_bytes(STAGE_BYTES)
	return {"encoded": encoded, "ok": r.ok() and not encoded.is_empty()}


## A join, or a change to who somebody is: name, side, avatar. The avatar is the document (JSON, capped at [constant
## AVATAR_BYTES]), not a skin index, which would make a slot added later need a new wire. Appended, never inserted: a
## field before it would move the team for readers of the old layout.
# hot-script: rules runs on an event: join, leave, prop or map change. Per-tick work here: WRITE IT IN RUST.
static func write_join(
	player_id: int, net_id: int, display_name: String, team: int,
	avatar: GSAvatar = null
) -> PackedByteArray:
	var w := _w()
	w.write_varint(player_id)
	w.write_varint(net_id)
	w.write_string(display_name, NAME_BYTES)
	w.write_varint(maxi(team, 0))
	w.write_string(JSON.stringify(avatar.to_dict()) if avatar != null else "", AVATAR_BYTES)
	return w.to_bytes()


static func read_join(r: GSNetReader) -> Dictionary:
	var player_id := r.read_varint()
	var net_id := r.read_varint()
	var display_name := r.read_string(NAME_BYTES)
	var team := r.read_varint()
	var text := r.read_string(AVATAR_BYTES)
	var avatar: GSAvatar = null

	# A document that does not parse is the stock person, not a refused join: an avatar is
	# cosmetic, and somebody who cannot be drawn as themselves can still be drawn.
	if text != "":
		var parsed: Variant = JSON.parse_string(text)

		if parsed is Dictionary:
			var built := GSAvatar.from_dict(parsed)

			if built.ok:
				avatar = built.value

	return {
		"player_id": player_id,
		"net_id": net_id,
		"name": display_name,
		"team": team,
		"avatar": avatar,
		"ok": r.ok(),
	}


static func write_player(player_id: int) -> PackedByteArray:
	var w := _w()
	w.write_varint(player_id)
	return w.to_bytes()


static func read_player(r: GSNetReader) -> int:
	return r.read_varint()


## Something the world has put out: a prop. [param vehicle] is always false in this game;
## the bit stays so the encoder is mg-smash-copter's, which already has both ends checked.
# hot-script: rules runs on an event: join, leave, prop or map change. Per-tick work here: WRITE IT IN RUST.
static func write_prop(
	net_id: int, kind_id: StringName, at: Vector3, vehicle: bool
) -> PackedByteArray:
	var w := _w()
	w.write_varint(net_id)
	w.write_string(String(kind_id), ID_BYTES)
	w.write_vector3_range(at, -WORLD_EXTENT, WORLD_EXTENT, POS_BITS)
	w.write_bool(vehicle)
	return w.to_bytes()


static func read_prop(r: GSNetReader) -> Dictionary:
	var net_id := r.read_varint()
	var kind_id := r.read_string(ID_BYTES)
	var at := r.read_vector3_range(-WORLD_EXTENT, WORLD_EXTENT, POS_BITS)
	var vehicle := r.read_bool()
	return {
		"net_id": net_id,
		"kind_id": StringName(kind_id),
		"position": at,
		"vehicle": vehicle,
		"ok": r.ok(),
	}


static func write_prop_gone(net_id: int, reason: StringName) -> PackedByteArray:
	var w := _w()
	w.write_varint(net_id)
	w.write_string(String(reason), ID_BYTES)
	return w.to_bytes()


static func read_prop_gone(r: GSNetReader) -> Dictionary:
	var net_id := r.read_varint()
	var reason := r.read_string(ID_BYTES)
	return {"net_id": net_id, "reason": StringName(reason), "ok": r.ok()}


static func write_phase(phase: int) -> PackedByteArray:
	var w := _w()
	w.write_uint(clampi(phase, 0, 7), PHASE_BITS)
	return w.to_bytes()


static func write_pickup(pickup_id: int, weapon_id: StringName, at: Vector3) -> PackedByteArray:
	var w := _w()
	w.write_varint(pickup_id)
	w.write_string(String(weapon_id), ID_BYTES)
	w.write_vector3_range(at, -WORLD_EXTENT, WORLD_EXTENT, POS_BITS)
	return w.to_bytes()


## The chat line's kind field, as gs-sim's `gs_net/chat.rs` writes it.
const CHAT_KIND_BITS := 4


## Whether every [enum GSChatMessage.Kind] fits in [constant CHAT_KIND_BITS]. gs-chat owns
## that enum, so it can grow under this game; headless_net reads this.
static func chat_kinds_fit() -> bool:
	return GSChatMessage.KIND_NAMES.size() <= (1 << CHAT_KIND_BITS)


## The toys' net ids in toy order, then the stage's id, which is what a client pairs them by:
## one whose STAGE has not been built (or never came) has another stage's toys, or none.
static func write_toys(stage_id: StringName, net_ids: PackedInt64Array) -> PackedByteArray:
	var w := _w()
	w.write_varint(net_ids.size())
	for id in net_ids:
		w.write_varint(maxi(int(id), 0))
	w.write_string(String(stage_id), ID_BYTES)
	return w.to_bytes()


static func read_toys(r: GSNetReader) -> Dictionary:
	var count := r.read_varint()
	var ids := PackedInt64Array()
	if count < 0 or count > 256:
		return {"stage_id": &"", "ids": ids, "ok": false}
	for i in count:
		ids.append(r.read_varint())
	var stage_id := StringName(r.read_string(ID_BYTES))
	return {"stage_id": stage_id, "ids": ids, "ok": r.ok()}

