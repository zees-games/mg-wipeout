#!/usr/bin/env bash
# The map roam: gs-game's shared driver (docs/map-roam.md there) with tools/map_roam.conf.
exec bash "$(dirname "$0")/../addons/gs_game/tools/gs_game_map_roam.sh" "$@"
