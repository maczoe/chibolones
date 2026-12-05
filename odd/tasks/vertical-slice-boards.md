# W4 — Vertical slice: 5-board run, 9 identity pool, demo polish

The vertical slice (rework-balatro-core.md T8, S12) replaces the run's board
roster with a demo-grade 5-board run: Cohete always opens, three random
boards from the 9-board pool, El Diablo always closes. The 25 existing
board defs stay untouched and debug-only.

## Specs

S1 (user): "Dejamos todos los tableros hasta ahora solo para el modo debug, vamos a definir en conjunto como se comportan los tableros del vertical slice."
S2 (user): "Los que ya existen y se mantienen en el vertical slice son Cohete (El tablero básico inicial), Guacamole, El fantasma, El espejo (este cambiará su definición). Los que se definiran como tableros nuevos serán El yoyo, la rana, orión, Básquetbol y el Diablo."
S3 (user): "Vamos construyendo tablero por tablero de la run en los primeros 5 tableros, el primero siempre será Cohetes y el último siempre será el diablo, los otros tres serán tableros aleatorios dentro del pool de los que se definieron."
S4 (user): "El objetivo es dejar estos tableros lo suficientemente pulidos como para presentarlos como demo, incluyendo el juice, musica, sonidos y mecánicas completas"
S5 (user): "Vertical slice son los 9 tableros en una run de 5 tableros"
S12 (feature, rework-balatro-core.md) quote of the board list: "tablero básico con temática de Juegos artificiales / Cohetes, Guacamole, El Yoyo, El Fantasma, La Rana, Orión, El Espejo, Básquetbol de Feria y El Diablo (Jefe del bloque 1 con 3 agujeros nulos visibles al inicio del turno)".
S13 (user, firework juice): "el juice que se agrega es un efecto que estará permanentemente en todos los tableros, es el efecto de un fuego artificial que se dibuja desde la posición en pantalla donde se realizó la anotación en el agujero, hasta la posición donde aparece la puntuación terminando con una explosión de juego artificial del tamaño variable en base a la cantidad de la anotación, esta animación debe variar y verse como un fuego artificial, vamos a probar solamente arrancar con este efecto en el tablero inicial cohete."
S14 (user, Crate mechanics kept): "La mecánica se queda simple como está" (Cohete).
S15 (user, Guacamole definition): "Mantenemos igual, pero con 4 topos" y el tiro que cae en un topo vivo queda "Tiro anulado (hoy)".
S16 (user, El Fantasma definition): "Mantener como está" (muesca fantasma por tiro, parpadeo cada 2s, solo cuenta visible).

## Tasks

- T1 [S13,S14] DONE commit 9d0b300. Cohete unit: board_01 re-themed to Cohete (feria espacial / juegos artificiales) + cross-board fireworks score effect, enabled only on Cohete for the first pass; committed with a headless regression suite. Commit: W4/U1.
- T2 [S2] Define the remaining 8 pool boards with the user, one at a time (Guacamole, El Yoyo, El Fantasma, La Rana, Orión, El Espejo new definition, Básquetbol de Feria, El Diablo). Commit: one unit per board.
- T3 [S3,S5] Run of 5: Cohete fixed first, 3 random pool picks, El Diablo fixed last (boss with 3 trap/void holes visible at turn start); old 25 boards leave the run roster but stay reachable in the debug picker. Commit: W4/U-run.
- T4 [S4] Demo polish per board: juice, music, sounds, complete mechanics. Commit: per-board units.
- T5 [S1,S2] Suites green + user playtest gate per board before calling it done.

## Log

