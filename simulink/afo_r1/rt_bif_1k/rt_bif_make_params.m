function out = rt_bif_make_params(export_dir, H)
%RT_BIF_MAKE_PARAMS  Turn a small-BIF export folder (export_h32 / export_h64 from WRSLAB) into the constant
% parameter file the real-time functions load with coder.load: rt_bif_params_h<H>.mat next to this file.
%   rt_bif_make_params('C:\...\export_h32', 32)
% Reads nets/{dvGRF,dCoP,dM}.json, physics.json, preprocessing.json.
here = fileparts(mfilename('fullpath'));
rd = @(f) jsondecode(fileread(fullfile(export_dir, f)));
phys = rd('physics.json');
pre = rd('preprocessing.json');
names = {'dvGRF', 'dCoP', 'dM'};
S = struct();
for k = 1:3
    J = rd(fullfile('nets', [names{k} '.json']));
    assert(J.hidden == H, 'export hidden size %d, expected %d', J.hidden, H);
    N.x_mean = J.x_mean(:)';   N.x_sd = J.x_sd(:)';
    N.Wih_f = J.W_ih_l0;        N.Whh_f = J.W_hh_l0;          N.b_f = J.b_ih_l0(:) + J.b_hh_l0(:);
    N.Wih_b = J.W_ih_l0_reverse; N.Whh_b = J.W_hh_l0_reverse; N.b_b = J.b_ih_l0_reverse(:) + J.b_hh_l0_reverse(:);
    N.head_hn = 1;              N.hidden_fc = 1;              % backward state after the oldest tick; ReLU head
    N.W1 = J.head0_W;           N.b1 = J.head0_b(:);
    N.W2 = reshape(J.head1_W, 1, []); N.b2 = J.head1_b(1);
    N.y_mean = J.y_mean;        N.y_sd = J.y_sd;
    assert(isequal(size(N.Wih_f), [4*H, J.n_inputs]) && J.window_samples == 50);
    % fast real-time form (single precision): z-scoring folded into the input weights,
    % so the gate input of a new row is  G = Ws * x + bs  (computed once per row, then cached)
    N.Ws_f = single(N.Wih_f ./ N.x_sd);  N.bs_f = single(N.b_f - double(N.Wih_f ./ N.x_sd) * N.x_mean(:));
    N.Ws_b = single(N.Wih_b ./ N.x_sd);  N.bs_b = single(N.b_b - double(N.Wih_b ./ N.x_sd) * N.x_mean(:));
    N.Whh_f_s = single(N.Whh_f);  N.Whh_b_s = single(N.Whh_b);
    N.W1_s = single(N.W1);  N.b1_s = single(N.b1);  N.W2_s = single(N.W2);  N.b2_s = single(N.b2);
    S.(names{k}) = N;
end
% physics
S.phys.a_kpa = phys.vgrf.a_kpa;
S.phys.n = phys.vgrf.n;
S.phys.area_m2 = phys.vgrf.cell_area_mm2 * 1e-6;
S.phys.cell_y_mm = phys.cop.cell_y_mm_p0_to_p7(:)';
S.phys.k = phys.cop.k_mm_per_mm;
S.phys.b_mm = phys.cop.b_mm;
S.phys.min_w = phys.cop.min_weight_sum;
% walk detector + FSR calibration
w = pre.walk_detector;
S.walk.on = w.insole_on_n_per_kg;  S.walk.off = w.insole_off_n_per_kg;
S.walk.nsteps = w.regular_steps;   S.walk.int_lo = w.step_interval_s(1); S.walk.int_hi = w.step_interval_s(2);
S.walk.hold_s = w.walking_hold_s;
c = pre.fsr_calibration;
S.cal.window_ticks = c.window_ticks;  S.cal.refresh_ticks = c.refresh_ticks;  S.cal.pct = c.top_percentile;
e = c.histogram_edges(:)';
assert(numel(e) == c.histogram_bins + 1 && all(abs(diff(e) - (e(2) - e(1))) < 1e-12), 'edges must be uniform');
S.cal.edge0 = e(1);  S.cal.edge_w = e(2) - e(1);  S.cal.nbins = c.histogram_bins;
% IMU (1 kHz)
g = pre.imu.gravity_tracker;
S.imu.dt = 1 / g.sample_rate_hz;  S.imu.pull = S.imu.dt / g.time_constant_s;
S.imu.max_dev = g.max_deviation_g;  S.imu.max_gyro = g.max_gyro_rad_s;  S.imu.max_acc = g.max_accel_g;
S.imu.lin_limit = pre.imu.corrupt_linear_accel_abs_g;
S.imu.b = pre.imu.lowpass_b(:)' / pre.imu.lowpass_a(1);
S.imu.a = pre.imu.lowpass_a(:)' / pre.imu.lowpass_a(1);
S.imu.bias_samples = 5000;          % 5 s of quiet standing at 1 kHz after reset (self-calibration)
S.window = 50;
S.H = H;
out = fullfile(here, sprintf('rt_bif_params_h%d.mat', H));
save(out, '-struct', 'S');
fprintf('Saved %s\n', out);
end
