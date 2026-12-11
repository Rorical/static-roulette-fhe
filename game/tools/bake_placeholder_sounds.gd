extends SceneTree
## Synthesises the placeholder sound effects in res://audio from scratch.
## They stand in until recorded sound design replaces them file for file.
##
##   godot --headless --path . --script res://tools/bake_placeholder_sounds.gd

## Low on purpose: nothing above 11 kHz survives, as on worn tape.
const SAMPLE_RATE := 22050
const OUTPUT_DIRECTORY := "res://audio"

var _rng := RandomNumberGenerator.new()


func _init() -> void:
	_rng.seed = 1977
	DirAccess.make_dir_recursive_absolute(OUTPUT_DIRECTORY)
	_save("ambience", _ambience(), 0.3)
	_save("white_noise", _white_noise_tape(), 0.45)
	_save("contaminated", _contaminated_tape(), 0.6)
	_save("deck_clunk", _deck_clunk(), 0.7)
	_save("button_click", _button_click(), 0.5)
	_save("item_use", _item_use(), 0.55)
	_save("tape_rattle", _tape_rattle(), 0.5)
	_save("hurt_player", _hurt_player(), 0.95)
	_save("hurt_entity", _hurt_entity(), 0.8)
	_save("overload_alarm", _overload_alarm(), 0.5)
	_save("duel_lost", _duel_lost(), 0.85)
	_save("duel_won", _duel_won(), 0.6)
	_save("scope_blip", _scope_blip(), 0.4)
	_save("page_flip", _page_flip(), 0.5)
	_save("degauss_hum", _degauss_hum(), 0.65)
	_save("jam_burst", _jam_burst(), 0.55)
	_save("hook_throw", _hook_throw(), 0.7)
	_save("knob_crank", _knob_crank(), 0.55)
	_save("earplug_squish", _earplug_squish(), 0.6)
	_save("transport_loop", _transport_loop(), 0.6)
	_save("turn_return", _turn_return(), 0.55)
	quit()


# --- The sounds ---------------------------------------------------------


## Mains hum under tape hiss. Loops without a seam.
func _ambience() -> PackedFloat32Array:
	var seconds := 6.0
	var samples := _silence(seconds)
	var hiss := _looping(_high_pass(_noise(seconds + 0.5), 2500.0), samples.size())
	for index in samples.size():
		var time := float(index) / SAMPLE_RATE
		# Harmonics of 50 Hz complete whole cycles in 6 s, so the hum loops too.
		var hum := sin(TAU * 50.0 * time) + 0.6 * sin(TAU * 100.0 * time) + 0.35 * sin(TAU * 150.0 * time)
		var breathing := 1.0 + 0.25 * sin(TAU * time / seconds)
		samples[index] = hum * 0.35 + hiss[index] * 0.5 * breathing
	return samples


## A motor and unmodulated tape hiss under the transport relays.
func _transport_loop() -> PackedFloat32Array:
	var seconds := 2.0
	var samples := _silence(seconds)
	var hiss := _looping(_high_pass(_noise(seconds + 0.25), 1500.0), samples.size())
	for index in samples.size():
		var time := float(index) / SAMPLE_RATE
		var flutter := 0.24 * sin(TAU * 3.5 * time)
		var motor := sin(TAU * 105.0 * time + flutter) + 0.22 * sin(TAU * 210.0 * time)
		samples[index] = motor * 0.25 + hiss[index] * 0.38
	return samples


## The transport gives a short two-note cue when its controls rearm.
func _turn_return() -> PackedFloat32Array:
	var samples := _silence(0.29)
	for note in 2:
		var pulse := _silence(0.14)
		for index in pulse.size():
			var time := float(index) / SAMPLE_RATE
			pulse[index] = sin(TAU * (540.0 + note * 180.0) * time)
		_fade(pulse, 0.012, 0.075)
		_add(samples, pulse, note * 0.10, 1.0)
	return samples


## What a safe tape plays: a soft wash of noise.
func _white_noise_tape() -> PackedFloat32Array:
	var samples := _low_pass(_noise(0.9), 5000.0)
	_fade(samples, 0.06, 0.12)
	return samples


