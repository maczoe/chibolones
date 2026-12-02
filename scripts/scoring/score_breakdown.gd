class_name ScoreBreakdown
extends RefCounted
## One embed's score math, collected by ScoreEngine.evaluate_embed: the
## painted value, the flat adds, the +Mult and xMult buckets every
## interested party contributed, and any retriggers. Legibility is the point
## (GDD §5): the same object renders the HUD line and, via final(), the
## number that is actually scored.
##
## Math order is fixed (rework S1/S3), Balatro-style:
##   Puntaje = (base + flat adds) * (1 + sum of +Mult) * product of xMult
##   * (retrigger effects applied where each source is summed)
## Flats and +Mult raise the sum; xMult multiplies the result; a retrigger
## repeats its source's own math (adds/add_mults summed again, xMults repeat
## their factor in the product). Only then the value is rounded, once.

## Painted value of the notch before any rule acts.
var base_value := 0
## Flat additions, keyed by source name (StringName -> int).
var adds: Dictionary = {}
## Additive multipliers (+Mult), keyed by source name (StringName -> float).
## Each contributes (1.0 + value) to the sum, Balatro-style: a +Mult of 0.5
## on a sum S scores S * 1.5; an empty bucket is a plain x1.
var add_mults: Dictionary = {}
## Multiplicative multipliers (xMult), keyed by source name
## (StringName -> float). Each is a factor multiplied into the result.
var mults: Dictionary = {}
## Retriggers, keyed by source name (StringName -> int): each entry repeats
## that source's own math once per count (adds/add_mults re-summed, mults
## re-multiplied). A source already in adds/add_mults/mults counts itself
## once plus one application per retrigger.
var retriggers: Dictionary = {}


## The value the board actually scores: (base + adds) * (1 + +Mults) *
## (xMults), with retriggers repeating their source's math, rounded once.
func final() -> int:
	var flat := float(base_value)
	for source in adds:
		flat += float(adds[source]) * (1 + int(retriggers.get(source, 0)))
	var add_product := 1.0
	for source in add_mults:
		add_product += float(add_mults[source]) * (1 + int(retriggers.get(source, 0)))
	var product := 1.0
	for source in mults:
		product *= pow(float(mults[source]), 1 + int(retriggers.get(source, 0)))
	return roundi(flat * add_product * product)


## True when a prize, marble or bonificador changed the value.
func acted() -> bool:
	return (
		not adds.is_empty()
		or not add_mults.is_empty()
		or not mults.is_empty()
		or not retriggers.is_empty()
	)


## Compact single line for the HUD ("20 +5 (Osito) +Mult x1.1 (Corona)
## x1.5 (Trompo) x2 (Fenix)"), or "" when nothing acted, so a clean throw
## shows no score-math noise.
func describe() -> String:
	if not acted():
		return ""
	var parts: Array[String] = [str(base_value)]
	for source in adds:
		parts.append("+%d (%s)" % [int(adds[source]), source])
	for source in add_mults:
		parts.append("+Mult %s (%s)" % [PrizeDef.format_mult(float(add_mults[source])), source])
	for source in mults:
		parts.append("%s (%s)" % [PrizeDef.format_mult(float(mults[source])), source])
	for source in retriggers:
		var count := int(retriggers[source])
		parts.append("x%d (%s)" % [1 + count, source])
	var line := ""
	for part in parts:
		line += (" " if line != "" else "") + part
	return line
