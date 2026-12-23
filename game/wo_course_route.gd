extends "wo_course_base.gd"

## The course's route: the points a stand-in runs along, its forks, and how far along each point is.


## The route a stand-in follows, as the document gives it.
func route() -> Array:  # perf-lint: allow all the document's own list, rows of mixed keys
	return doc.get("route", [])  # perf-lint: allow all the document's own list, handed out as it is


## The route point nearest [param at], the first of equals; 0 without a route.
func route_nearest(at: Vector3) -> int:
	var points := route()
	if not is_same(_route_of, points) or _route_at.size() != points.size():
		_route_of = points
		_route_at.resize(points.size())
		for index in points.size():
			_route_at[index] = (points[index] as Dictionary)["at"]
	var best := 0
	var best_distance := INF
	for index in _route_at.size():
		var distance := at.distance_to(_route_at[index])
		if distance < best_distance:
			best_distance = distance
			best = index
	return best


## The route point after [param index] for somebody on [param branch] of a fork. A fork's branches are laid out one
## after the other, so walking on skips every branch but your own: its own on a branch point, else [param branch].
func route_next(index: int, branch: int = 0) -> int:
	var points := route()
	if index >= 0 and index < points.size() and int((points[index] as Dictionary).get("branch", 0)) != 0:  # perf-lint: allow all the document's own row, a few reads a step
		branch = int((points[index] as Dictionary)["branch"])
	var next := index + 1
	while next < points.size():
		var on := int((points[next] as Dictionary).get("branch", 0))  # perf-lint: allow all the document's own row, a few reads a step
		if on == 0 or on == branch:
			return next
		if branch == 0:
			branch = on
			return next
		next += 1
	return next


## The route point before [param index] on the same way through (see [method route_next]).
func route_prev(index: int, branch: int = 0) -> int:
	var points := route()
	if index >= 0 and index < points.size() and int((points[index] as Dictionary).get("branch", 0)) != 0:  # perf-lint: allow all the document's own row, a few reads a step
		branch = int((points[index] as Dictionary)["branch"])
	var before := index - 1
	while before >= 0:
		var on := int((points[before] as Dictionary).get("branch", 0))  # perf-lint: allow all the document's own row, a few reads a step
		if on == 0 or on == branch or branch == 0:
			return before
		before -= 1
	return before


## The branches of the fork that starts after route point [param index], as
## `[{branch, risky}]` in the order they are laid out; empty where no fork starts.
## Kept per route point: every stand-in asks each time it picks its next point. Read only.
func route_branches(index: int) -> Array[Dictionary]:
	var points := route()
	if not is_same(_forks_of, points) or _forks_size != points.size():
		_forks_of = points
		_forks_size = points.size()
		_forks.clear()
	if not _forks.has(index):
		_forks[index] = _read_branches(points, index)
	return _forks[index]


func _read_branches(points: Array, index: int) -> Array[Dictionary]:  # perf-lint: allow all once a route point, then kept
	var out: Array[Dictionary] = []  # perf-lint: allow all once a route point, then kept
	if index < 0 or index + 1 >= points.size() or int((points[index] as Dictionary).get("branch", 0)) != 0:  # perf-lint: allow all once a route point, then kept
		return out
	var seen := {}  # perf-lint: allow all once a route point, then kept
	var next := index + 1
	while next < points.size():
		var point: Dictionary = points[next]  # perf-lint: allow all once a route point, then kept
		var on := int(point.get("branch", 0))  # perf-lint: allow all once a route point, then kept
		if on == 0:
			break
		if not seen.has(on):
			seen[on] = true
			out.append({"branch": on, "risky": bool(point.get("risky", false))})  # perf-lint: allow all once a route point, then kept
		next += 1
	return out


var _progress: PackedFloat32Array = PackedFloat32Array()
var _progress_of: Array = []  # perf-lint: allow all the document's own list, kept to compare
## Each route point's place, for [method route_nearest], and the route they were read from.
var _route_at := PackedVector3Array()
var _route_of: Array = []  # perf-lint: allow all the document's own list, kept to compare
## The branches read so far for [method route_branches], by route point, and the route they were read from.
var _forks: Dictionary[int, Array] = {}
var _forks_size := -1
var _forks_of: Array = []  # perf-lint: allow all the document's own list, kept to compare


## How far along the course each route point is, in metres, a fork counted as long as its shortest branch. What the
## race order reads, so a runner on the long way round is not counted ahead of one who took the short cut.
func route_progress() -> PackedFloat32Array:
	var points := route()
	if is_same(_progress_of, points) and _progress.size() == points.size():
		return _progress
	var out := PackedFloat32Array()  # perf-lint: allow all once a route, then kept
	out.resize(points.size())
	var fork_from := 0
	var index := 0
	while index < points.size():
		var point: Dictionary = points[index]  # perf-lint: allow all once a route, then kept
		if index == 0:
			out[0] = 0.0
			index += 1
			continue
		if int(point.get("branch", 0)) == 0:  # perf-lint: allow all once a route, then kept
			var before: Dictionary = points[index - 1]  # perf-lint: allow all once a route, then kept
			out[index] = out[index - 1] + (before["at"] as Vector3).distance_to(point["at"])
			fork_from = index
			index += 1
			continue
		# A fork from `fork_from` to the next point on branch 0.
		var join := index
		while join < points.size() and int((points[join] as Dictionary).get("branch", 0)) != 0:  # perf-lint: allow all once a route, then kept
			join += 1
		var lengths := {}  # perf-lint: allow all once a route, then kept
		var walked := {}  # perf-lint: allow all once a route, then kept
		for b: Dictionary in route_branches(fork_from):
			var on := int(b["branch"])
			var last: Vector3 = (points[fork_from] as Dictionary)["at"]
			var total := 0.0
			for k in range(index, join):
				if int((points[k] as Dictionary)["branch"]) == on:
					total += last.distance_to((points[k] as Dictionary)["at"])
					walked[k] = total
					last = (points[k] as Dictionary)["at"]
			if join < points.size():
				total += last.distance_to((points[join] as Dictionary)["at"])
			lengths[on] = maxf(total, 0.01)
		var shortest := INF
		for on: int in lengths:
			shortest = minf(shortest, float(lengths[on]))
		for k in range(index, join):
			var on := int((points[k] as Dictionary)["branch"])
			out[k] = out[fork_from] + float(walked.get(k, 0.0)) * shortest / float(lengths.get(on, 1.0))  # perf-lint: allow all once a route, then kept
		if join < points.size():
			out[join] = out[fork_from] + shortest
			fork_from = join
		index = join + 1
	_progress = out
	_progress_of = points
	return out