## What a contaminated tape plays: a clipped, stuttering shriek.
func _contaminated_tape() -> PackedFloat32Array:
	var samples := _silence(0.9)
	var grit := _noise(0.9)
	var carrier_phase := 0.0
	var held_sample := 0.0
	var is_gate_open := true
	for index in samples.size():
		var time := float(index) / SAMPLE_RATE
		var progress := float(index) / samples.size()
		var carrier_hz := lerpf(310.0, 940.0, progress * progress)
		carrier_phase += TAU * carrier_hz / SAMPLE_RATE
		var voice := sin(carrier_phase + 7.0 * sin(TAU * 137.0 * time))
		voice = voice * (0.6 + 0.4 * grit[index]) + 0.3 * grit[index]
		# Hard clipping, then holding each value for three samples, is what
		# makes it sound broken instead of merely loud.
		if index % 3 == 0:
			held_sample = clampf(voice * 4.0, -1.0, 1.0)
		# The signal cuts in and out about 23 times a second, unevenly.
		if index % (SAMPLE_RATE / 23) == 0:
			is_gate_open = _rng.randf() < 0.8
		samples[index] = held_sample if is_gate_open else held_sample * 0.08
	# Clipping leaves the waveform lopsided; this recentres it.
	samples = _high_pass(samples, 60.0)
	_fade(samples, 0.002, 0.02)
	return samples


## A cassette seating in the deck: a thump with two clicks.
func _deck_clunk() -> PackedFloat32Array:
	var samples := _silence(0.25)
	_add(samples, _thump(0.12, 95.0, 60.0, 0.03), 0.0, 1.0)
	_add(samples, _click(0.02, 2500.0), 0.0, 0.7)
	_add(samples, _click(0.02, 1800.0), 0.09, 0.45)
	return samples


func _button_click() -> PackedFloat32Array:
	var samples := _silence(0.08)
	_add(samples, _click(0.03, 3000.0), 0.0, 1.0)
	_add(samples, _thump(0.05, 240.0, 180.0, 0.012), 0.0, 0.5)
	return samples


## A relay closing and a short burst of mains buzz.
func _item_use() -> PackedFloat32Array:
	var samples := _silence(0.3)
	_add(samples, _click(0.02, 2200.0), 0.0, 1.0)
	var buzz := _silence(0.16)
	for index in buzz.size():
		var time := float(index) / SAMPLE_RATE
		buzz[index] = fposmod(time * 100.0, 1.0) * 2.0 - 1.0
	buzz = _high_pass(buzz, 400.0)
	_fade(buzz, 0.005, 0.08)
	_add(samples, buzz, 0.04, 0.6)
	return samples


## Plastic shells knocking together as the tapes are shuffled.
func _tape_rattle() -> PackedFloat32Array:
	var samples := _silence(0.6)
	var start := 0.0
	while start < 0.5:
		_add(samples, _click(0.03, _rng.randf_range(1200.0, 3200.0)), start, _rng.randf_range(0.4, 1.0))
		start += _rng.randf_range(0.04, 0.11)
	return samples


## A blow to the head and the ringing in the ears that follows.
func _hurt_player() -> PackedFloat32Array:
	var samples := _silence(1.4)
	_add(samples, _thump(0.4, 58.0, 34.0, 0.11), 0.0, 1.0)
	var ringing := _silence(1.3)
	for index in ringing.size():
		var time := float(index) / SAMPLE_RATE
		# Two tones 30 Hz apart beat against each other.
		ringing[index] = (sin(TAU * 3800.0 * time) + sin(TAU * 3830.0 * time)) * exp(-time * 2.6)
	_fade(ringing, 0.01, 0.2)
	_add(samples, ringing, 0.05, 0.16)
	return samples


## The entity taking a hit: a low, rough growl.
func _hurt_entity() -> PackedFloat32Array:
	var samples := _silence(1.0)
	var low_phase := 0.0
	var high_phase := 0.0
	for index in samples.size():
		var time := float(index) / SAMPLE_RATE
		var vibrato := 1.0 + 0.04 * sin(TAU * 9.0 * time)
		low_phase += 70.0 * vibrato / SAMPLE_RATE
		high_phase += 73.5 * vibrato / SAMPLE_RATE
		var voices := fposmod(low_phase, 1.0) + fposmod(high_phase, 1.0) - 1.0
		var roughness := 0.6 + 0.4 * sin(TAU * 31.0 * time)
		samples[index] = voices * roughness * exp(-time * 2.2)
	samples = _low_pass(samples, 900.0)
	_fade(samples, 0.02, 0.2)
	return samples


## Two blasts of a klaxon when overload begins.
func _overload_alarm() -> PackedFloat32Array:
	var samples := _silence(1.4)
	for blast_start: float in [0.0, 0.7]:
		var blast := _silence(0.55)
		for index in blast.size():
			var time := float(index) / SAMPLE_RATE
			var pitch_hz := 520.0 if fposmod(time, 0.18) < 0.09 else 390.0
			blast[index] = 1.0 if fposmod(time * pitch_hz, 1.0) < 0.5 else -1.0
		blast = _low_pass(blast, 2500.0)
		_fade(blast, 0.01, 0.05)
		_add(samples, blast, blast_start, 1.0)
	return samples


