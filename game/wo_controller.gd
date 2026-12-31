extends GSFpsController

## The first-person controller with the hooks a course needs INSIDE the tick: gs-net's predictor replays ticks by
## calling `simulate_tick` directly, so anything done around the tick is skipped on a replay and obstacles would be
## swept where they are now. [method _on_pre_simulate] and [method _on_post_simulate] run in replays.

## The roster walk may call the two hooks below: [member before_fn] only poses the course.
const WALK_HOOKS := true

## `func(tick: int) -> void`: put the world where it is on [param tick], before the motor runs.
var before_fn: Callable = Callable()

## `func(tick: int, state: GSFpsState) -> void`: what the world does to the player after
## the motor has moved them — a carry, a knock, a bounce.
var after_fn: Callable = Callable()

## Set round a roster walk whose after-moves run in one call once everyone has moved ([code]wo_after.gd[/code]):
## the tick only marks [member after_due]. [member batch_fn] is what that call stands for; another
## [member after_fn] is still called.
var after_batched := false
var after_due := false
var batch_fn: Callable = Callable()


func _on_pre_simulate(tick: int, _delta: float) -> void:
	if not GSSimWipeoutAfter.before_tick(self, tick) and before_fn.is_valid():
		before_fn.call(tick)


func _on_post_simulate(tick: int, _delta: float) -> void:
	if not GSSimWipeoutAfter.after_tick(self, tick) and after_fn.is_valid():
		after_fn.call(tick, state)
