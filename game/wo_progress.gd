extends Node

const WoPlayer := preload("wo_player.gd")

## What a player keeps from a round: the course's numbers, declared in [method schema] and reported to gs-stats as
## DELTAs, and the achievements over them via [GSAchievementStatsLink]. Stand-ins are never counted. Filed under the
## scoped profile key ([member durable_key_fn]) else `u<session>`, fixed when counting begins.

const CHANNEL := "wo.progress"
const REPORT_INTERVAL := 60.0

## Rounds a player was in from the start to the end.
const ROUNDS_PLAYED := &"wo.rounds_played"
## A course crossed before it closed.
const COURSES_FINISHED := &"wo.courses_finished"
## A course crossed first.
const COURSES_FIRST := &"wo.courses_first"
const ROUNDS_WON := &"wo.rounds_won"
## A final death won, still standing in it.
const FINALE_WINS := &"wo.finale_wins"
const FINALE_KILLS := &"wo.finale_kills"
const BEST_ROUND_KILLS := &"wo.best_round_kills"
const DEATHS := &"wo.deaths"
## Into the water on a course: a restart from the last checkpoint, not a death.
const FALLS := &"wo.falls"
## Thrown by an arm, a pendulum or a pusher.
const KNOCKS := &"wo.knocks"
## A course finished without falling in once.
const CLEAN_RUNS := &"wo.clean_runs"
## The published skill figure the site orders by (gs-stats' GSStatsRank).
const RANK_SCORE := &"rank_score"

signal earned(player_id: StringName, title: String, points: int)

var stats: GSStatsTracker = null

## Kills and hits by body zone, through gs-stats' event feed.
var feed: GSStatsEventFeed = null
var achievements: GSAchievementTracker = null
var link: GSAchievementStatsLink = null

## The skill rank: weighted figures or Elo on final-death knockouts, chosen by the wo_rank cvar.
var rank: GSStatsRank = null

## The world's own dictionaries, shared. See [WoSpectate] for why not a reference to it.
var players: Dictionary = {}
var sides: Dictionary = {}

## Metres from a landing inside which a player was not "missed". The world's own hurt
## radius, handed in rather than copied.

## Players present when this round began. Only they have played it.
var _in_round: Dictionary = {}

## player id -> kills in this round, for [constant BEST_ROUND_KILLS].
var _round_kills: Dictionary = {}

## Whether this round reached the corners.
var _reached_finale: bool = false

## `func(player_id: StringName) -> String`: the durable key to file this player under, or
## "" for none. Set by the module from gs-platform; see the class note.
var durable_key_fn: Callable = Callable()

## World id -> the key their numbers are filed under, and back. Fixed at [method record]'s
## first reading for them.
var _keys: Dictionary = {}
## Keys that are only a world id, kept after [method leave] forgets [member _keys].
var _unkept: Dictionary[StringName, bool] = {}
var _ids: Dictionary = {}


static func ids() -> Array[StringName]:
	return [
		ROUNDS_PLAYED, COURSES_FINISHED, COURSES_FIRST, ROUNDS_WON, FINALE_WINS, FINALE_KILLS,
		BEST_ROUND_KILLS, DEATHS, FALLS, KNOCKS, CLEAN_RUNS, RANK_SCORE,
	]


## Every number, once. [b]`publish` on the ones a player page would show[/b]; deaths and
## rounds played are inputs to a ratio rather than figures anybody reads.
static func schema() -> GSStatsSchema:
	var out := GSStatsSchema.new()
	_add(out, ROUNDS_PLAYED, GSStatsDef.Kind.COUNTER, "Rounds played", "rounds", false)
	_add(out, COURSES_FINISHED, GSStatsDef.Kind.COUNTER, "Courses finished", "courses", true)
	_add(out, COURSES_FIRST, GSStatsDef.Kind.COUNTER, "Courses finished first", "courses", true)
	_add(out, ROUNDS_WON, GSStatsDef.Kind.COUNTER, "Rounds won", "rounds", true)
	_add(out, FINALE_WINS, GSStatsDef.Kind.COUNTER, "Final deaths won", "rounds", true)
	_add(out, FINALE_KILLS, GSStatsDef.Kind.COUNTER, "Final death knockouts", "kills", true)
	_add(out, BEST_ROUND_KILLS, GSStatsDef.Kind.BEST, "Best final death", "kills", true)
	_add(out, DEATHS, GSStatsDef.Kind.COUNTER, "Deaths", "deaths", false)
	_add(out, FALLS, GSStatsDef.Kind.COUNTER, "Falls", "falls", true)
	_add(out, KNOCKS, GSStatsDef.Kind.COUNTER, "Wiped out", "knocks", true)
	_add(out, CLEAN_RUNS, GSStatsDef.Kind.COUNTER, "Clean runs", "courses", true)
	GSStatsRank.declare(out, RANK_SCORE, "Rank score")
	GSStatsHitzones.declare(out)
	return out