## Losing: everything winds down like a tape coming to a stop.
func _duel_lost() -> PackedFloat32Array:
	var samples := _silence(2.2)
	var hiss := _low_pass(_noise(2.2), 1800.0)
	var phase := 0.0
	for index in samples.size():
		var progress := float(index) / samples.size()
		var pitch_hz := 220.0 * pow(0.12, progress)
		phase += pitch_hz / SAMPLE_RATE
		var drone := fposmod(phase, 1.0) * 2.0 - 1.0
		samples[index] = (drone * 0.7 + hiss[index] * 0.6) * (1.0 - progress)
	samples = _low_pass(samples, 2200.0)
	_fade(samples, 0.03, 0.4)
	return samples


## Winning: the pressure drains away and the deck stops.
func _duel_won() -> PackedFloat32Array:
	var samples := _silence(1.5)
	var phase := 0.0
	for index in samples.size():
		var time := float(index) / SAMPLE_RATE
		var progress := float(index) / samples.size()
		phase += TAU * lerpf(110.0, 55.0, progress) / SAMPLE_RATE
		samples[index] = sin(phase) * (1.0 - progress) * (0.8 + 0.2 * sin(TAU * 6.0 * time))
	_fade(samples, 0.05, 0.3)
	_add(samples, _click(0.02, 2000.0), 1.2, 0.8)
	return samples


## Two short beeps as the oscilloscope locks on.
func _scope_blip() -> PackedFloat32Array:
	var samples := _silence(0.4)
	for beep_start: float in [0.0, 0.14]:
		var beep := _silence(0.07)
		for index in beep.size():
			beep[index] = sin(TAU * 1760.0 * index / SAMPLE_RATE)
		_fade(beep, 0.004, 0.02)
		_add(samples, beep, beep_start, 1.0)
	return samples


## Pages riffled with a thumb, then the cover slapped shut.
func _page_flip() -> PackedFloat32Array:
	var samples := _silence(1.6)
	var start := 0.35
	while start < 1.1:
		var rustle := _high_pass(_noise(0.05), 1500.0)
		_fade(rustle, 0.005, 0.03)
		_add(samples, rustle, start, _rng.randf_range(0.4, 0.8))
		start += _rng.randf_range(0.05, 0.1)
	_add(samples, _thump(0.1, 160.0, 90.0, 0.02), 1.45, 0.8)
	_add(samples, _click(0.03, 2000.0), 1.45, 0.6)
	return samples


## A coil drawing current: mains buzz that swells and wavers.
func _degauss_hum() -> PackedFloat32Array:
	var samples := _silence(1.5)
	for index in samples.size():
		var time := float(index) / SAMPLE_RATE
		var swell := smoothstep(0.0, 0.5, time) * (1.0 - smoothstep(1.2, 1.5, time))
		var buzz := fposmod(time * 100.0 + 0.3 * sin(TAU * 3.0 * time), 1.0) * 2.0 - 1.0
		samples[index] = (buzz * 0.7 + sin(TAU * 50.0 * time)) * swell
	samples = _low_pass(samples, 1400.0)
	_add(samples, _click(0.04, 2500.0), 1.25, 0.8)
	return samples


## Bursts of hash on a dead frequency.
func _jam_burst() -> PackedFloat32Array:
	var samples := _silence(1.0)
	var noise := _noise(1.0)
	for index in samples.size():
		var time := float(index) / SAMPLE_RATE
		var gate := 1.0 if fposmod(time * 4.5, 1.0) < 0.6 else 0.15
		var whine := sin(TAU * (900.0 + 400.0 * sin(TAU * 7.0 * time)) * time)
		samples[index] = (noise[index] * 0.8 + whine * 0.3) * gate
	samples = _low_pass(samples, 4000.0)
	_fade(samples, 0.01, 0.15)
	return samples


## A rope whipping through the air, a clank, and a drag back.
func _hook_throw() -> PackedFloat32Array:
	var samples := _silence(1.2)
	var whoosh := _noise(0.4)
	for index in whoosh.size():
		whoosh[index] *= sin(PI * index / whoosh.size())
	_add(samples, _low_pass(whoosh, 1200.0), 0.0, 1.0)
	_add(samples, _click(0.08, 3500.0), 0.45, 1.0)
	_add(samples, _thump(0.15, 300.0, 200.0, 0.04), 0.45, 0.6)
	var drag := _low_pass(_noise(0.4), 600.0)
	_fade(drag, 0.05, 0.2)
	_add(samples, drag, 0.65, 0.6)
	return samples


