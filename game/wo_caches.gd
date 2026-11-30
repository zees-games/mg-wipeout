extends RefCounted

## Releases the static caches the game and the family addons hold, for a suite to call just before it quits,
## so a suite that built a map world does not end with "resources still in use at exit" (docs/comment-notes.md).
## After it the statics are empty: a running game never calls it.

const WoTextures := preload("wo_textures.gd")
const WoWorld := preload("wo_world.gd")
const WoPlayer := preload("wo_player.gd")
const WoCourseBase := preload("wo_course_base.gd")


static func release() -> void:
	GSMapBspMesh.release_statics()
	WoTextures.forget_cache()
	WoWorld.forget_cache()
	WoPlayer.forget_cache()
	WoCourseBase._streaks = null
	WoCourseBase._crowd_shader = null
	GSHumanoidFigure.clear_cache()
	GSHudPiece.clear_cache()
	GSMenuKit.clear_cache()
	GSPropBodyLook.clear_cache()
	GSPropModel.clear_cache()
	ZeeWeaponsStatics.release()
	GSVoiceCodec.clear_registry()
	GSLog.clear_cache()
	GSRegistry.clear_cache()
