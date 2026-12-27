extends "wo_course_base.gd"

## The course's route: the points a stand-in runs along, its forks, and how far along each point is.


## The route a stand-in follows, as the document gives it.
func route() -> Array:  # perf-lint: allow all the document's own list, rows of mixed keys
	return doc.get("route", [])  # perf-lint: allow all the document's own list, handed out as it is
