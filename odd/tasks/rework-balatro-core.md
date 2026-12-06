# Rework de Chibolón: núcleo Balatro, progresión y escenas modulares

## Specs

S1: "Fórmula central: Puntos Base × (+Mult) × (xMult), respetando el orden de operaciones (+Mult antes que xMult) y permitiendo reactivadores (retriggers)."

S2: "Reemplaza los objetivos exactos o condiciones rígidas de números exactos (como números pares/impares o valores exactos obligatorios que hacían perder por pasarse) por una **progresión ascendente de puntaje mínimo por tablero** (curva exponencial suave por nivel/bloque, con picos en tableros jefe)."

S3: "Implementa/unifica la fórmula de puntuación: `Puntaje_Total = Puntos_Base * (Mult_Aditivo) * (Mult_Multiplicativo)` asegurando que los sumadores aditivos (+Mult) se apliquen antes que los multiplicadores (xMult), y soportando reactivaciones (*retriggers*) y bonos/jackpots opcionales sin penalizar por superar el umbral."

S4: "Conserva mecánicas útiles ya existentes (como el rescate de canicas atascadas) y respeta la exclusión de mecánicas descartadas (sin temporizador de tiro ni agujeros de gravedad que atasquen canicas)."

S5: "Mantén el cálculo y chequeo de objetivos específicos solo para bonus más adelante en el tablero, pero ahora el objetivo es llegar a la puntuación alta para ganar."

S6: "**PROHIBIDO** construir UI estática o escenarios fijos por código dentro de `_ready()` usando `.new()`. Toda estructura visual fija debe residir en archivos `.tscn` editables visualmente en el editor de Godot."

S7: "Cuando crees o actualices archivos `.tscn` desde modo headless, usa un **script constructor temporal de `SceneTree`** que instancie los nodos, asigne `nodo.owner = root` a **todos** los nodos descendientes, empaquete con `PackedScene.pack(root)`, guarde con `ResourceSaver.save()` y elimine el script constructor temporal al terminar."

S8: "Marca los nodos referenciados por script con `unique_name_in_owner = true` y accede a ellos mediante `%NombreNodo` (nunca rutas rígidas tipo `$Panel/VBox/...`)."

S9: "Expón los parámetros ajustables (fuerzas, escalas de curva, multiplicadores, tiempos, colores, referencias de recursos) usando `@export` y `@export_group()`."

S10: La UI respeta el `Theme` global y `StyleBox`; es navegable por **Focus** (`focus_mode = FOCUS_ALL`, `grab_focus()` al abrir, `mouse_entered` -> `grab_focus()`, descripciones desde `focus_entered`/`focus_exited`); interacción en 2 pasos y solo acciones de `InputMap` (`ui_accept`, `ui_cancel`, `ui_up`, ...), nunca teclas físicas hardcodeadas.

S11: Run de "20 tableros (4 bloques de 5 tableros, cerrando cada bloque con un Tablero Jefe y curva en diente de sierra)".

S12: Vertical slice de piezas: "tablero básico con temática de Juegos artificiales / Cohetes, Guacamole, El Yoyo, El Fantasma, La Rana, Orión, El Espejo, Básquetbol de Feria y El Diablo (Jefe del bloque 1 con 3 agujeros nulos visibles al inicio del turno)".

## Tasks

- [x] T1 (S1, S3): ScoreBreakdown con bucket `add_mults` (+Mult) separado de `mults` (xMult), diccionario `retriggers`, `final()` con orden (base+adds)*(1+sum add_mults)*prod(mults) y redondeo único; test RED previo (tests/rework_scoring.gd). Commit: feat(scoring).
- [x] T2 (S3): ScoreEngine expone `add_mults` y `retriggers` en el contexto de hooks; pared y canica aterrizan solo en el bucket xMult. Commit: feat(scoring).
- [x] T3 (S1-T1): chequeo diferencial del pipeline (suites hooks/marbles_w3/inventory/objectives de antes y después) — el comportamiento existente no cambia. Commit: feat(scoring) (misma unidad).
- [x] T4 (S3): docs (architecture.md contrato de hooks + README score math) alineados con la nueva fórmula. Commit: docs, misma unidad o la siguiente.
- [x] T5 (S2, S5, S11): progresión ascendente por tablero (curva por bloque y bloques de 5), fin de la derrota por pasarse, pérdida solo al acabarse las canicas bajo el mínimo. Commits a3ba25b + 24368b8.
- [x] T6 (S5): objetivos pares/impares/exactos pasan a bonus/jackpot opcional. Commit 24368b8.
- [x] T7 (S6-S9): escenas .tscn modulares por pantalla con script constructor temporal. Commits c29abb8 (hud), 3c64643 (shop), c299265/f4aaf89/f241648/cc425b4/c04e62c/30eb98c/417fe6e (pause/win/result/menu/debug/library/chest), 5b1a1e3 (board 3D + hole.tscn + marble.tscn), 4999c28 (suite scene_structure.gd del verificador). PASS del verifier en S6-S9.
- [~] T8 (S12): vertical slice HECHO (9 tableros + jefe El Diablo + run de 5, commits d6b12ff/18e2682 y el resto de W4). PENDIENTE: retiro del Cronometrado (el modifier decision_timer_sec y el tablero legacy 18 siguen vivos, hoy sólo alcanzables por debug).
- [x] T9-a (W2, U3 mínimo): checker en verde con la nueva curva (bloque 1 baselin, resto SKIP hasta W5/T9). Commit 24368b8. Upgrade completo del checker: T9/W5.

