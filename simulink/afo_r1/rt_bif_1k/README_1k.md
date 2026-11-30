# Small BIF estimator, v3: moment output at 1 kHz (Nov 24 2026)

Andy chose option 1 on Nov 24: physics every 1 ms, net corrections every 10 ms held in between.
This folder = the v2 files (../matlab_estimator, as in AFO_r1) plus two changes:

- `rt_bif_estimator.m`: same as v2 (md5 of v2 3872067e5ad7782d0bcdd84e15b0988c), plus a 5th output
  `corr` 1x22 = [state, valid, dvGRF, dCoP, dM, out, low(1x8), top(1x8)]. The first four outputs are unchanged.
- `rt_bif_moment_1ms.m` (NEW, 1 ms task): `[M_Nmkg, stance, dbg1k] = rt_bif_moment_1ms(p_all, BIF_mass_kg, corr, reset)`.
  Every 1 ms: insole force -> nGRF_phys, scaled cells (held low/top) -> xCoP -> CoP_phys from the CURRENT sample;
  state 2: M = -(CoP_phys + dCoP) * max(nGRF_phys + dvGRF, 0) + dM with the held corrections;
  state 3: last 1 ms BIF value; state 4: M_bio now; else 0. Stance gate (> 20 N) every 1 ms. dbg1k = [M ungated, M_bio, vGRF, xCoP].

## Simulink wiring (change to the Bi-LSTM block)
1 ms: rt_bif_imu_1ms (unchanged) -> ZOH Rate Transition -> 10 ms: rt_bif_estimator (now 5 outputs)
-> corr -> Rate Transition 10 ms -> 1 ms (deterministic, default) -> 1 ms: rt_bif_moment_1ms(p_all, BIF_mass_kg, corr, reset)
-> estimated_ankle_moment = 1000 * M_Nmkg (replaces the 10 ms M_Nmkg path). Keep the 10 ms valid/stance/dbg for the GUI.
p_all into rt_bif_moment_1ms comes straight from the 1 ms bus (not held).

## Offline result (S45 1 kHz replay, NumPy prototype proto_1k.py; S45 is in the training set, so compare rows, not absolutes)
RMSE vs true moment on the 1 kHz grid (truth interpolated between its 100 Hz samples), stance, after calibration:
| output | RMSE (N*m/kg) | max 1 ms step |
|---|---|---|
| now: 100 Hz, deterministic Rate Transition (10 ms late, held) | 0.097 | 0.150 |
| 100 Hz, visible 4 ms after the tick, held | 0.085 | 0.150 |
| **1 kHz hybrid, corr from the previous tick (what this wiring does)** | **0.077** | 0.088 |
| 1 kHz hybrid, same-tick corr (ideal, not reachable) | 0.074 | 0.078 |
At each 100 Hz tick with same-tick corrections the 1 kHz value equals the 100 Hz estimator (max diff 5e-13).

## Check
```
rt_bif_make_params('<path>\export_h32', 32);   % same params file as v2
R = test_rt_bif_1k('<path>\export_h32', true)
```
Expect: age0_vs_estimator_at_ticks ~1e-6 or less, age0/age1_vs_python ~1e-5 or less (single-precision nets),
age1_rmse_vs_true_1k ~0.077, mex_us_per_1ms_call a few us (laptop).