## A ratchet of detent clicks as the knob is wound up.
func _knob_crank() -> PackedFloat32Array:
	var samples := _silence(1.2)
	for step in 11:
		_add(samples, _click(0.015, 2800.0), 0.15 + step * 0.06 * (1.0 - step * 0.04), 0.7)
	var rise := _silence(0.6)
	for index in rise.size():
		var progress := float(index) / rise.size()
		rise[index] = sin(TAU * lerpf(60.0, 120.0, progress) * index / SAMPLE_RATE) * progress
	_fade(rise, 0.01, 0.1)
	_add(samples, rise, 0.55, 0.5)
	return samples


## Foam pressed into the ear: a muffled squeeze.
func _earplug_squish() -> PackedFloat32Array:
	var samples := _silence(1.0)
	for squeeze_start: float in [0.4, 0.62]:
		var squeeze := _low_pass(_noise(0.15), 500.0)
		_fade(squeeze, 0.03, 0.08)
		_add(samples, squeeze, squeeze_start, 1.0)
		_add(samples, _thump(0.1, 90.0, 60.0, 0.03), squeeze_start + 0.08, 0.6)
	return samples


# --- Building blocks ----------------------------------------------------


func _silence(seconds: float) -> PackedFloat32Array:
	var samples := PackedFloat32Array()
	samples.resize(roundi(seconds * SAMPLE_RATE))
	return samples


func _noise(seconds: float) -> PackedFloat32Array:
	var samples := _silence(seconds)
	for index in samples.size():
		samples[index] = _rng.randf_range(-1.0, 1.0)
	return samples


## A burst of noise that dies away within the given time.
func _click(seconds: float, brightness_hz: float) -> PackedFloat32Array:
	var samples := _low_pass(_noise(seconds), brightness_hz)
	for index in samples.size():
		samples[index] *= exp(-float(index) / SAMPLE_RATE * 5.0 / seconds)
	return samples


## A sine falling in pitch from `start_hz` to `end_hz` as it decays.
func _thump(seconds: float, start_hz: float, end_hz: float, decay_seconds: float) -> PackedFloat32Array:
	var samples := _silence(seconds)
	var phase := 0.0
	for index in samples.size():
		var time := float(index) / SAMPLE_RATE
		phase += TAU * lerpf(start_hz, end_hz, float(index) / samples.size()) / SAMPLE_RATE
		samples[index] = sin(phase) * exp(-time / decay_seconds)
	return samples


func _low_pass(samples: PackedFloat32Array, cutoff_hz: float) -> PackedFloat32Array:
	var filtered := PackedFloat32Array()
	filtered.resize(samples.size())
	var smoothing := 1.0 - exp(-TAU * cutoff_hz / SAMPLE_RATE)
	var level := 0.0
	for index in samples.size():
		level += smoothing * (samples[index] - level)
		filtered[index] = level
	return filtered


func _high_pass(samples: PackedFloat32Array, cutoff_hz: float) -> PackedFloat32Array:
	var low := _low_pass(samples, cutoff_hz)
	for index in samples.size():
		low[index] = samples[index] - low[index]
	return low


## Fades the two ends in place so the sound neither starts nor stops with a pop.
func _fade(samples: PackedFloat32Array, attack_seconds: float, release_seconds: float) -> void:
	var attack := roundi(attack_seconds * SAMPLE_RATE)
	var release := roundi(release_seconds * SAMPLE_RATE)
	for index in attack:
		samples[index] *= float(index) / attack
	for index in release:
		samples[samples.size() - 1 - index] *= float(index) / release


## Mixes `layer` into `samples`, starting `start_seconds` in.
func _add(samples: PackedFloat32Array, layer: PackedFloat32Array, start_seconds: float, gain: float) -> void:
	var offset := roundi(start_seconds * SAMPLE_RATE)
	for index in mini(layer.size(), samples.size() - offset):
		samples[offset + index] += layer[index] * gain


## Cuts `samples` to `length` and blends its overhang into its start, so the
## end runs into the beginning without a jump.
func _looping(samples: PackedFloat32Array, length: int) -> PackedFloat32Array:
	var looped := samples.slice(0, length)
	var overhang := samples.size() - length
	for index in overhang:
		var blend := float(index) / overhang
		looped[index] = samples[length + index] * (1.0 - blend) + samples[index] * blend
	return looped


## Writes the samples as 16-bit mono, scaled so the loudest one is at `peak`.
func _save(sound_name: String, samples: PackedFloat32Array, peak: float) -> void:
	var loudest := 0.0
	for sample in samples:
		loudest = maxf(loudest, absf(sample))
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for index in samples.size():
		data.encode_s16(index * 2, roundi(samples[index] / loudest * peak * 32767.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = SAMPLE_RATE
	stream.data = data
	stream.save_to_wav(OUTPUT_DIRECTORY.path_join(sound_name + ".wav"))