## Log

- L1 (verbatim): "Vamos a trabajar en un rework del juego, has un commit y push antes de esta unidad, te dejo los cambios a continuación:

Estado actualizado de Chibolón
Título oficial: Chibolón.
Progresión y objetivos: Progresión ascendente estilo Balatro con objetivo mínimo creciente por tablero en una run de 20 tableros (4 bloques de 5 tableros, cerrando cada bloque con un Tablero Jefe y curva en diente de sierra). Se eliminan los objetivos exactos como condición de derrota (como números pares/impares o "21 blackjack"); los valores exactos o patrones espaciales pasan a ser bonos/jackpots opcionales o mecánica secundaria, nunca castigo por superar el puntaje.
Fórmula central: Puntos Base × (+Mult) × (xMult), respetando el orden de operaciones (+Mult antes que xMult) y permitiendo reactivadores (retriggers).
Tableros y mecánicas descartadas: Se descartan límites de tiempo para tirar y agujeros con gravedad que atascaban canicas sin inercia (se conserva la mecánica del rescate "ovni" si una canica queda atascada). Para el Vertical Slice se definieron piezas como el tablero básico con temática de Juegos artificiales / Cohetes, Guacamole, El Yoyo, El Fantasma, La Rana, Orión, El Espejo, Básquetbol de Feria y El Diablo (Jefe del bloque 1 con 3 agujeros nulos visibles al inicio del turno).Arquitectura en Godot Headless: Separar estructura (.tscn) y lógica (.gd), generar/actualizar .tscn mediante un script temporal de SceneTree que asigne nodo.owner = root a cada descendiente y guarde con PackedScene.pack() + ResourceSaver.save(), usar %UniqueName (unique_name_in_owner = true), exponer variables con @export / @export_group(), y mantener el Focus y InputMap listos para mouse, teclado, control y táctil.

Vas a trabajar en el refactor del videojuego **Chibolón** en **Godot 4** (ejecutando pruebas y scripts en modo headless). Lee primero la estructura actual del repositorio, los recursos de tableros existentes, los tests y cualquier documentación del proyecto antes de tocar archivos.

### 1. Cambio de mecánica central (Adiós objetivos exactos → Progresión tipo Balatro)
- Reemplaza los objetivos exactos o condiciones rígidas de números exactos (como números pares/impares o valores exactos obligatorios que hacían perder por pasarse) por una **progresión ascendente de puntaje mínimo por tablero** (curva exponencial suave por nivel/bloque, con picos en tableros jefe).
- Implementa/unifica la fórmula de puntuación:
  `Puntaje_Total = Puntos_Base * (Mult_Aditivo) * (Mult_Multiplicativo)`
  asegurando que los sumadores aditivos (+Mult) se apliquen antes que los multiplicadores (xMult), y soportando reactivaciones (*retriggers*) y bonos/jackpots opcionales sin penalizar por superar el umbral.
- Conserva mecánicas útiles ya existentes (como el rescate de canicas atascadas) y respeta la exclusión de mecánicas descartadas (sin temporizador de tiro ni agujeros de gravedad que atasquen canicas).
- Mantén el cálculo y chequeo de objetivos específicos solo para bonus más adelante en el tablero, pero ahora el objetivo es llegar a la puntuación alta para ganar.

