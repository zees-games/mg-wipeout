extends GSGameModule

const WoServices := preload("wo_services.gd")
const WoSimHost := preload("wo_sim_host.gd")
const WoWorld := preload("wo_world.gd")
const WoGame := preload("wo_game.gd")
const WoVote := preload("wo_vote.gd")
## By path, so the game still loads on a zee-gs-weapons older than API 20.
const ZEE_GROUPS := "res://addons/zee_weapons/zee_weapon_groups.gd"

## The players' vote for the next course; null when it could not be built.
var vote: WoVote = null


## The courses the SERVER names (its map config, not this game's), added to the catalogue.
## Called after EVERY catalogue load: `load_from` forgets everything read before, so a reload
## that skipped this dropped every delivered course.
func _add_delivered_courses(world: WoGame) -> int:
	if server == null or world.catalogue == null:
		return 0

	var read := 0

	# Every course's world mesh up front: a server that read the catalogue with only the ungrouped files mounted would
	# skip each course whose mesh is in a download group and play the one that has none.
	var _failed: PackedStringArray = await WoWorld.fetch_all_groups()

	for root in await GSGameContent.map_dirs(server, "courses"):
		read += world.catalogue.add_directory(root)

	return read


@warning_ignore("native_method_override")
func _on_say_requested(peer_id: int, channel_id: StringName, text: String) -> void:
	var said: GSResult = services.call("say", peer_id, channel_id, text)

	if said.ok:
		return

	# Back to the one person who asked. A refusal broadcast would be a rate limit announced
	# to the server.
	bridge.call("notice", peer_id, said.error.message)


## A `!command` typed into chat, run through the console as the person who typed it, so a
## missing flag is refused by the same file that refuses it at the console.
func _on_chat_command(peer_id: int, command: String, args: PackedStringArray) -> void:
	if server == null:
		return

	var session := server.session_of(peer_id)

	if session == null:
		return

	for reply in server.run_command_as_uid(
		session.uid(), command, args, GSCmdContext.Source.CHAT
	):
		bridge.call("notice", peer_id, reply)


func _cmd_say(ctx: GSCmdContext) -> void:
	var text := ctx.rest()

	if text.strip_edges() == "":
		ctx.reply("Say what?")
		return

	if services == null or services.get("chat") == null:
		ctx.reply("This server has no chat.")
		return

	var announced: Variant = services.get("chat").call("announce", text, WoServices.CH_ALL)

	if announced is GSResult and not (announced as GSResult).ok:
		ctx.reply_error(announced)
		return

	ctx.reply("Said: %s" % text)


func _cmd_status(ctx: GSCmdContext) -> void:
	var world := game as WoGame

	if world == null:
		ctx.reply("No world.")
		return

	ctx.reply_lines(world.describe_lines())


func _cmd_net(ctx: GSCmdContext) -> void:
	if bridge == null:
		ctx.reply("No bridge; this server is not replicating anything.")
		return

	ctx.reply_lines(bridge.call("describe_lines"))

	if services != null:
		ctx.reply_lines(services.call("describe_lines"))


func _cmd_courses(ctx: GSCmdContext) -> void:
	var world := game as WoGame

	if world == null or world.catalogue == null:
		ctx.reply("No world.")
		return

	ctx.reply_lines(world.catalogue.describe_lines())
	ctx.reply("playing: %s" % str(world.course_doc.get("id", "-")))


func _cmd_rotation(ctx: GSCmdContext) -> void:
	var world := game as WoGame

	if world == null or world.catalogue == null or not world.catalogue.has_rotation_file():
		ctx.reply("There is no maps.yml; every course rotates.")
		return

	var file := world.catalogue.rotation_file

	if ctx.argc() == 0:
		ctx.reply("Rotations: %s (active: %s)" % [", ".join(file.rotation_names()), file.active_name()])
		return

	var wanted := ctx.arg(0)
	var switched := world.catalogue.switch_rotation(wanted)

	if not switched.ok:
		ctx.reply(switched.error.message)
		return

	if vote != null:
		vote.refresh_maps()

	ctx.reply("Rotation: %s" % wanted)


func _cmd_maps_reload(ctx: GSCmdContext) -> void:
	var world := game as WoGame

	if world == null or world.catalogue == null:
		ctx.reply("No world.")
		return

	var read := world.load_rotation()

	if vote != null:
		vote.refresh_maps()

	ctx.reply("maps.yml read." if read.ok else read.error.message)


func _cmd_reload(ctx: GSCmdContext) -> void:
	var world := game as WoGame

	if world == null or world.catalogue == null:
		ctx.reply("No world.")
		return

	var loaded := world.catalogue.load_from(world.config.course_directory)
	loaded += await _add_delivered_courses(world)
	world.catalogue.apply_rotation(world.config.course_ids)

	if vote != null:
		vote.refresh_maps()

	ctx.reply("%d documents read; %d refused. The next round draws from them." % [
		loaded, world.catalogue.refused.size()])


## One `round_played` app points event per seated player; nothing without a points config or platform key.
## Every seated player played the round. One abandoned for want of players pays nobody, or two
## accounts could farm it by joining and leaving; `humans` is what the site's bot-match rule reads.
func _report_round_points(_number: int, _winner: int, outcome: int) -> void:
	if outcome == GSMatchRules.Outcome.ABANDONED:
		return
	if not has_method(&"report_points"):
		return
	for userid: int in roster.joined:
		var _r: Variant = call(&"report_points", roster.session_of(userid), "round_played", 1, {"humans": roster.joined.size()})


func _wire_round_points(match_node: Node) -> void:
	if match_node != null:
		var _points: int = match_node.connect(&"round_ended", _report_round_points)


## The zee-gs-weapons download groups a joining web client needs: the weapons that lie about here. None with a zee older than API 20, which has no groups.
func addon_groups() -> Dictionary[String, Array]:
	var out: Dictionary[String, Array] = {}  # perf-lint: allow alloc once, as a server starts
	if ResourceLoader.exists(ZEE_GROUPS):
		out["zee_weapons"] = (load(ZEE_GROUPS) as Script).call(&"join_groups", (game as WoGame).weapon_pool())  # perf-lint: allow all once, as a server starts
	return out
