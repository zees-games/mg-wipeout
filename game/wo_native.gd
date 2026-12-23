extends RefCounted
## Whether an object of this game may use its gs-sim twin: only while no developer's script changes what the twin replaces.


## Whether [param owner]'s script overrides one of [param hooks] of this game's own [param file] ("wo_course.gd").
## A script cannot preload the one that extends it, so the chain is searched for the stock file name.
static func overridden(owner: Object, file: String, hooks: PackedStringArray, system: String) -> bool:
	var stock: Script = null
	var script: Script = owner.get_script()

	while script != null:
		if script.resource_path.get_file() == file:
			stock = script
		script = script.get_base_script()

	return stock != null and GSNativeHooks.overridden(owner, stock, hooks, system)
