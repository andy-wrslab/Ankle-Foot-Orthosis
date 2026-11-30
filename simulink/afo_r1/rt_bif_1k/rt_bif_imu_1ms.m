function [acc_mag_g, imu_good, bias_ready] = rt_bif_imu_1ms(acc_g, gyro_rads, imu_ok, reset, gyro_bias_in)
%RT_BIF_IMU_1MS  1 kHz IMU front end of the small BIF estimator (port of realtime_reference.py imu_1khz).
%   acc_g         1x3 heel IMU accel INCLUDING gravity (g), raw (r_ax, r_ay, r_az)
%   gyro_rads     1x3 heel IMU gyro as logged (rad/s)
%   imu_ok        1 = this sample passed the IMU check (imu_check.m); 0 = bad/held
%   reset         1 = clear all state (also re-runs the gyro bias calibration)
%   gyro_bias_in  1x3 gyro bias (rad/s); NaN(1,3) = self-calibrate: mean gyro over the first 5 s after reset
%                 (the wearer must stand still for those 5 s). The offline test passes the stored bias.
%   acc_mag_g     |a| of the gravity-free, 12 Hz low-passed accel (g). Sample it every 10th call (ZOH Rate
%                 Transition to the 10 ms task): that is exactly the training decimation.
%   imu_good      1 = this sample's IMU value was used; 0 = held (bad sample, imu_ok low, or not calibrated)
%   bias_ready    1 = gyro bias known, tracker running
% Corrupt values (non-finite, |linear accel| > 16 g) hold the last good value per axis, as in training.
%#codegen
P = coder.load(coder.const(rt_bif_params_file()), 'imu');
I = P.imu;
persistent g zf1 zf2 last_good bias bias_sum bias_n started
if isempty(started) || reset
    g = zeros(3, 1);  zf1 = zeros(3, 1);  zf2 = zeros(3, 1);  last_good = zeros(3, 1);
    bias = zeros(3, 1);  bias_sum = zeros(3, 1);  bias_n = 0;  started = false;
end
a = double(acc_g(:));  w = double(gyro_rads(:));
ok = imu_ok ~= 0;
% NaN handling below mirrors NumPy exactly (comparisons with NaN are false), so a NaN axis is held, not propagated

% gyro bias: given, or the mean over the first bias_samples good samples after reset
if all(isfinite(gyro_bias_in))
    bias = double(gyro_bias_in(:));  bias_ready = true;
else
    if bias_n < I.bias_samples
        if ok && all(isfinite(w))
            bias_sum = bias_sum + w;  bias_n = bias_n + 1;
        end
        bias = bias_sum / max(bias_n, 1);
    end
    bias_ready = bias_n >= I.bias_samples;
end

lin = last_good;                       % default: hold
if ok && bias_ready
    w = w - bias;
    nrm = sqrt(a' * a);
    if ~started
        if nrm > 0.5
            g = a / nrm;  started = true;      % the foot is still at the start
        end
    end
    if started
        if ~any(abs(a) > I.max_acc)            % corrupt packet (any |a| > 16 g): keep g
            if all(abs(w) <= I.max_gyro)
                g = g + cross(g, w) * I.dt;
            end
            if nrm > 0 && abs(nrm - 1) < I.max_dev
                g = g + I.pull * (a / nrm - g);
            end
            g = g / sqrt(g' * g);
        end
        lin = a - g;
    else
        lin = zeros(3, 1);                     % reference returns 0 before the first |a| > 0.5 g
    end
    for k = 1:3
        if ~isfinite(lin(k)) || abs(lin(k)) > I.lin_limit
            lin(k) = last_good(k);
        end
    end
    last_good = lin;
    imu_good = true;
else
    imu_good = false;
end
% 2nd-order Butterworth 12 Hz per axis, direct form II transposed (runs every sample, also on held values)
y = I.b(1) * lin + zf1;
zf1 = I.b(2) * lin - I.a(2) * y + zf2;
zf2 = I.b(3) * lin - I.a(3) * y;
acc_mag_g = sqrt(y' * y);
imu_good = imu_good && bias_ready;
end
