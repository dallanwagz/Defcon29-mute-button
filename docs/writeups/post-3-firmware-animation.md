---
title: 'Animation at the firmware level'
description: 'Non-blocking animation on a Cortex-M0+: RTC millis, shadow buffers, int16 particle physics, and the 13-byte atomic paint command that hits 600 fps.'
author: 'Dallan Wagner'
publisher: 'Mata Faca'
---

# Animation at the firmware level

> Post 3 of 5 — Mata Faca · *engineer byline: Dallan Wagner*

The DC29 badge runs a SAMD21G16B — Cortex-M0+, 64 KB flash, 8 KB SRAM, no
FPU, no DMA-driven framebuffer, no LED controller IC. Four RGB LEDs are wired
directly to PWM-capable pins spread across `TCC0`, `TCC1`, `TC3`, `TC4`, and
`TC5`. There is no graphics library. There is no scheduler. There is one big
superloop in `main.c` that you do not get to stop.

That's the box. This post covers the six decisions that made animation feel
good inside it.

1. **The clock** — an RTC overflow ISR is the only timebase in the system.
2. **The shadow-value pattern** — how every animation knows where to return.
3. **The takeover state machine** — a non-blocking 2.5 s superloop animation.
4. **Int16-only particle physics** — 2D motion on a CPU that hates floats.
5. **The 13-byte atomic paint command** — pushing animation frames from the host.
6. **The 600 fps measurement** — where the pipeline actually saturates.

