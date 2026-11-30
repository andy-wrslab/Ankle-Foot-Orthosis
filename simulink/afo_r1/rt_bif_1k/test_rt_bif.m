function R = test_rt_bif(export_dir, use_mex)
%TEST_RT_BIF  Check the MATLAB real-time BIF (rt_bif_imu_1ms + rt_bif_estimator) against the export's test files.
%   rt_bif_make_params(export_dir, 32);   % once
%   R = test_rt_bif(export_dir)           % interpreted (a few minutes)
%   R = test_rt_bif(export_dir, true)     % compiled MEX of both functions first (faster, also proves codegen works)
% 1) the 200 net test windows per net; 2) the whole S45 raw 1 kHz recording replayed from its first sample,
% compared on the 200 check ticks. Target: within ~1e-6 of the NumPy/PyTorch values.
if nargin < 2, use_mex = false; end
here = fileparts(mfilename('fullpath'));
addpath(here);  cd(here);
P = load(fullfile(here, rt_bif_params_file()));
R = struct();
names = {'dvGRF', 'dCoP', 'dM'};
for k = 1:3
    T = load(fullfile(export_dir, ['test_windows_' names{k} '.mat']));
    X = T.raw_window;                          % n x 50 x n_in
    y = T.expected_output(:);
    mine = zeros(size(y));  fast = zeros(size(y));
    N = P.(names{k});
    for j = 1:numel(y)
        Xw = squeeze(X(j, :, :));                          % 50 x n_in, oldest first
        mine(j) = rt_bilstm_net(Xw, N);
        Gf = N.Ws_f * single(Xw') + N.bs_f;  Gb = N.Ws_b * single(Xw') + N.bs_b;
        fast(j) = rt_bif_net_fast(Gf, Gb, size(Xw, 1), N);  % newest = last column
    end
    R.(['net_' names{k} '_max_abs_diff']) = max(abs(mine - y));
    R.(['fastnet_' names{k} '_max_abs_diff']) = max(abs(fast - y));
end
E = load(fullfile(export_dir, 'test_end_to_end.mat'));
imu = @rt_bif_imu_1ms;  est = @rt_bif_estimator;
if use_mex
    codegen('-silent', 'rt_bif_imu_1ms', '-args', {zeros(1, 3), zeros(1, 3), true, true, zeros(1, 3)}, '-o', 'rt_bif_imu_1ms_mex');
    codegen('-silent', 'rt_bif_estimator', '-args', {zeros(1, 8), 0, true, 0, true, true}, '-o', 'rt_bif_estimator_mex');
    imu = @rt_bif_imu_1ms_mex;  est = @rt_bif_estimator_mex;
end
clear rt_bif_imu_1ms rt_bif_estimator rt_bif_imu_1ms_mex rt_bif_estimator_mex   % fresh persistent state
bias = double(E.gyro_bias_rad_s(:)');  mass = double(E.mass_kg);
is_tick = logical(E.is_100hz_tick(:));
n = numel(is_tick);  nt = sum(is_tick);
D = zeros(nt, 10);  A = zeros(nt, 1);  tk = 0;
tic;
for j = 1:n
    am = imu(E.accel_raw_g_1khz(j, :), E.gyro_logged_rad_s_1khz(j, :), true, j == 1, bias);
    if is_tick(j)
        tk = tk + 1;
        [~, ~, ~, d] = est(E.fsr_1khz(j, :), am, true, mass, false, tk == 1);
        D(tk, :) = d;  A(tk) = am;
    end
end
R.replay_seconds = toc;
c = double(E.check_ticks(:)) + 1;                                   % 0-based -> 1-based
R.acc_mag_max_abs_diff = max(abs(A(c) - col(E.expected_acc_mag_g, c)));
R.xcop_mm_max_abs_diff = max(abs(D(c, 4) - col(E.expected_xcop_mm, c)));
R.vgrf_max_abs_diff = max(abs(D(c, 3) - col(E.expected_vgrf, c)));
R.m_raw_max_abs_diff = max(abs(D(c, 9) - col(E.expected_m_raw, c)));
R.delta_m_max_abs_diff = max(abs(D(c, 5) - col(E.expected_delta_m, c)));
R.moment_max_abs_diff = max(abs(D(c, 10) - col(E.expected_moment_nm_per_kg, c)));
R.moment_rmse_vs_true = sqrt(mean((D(c, 10) - col(E.true_moment_nm_per_kg, c)).^2));
ws = find(D(:, 7) > 0, 1) - 1;
if use_mex                                                          % compiled time per 10 ms call, after calibration
    k0 = find(is_tick);  j0 = k0(end - 2000 + 1:end);
    tic;
    for j = j0(:)'
        est(E.fsr_1khz(j, :), 0.3, true, mass, false, false);
    end
    R.mex_ms_per_10ms_call = 1000 * toc / numel(j0);
end
R.walk_start_tick = ws;  R.walk_start_tick_expected = double(E.walk_start_tick);
R.state_on_check_ticks = unique(D(c, 1))';
disp(R);
end

function v = col(x, c)
x = double(x(:));
v = x(c);
end
