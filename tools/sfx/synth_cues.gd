extends SceneTree
## Renders the big-event cues of #876 into assets/sfx/<cue>.wav: the incompletion thud, the big hit,
## the touchdown fanfare, the interception and fumble stings and the Chaosball explosion; then the menu
## and HUD button sounds of #893 (ui_tick, ui_click; their gains are in src/ui/ui_sounds.gd). Every one is
## synthesized here from sine partials and seeded noise (no samples, no third-party recordings), so the
## files are original to Crater Bowl. The seed is fixed, so a re-run writes the same files. Run from the
## repo root, then listen before committing (the gains that level them in a match are in sfx.gd CUES):
##   godot --headless --path . -s res://tools/sfx/synth_cues.gd

const RATE := 22050
const PEAK := 0.89   # -1 dBFS, like the CC0 files beside them
const BRASS := [1.0, 0.7, 0.5, 0.36, 0.26, 0.18, 0.12, 0.08]   # partial levels of the fanfare/sting voice

var rng := RandomNumberGenerator.new()

func _init() -> void:
	rng.seed = 876
	for cue in ["incomplete", "big_hit", "touchdown", "interception", "fumble", "explosion", "ui_tick", "ui_click"]:   # new cues go last: the seeded noise of the earlier ones stays the same
		_write(cue, call(cue))
	quit()

## The ball bouncing dead on the turf, under a soft falling "bwomp".
func incomplete() -> PackedFloat32Array:
	var b := _buf(0.6)
	for hop in [[0.0, 1.0, 150.0], [0.17, 0.5, 175.0], [0.29, 0.22, 190.0]]:   # [time, level, pitch]
		_tone(b, hop[0], 0.2, hop[2], hop[2] * 0.42, 0.045, hop[1], [1.0, 0.25])
		_noise(b, hop[0], 0.08, 0.018, 0.35 * hop[1], 900.0, 120.0)
	_tone(b, 0.04, 0.42, 233.0, 156.0, 0.22, 0.3, [1.0, 0.0, 0.11, 0.0, 0.04], 0.03)
	return b

## Pads cracking, a chest-deep thump and a crunch, then the second body landing.
func big_hit() -> PackedFloat32Array:
	var b := _buf(0.65)
	_noise(b, 0.0, 0.03, 0.005, 0.7, 7000.0, 2200.0)
	_tone(b, 0.0, 0.6, 115.0, 38.0, 0.14, 1.0, [1.0, 0.35, 0.12])
	_noise(b, 0.0, 0.3, 0.05, 0.9, 2600.0, 250.0)
	_tone(b, 0.055, 0.3, 92.0, 50.0, 0.06, 0.45)
	_drive(b, 2.2)
	return b

## Da-da-da-DAAA: G4 C5 E5, then a held C major chord over a timpani hit and a cymbal wash.
func touchdown() -> PackedFloat32Array:
	var b := _buf(1.8)
	var lead := [392.0, 523.25, 659.25]
	for k in lead.size():
		_tone(b, 0.12 * k, 0.13, lead[k], lead[k], 0.35, 0.5, BRASS, 0.012)
	for f in [261.63, 523.25, 659.25, 783.99]:
		_tone(b, 0.36, 1.4, f, f, 0.7, 0.32, BRASS, 0.02, 0.004)
	_tone(b, 0.36, 0.5, 82.0, 52.0, 0.18, 0.6)
	_noise(b, 0.36, 1.3, 0.45, 0.14, 11000.0, 4500.0, 0.0, 0.01)
	_drive(b, 1.3)
	return b

## Dun-DUN: a short diminished stab (D F Ab), then a lower held one (C# E G over C#) that sags,
## over a timpani hit. Minor and falling, against the touchdown's major and rising.
func interception() -> PackedFloat32Array:
	var b := _buf(1.2)
	for f in [293.66, 349.23, 415.30]:
		_tone(b, 0.0, 0.14, f, f, 0.1, 0.3, BRASS, 0.008)
	for f in [138.59, 277.18, 329.63, 392.0]:
		_tone(b, 0.2, 0.95, f, f * 0.985, 0.4, 0.3, BRASS, 0.01, 0.003)
	_tone(b, 0.2, 0.7, 70.0, 44.0, 0.28, 0.8, [1.0, 0.3])
	_noise(b, 0.2, 0.1, 0.02, 0.3, 3000.0, 300.0)
	_drive(b, 1.4)
	return b

## The loose ball bouncing off-beat (it isn't round), under a scrambling two-note trill.
func fumble() -> PackedFloat32Array:
	var b := _buf(1.0)
	for hop in [[0.0, 1.0], [0.13, 0.7], [0.31, 0.55], [0.4, 0.35], [0.6, 0.22]]:   # [time, level]
		var f := rng.randf_range(210.0, 330.0)
		_tone(b, hop[0], 0.12, f, f * 0.6, 0.028, hop[1], [1.0, 0.0, 0.4])
		_noise(b, hop[0], 0.04, 0.01, 0.4 * hop[1], 1800.0, 200.0)
	for k in 6:
		var f: float = [466.16, 415.30][k % 2]
		_tone(b, 0.03 + 0.065 * k, 0.07, f, f, 0.2, 0.22, [1.0, 0.0, 0.33, 0.0, 0.2], 0.005)
	return b

