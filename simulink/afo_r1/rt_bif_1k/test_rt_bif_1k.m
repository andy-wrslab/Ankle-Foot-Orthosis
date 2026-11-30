function R = test_rt_bif_1k(export_dir, use_mex)
%TEST_RT_BIF_1K  Check the 1 kHz output (rt_bif_estimator v3 corr + rt_bif_moment_1ms) on the S45 1 kHz replay.
%   rt_bif_make_params(export_dir, 32);     % once (same params file as v2)
%   R = test_rt_bif_1k(export_dir, true)    % MEX (also proves codegen works)
% Emulates the Simulink wiring: rt_bif_imu_1ms every 1 ms, rt_bif_estimator every 10th sample, and a deterministic
% 10 ms -> 1 ms Rate Transition, so samples j_k .. j_k+9 use corr from tick k-1 ("age 1"). Also runs "age 0"
% (same-tick corr), which at the 100 Hz ticks must equal the estimator's own moment.
% Compared with the NumPy prototype proto_1k.py (python_hybrid_age{0,1}.bin, ungated, NaN where not available).
if nargin < 2, use_mex = false; end
here = fileparts(mfilename('fullpath'));
addpath(here);  cd(here);
E = load(fullfile(export_dir, 'test_end_to_end.mat'));
imu = @rt_bif_imu_1ms;  est = @rt_bif_estimator;  mom = @rt_bif_moment_1ms;
if use_mex
    codegen('-silent', 'rt_bif_imu_1ms', '-args', {zeros(1, 3), zeros(1, 3), true, true, zeros(1, 3)}, '-o', 'rt_bif_imu_1ms_mex');
    codegen('-silent', 'rt_bif_estimator', '-args', {zeros(1, 8), 0, true, 0, true, true}, '-o', 'rt_bif_estimator_mex');
    codegen('-silent', 'rt_bif_moment_1ms', '-args', {zeros(1, 8), 0, zeros(1, 22), true}, '-o', 'rt_bif_moment_1ms_mex');
    imu = @rt_bif_imu_1ms_mex;  est = @rt_bif_estimator_mex;  mom = @rt_bif_moment_1ms_mex;
end
clear rt_bif_imu_1ms rt_bif_estimator rt_bif_moment_1ms rt_bif_imu_1ms_mex rt_bif_estimator_mex rt_bif_moment_1ms_mex
bias = double(E.gyro_bias_rad_s(:)');  mass = double(E.mass_kg);
is_tick = logical(E.is_100hz_tick(:));
n = numel(is_tick);  nt = sum(is_tick);
C = zeros(nt, 22);  D = zeros(nt, 10);  Mt = zeros(nt, 1);  tk = 0;
tic;
for j = 1:n                                     % pass 1: the 1 ms IMU + the 10 ms estimator (as in v2)
    am = imu(E.accel_raw_g_1khz(j, :), E.gyro_logged_rad_s_1khz(j, :), true, j == 1, bias);
    if is_tick(j)
        tk = tk + 1;
        [Mt(tk), ~, ~, D(tk, :), C(tk, :)] = est(E.fsr_1khz(j, :), am, true, mass, false, tk == 1);
    end
end
kj = cumsum(is_tick);                           % 1-based tick that sample j belongs to (0 = before the first)
U = zeros(n, 2);  G = zeros(n, 2);  S = zeros(n, 2);  Sk = zeros(n, 2);
for age = 0:1                                   % pass 2: the 1 ms output with same-tick / previous-tick corr
    clear rt_bif_moment_1ms rt_bif_moment_1ms_mex
    for j = 1:n
        kc = kj(j) - age;
        if kc >= 1, cj = C(kc, :); else, cj = zeros(1, 22); end
        [G(j, age + 1), st, d1] = mom(E.fsr_1khz(j, :), mass, cj, j == 1);
        U(j, age + 1) = d1(1);  S(j, age + 1) = st;  Sk(j, age + 1) = cj(1);
    end
end
R.replay_seconds = toc;
jt = find(is_tick);
on = Sk(jt, 1) == 2 & S(jt, 1) > 0;             % BIF state, stance, at the ticks
R.age0_vs_estimator_at_ticks_max_abs_diff = max(abs(G(jt(on), 1) - Mt(on)));
fid = fopen(fullfile(here, 'python_hybrid_age0.bin'));  p0 = fread(fid, inf, 'double');  fclose(fid);
fid = fopen(fullfile(here, 'python_hybrid_age1.bin'));  p1 = fread(fid, inf, 'double');  fclose(fid);
s0 = Sk(:, 1) == 2 & isfinite(p0);  s1 = Sk(:, 2) == 2 & isfinite(p1);
R.age0_vs_python_max_abs_diff = max(abs(U(s0, 1) - p0(s0)));
R.age1_vs_python_max_abs_diff = max(abs(U(s1, 2) - p1(s1)));
tr = interp1(jt, double(E.true_moment_nm_per_kg(:)), (1:n)', 'linear', NaN);
sel = s1 & S(:, 2) > 0 & kj >= double(E.calibration_end_tick) + 3 & isfinite(tr);
R.age1_rmse_vs_true_1k = sqrt(mean((G(sel, 2) - tr(sel)).^2));   % NumPy: 0.0768 (100 Hz output: 0.085-0.097)
if use_mex                                      % compiled time per 1 ms call
    j0 = n - 20000 + 1:n;  c = C(end, :);
    tic;
    for j = j0, mom(E.fsr_1khz(j, :), mass, c, false); end
    R.mex_us_per_1ms_call = 1e6 * toc / numel(j0);
end
disp(R);
end