# hot-script: rules runs on a scoring event. Per-tick work here: WRITE IT IN RUST.
static func _add(
	out: GSStatsSchema, id: StringName, kind: GSStatsDef.Kind, display: String,
	unit: String, publish: bool
) -> void:
	var def := GSStatsDef.make(id, kind, display)
	def.unit = unit
	def.publish = publish
	out.stats.append(def)


## The site boards over these numbers. Each holds a person's best visit; bots and people with no durable key are on none.
const BOARD_ROWS := [
	{"key": "wo.courses_finished", "stat": COURSES_FINISHED, "name": "Most courses finished", "description": "Courses finished in one visit.", "unit": "courses"},
	{"key": "wo.courses_first", "stat": COURSES_FIRST, "name": "First across", "description": "Courses finished first, in one visit.", "unit": "courses"},
	{"key": "wo.rounds_won", "stat": ROUNDS_WON, "name": "Most rounds won", "description": "Rounds won in one visit.", "unit": "rounds"},
	{"key": "wo.finale_wins", "stat": FINALE_WINS, "name": "Final word", "description": "Final deaths won in one visit.", "unit": "rounds"},
]
# By path: a gs-stats from before boards has no such file.
const BOARDS_SCRIPT := "res://addons/gs_stats/runtime/gs_stats_boards.gd"


## For gs-leaderboard's export_site_defs; null without the addons.
static func boards() -> Variant:
	return load(BOARDS_SCRIPT).definitions(BOARD_ROWS) if ResourceLoader.exists(BOARDS_SCRIPT) else null


## What a player can earn, as rules over [method schema]'s numbers. A rule over a stat nothing reports never unlocks
## and nothing errors (the suite checks both ways). Everything is SUM except the best round, HIGHEST.
static func catalogue() -> GSAchievementCatalogue:
	var made: Array[GSAchievement] = []

	made.append(_sum(&"wo.across_the_line", "Across the Line", COURSES_FINISHED, 1.0, 10,
		"Finish a course before it closes.", &"wo.finisher", 1))
	made.append(_sum(&"wo.course_regular", "Course Regular", COURSES_FINISHED, 25.0, 30,
		"Finish twenty-five courses.", &"wo.finisher", 2))
	made.append(_sum(&"wo.first_across", "First Across", COURSES_FIRST, 1.0, 20,
		"Be the first across the finish."))
	made.append(_sum(&"wo.not_a_drop", "Not a Drop", CLEAN_RUNS, 1.0, 25,
		"Finish a course without falling in once."))
	made.append(_sum(&"wo.last_one_dry", "Last One Dry", FINALE_WINS, 1.0, 20,
		"Win a final death, still standing in it."))
	made.append(_sum(&"wo.heavy_hitter", "Heavy Hitter", FINALE_KILLS, 10.0, 25,
		"Put ten people out of final deaths."))

	# A BEST: three in one final death, not three over a career.
	var sweep := GSAchievement.make(&"wo.clean_sweep", "Clean Sweep", [
		GSAchievementRule.make(
			BEST_ROUND_KILLS, 3.0, GSAchievementRule.Op.AT_LEAST,
			GSAchievementRule.Merge.HIGHEST
		),
	])
	sweep.description = "Put three people out in one final death."
	sweep.points = 30
	made.append(sweep)

	# Secret: both are earned by the thing the game is named after, which a player does long
	# before they know there is anything to earn — and the joke only works afterwards.
	var swimmer := _sum(&"wo.strong_swimmer", "Strong Swimmer", FALLS, 50.0, 10,
		"Fall in fifty times.")
	swimmer.secret = true
	made.append(swimmer)

	var wiped := _sum(&"wo.wiped_out", "Wiped Out", KNOCKS, 25.0, 10,
		"Be thrown by an obstacle twenty-five times.")
	wiped.secret = true
	made.append(wiped)

	var out := GSAchievementCatalogue.new()
	out.achievements = made
	return out


