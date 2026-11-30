# Design notes moved out of the code

The longer reasoning that used to sit above code in the files below, kept here when the comment was cut to its summary. Each entry starts with the line that stayed in the code.

## `game/wo_caches.gd`

- Releases the static caches the game and the family addons hold, for a suite to call just before it quits. The mesh cache holds a built map's collision shapes and meshes, so a suite that built a map world otherwise ends with "resources still in use at exit" (about 14k leaked shapes), which the runner counts as a failure.

## `game/wo_client_view.gd`

- Builds each weapon that can lie about once on a hidden view model under the loading cover. The hands only exist from the first pickup on, so the warm copies a bare [ZeeViewModel], which is what [method _arm_locally] builds (start_for's default look).
