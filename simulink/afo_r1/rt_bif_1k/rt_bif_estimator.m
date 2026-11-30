function [M_Nmkg, valid, stance, dbg, corr] = rt_bif_estimator(fsr, acc_mag_g, imu_good, mass_kg, calib_trigger, reset)
%RT_BIF_ESTIMATOR  10 ms (100 Hz) step of the small BIF Bi-LSTM ankle-moment estimator
% (port of realtime_reference.py step_100hz; nets = rt_bilstm_net, params = rt_bif_params_file()).
%   fsr            1x8 insole FSR p0..p7 as on the bus (after the Simulink 12 Hz low-pass; raw, not zeroed)
%   acc_mag_g      |a| from rt_bif_imu_1ms, zero-order-held to this 10 ms task
%   imu_good       imu_good from rt_bif_imu_1ms (held the same way)
%   mass_kg        the wearer's mass weighed WITH the same gear (tunable parameter)
%   calib_trigger  a rising edge restarts the estimator (same as reset): walk detection, then a 30 s calibration walk
%   reset          1 = clear all state
% Outputs
%   M_Nmkg   ankle moment, N*m/kg (plantarflexion +); 0 when not valid or not in stance. x mass = N*m; x 1000 = mN*m/kg.
%   valid    1 = calibrated and the estimate is finite (BIF or the physics-only fallback)
%   stance   insole stance gate (insole force > 20 N)
%   dbg      1x10 [state, M_bio, vGRF (N/kg), xCoP (mm), dM, imu_fallback, walk_started, calib_progress 0..1,
%            M_raw, M_BIF (ungated)]; non-finite entries are sent as 0 (the GUI cannot take NaN)
%            state: 0 waiting for walk, 1 calibrating, 2 BIF, 3 holding (IMU bad <= 50 ms), 4 physics-only fallback, 5 bad input
%   corr     1x22 for the 1 kHz output (rt_bif_moment_1ms, via a 10 ms -> 1 ms Rate Transition):
%            [state, valid, dvGRF, dCoP, dM, out, low(1x8), top(1x8)]; non-finite entries are sent as 0.
%            (v3, Nov 24 2026: the first four outputs are unchanged from v2.)
% IMU fallback: when imu_good drops, hold the last output for 50 ms, then use the physics-only (BO) moment
% M_bio = -CoP_phys * nGRF_phys until the IMU has been good for a full 50-tick window again.
% Every tick still pushes the net histories (with the last good |a|), so the state matches the reference.
%#codegen
P = coder.load(coder.const(rt_bif_params_file()));
W = P.window;
STANCE_N = 20;       % insole stance gate (N), as the 20 N plate stance used in training
HOLD_TICKS = 5;      % 50 ms hold before the physics-only fallback

persistent tick armed last_step run_len walk_start low top hcount ...
    Gv_f Gv_b Gc_f Gc_b Gm_f Gm_b fin_v fin_c fin_m ptr nbuf last_fsr last_acc imu_good_run fallback_ticks last_out prev_trig
if isempty(prev_trig)
    prev_trig = false;
end
trig_edge = (calib_trigger ~= 0) && ~prev_trig;
prev_trig = calib_trigger ~= 0;
if isempty(tick) || reset ~= 0 || trig_edge
    tick = -1;  armed = true;  last_step = -Inf;  run_len = 1;  walk_start = -1;
    low = NaN(1, 8);  top = NaN(1, 8);  hcount = zeros(8, P.cal.nbins);
    G4 = 4 * size(P.dM.Whh_f_s, 2);
    Gv_f = zeros(G4, W, 'single');  Gv_b = Gv_f;  Gc_f = Gv_f;  Gc_b = Gv_f;  Gm_f = Gv_f;  Gm_b = Gv_f;
    fin_v = false(1, W);  fin_c = fin_v;  fin_m = fin_v;  ptr = 0;  nbuf = 0;
    last_fsr = zeros(1, 8);  last_acc = 0;  imu_good_run = 0;  fallback_ticks = 0;  last_out = 0;
