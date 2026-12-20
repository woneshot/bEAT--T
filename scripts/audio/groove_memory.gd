extends RefCounted

const Plan = preload("res://scripts/audio/performance_plan.gd")
const HISTORY := 64
const SIZE := 32 # Eight pulses with up to four positions per pulse.
const LOW := ["KICK", "BASS"]


static func _count(mask: int) -> int:
	var result := 0
	while mask > 0:
		mask &= mask - 1
		result += 1
	return result


static func _similarity(a: int, b: int) -> float:
	return 2.0 * _count(a & b) / maxi(1, _count(a) + _count(b))


# Match the rhythm section separately from the top line. A different vocal
# take may change the latter without changing the form of the accompaniment.
static func _recall(blocks: Array) -> int:
	var returns := 0
	for i in blocks.size():
		var here: Dictionary = blocks[i]
		here.theme = i
		here.shared = 0
		here.lead_shared = 0
		if _count(here.low | here.drum) < 5:
			continue
		var best := 0.64
		for j in range(maxi(i - HISTORY, 0), i):
			var prev: Dictionary = blocks[j]
			var score := 0.64 * _similarity(here.low | here.drum, prev.low | prev.drum) \
					+ 0.36 * _similarity(here.low, prev.low)
			if score > best:
				best = score
				here.theme = prev.theme
				here.shared = (here.low | here.drum) & (prev.low | prev.drum)
				here.lead_shared = here.lead & prev.lead
		if here.theme != i:
			returns += 1
			var other: Dictionary = blocks[here.theme]
			other.shared |= here.shared & (other.low | other.drum)
			other.lead_shared |= here.lead_shared & other.lead
	return returns


static func build(a: Dictionary, parts: Array) -> Dictionary:
	if parts.is_empty():
		return {}
	var skeleton: Array = a.musical_skeleton
	var pulse: Dictionary = a.drum_pulse
	var step := float(pulse.step)
	var origin := float(pulse.phase)
	var low := [0, 0, 0, 0]
	var top := [0, 0, 0, 0]
	var voices := 0
	var drums := 0
	var lows := 0
	var on_voice := 0
	var on_drum := 0
	var fast := 0
	var previous := -INF
	var blocks := []
	if step <= 0.0:
		return {"style": "melody", "returns": 0, "step": 0.0}
	for anchor: Dictionary in skeleton:
		var voice: bool = anchor.role in Plan.VOICES
		var bass: bool = anchor.role in LOW
		var drum: bool = anchor.role in Plan.DRUMS
		lows += int(bass)
		voices += int(voice)
		drums += int(drum)
		fast += int(anchor.time_sec - previous <= 0.145)
		previous = anchor.time_sec
		var tick := roundi((anchor.time_sec - origin) / step)
		if tick < 0 or absf(anchor.time_sec - origin - tick * step) > minf(0.034, step * 0.27):
			continue
		while blocks.size() <= (tick >> 5):
			blocks.append({"low": 0, "drum": 0, "lead": 0, "hits": []})
		var block: Dictionary = blocks[tick >> 5]
		var bit := 1 << (tick % SIZE)
		if bass:
			low[tick % 4] += 1
			block.low |= bit
		elif drum:
			block.drum |= bit
		elif voice:
			top[tick % 4] += 1
			block.lead |= bit
		on_voice += int(voice)
		on_drum += int(drum)
		anchor.pulse_tick = tick
		block.hits.append(anchor)
	var returns := _recall(blocks)
	var bass_phase := low.find(low.max())
	var reply_phase := top.find(top.max())
	var period := step * 4.0
	var repeats := maxf(1.0, a.duration_sec / period)
	var strong := float(low.max()) / repeats
	var answers := float(top.max()) / repeats
	var groove := float(on_drum) / maxi(1, drums)
	var melody := float(on_voice) / maxi(1, voices)
	var style := "layered"
	if pulse.confidence < 0.42:
		style = "layered" if lows * 3 >= skeleton.size() else "melody"
	elif drums >= 2 * maxi(lows, 1) and groove >= melody + 0.10 and voices >= 8:
		style = "drums"
	elif strong >= 0.38 and answers >= 0.22 and posmod(reply_phase - bass_phase, 4) == 2:
		style = "call_response" if period < 0.42 else "backbeat"
	elif fast > skeleton.size() * 0.30 and step < 0.115:
		style = "runs"
	elif strong >= 0.38:
		style = "syncopation"
	elif voices > drums:
		style = "melody"
	for block: Dictionary in blocks:
		for anchor: Dictionary in block.hits:
			var bit := 1 << (int(anchor.pulse_tick) % SIZE)
			anchor.groove_theme = block.theme
			anchor.shared_drum = bool(block.shared & bit)
			anchor.shared_voice = bool(block.lead_shared & bit)
			anchor.bass_pulse = int(anchor.pulse_tick) % 4 == bass_phase
		block.erase("hits")
	# A weak beat fit never suppresses free phrasing. Stable parts can return
	# as one recurring rhythm even across different vocal takes.
	for p: Dictionary in parts:
		if style == "drums" and p.active:
			p.focus = "drums"
		elif style in ["backbeat", "call_response"] and p.active:
			p.focus = "mixed"
	return {"style": style, "step": step, "phase": origin, "bass_phase": bass_phase,
		"reply_phase": reply_phase, "confidence": pulse.confidence, "blocks": blocks,
		"returns": returns, "drum_fit": groove, "voice_fit": melody}