# hot-script: rules runs on a scoring event. Per-tick work here: WRITE IT IN RUST.
static func _sum(
	id: StringName, title: String, stat: StringName, target: float, points: int,
	description: String, series: StringName = &"", tier: int = 0
) -> GSAchievement:
	var out := GSAchievement.make(id, title, [
		GSAchievementRule.make(
			stat, target, GSAchievementRule.Op.AT_LEAST, GSAchievementRule.Merge.SUM
		),
	])
	out.description = description
	out.points = points
	out.series = series
	out.tier = tier
	return out


## Turns the backbone report on or off at run time (the family cvar `stats_report`); the cvar is registered after this tracker is built.
func set_reporting(on: bool) -> GSResult:
	if stats == null:
		return GSResult.fail(GSError.CODE_STATE, "There is no stats tracker.")

	if achievements != null:
		achievements.report_to_backbone = on

	if not on:
		stats.report_to_backbone = false
		return GSResult.success(false)

	stats.report_to_backbone = true
	stats.define_on_start = true

	if not stats.reporter.is_available():
		stats.report_to_backbone = false
		GSLog.warn(CHANNEL, "stats reporting needs a backbone client with STATS_WRITE; staying off")
		return GSResult.fail(GSError.CODE_STATE, "No backbone client to report stats through.")

	if stats.get_node_or_null("StatsReportTimer") == null:
		var timer := Timer.new()
		timer.name = "StatsReportTimer"
		timer.wait_time = REPORT_INTERVAL
		timer.autostart = true
		timer.timeout.connect(func() -> void: stats.flush())
		stats.add_child(timer)

	return GSResult.success(true)


## [param directory] empty keeps achievement progress in memory; see
## [member WoConfig.progress_directory]. [param report] is [member WoConfig.report_progress].
func setup(directory: String, report: bool) -> GSResult:
	stats = GSStatsTracker.new()
	stats.name = "Stats"
	stats.schema = schema()
	stats.report_to_backbone = report
	stats.define_on_start = report
	add_child(stats)
	feed = GSStatsEventFeed.new(stats)
	feed.key_of = func(id: Variant) -> StringName: return _key(StringName(str(id)))
	feed.is_bot = func(id: Variant) -> bool: return players.has(id) and (players[id] as WoPlayer).is_bot

	if ResourceLoader.exists(BOARDS_SCRIPT):
		var site_boards: GDScript = load(BOARDS_SCRIPT)
		site_boards.attach(stats, BOARD_ROWS, func(k: StringName) -> bool: return not _unkept.has(k))

	var counted := stats.start()

	if not counted.ok:
		return counted.wrap("wipeout stats")

	achievements = GSAchievementTracker.new()
	achievements.name = "Achievements"
	achievements.catalogue = catalogue()
	achievements.report_to_backbone = report
	# Not published: a server and a client in one process — every suite here — would fight
	# over one registry name, and the link below is handed the tracker directly.
	achievements.register_as = &""

	if directory != "":
		var file_store := GSAchievementStoreFile.new()
		file_store.directory = directory
		achievements.store = file_store
	else:
		achievements.store = GSAchievementStoreMemory.new()

	add_child(achievements)

	var awarded := achievements.start()

	if not awarded.ok:
		return awarded.wrap("wipeout achievements")

	achievements.unlocked.connect(_on_unlocked)

	rank = GSStatsRank.new()
	rank.stat_id = RANK_SCORE
	# Racing and surviving the final death are all the game reports; no kill/death split exists, so a fall costs little.
	rank.terms = [
		{"stat": String(COURSES_FINISHED), "weight": 1.0},
		{"stat": String(COURSES_FIRST), "weight": 2.0},
		{"stat": String(ROUNDS_WON), "weight": 3.0},
		{"stat": String(FINALE_WINS), "weight": 2.0},
		{"stat": String(FINALE_KILLS), "weight": 0.5},
		{"stat": String(FALLS), "weight": -0.05},
	]
	rank.record_fn = func(who: Variant, stat: StringName, value: float) -> void: record(StringName(str(who)), stat, value)  # hot-script: hook callback for events, setup or a script override, not on a traced tick path. Per-tick work here: WRITE IT IN RUST.
	rank.key_fn = func(who: Variant) -> StringName: return _key(StringName(str(who)))  # hot-script: hook callback for events, setup or a script override, not on a traced tick path. Per-tick work here: WRITE IT IN RUST.

	link = GSAchievementStatsLink.new()
	link.name = "StatsLink"
	link.tracker = achievements
	link.stats = stats
	add_child(link)

	return link.start().wrap("wipeout's stats-to-achievements link")