end
% ---- input guards
x = double(fsr(:)');
bad_fsr = ~all(isfinite(x));
if bad_fsr
    x = last_fsr;                         % hold the last finite FSR sample
else
    last_fsr = x;
end
a_mag = double(acc_mag_g);
if imu_good && isfinite(a_mag)
    last_acc = a_mag;  imu_good_run = imu_good_run + 1;
else
    a_mag = last_acc;  imu_good_run = 0;
end

tick = tick + 1;
t = tick * 0.01;

% ---- physics vGRF
force = sum(P.phys.a_kpa * max(x, 0) .^ P.phys.n) * P.phys.area_m2 * 1e3;   % N
ngrf_phys = force / max(double(mass_kg), 20);     % guard against a 0 / unset mass
stance = force > STANCE_N;

% ---- walk detector
if armed && ngrf_phys > P.walk.on
    armed = false;
    if isfinite(last_step)
        interval = t - last_step;
        if interval >= P.walk.int_lo && interval <= P.walk.int_hi
            run_len = run_len + 1;
        else
            run_len = 1;
        end
    end
    last_step = t;
    if walk_start < 0 && run_len >= P.walk.nsteps
        walk_start = tick;
    end
elseif ~armed && ngrf_phys < P.walk.off
    armed = true;
end
walking = walk_start >= 0 && tick >= walk_start && (t - last_step) <= P.walk.hold_s;

% ---- FSR cell scaling: refresh the P99 top first (ticks before this one), then add this tick
calibrated = false;
if walk_start >= 0
    cal_end = walk_start + P.cal.window_ticks;
    calibrated = tick >= cal_end;
    if calibrated && mod(tick - cal_end, P.cal.refresh_ticks) == 0
        for i = 1:8
            if sum(hcount(i, :)) > 0
                top(i) = hist_pct(hcount(i, :), P.cal.pct, P.cal.edge0, P.cal.edge_w);
            end
        end
    end
    if walking
        for i = 1:8
            b = floor((x(i) - P.cal.edge0) / P.cal.edge_w) + 1;
            b = min(max(b, 1), P.cal.nbins);
            hcount(i, b) = hcount(i, b) + 1;
        end
        if tick < cal_end
            for i = 1:8
                if isnan(low(i)), low(i) = x(i); else, low(i) = min(low(i), x(i)); end
                if isnan(top(i)), top(i) = x(i); else, top(i) = max(top(i), x(i)); end
            end
        end
    end
end
s = (x - low) ./ max(top - low, 1);            % NaN before the walk start, as in the reference
wgt = s;  wgt(~isfinite(wgt)) = 0;  wgt = max(wgt, 0);
xcop = sum(wgt .* P.phys.cell_y_mm) / max(sum(wgt), P.phys.min_w);
cop_phys = -(P.phys.k * xcop + P.phys.b_mm) / 1000;
m_bio = -cop_phys * ngrf_phys;

% ---- nets over the last 50 ticks (first row repeated before 50 ticks of history).
% Each row's gate inputs (Ws*x + bs, both directions) are computed once when the row arrives and kept in rings;
% each tick then only runs the two recurrences per net (rt_bif_net_fast).
row_v = [a_mag, s, ngrf_phys];
row_c = [a_mag, s, cop_phys];
ptr = mod(ptr, W) + 1;                          % column of this (newest) row
[Gv_f, Gv_b, fin_v] = push_row(Gv_f, Gv_b, fin_v, row_v, P.dvGRF, ptr, nbuf == 0);
[Gc_f, Gc_b, fin_c] = push_row(Gc_f, Gc_b, fin_c, row_c, P.dCoP, ptr, nbuf == 0);
dv = NaN;  dc = NaN;
if all(fin_v), dv = rt_bif_net_fast(Gv_f, Gv_b, ptr, P.dvGRF); end
if all(fin_c), dc = rt_bif_net_fast(Gc_f, Gc_b, ptr, P.dCoP); end
if isfinite(dv), vgrf = max(ngrf_phys + dv, 0); else, vgrf = NaN; end
cop = cop_phys + dc;
m_raw = -cop * vgrf;
row_m = [m_raw, a_mag, s];
[Gm_f, Gm_b, fin_m] = push_row(Gm_f, Gm_b, fin_m, row_m, P.dM, ptr, nbuf == 0);
nbuf = min(nbuf + 1, W);
dm = NaN;
if all(fin_m), dm = rt_bif_net_fast(Gm_f, Gm_b, ptr, P.dM); end
m_bif = m_raw + dm;

% ---- output selection
imu_fallback = imu_good_run < W;                % the net windows hold a held |a|
if bad_fsr
    state = 5;  out = 0;  valid = false;
elseif ~calibrated
    if walk_start < 0, state = 0; else, state = 1; end
    out = 0;  valid = false;  fallback_ticks = 0;
elseif ~imu_fallback && isfinite(m_bif)
    state = 2;  out = m_bif;  valid = true;  fallback_ticks = 0;
elseif fallback_ticks < HOLD_TICKS
    state = 3;  out = last_out;  valid = true;  fallback_ticks = fallback_ticks + 1;
else
    state = 4;  out = m_bio;  valid = isfinite(m_bio);
    if ~valid, out = 0; end
end
last_out = out;
if stance && valid
    M_Nmkg = out;
else
    M_Nmkg = 0;
end
if walk_start >= 0
    prog = min((tick - walk_start) / P.cal.window_ticks, 1);
else
    prog = 0;
end
dbg = [state, m_bio, vgrf, xcop, dm, double(imu_fallback), double(walk_start >= 0), prog, m_raw, m_bif];
dbg(~isfinite(dbg)) = 0;
corr = [state, double(valid), dv, dc, dm, out, low, top];
corr(~isfinite(corr)) = 0;
end

function v = hist_pct(counts, pct, edge0, edge_w)
% percentile of a histogram, linear inside its bin (realtime_reference.py histogram_p99)
cum = cumsum(counts);
target = pct / 100 * cum(end);
k = find(cum >= target, 1);
if isempty(k), k = numel(counts); end
if k > 1, before = cum(k - 1); else, before = 0; end
inside = (target - before) / max(counts(k), 1);
v = edge0 + (k - 1) * edge_w + inside * edge_w;
end

function [Gf, Gb, fin] = push_row(Gf, Gb, fin, row, N, col, first)
% gate inputs of one new raw row; on the first row fill the whole ring (the training padding rule)
ok = all(isfinite(row));
if ok
    xs = single(row(:));
    gf = N.Ws_f * xs + N.bs_f;
    gb = N.Ws_b * xs + N.bs_b;
else
    gf = zeros(size(Gf, 1), 1, 'single');  gb = gf;
end
if first
    Gf = repmat(gf, 1, size(Gf, 2));  Gb = repmat(gb, 1, size(Gb, 2));  fin(:) = ok;
else
    Gf(:, col) = gf;  Gb(:, col) = gb;  fin(col) = ok;
end
end
