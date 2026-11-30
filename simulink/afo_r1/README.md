# AFO_r1 (run 16g)

AFO_r1 is the Round 1 Speedgoat model of the AFO. It is built from the original `AFO.slx` by
`round1/make_afo_r1.m`, which adds the safety fixes, the UDP settings gates (5434/5435/5436), the 5433
console echo, the Bi-LSTM ankle-moment estimator (1 kHz), the torque guard, the assist ramp and, in run 16g,
zero torque in swing. `AFO.slx` (the source model) and the build output are not in this folder.

This folder is a snapshot of the working files on the lab PC (`Desktop\AFO\AFO_r1.slx`, `Desktop\AFO\round1\`,
`Desktop\AFO\rt_bif_1k\`) taken on Nov 30 2026. The working copies stay on the PC and are the ones in use.

## Build and test

Put `AFO.slx` next to `AFO_r1.slx` (it is not included), then in MATLAB R2024b:

```matlab
cd round1
make_afo_r1      % AFO.slx -> AFO_r1.slx (stops if AFO_r1.slx already exists: rename it first)
test_afo_r1      % 90 PASS / 0 FAIL for run 16g
```

The T05/T06 replay tests read `round1/sim_small/T05_small.f32` and `T06_small.f32` (about 29 MB each, not
included). Without them those tests fail.

The 16g host build (`build_r1_run16g.m`, Simulink Real-Time, not committed) gave `AFO_r1.mldatx`
5,918,170 B, SHA-256 `32c4bda286b76f061131e2b362d409033ffe513e34cddb9559ec1ae44899b368`, with 10 build warnings.
It has not been loaded on the Speedgoat yet.

## Run 16g layouts

- UDP 5436 `<12f` (48 B, 0-based): [0] magic 4136, [1] version 1, [2] seq, [3] slack_floor_on, [4] slack_thr_nm,
  [5] slack_ms, [6] slack_floor_nm, [7] jam_cut_on, [8] jam_apnm (7.5), [9] jam_ms (150), [10] fb_filter,
  [11] swing_fade_ms: -1 = off (as before 16g), 0 = hard cut, 1..300 ms (default 100), else keep.
- UDP 5435 `<16f`: [14] assist_ramp_step (0..10 %/strike, default 1), [15] standstill_fade_ms.
- UDP 5433 console echo `<49f`: column 0 model time, columns 1-46 as before, 47 swing_fade_ms, 48 swing_gain.
  The full table is in `round1/console_udp_layout.json`.
- File Log Timing (`Mux_Timing`, 1 ms, single, 10 columns): tet_1ms, overload_count_1ms, tet_10ms,
  overload_count_10ms, pressure_cal_ok, assist_ramp_cap, assist_ramp_active, assist_level_applied, swing_gain,
  swing_flag. With `fl3Extra = true` in make_afo_r1.m, 8 more columns follow from column 11.
  It appears in the exported log as `Mux_Timing:1`.