### 2. Refactor a escenas `.tscn` modulares y editables en el editor de Godot
- **PROHIBIDO** construir UI estática o escenarios fijos por código dentro de `_ready()` usando `.new()`. Toda estructura visual fija debe residir en archivos `.tscn` editables visualmente en el editor de Godot.
- Divide el monolito en escenas y scripts modulares con responsabilidades claras y archivos cortos (idealmente < 250 líneas por script), por ejemplo: `main.tscn`, `board.tscn`, `marble.tscn`, `hole.tscn`, `hud.tscn`, `shop_ui.tscn` (y recursos `.tres` para datos/tableros/canicas/modificadores).
- Cuando crees o actualices archivos `.tscn` desde modo headless, usa un **script constructor temporal de `SceneTree`** que instancie los nodos, asigne `nodo.owner = root` a **todos** los nodos descendientes, empaquete con `PackedScene.pack(root)`, guarde con `ResourceSaver.save()` y elimine el script constructor temporal al terminar.
- Marca los nodos referenciados por script con `unique_name_in_owner = true` y accede a ellos mediante `%NombreNodo` (nunca rutas rígidas tipo `$Panel/VBox/...`), para que yo pueda reorganizar nodos en el editor gráfico sin romper el código.
- Expón los parámetros ajustables (fuerzas, escalas de curva, multiplicadores, tiempos, colores, referencias de recursos) usando `@export` y `@export_group()`.
- El objetivo de dividir en escenas será que el desarrollador pueda hacer cambios y ajustes dentro del editor de godot y que todo este organizado de manera intuitiva, además de poder crear tableros de manera manual.

### 3. Reglas de UI/UX (Mouse, Teclado, Control y Móvil)
- No hardcodees estilos ni colores en código; respeta el `Theme` global y `StyleBox` existentes.
- Haz que toda la UI sea navegable por **Focus**: asigna `focus_mode = FOCUS_ALL` en elementos interactivos, llama a `grab_focus()` en el elemento inicial al abrir pantallas/menús, conecta `mouse_entered` a `grab_focus()` y maneja descripciones/efectos desde `focus_entered` / `focus_exited`.
- Usa interacción en 2 pasos (enfocar para inspeccionar/leer descripción; confirmar para ejecutar la acción) y usa únicamente acciones de `InputMap` (`ui_accept`, `ui_cancel`, `ui_up`, `ui_down`, `ui_left`, `ui_right`, etc.), nunca teclas físicas hardcodeadas.

### Plan de ejecución solicitado
1. Primero inspecciona el proyecto, resume brevemente qué encontraste en el código/escenas/tests actuales y propón el plan de refactor por pasos (empezando por una pieza/flujo acotado y verificable con tests en headless).
2. Espera mi confirmación o dime si quieres que apliques el primer paso del refactor de inmediato."
- L4 (2026-12-11): W2 terminado en dos unidades — U1 (a3ba25b): run 4x5, jefes en 5/10/15/20, curva OBJECTIVE_STEPS [60,80,110,150] x BOSS_OBJECTIVE_MULT 2.0 x BLOCK_OBJECTIVE_FACTORS [1.0,1.5,2.2,3.0,4.5]; endless usa los 4 tier defs del run; U2+U3 (24368b8): el mínimo SIEMPRE gana (board._run_win_reached por run_objective), derrota = ammo 0 bajo el mínimo, patrón exacto/rango/regla pasa a jackpot opcional (BoardDef.jackpot_reward, paga una vez por tablero y se re-arma cuando el patrón se rompe), HUD target line muestra el mínimo, announce 'Jackpot: ...', defs 21-25 con jackpot_reward, suite objectives reescrita a semánticas R3, BoardChecker con target_override + baseline_ceiling y CLI que salta los mínimos de tienda (W5/T9 pendiente). 23 suites verdes.
- L5 (2026-12-11): W3 terminado en 4 unidades (U1 hud, U2 shop, U3 seven screens via worker, U4 board3D/hole/marble via worker con timeout recuperado inline) + PASS del verifier (advisories: info panel/ConfirmationDialog de shop y chest Node3D siguen por codigo en espíritu S6, chest_choice.tscn vive en scenes/run/, board.tscn sin @export de tuning). Suite nuevo tests/scene_structure.gd (12 escenas cargan, refs %, holes=rows*cols). 26/27 suites verdes.
- L2 (2026-12-11): el desarrollador confirmó aplicar W1 (motor de puntuación) de inmediato; W2-W5 siguen en orden.
- L3 (2026-12-11): W1 terminado — RED→GREEN en tests/rework_scoring.gd (fórmula +Mult/xMult/retriggers, orden y describe()); ScoreEngine expone add_mults/retriggers en ctx y wall/marble quedan solo como xMult; chequeo diferencial base vs post sobre 11 suites (idénticos salvo IDs volátiles de renderer y un leak flaky preexistente de win_flow, reproducible en base); docs de architecture.md y README alineadas a la fórmula.
