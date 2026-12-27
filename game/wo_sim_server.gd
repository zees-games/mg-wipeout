extends GSGameSimServer

const WoConfig := preload("wo_config.gd")
const WoGame := preload("wo_game.gd")
const WoSimHost := preload("wo_sim_host.gd")

## The authoritative game of a solo session in its own process ([code]wo_sim_host.gd[/code]): the same world,
## [GSServer] and [code]wo_module.gd[/code] a public server runs, as a loopback server the solo client spawns and joins.
## Flags after `--`: `--port N --bots N --ready PATH --config_file PATH --cvar name=value` plus `--wo-*`.

var world: WoGame = null


func _build(server: GSServer) -> GSGameModule:
	# The solo client's config layers (its file, the environment, the forwarded `--wo-*`): both ends read the same numbers.
	var game_config := WoConfig.new()
	var config_file := WoSimHost.arg("--config_file")
	var binder := WoConfig.make_binder(game_config, config_file if config_file != "" else "user://cfg/wipeout.json")
	var loaded := binder.load_layers()
	if not loaded.ok:
		_die("config: %s" % loaded.error.message)
		return null
	world = WoGame.new()
	world.name = "World"
	world.config = game_config
	world.config_binder = binder
	world.tick_rate = Engine.physics_ticks_per_second
	add_child(world)
	await get_tree().process_frame

	var path := (get_script() as Script).resource_path.get_base_dir().path_join("wo_module.gd")
	var module_loaded: GSResult = await server.modules.load_module(path)
	if not module_loaded.ok:
		_die("module: %s" % module_loaded.error.message)
		return null
	return server.modules.get_module("wipeout") as GSGameModule


func _setup(server: GSServer) -> bool:
	# Solo's field: the stand-ins and one seat for the player, whatever `bot_quota` says on a public server.
	var bots := int(WoSimHost.arg("--bots"))
	if not _set_cvar(server, "bot_quota_mode", "fill") or not _set_cvar(server, "bot_quota", str(bots + 1)) \
			or not _set_cvar(server, "bot_quota_empty", "0") or not _set_cvar(server, "wo_bots", "1" if bots > 0 else "0"):
		return false
	var difficulty := WoSimHost.arg("--bot_difficulty")
	if difficulty != "":
		GSLog.result(CHANNEL, "bot difficulty from the command line", GSBotSettings.of(world).set_difficulty(difficulty))
	return true


# hot-script: hook boot log only, runs once
func _ready_note() -> String:
	return "bots=%d" % int(WoSimHost.arg("--bots"))  # perf-lint: allow string_build (boot log, runs once)