- L1 (user, verbatim): "Dejamos todos los tableros hasta ahora solo para el modo debug, vamos a definir en conjunto como se comportan los tableros del vertical slice. Los que ya existen y se mantienen en el vertical slice son Cohete (El tablero básico inicial), Guacamole, El fantasma, El espejo (este cambiará su definición). Los que se definiran como tableros nuevos serán El yoyo, la rana, orión, Básquetbol y el Diablo. Vamos construyendo tablero por tablero de la run en los primeros 5 tableros, el primero siempre será Cohetes y el último siempre será el diablo, los otros tres serán tableros aleatorios dentro del pool de los que se definieron. El objetivo es dejar estos tableros lo suficientemente pulidos como para presentarlos como demo, incluyendo el juice, musica, sonidos y mecánicas completas"
- L2 (user, verbatim): "Vertical slice son los 9 tableros en una run de 5 tableros"
- L3 (user, Cohete definition, verbatim): "La mecánica se queda simple como está, el tema son cohetes y juegos artificiales, el juice que se agrega es un efecto que estará permanentemente en todos los tableros, es el efecto de un fuego artificial que se dibuja desde la posición en pantalla donde se realizó la anotación en el agujero, hasta la posición donde aparece la puntuación terminando con una explosión de juego artificial del tamaño variable en base a la cantidad de la anotación, esta animación debe variar y verse como un fuego artificial, vamos a probar solamente arrancar con este efecto en el tablero inicial cohete. Luego vamos a iterar sobre otros efectos que estarán presentes en todo el aspecto y juice del juego, hasta tener el primer tablero bien pulido"


## Log
- L4: U1 delivered (commit 9d0b300): BoardDef.score_fx data gate, fireworks in juice.gd (tracer hole->HUD score + burst sized by value, varied palette/jitter/count), board 1 Cohete-only for now. RED->GREEN suite tests/cochete.gd; themes fixed backdrop_speed range; smoke/hooks/run_loop/scene_structure/objectives green.
- L5: playtest round 1 (user fixes, commit 3b321ee): board length 8.0 restored (dropped on re-theme); fireworks reworked — rocket sized by BASE score from board.last_breakdown, one extra staggered explosion per +Mult/xMult application, fuse-colored trail (naranja/amarillo/fuego), random colors per explosion, board.fx_lock blocks controls while the show plays (pause exempt), JuiceFX on layer 1 under hosted overlays; smoke waits for fx_finished between attempts. Shop issue reported by user NOT reproduced headless (w3_flow green); suspect debug picker (S8: no shop in debug by design) — awaiting user repro confirmation.
- L6: user tweak (commit 24c33f1): the firework rocket trail now bends with a per-show random lateral arc (-110..110 px around the midpoint along the perpendicular of the hole-to-score span), so the flight is never the same straight seam.
- L7: user request (commit f9d97b4): the fireworks show now GATES the embed apply — real-play embeds (inside the _update_flight physics scan) spawn the show and defer the score to juice.fx_finished, so HUD total, objective re-check and win/loss (ammo spend / round over / defeat) all land after the explosion. _in_marble_scan window is the real-play discriminator (Engine.is_in_physics_frame was true inside suite coroutines resumed by await physics_frame); _force_score_defer is the test seam; juice.show_firework returns bool so a no-show embed applies immediately. inventory suite gained _await_fx around throw assertions.
- L8: playtest round 2 (commit 0791e67): three-phase show — (1) rocket arc pronounced (bend +-220 px), (2) detonation fires fx_finished, board applies score there and PUNTOS label pops (scale TRANS_BACK + random hue sweep; hud.score_pop), shells burst radially (born rotated anywhere in circle, gravity ZERO during expansion), (3) particles drain before juice.drained releases fx_lock.
- L9: user rejected the burst look (commit 4dbee07): explosion rebuilt on the user-supplied SingleFirework class (scripts/board/firework.gd — soft-circle texture, core->color->fade ramp, flash particle, shockwave double ring, tiers PEQUENA/GRANDE/MEGA/MEDIANA). FireworkShow fires shells tiered by base power; glow-enabled WorldEnvironment raised palette RGB >1.0 for bloom. Phases/ordering/rocket arc/fuse trail unchanged.
- L10: look round 3 (commit 7043683): sparks cut to 65% tier size; each shell rolls 30% chance of a white-hot ramp (white -> warm white -> gold fade) so bursts mix color shells with white glints.
- L11 (user, verbatim): "Mantenemos igual, pero con 4 topos" (mecánica Guacamole) y penalti de topo vivo: "Tiro anulado (hoy)". Commit: mole_trap_count 5->4 en data/modifiers/guacamole.tres + hooks suite expectation; RED->GREEN (hooks, objectives, themes).
- L12 (user, verbatim): El Fantasma "Mantener como está" (T2 confirmación, sin cambio de código). Definido el pool como candidato aleatorio; commit f4082cb (Guacamole) + este log.
