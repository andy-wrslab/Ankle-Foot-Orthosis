function [lin_acc, started] = rt_imu_linear_accel(racc, gyro_c, dt)
%RT_IMU_LINEAR_ACCEL  Shoe-frame, gravity-removed acceleration (g), one 1 kHz step.
%   racc     1x3 r_ax r_ay r_az from the Teensy (g, gravity included)
%   gyro_c   1x3 gyro minus bias (rad/s)
%   dt       step (s), 0.001
%   lin_acc  1x3 r_a - g, same axes and signs as r_ax/r_ay/r_az
%   started  false until the IMU streams (rows before that stay 0)
%
% Line-for-line port of WRSLAB tools/imu_linear_accel.py (rebuild_linear_accel),
% which the model was trained on:
%   1. rotate gravity with the gyro:  g <- g + (g x w) dt
%   2. pull g toward the accel direction when | |r_a| - 1 | < 0.15 g, time constant 1 s
%   3. normalize g, linear accel = r_a - g
% Start: g = direction of the first r_a with |r_a| > 0.5 g (foot still at power-up).
%#codegen

TIME_CONSTANT_S = 1.0;      % afo_config.GRAVITY_FILTER_TIME_CONSTANT_S
MAX_DEVIATION_G = 0.15;     % afo_config.GRAVITY_UPDATE_MAX_DEVIATION_G

persistent g isOn
if isempty(g)
    g = zeros(1, 3);
    isOn = false;
end

lin_acc = zeros(1, 3);
accel_norm = sqrt(sum(racc .^ 2));
if ~isOn
    if accel_norm > 0.5
        g = racc / accel_norm;
        isOn = true;
    else
        started = false;
        return;
    end
end

% Round 1 (Nov 19 2026): never let a non-finite sample into the persistent g.
if ~all(isfinite(racc)) || ~all(isfinite(gyro_c))
    started = isOn;
    if isOn
        lin_acc = zeros(1, 3);
    end
    return;
end

pull = dt / TIME_CONSTANT_S;
% 1. rotate g with the gyro
c = [g(2) * gyro_c(3) - g(3) * gyro_c(2), ...
     g(3) * gyro_c(1) - g(1) * gyro_c(3), ...
     g(1) * gyro_c(2) - g(2) * gyro_c(1)];
g = g + c * dt;
% 2. pull toward the measured accel direction only when the foot is not accelerating much
if accel_norm > 0 && abs(accel_norm - 1.0) < MAX_DEVIATION_G
    g = g + pull * (racc / accel_norm - g);
end
g = g / sqrt(sum(g .^ 2));
if ~all(isfinite(g))                % belt and braces: restart from the next good sample
    g = zeros(1, 3);  isOn = false;  started = false;
    return;
end
% 3. remove 1 g of gravity along g
lin_acc = racc - g;
started = true;
end