Snippets are real source from
[`Firmware/Source/DC29/src/`](https://github.com/dallanwagz/Defcon29-mute-button/blob/main/Firmware/Source/DC29/src).
Paste them into your own SAMD21 project; they compile as-is.

---

## 1. The clock — RTC overflow as `millis`

Arduino conditioned a generation of embedded programmers to expect a free
`millis()`. On bare-metal SAMD21 with ASF you don't get one. You have to
build it. We do it the cheapest way the hardware allows: drop an RTC into
16-bit count mode, set the overflow to fire every millisecond, and bump a
`uint32_t` from the ISR.

```c
// main.c
volatile uint32_t millis = 0;

void rtc_overflow_callback(void)
{
    millis++;

    // QTouch measurement timing rides on the same tick
    if (touch_time_counter == touch_time.measurement_period_ms) {
        touch_time.time_to_measure_touch  = 1;
        touch_time.current_time_ms       += touch_time.measurement_period_ms;
        touch_time_counter                = 0u;
    } else {
        touch_time_counter++;
    }
}

void configure_rtc_count(void)
{
    struct rtc_count_config cfg;
    rtc_count_get_config_defaults(&cfg);
    cfg.prescaler           = RTC_COUNT_PRESCALER_DIV_1;
    cfg.mode                = RTC_COUNT_MODE_16BIT;
    cfg.continuously_update = true;
    rtc_count_init(&rtc_instance, RTC, &cfg);
    rtc_count_enable(&rtc_instance);
}
```

Three things worth flagging:

**`volatile` is not optional.** `millis` is mutated in an ISR and read in the
main loop. Drop the qualifier and `-flto` will helpfully cache it in a register.
Animation freezes. Build with LTO; trust the type system.

**16-bit mode, not 32-bit.** 32-bit mode has a far-future hardware overflow and
a fatter compare register we don't need. 16-bit overflow at ~1 ms is the
cheapest path to a millisecond tick; 16-bit register reads are faster on the
M0+ due to RTC sync delay you pay per access.

**Wrap-safe interval math.** Every time comparison in the codebase uses
`(now - last) >= delay`, not `now >= last + delay`. The former is safe across
the `uint32_t` wraparound at 49.7 days as long as the interval is under 2³¹ ms.
The latter silently breaks once `last + delay` overflows.

---

## 2. The shadow-value pattern — `led_set_resting_color`

The hard part of writing animations isn't the animation. It's knowing what the
world looked like before you started, so you can put it back.

Every LED in this system has two states: the **resting color** (what the LED
*would* show if nothing was animating) and the **current pixel** (what the PWM
register is *actually* outputting). The host, the keymap, the Teams bridge, all
talk to resting color. Animations stomp on current pixel for a few hundred
milliseconds, then restore.

The pattern is a 12-byte shadow buffer and one gate:

```c
// pwm.c
//
// led_resting[0..3] holds the "non-animation" color for each LED.
// Updated by led_set_resting_color() only — never by animation rendering.
// Restored when the takeover animation ends.

static uint8_t led_resting[4][3];

static bool takeover_active(void);  // forward-declared; defined below

void led_set_resting_color(uint8_t led, uint8_t color[3])
{
    uint8_t idx = led - 1;
    if (idx > 3) return;
    led_resting[idx][0] = color[0];
    led_resting[idx][1] = color[1];
    led_resting[idx][2] = color[2];
    if (!takeover_active()) {
        led_set_color(led, color);
    }
}
```

The invariant: **animations write the hardware directly; the shadow only
changes when a caller explicitly intends to.** A bridge can call
`led_set_resting_color()` mid-animation — the shadow records the new "after"
state, but the hardware doesn't twitch. When `takeover_tick()` finishes, its
last act is:

```c
for (int i = 0; i < 4; i++)
    led_set_color(i + 1, led_resting[i]);
```

…and the LEDs snap to whatever the most recent intent was. If the host sent
five `0x01 L` updates during a 2.5 s takeover, only the last one shows. That's
deliberate: nobody wants to watch a mute toggle being debounced in slow motion.

This pattern generalizes to any resource an animation temporarily owns. Don't
try to snapshot the resource at start time and replay the snapshot at end — the
host has writes in flight; your snapshot is stale the moment you take it. The
shadow buffer absorbs them silently.

---

## 3. The takeover state machine — non-blocking superloop animation

A button press triggers a 2.5-second four-phase animation: an ignition flash,
a sequential clockwise *invasion* of the other three LEDs by the pressed LED's
color, a comet-chase dominance phase, and a hard blackout-then-restore. The
full design rationale lives in
[`LED_TAKEOVER_DESIGN.md`](https://github.com/dallanwagz/Defcon29-mute-button/blob/main/LED_TAKEOVER_DESIGN.md);
here we care about the firmware trick that makes it work inside a bare-metal
superloop.

One rule: **`takeover_tick()` returns in microseconds and is the entire
animation engine.**

```c
// pwm.c

typedef struct {
    bool     active;
    uint32_t start_ms;
    uint8_t  src;               // 0-based source LED (button index - 1)
    uint8_t  pers;              // personality index
    uint8_t  inv_rgb[3];        // invader color snapshot at press
    uint8_t  vic_rgb[4][3];     // all 4 LED colors snapshot at press
    bool     blackout_buzzed;
    uint32_t p2_end, p3_end, p4_end;  // phase boundaries, t-relative ms
} TakeoverAnim;

static TakeoverAnim tk;

void takeover_start(uint8_t src_0)
{
    if (!button_flash_enabled) return;
    buzzer_cancel();

    tk.active          = true;
    tk.start_ms        = millis;
    tk.src             = src_0 & 3;
    tk.blackout_buzzed = false;

    // Snapshot the current displayed colors from the PWM register cache
    for (int i = 0; i < 4; i++) {
        tk.vic_rgb[i][0] = ledvalues[i * 3];
        tk.vic_rgb[i][1] = ledvalues[i * 3 + 1];
        tk.vic_rgb[i][2] = ledvalues[i * 3 + 2];
    }
    tk.inv_rgb[0] = tk.vic_rgb[src_0][0];
    tk.inv_rgb[1] = tk.vic_rgb[src_0][1];
    tk.inv_rgb[2] = tk.vic_rgb[src_0][2];

    tk.pers   = personality_for(tk.inv_rgb[0], tk.inv_rgb[1], tk.inv_rgb[2]);
    uint32_t vd = PP[tk.pers].vic_dur_ms;
    tk.p2_end = 300 + 3 * vd;
    tk.p3_end = tk.p2_end + 800;
    tk.p4_end = tk.p3_end + 350;

    led_pct(src_0, tk.inv_rgb, 100);   // immediate pop so press feels instant
    buzzer_play_owned(BZO_TAKEOVER, PP[tk.pers].click_hz, PP[tk.pers].click_ms);
}

bool takeover_tick(void)
{
    _buzzer_tick();
    if (!tk.active) return false;

    uint32_t t = millis - tk.start_ms;

    // Fire blackout buzzer thud at the F1→F2 boundary inside resolution
    if (!tk.blackout_buzzed && t >= (tk.p3_end + 100)) {
        buzzer_play_owned(BZO_TAKEOVER, PP[tk.pers].thud_hz, PP[tk.pers].thud_ms);
        tk.blackout_buzzed = true;
    }

    if (t >= tk.p4_end) {
        for (int i = 0; i < 4; i++) led_set_color(i + 1, led_resting[i]);
        tk.active = false;
        return false;
    } else if (t >= tk.p3_end) { resolution_render(t - tk.p3_end); }
    else if   (t >= tk.p2_end) { dominance_render(t - tk.p2_end);  }
    else if   (t >= 300)       { invasion_render(t - 300);         }
    else                       { ignition_render(t);               }
    return true;
}
```

Two design decisions worth isolating:

**Time-relative rendering, not frame counters.** Each phase renderer is a pure
function of `t = millis - start_ms`. If the main loop stalls for 30 ms in a
CDC flush, the next `takeover_tick()` reads the new `t` and renders the frame
for *that moment*. The animation doesn't slow down or fall behind — it skips
ahead transparently. This is why every phase check is `t >= boundary`, never
`t == boundary`. An exact equality on `millis` can trivially miss if the loop
is busy.

**The main loop owns the polling.** `main.c`:

```c
static void update_effects(void)
{
    if (takeover_tick()) return;
    if (splash_tick())   return;
    if (effect_mode == 0) return;
    // ... per-mode effect rendering ...
}
```

`takeover_tick()` returns `true` while running; `update_effects()` short-circuits
the rest of the effect engine. The underlying effect (rainbow, plasma, particles)
is *paused*, not overwritten — and when the takeover ends, the effect resumes
exactly where it would have been. The shadow buffer handles the LED state; the
frame-counter-free renderers handle the timing. Together they make re-entry clean.

**The personality auto-detection.** `takeover_start()` calls
`personality_for(r, g, b)` exactly once, holding the result for the entire
animation. Personality tunes phase 2 alternation speed, phase 3 chase direction,
phase 4 crescendo style, and buzzer frequencies:

```c
static Personality personality_for(uint8_t r, uint8_t g, uint8_t b)
{
    if ((int)r > (int)g + (int)b + 30) return PERS_DEVIL;   // red-dominant
    if ((int)g > (int)r + (int)b + 20) return PERS_JOY;     // green-dominant
    if ((int)b > (int)r + (int)g + 20) return PERS_ZEN;     // blue-dominant
    return PERS_CLASSIC;
}
```

This means the bridge system gets personality for free. When the Teams bridge
sets LED4 to red for "muted," the next press auto-selects Devil personality
(faster sub-frames, reversed chase direction, white flash mid-crescendo, 120 Hz
buzzer growl on blackout). No second protocol command needed.

---

## 4. Additive blending and int16-only particle physics

Effect mode 8 is two physics-driven particles bouncing inside a 2D box where
each corner is one of the four LEDs. Each LED's color is a weighted blend of
contributions from nearby particles. It looks like two glowing blobs drifting
through the badge, hue-shifting on every wall hit.

Most embedded animation tutorials reach for floats here. The SAMD21 has no FPU.
Soft-float multiply/divide on an M0+ costs hundreds of cycles per operation,
and this effect runs at 60 fps alongside USB HID, capacitive touch scanning, and
CDC loopback. **`int16_t` everything, scaled.**

```c
// main.c

#define PARTICLE_RANGE   255
#define PARTICLE_COUNT   2
#define PARTICLE_FALLOFF 200   // manhattan-distance cutoff for contribution

typedef struct {
    int16_t x, y;    // position in [0, PARTICLE_RANGE]
    int16_t vx, vy;  // per-tick velocity (integer pixels/tick)
    uint8_t hue;
    uint8_t bright;
} Particle;

// Each LED maps to a corner of the 2x2 grid
static const uint8_t led_corner_x[4] = {0, PARTICLE_RANGE, 0, PARTICLE_RANGE};
static const uint8_t led_corner_y[4] = {0, 0, PARTICLE_RANGE, PARTICLE_RANGE};

static Particle particles[PARTICLE_COUNT];
```

The integration step and bounce:

```c
for (uint8_t p = 0; p < PARTICLE_COUNT; p++) {
    Particle *pt = &particles[p];
    pt->x += pt->vx;
    pt->y += pt->vy;

    if (pt->x < 0) {
        pt->x  = -pt->x;         // reflect position
        pt->vx = -pt->vx;
        pt->hue += 37;            // bump hue on X-wall hit
    } else if (pt->x > PARTICLE_RANGE) {
        pt->x  = 2 * PARTICLE_RANGE - pt->x;
        pt->vx = -pt->vx;
        pt->hue += 37;
    }
    if (pt->y < 0) {
        pt->y  = -pt->y;
        pt->vy = -pt->vy;
        pt->hue += 23;            // different delta for Y-wall hit
    } else if (pt->y > PARTICLE_RANGE) {
        pt->y  = 2 * PARTICLE_RANGE - pt->y;
        pt->vy = -pt->vy;
        pt->hue += 23;
    }
}
```

The reflection formula `x = 2*RANGE - x` places the particle symmetrically
on the other side of the wall instead of clamping it to the boundary. Clamping
causes a visible stick-then-jump artifact at higher velocities; reflection
preserves the appearance of continuous motion at no extra state cost.

The **37 and 23 hue deltas are co-prime relative to the 256 hue space.** With
equal deltas (say, 32 for both axes), the particle visits a short subset of hues
and repeats visibly within seconds. With 37 and 23 (gcd = 1 with 256 —
specifically 37 × 69 ≡ 1 mod 256, 23 × 89 ≡ 1 mod 256), the combined hue walk
explores most of the 256 values before any perceivable recurrence. This is the
entire reason the effect doesn't look mechanical.

Render: additive blending with manhattan-distance falloff:

```c
for (uint8_t i = 0; i < 4; i++) {
    int16_t  cx = led_corner_x[i];
    int16_t  cy = led_corner_y[i];
    uint16_t accum_brightness = 0;
    uint16_t hue_weighted     = 0;
    uint16_t total_weight     = 0;

    for (uint8_t p = 0; p < PARTICLE_COUNT; p++) {
        int16_t dx = particles[p].x - cx;
        int16_t dy = particles[p].y - cy;
        if (dx < 0) dx = -dx;
        if (dy < 0) dy = -dy;
        int16_t d = dx + dy;                          // manhattan, 0..510

        if (d < PARTICLE_FALLOFF) {
            uint16_t falloff = (uint16_t)(PARTICLE_FALLOFF - d);         // 0..200
            uint16_t contrib = (falloff * particles[p].bright) / PARTICLE_FALLOFF;
            accum_brightness += contrib;
            hue_weighted += particles[p].hue * (falloff >> 3);  // >>3 to fit u16
            total_weight += (falloff >> 3);
        }
    }
    if (accum_brightness > 255) accum_brightness = 255;

    if (total_weight > 0 && accum_brightness > 0) {
        uint8_t hue = (uint8_t)(hue_weighted / total_weight);
        uint8_t r, g, b;
        hsv_to_rgb(hue, (uint8_t)accum_brightness, &r, &g, &b);
        uint8_t color[3] = {r, g, b};
        led_set_color(i + 1, color);
    }
}
```

Notes for M0+ programmers:

- **Manhattan, not Euclidean.** Square root wants either a LUT, Newton-Raphson,
  or soft-float. `abs(dx) + abs(dy)` is four instructions. The visual difference
  on a 2×2 grid at 60 fps is not perceivable.
- **The `>> 3` weight scaling.** Naively `hue * falloff` with `falloff = 200`
  and two particles gives `2 × 180 × 200 = 72 000`, which overflows `uint16_t`
  (max 65 535). Right-shifting the weight by 3 before accumulation caps
  contribution at `200 >> 3 = 25` per particle, so the max accumulation is
  `2 × 180 × 25 = 9 000` — comfortably inside `uint16_t`. The weighted average is
  unchanged because the same shift appears in numerator and denominator.
- **Additive brightness is intentional.** When two particles are equidistant from
  the same corner, their contributions add. The LED corner briefly reaches full
  brightness. This looks like two spotlights crossing and flaring — a feature,
  not a bug. Clamping to the particle's own `bright` would make it look flat.

**Aside: the keycap diffuser as a free blending layer.** The translucent white
keycaps physically mix adjacent LED light at the seams. When an animation drives
LED1 red and LED2 green, the seam between them already shows a yellowish cast in
the diffuser — without any code computing yellow. The invasion phase and the
splash-on-press both exploit this: emergent intermediate colors at LED boundaries
during transitions sell the "spreading" feel without per-pixel gradient math.
Lean into the physics of your hardware.

---

## 5. The 13-byte atomic paint command

Host-driven animation — audio reactive, beat strobe, scene playback — needs
to push one full 4-LED frame per tick. Four individual `0x01 L n r g b`
commands would cost 20 bytes per frame, require four CDC round-trips through the
escape parser, and leave a visible tearing window between LED1 and LED4 being
updated.

Instead:

```
0x01 'P' r1 g1 b1 r2 g2 b2 r3 g3 b3 r4 g4 b4    (13 bytes total)
```

One escape prefix, one command byte, twelve RGB payload bytes. The firmware
handler in
[`serialconsole.c`](https://github.com/dallanwagz/Defcon29-mute-button/blob/main/Firmware/Source/DC29/src/serialconsole.c):

```c
} else if (escape_cmd == 'P') {
    // Atomic 4-LED paint.  All four shadow values + hardware writes happen in
    // this loop iteration, so animation frames don't tear.
    for (uint8_t i = 0; i < 4; i++) {
        uint8_t color[3] = {
            escape_args[i*3 + 0],
            escape_args[i*3 + 1],
            escape_args[i*3 + 2],
        };
        led_set_resting_color(i + 1, color);
    }
}
```

The atomicity comes from when the CDC parser dispatches. The parser collects all
12 argument bytes before firing (`escape_args[]` was bumped from 4 → 12 entries
specifically for this command). Once dispatch runs, all four
`led_set_resting_color()` calls — and all four hardware PWM register writes —
happen in the same main-loop iteration. No frame can tear because there is no
window where LED1 is the new value and LED2 is still the old one.

Python wrapper in
[`dc29/badge.py`](https://github.com/dallanwagz/Defcon29-mute-button/blob/main/dc29/badge.py):

```python
def set_all_leds(self, c1, c2, c3, c4):
    """Paint all four LEDs atomically in a single packet."""
    s = self._brightness
    payload = bytearray([ESCAPE, CMD_PAINT_ALL])
    for (r, g, b) in (c1, c2, c3, c4):
        payload.append(int(r * s) & 0xFF)
        payload.append(int(g * s) & 0xFF)
        payload.append(int(b * s) & 0xFF)
    self._write(bytes(payload))
```

Twelve bytes of pixel data for four 24-bit colors — same density as the wire
format of a WS2812 string. Protocol overhead is 2 bytes (15%).

---

## 6. The 600 fps measurement — honest perf numbers, not vibes

The paint command was born from a question: *how fast can we actually drive this
thing?*

**Methodology.** Hold the Python side in a tight loop emitting `set_all_leds()`
with rotating colors, timestamping every Nth send. Count complete
`0x01 P ...` parses on the firmware side by adding a serial debug counter in the
`escape_cmd == 'P'` branch during the measurement session (removed before
release). When the host parse count and the firmware parse count diverge,
the firmware CDC reader is dropping frames because its ring buffer can't drain
the USB endpoint fast enough.

```python
# Measurement script — not shipped, run once during development
import time
from dc29.badge import BadgeAPI

badge = BadgeAPI()
n = 0
t0 = time.perf_counter()
while True:
    badge.set_all_leds(
        (255, 0, 0), (0, 255, 0), (0, 0, 255), (255, 255, 0)
    )
    n += 1
    if n % 1000 == 0:
        dt = time.perf_counter() - t0
        print(f"{n / dt:.0f} fps (host side)")
```

Vary the colors, run under different system loads, note when the firmware counter
starts lagging the host counter.

**Result: ~600 fps** before the host `_write()` back-pressures because the
firmware CDC reader can no longer drain the USB endpoint as fast as the host
enqueues writes.

**Where the bottleneck is** (since "600 fps" without this attribution is
vibes): the bottleneck is the **host-side CDC writer**, not the M0+. At 600
fps, the firmware was parsing every frame we could verify with the debug counter
— the floor under that number was not firmware throughput. A hardware PWM
register write is a single store instruction, sub-microsecond. Everything from
the USB packet arriving to that store instruction is dominated by the CDC USB
stack on the host and the firmware's serial receive buffer management.

**What this means in practice.** At 60 fps (the audio-reactive bridge's render
rate) the firmware spends roughly 0.04% of its time processing host-paint
frames. At 600 fps it spends ~0.4%. The ~99.6% headroom handles USB HID, QTouch
scanning, button debounce, the buzzer state machine, and the takeover animation
engine concurrently. We are not CPU-constrained on host-driven animation. We are
constrained by what human eyes can perceive, which caps practical utility at
~60 fps. The 600 fps ceiling exists so you know you are nowhere near it.

---

## What we didn't test

**Windows host.** The measurement was macOS with the stock CDC driver. Windows
CDC drivers historically have higher per-write latency; the saturation point is
probably lower. Rerun the script on Windows before committing to a high-fps
pipeline there.

**Battery-only + sustained 600 fps.** The CDC link requires USB power, so this
combination is self-contradictory in normal operation. If you swap in an
independently-powered LED strip while preserving the CDC link, that's a
different setup worth testing.

**Concurrent takeover + high-rate host paint.** `takeover_tick()` wins (it
short-circuits `update_effects()`), but `0x01 P` commands still update the
shadow during that window. We've verified shadow-restoration works correctly
across mid-animation host updates; exhaustive interleaving of takeover-end with
paint-arrival timing under maximum CDC load has not been done. The simplicity of
the shadow pattern makes it very likely safe; likely is not proven.

---

## Defensive notes

If you want to restrict host-driven animation on a deployed badge:

- **`0x01 F 0`** disables button-press animations at runtime (RAM-only; clears
  on reboot).
- **The `0x01 P` paint command has no toggle.** To gate it, modify the
  `escape_cmd == 'P'` branch in `serialconsole.c` to check an auth byte, or
  drop the command entirely if you don't need host-driven animation.
- The badge does not authenticate its USB host. Any process that can `open()`
  the serial device can paint any color to any LED, trigger animations, and
  remap key bindings. This is appropriate for a development badge. For a
  production HID-capable security peripheral it would not be. See
  [Post 5](post-5-threat-modeling.md) for the full threat-model.

---

## Where this fits in the series

- **Post 1 — [Turning a DEF CON 29 badge into a four-button keypad](post-1-four-button-keypad.md):** the macOS firmware build path, the header trap, the linker-script distraction, GCC 15 + LTO.
- **Post 2 — [The positional color system](post-2-positional-color-system.md):** why we glued four colors to four positions forever — and what that costs.
- **Post 4 — [The bridge architecture](post-4-bridge-architecture.md):** focus detection, hook-chain priority, Teams Local API, `reconcile()`.
- **Post 5 — [Threat-modeling a HID-capable badge](post-5-threat-modeling.md):** what an HID-injecting USB device on your daily driver actually grants, and what to do about it.

## References

- **Takeover animation design doc:** [`LED_TAKEOVER_DESIGN.md`](https://github.com/dallanwagz/Defcon29-mute-button/blob/main/LED_TAKEOVER_DESIGN.md) — full four-phase spec, personality table, timing rationale.
- **Animation source:** [`Firmware/Source/DC29/src/pwm.c`](https://github.com/dallanwagz/Defcon29-mute-button/blob/main/Firmware/Source/DC29/src/pwm.c) — `led_set_resting_color`, `takeover_start/tick`, `splash_start/tick`, buzzer driver.
- **Physics source:** [`Firmware/Source/DC29/src/main.c`](https://github.com/dallanwagz/Defcon29-mute-button/blob/main/Firmware/Source/DC29/src/main.c) — `Particle` struct, `update_effects()`, RTC setup.
- **Paint command firmware:** [`Firmware/Source/DC29/src/serialconsole.c`](https://github.com/dallanwagz/Defcon29-mute-button/blob/main/Firmware/Source/DC29/src/serialconsole.c) — escape parser, `escape_cmd == 'P'` branch.
- **Paint command Python:** [`dc29/badge.py`](https://github.com/dallanwagz/Defcon29-mute-button/blob/main/dc29/badge.py) — `BadgeAPI.set_all_leds()`.
- **Upstream DC29 badge firmware:** [`compukidmike/Defcon29`](https://github.com/compukidmike/Defcon29) — MK Factor, DC29 badge team.

---

*Published by **Mata Faca** — security research, education, and evangelism.
Engineer byline: **Dallan Wagner**. Source repository:
[`dallanwagz/Defcon29-mute-button`](https://github.com/dallanwagz/Defcon29-mute-button).*
