#!/usr/bin/env bash
# One map roam capture on this machine, on gs-game's visual QA shot tool; normally started by tools/map_roam.sh.
exec bash "$(dirname "$0")/../addons/gs_game/tools/gs_game_visual_qa_shot.sh" --script tools/map_roam.gd --out screenshots/map_roam --fps 5 \
  --keep '^ROAM\|map_roam:' -- "$@"