## Files one reading for one person, and starts counting for them the first time. Begun lazily, which keeps stand-ins
## out: a player is added before a bridge or client marks them a stand-in, so a check at join time would count every
## bot. The stores load synchronously, so the tracker has them before the reading that follows.
func record(player_id: StringName, stat: StringName, value: float = 1.0) -> void:
	if stats == null:
		return

	var body: WoPlayer = players.get(player_id)

	if body == null or body.is_bot:
		return

	var key := _key(player_id)

	if not stats.has_player(key):
		_load_baseline(player_id)
		stats.begin(key, body.display_name)
		_begin(key)

	var filed := stats.record(key, stat, value)

	if not filed.ok:
		# WARN: a number a player earned that nobody will ever see. It is a schema or a key
		# that is wrong, and it only ever happens for a reason worth looking at.
		GSLog.warn(CHANNEL, "a reading was refused", {
			"player": String(player_id), "stat": String(stat), "why": filed.error.message,
		})


## A landed hit by body zone; a trace that met no hitbox has no zone.
func report_hit(attacker: StringName, victim: StringName, damage: GSDamage) -> void:
	if feed == null or damage.hit_group == GSHitGroup.GENERIC or not _begun(attacker):
		return
	var side := StringName(str(damage.context.get(GSHitzone.CONTEXT_SIDE, "")))
	var _ok := feed.report_hit(attacker, victim, String(damage.weapon_id), damage.hit_group, damage.health_lost, damage.lethal, side)


## Files a kill for the head-to-head table.
func report_kill(killer: StringName, victim: StringName) -> void:
	if feed != null and _begun(killer):
		var _ok := feed.report_kill(killer, victim)

	if rank != null and rank.mode == GSStatsRank.MODE_ELO and _begun(killer) and _begun(victim):
		var _moved := rank.duel(killer, victim)


## Starts counting for a human player (stand-ins stay out); true when they are counted.
func _begun(player_id: StringName) -> bool:
	var body: WoPlayer = players.get(player_id)
	if stats == null or body == null or body.is_bot:
		return false
	var key := _key(player_id)
	if not stats.has_player(key):
		_load_baseline(player_id)
		stats.begin(key, body.display_name)
		_begin(key)
	return true


## Reads the player's stored lifetime totals before this session's figures are flushed into the store (reading later would count them twice). The file store answers without suspending.
func _load_baseline(player_id: StringName) -> void:
	if rank != null and stats.store != null:
		rank.load_baseline(stats.store, player_id)


## The key a player's numbers are filed under. Asked of [member durable_key_fn] once, then
## remembered; see the class note.
# hot-script: rules runs on an event: called once when it happens, not per tick. Per-tick work here: WRITE IT IN RUST.
func _key(player_id: StringName) -> StringName:
	if _keys.has(player_id):
		return _keys[player_id]

	var key := player_id

	if durable_key_fn.is_valid():
		var durable := str(durable_key_fn.call(player_id))

		if durable != "":
			key = StringName(durable)

	_keys[player_id] = key
	_ids[key] = player_id

	if key == player_id:
		_unkept[key] = true

	return key


## Loads somebody's lifetime progress. A statement call, never assigned: the tracker's
## `begin` is a coroutine, and this is the family's pattern for starting one from code that
## is not — `await` inside, a bare call outside.
func _begin(player_id: StringName) -> void:
	var began: GSResult = await achievements.begin(String(player_id))

	if not began.ok:
		# WARN: this player will earn nothing this session, and they will not be told why.
		GSLog.warn(CHANNEL, "achievement progress could not be loaded", {
			"player": String(player_id), "why": began.error.message,
		})


## Saves somebody's progress as they go. See [method _begin].
func _end(player_id: StringName) -> void:
	var ended: GSResult = await achievements.end(String(player_id))

	if not ended.ok:
		GSLog.warn(CHANNEL, "achievement progress could not be saved", {
			"player": String(player_id), "why": ended.error.message,
		})


