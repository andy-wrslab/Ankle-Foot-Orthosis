function [x, ready] = rt_feature_core(p, imu6, sv, fsr_min, fsr_max)
%RT_FEATURE_CORE  One 1 kHz step of the GPR input chain (after IMU clean-up).
%   p        1x8 FSR p0..p7, the AFO's 12 Hz filtered signal (no extra filter)
%   imu6     1x6 [ax ay az] shoe-frame linear accel (g) and [wx wy wz] gyro minus bias (rad/s), not yet low-passed
%   sv       stride velocity from the controller's SV estimator (m/s)
%   fsr_min, fsr_max  1x8 per-sensor scaling (NaN min = dead sensor, left out)
%   x        1xD model features, lag-major: the model's base inputs at 0 ms, -50 ms, -100 ms
%   ready    true once 100 ms of history is in the buffer
%
% All 14 candidate base inputs are built every step:
%   1 heel  2 arc  3 meta  4 toe  5 p_sum  6 ax  7 ay  8 az  9 wx  10 wy  11 wz
%   12 stride_velocity  13 a_mag (|a|)  14 w_mag (|w|)
% and the model's own list (base_cols in rt_gpr_params.mat, set by
% rt_make_params from the export's feature names) picks which go in.
%
% Matches the GPR export: scale each sensor first, then each group takes the
% max of its scaled sensors, p_sum is the sum of the working scaled sensors,
% the IMU goes through the 2nd-order 12 Hz Butterworth at 1 kHz from a zero
% start (MATLAB filter()), and |a|, |w| are norms of the filtered axes.
%#codegen

P = coder.load('rt_gpr_params.mat', 'imu_filter_b', 'imu_filter_a', 'base_cols');
LAGS = [0 50 100];                 % in 1 kHz samples
NBUF = LAGS(end) + 1;
NB = numel(P.base_cols);

persistent zf buf head nfill
if isempty(zf)
    zf = zeros(2, 6);              % filter state, one column per IMU channel
    buf = zeros(NBUF, 14);         % ring buffer of the 14 base inputs
    head = 0;
    nfill = 0;
end

% --- FSR: scale each sensor, then group (0-based: heel p1 p6, arc p4, meta p2 p3 p7, toe p0 p5)
s = (p - fsr_min) ./ (fsr_max - fsr_min);       % MATLAB index k = sensor p(k-1)
heel = max(s(2), s(7));
arc  = s(5);
meta = max(max(s(3), s(4)), s(8));
toe  = max(s(1), s(6));
p_sum = 0;
for k = 1:8
    if ~isnan(fsr_min(k))
        p_sum = p_sum + s(k);
    end
end

% Round 1 (Nov 19 2026): non-finite inputs are replaced so they cannot stick in zf/buf
imu6(~isfinite(imu6)) = 0;
if ~isfinite(sv)
    sv = 0;
end
if any(~isfinite(zf(:)))
    zf = zeros(2, 6);
end

% --- IMU: causal 12 Hz low-pass, transposed direct form II (same as filter())
b = P.imu_filter_b;  a = P.imu_filter_a;
imu_f = zeros(1, 6);
for c = 1:6
    u = imu6(c);
    y = b(1) * u + zf(1, c);
    zf(1, c) = b(2) * u - a(2) * y + zf(2, c);
    zf(2, c) = b(3) * u - a(3) * y;
    imu_f(c) = y;
end
a_mag = sqrt(sum(imu_f(1:3) .^ 2));
w_mag = sqrt(sum(imu_f(4:6) .^ 2));

% --- ring buffer of the base inputs
head = mod(head, NBUF) + 1;
buf(head, :) = [heel, arc, meta, toe, p_sum, imu_f, sv, a_mag, w_mag];
nfill = min(nfill + 1, NBUF);
ready = nfill >= NBUF;

x = zeros(1, 3 * NB);
for L = 1:3
    row = mod(head - 1 - LAGS(L), NBUF) + 1;
    x((L - 1) * NB + (1:NB)) = buf(row, P.base_cols);
end
end