## A sub-bass boom, a blast that darkens as it rolls off, and debris crackle thinning out.
func explosion() -> PackedFloat32Array:
	var b := _buf(1.7)
	_tone(b, 0.0, 1.6, 72.0, 26.0, 0.38, 1.0, [1.0, 0.45, 0.2], 0.002)
	_noise(b, 0.0, 1.5, 0.28, 1.1, 7000.0, 40.0, 250.0, 0.002)
	for k in 36:
		var at := 0.04 + pow(rng.randf(), 1.8) * 1.2
		_noise(b, at, 0.012, 0.003, rng.randf_range(0.15, 0.5) * exp(-at / 0.6), 6000.0, 1500.0)
	_drive(b, 2.0)
	return b

## Hover / focus (#893): a 2.4 kHz ping that dies in a few ms over a tiny noise click. Barely there.
func ui_tick() -> PackedFloat32Array:
	var b := _buf(0.05)
	_tone(b, 0.0, 0.05, 2400.0, 2100.0, 0.008, 1.0, [1.0, 0.0, 0.15], 0.001)
	_noise(b, 0.0, 0.012, 0.002, 0.5, 9000.0, 2500.0)
	return b

## Press (#893): two quick rising blips a fifth apart (A5, E6), a soft "confirm".
func ui_click() -> PackedFloat32Array:
	var b := _buf(0.13)
	_tone(b, 0.0, 0.06, 880.0, 880.0, 0.025, 0.8, [1.0, 0.25, 0.08], 0.002)
	_tone(b, 0.04, 0.09, 1318.51, 1318.51, 0.03, 0.7, [1.0, 0.25, 0.08], 0.002)
	_noise(b, 0.0, 0.01, 0.002, 0.25, 6000.0, 1500.0)
	return b

func _buf(sec: float) -> PackedFloat32Array:
	var b := PackedFloat32Array()
	b.resize(int(sec * RATE))   # zero-filled
	return b

## Mix a tone into `b` from `at` s for `dur` s: pitch glides f0 -> f1 (exponential), `harmonics[k]` is the
## level of partial k+1, `atk` s attack, exponential decay `tau` s, `vib` vibrato depth (fraction, 5.5 Hz),
## and a 10 ms fade at the cut.
func _tone(b: PackedFloat32Array, at: float, dur: float, f0: float, f1: float, tau: float, gain: float,
		harmonics := [1.0], atk := 0.003, vib := 0.0) -> void:
	var i0 := int(at * RATE)
	var phase := 0.0
	for i in mini(int(dur * RATE), b.size() - i0):
		var t := float(i) / RATE
		phase += TAU * f0 * pow(f1 / f0, t / dur) * (1.0 + vib * sin(TAU * 5.5 * t)) / RATE
		var v := 0.0
		for k in harmonics.size():
			v += harmonics[k] * sin(phase * (k + 1))
		b[i0 + i] += gain * _env(t, dur, atk, tau) * v

## Mix seeded white noise into `b`: one-pole low-pass at `lp` Hz (sweeping to `lp_end` if > 0) and
## high-pass at `hp` Hz, level-compensated so the cutoff doesn't change its loudness, same envelope as _tone.
func _noise(b: PackedFloat32Array, at: float, dur: float, tau: float, gain: float, lp: float, hp: float,
		lp_end := 0.0, atk := 0.001) -> void:
	var i0 := int(at * RATE)
	var low := 0.0
	var floor_ := 0.0
	var a_hp := 1.0 - exp(-TAU * hp / RATE)
	for i in mini(int(dur * RATE), b.size() - i0):
		var t := float(i) / RATE
		var cut := lp * pow(lp_end / lp, t / dur) if lp_end > 0.0 else lp
		var a := 1.0 - exp(-TAU * cut / RATE)
		low += a * (rng.randf_range(-1.0, 1.0) - low)
		floor_ += a_hp * (low - floor_)
		b[i0 + i] += gain * _env(t, dur, atk, tau) * (low - floor_) / sqrt(a / (2.0 - a))

func _env(t: float, dur: float, atk: float, tau: float) -> float:
	return minf(1.0, t / atk) * exp(-t / tau) * clampf((dur - t) / 0.01, 0.0, 1.0)

## Soft-clip for punch: tanh(k x), rescaled so full scale stays full scale.
func _drive(b: PackedFloat32Array, k: float) -> void:
	var peak := 0.0
	for v in b:
		peak = maxf(peak, absf(v))
	for i in b.size():
		b[i] = tanh(k * b[i] / peak) / tanh(k)

## Normalize to PEAK, fade the last 20 ms, write 16-bit mono PCM, and print length and loudness.
func _write(cue: String, b: PackedFloat32Array) -> void:
	var peak := 0.0
	for v in b:
		peak = maxf(peak, absf(v))
	var fade := int(0.02 * RATE)
	var bytes := PackedByteArray()
	bytes.resize(b.size() * 2)
	var sum := 0.0
	for i in b.size():
		var v := b[i] * PEAK / peak * minf(1.0, float(b.size() - 1 - i) / fade)
		sum += v * v
		bytes.encode_s16(i * 2, int(round(v * 32767.0)))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_16_BITS
	s.mix_rate = RATE
	s.data = bytes
	var path := "res://assets/sfx/%s.wav" % cue
	var err := s.save_to_wav(ProjectSettings.globalize_path(path))
	print("%s: %.2f s, RMS %.1f dBFS%s" % [path, b.size() / float(RATE), linear_to_db(sqrt(sum / b.size())),
		"" if err == OK else " WRITE FAILED (%d)" % err])