## Stops counting for somebody who left, and saves what they earned.
func leave(player_id: StringName) -> void:
	_in_round.erase(player_id)
	_round_kills.erase(player_id)

	var key: StringName = _keys.get(player_id, player_id)
	_keys.erase(player_id)
	_ids.erase(key)

	if stats == null or not stats.has_player(key):
		return

	var _values := stats.end(key)
	if rank != null:
		rank.forget(player_id)
	link.forget(String(key))
	_end(key)


func session_values(player_id: StringName) -> GSStatsValues:
	return stats.session_values(_keys.get(player_id, player_id)) \
		if stats != null else GSStatsValues.new()


## The key [param player_id]'s numbers are filed under. For a console command and a suite.
func filed_under(player_id: StringName) -> StringName:
	return _keys.get(player_id, player_id)


func on_round_began() -> void:
	_in_round.clear()
	_round_kills.clear()
	_reached_finale = false

	for id: StringName in players:
		_in_round[id] = true


## The finishers are in an arena.
func on_handover() -> void:
	_reached_finale = true


## Somebody fell in on a course and was put back.
func on_fell(player_id: StringName) -> void:
	record(player_id, FALLS)


## An obstacle threw somebody. Counted where the knock is decided, which on a server is the
## player's own tick.
func on_knocked(player_id: StringName) -> void:
	record(player_id, KNOCKS)


## Somebody crossed the finish, [param place] first.
func on_finished(player_id: StringName, place: int, _seconds: float) -> void:
	record(player_id, COURSES_FINISHED)

	if place == 1:
		record(player_id, COURSES_FIRST)

	var body: WoPlayer = players.get(player_id)

	if body != null and body.falls == 0:
		record(player_id, CLEAN_RUNS)

	_publish_rank(player_id)


## A round ended. [param winner] is a side, or 0 for a draw.
func on_round_over(winner: int) -> void:
	for id: StringName in _in_round.keys():
		var body: WoPlayer = players.get(id)

		if body == null:
			continue

		record(id, ROUNDS_PLAYED)

		var side := int(sides.get(id, 0))

		if winner > 0 and side == winner:
			record(id, ROUNDS_WON)

			if _reached_finale and body.is_alive() and not body.watching:
				record(id, FINALE_WINS)

		var kills := int(_round_kills.get(id, 0))

		if kills > 0:
			record(id, BEST_ROUND_KILLS, float(kills))

		_publish_rank(id)

	_in_round.clear()
	_round_kills.clear()


## Republishes the weighted score from this session's figures; Elo files itself on each duel.
func _publish_rank(player_id: StringName) -> void:
	if rank == null or rank.mode != GSStatsRank.MODE_WEIGHTED or not _begun(player_id):
		return
	var _s := rank.publish_lifetime(player_id, session_values(player_id), stats.schema)


## Somebody is out. [param by] is who did it, or empty for the world.
func on_died(player_id: StringName, by: StringName, _fell: bool, in_finale: bool) -> void:
	record(player_id, DEATHS)

	if by == &"" or by == player_id or not players.has(by):
		return

	if int(sides.get(by, 0)) == int(sides.get(player_id, 0)):
		return

	if in_finale:
		record(by, FINALE_KILLS)
		_round_kills[by] = int(_round_kills.get(by, 0)) + 1


func _on_unlocked(player: String, achievement: GSAchievement) -> void:
	# INFO: what an admin keeps. "I did the thing and was not told" is answered here.
	GSLog.info(CHANNEL, "an achievement was unlocked", {
		"player": player, "achievement": String(achievement.id), "points": achievement.points,
	})
	# Back to the world's id: the world tells the player, and the world knows them by that.
	earned.emit(_ids.get(StringName(player), StringName(player)),
		achievement.display_name, achievement.points)


func describe() -> Dictionary:
	return {
		"tracking": stats.players().size() if stats != null else 0,
		"in_round": _in_round.size(),
		"achievements": achievements.catalogue.size() if achievements != null else 0,
	}


func describe_lines() -> PackedStringArray:
	var out := PackedStringArray()

	if stats != null:
		out.append_array(stats.describe_lines())

	if achievements != null:
		out.append_array(achievements.describe_lines())

	return out
