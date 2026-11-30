function x = rt_features(p_all, IMU_all, sv, cal_trigger, cal_window_s, bias_end_s)
%RT_FEATURES  GPR model inputs, built every 1 ms inside the pack_data block.
%   p_all        1x8 FSR p0..p7 (Sensor Readings, after its 12 Hz filter)
%   IMU_all      1x12 [ax ay az yaw pitch roll wx wy wz r_ax r_ay r_az] from the Teensy
%   sv           stride velocity (m/s), Goto tag SV
%   cal_trigger  Pressure_Calibration_Trigger (the same button as the Heel_Strike calibration)
%   cal_window_s FSR calibration window after the trigger's rising edge (30 s)
%   bias_end_s   gyro bias = mean gyro over the 5 s before this app time (10 s): stand still
%   x            1x(D+1): the D model features, then a valid flag (1 = inputs usable)
%
% FSR scaling: from the training file until the first calibration; after a
% trigger, each sensor's own min and max over cal_window_s, then frozen (D2).
%#codegen

DT = 0.001;                         % this block runs in the 1 ms task
BIAS_LEN_S = 5;
STALE_MS = 20;                      % IMU updates every 4 ms; 20 ms unchanged = dropout
P = coder.load('rt_gpr_params.mat', 'fsr_min', 'fsr_max');

persistent t prevTrig calActive calStart pmin pmax fmin fmax biasSum biasN bias prevImu sameCount lastGood
if isempty(t)
    t = 0;  prevTrig = false;  calActive = false;  calStart = 0;
    pmin = zeros(1, 8);  pmax = zeros(1, 8);
    fmin = P.fsr_min;  fmax = P.fsr_max;
    biasSum = zeros(1, 3);  biasN = 0;  bias = zeros(1, 3);
    prevImu = zeros(1, 6);  sameCount = 0;  lastGood = zeros(1, 6);
end
t = t + DT;
p = reshape(double(p_all(1:8)), 1, 8);
p(~isfinite(p)) = 0;                  % Round 1: a NaN FSR must not reach the persistent buffers
imu = reshape(double(IMU_all(1:12)), 1, 12);
raw6 = [imu(7:9), imu(10:12)];          % wx wy wz r_ax r_ay r_az

% --- corrupt-sample gate: offline interpolates over these; live holds the last good value
% Round 1 (Nov 19 2026): NaN/Inf fail every '>' test, so check isfinite first.
if ~all(isfinite(raw6)) || sqrt(sum(raw6(4:6) .^ 2)) > 16 || sqrt(sum(raw6(1:3) .^ 2)) > 35
    raw6 = lastGood;
else
    lastGood = raw6;
end
gyro = raw6(1:3);
racc = raw6(4:6);

% --- FSR calibration on the trigger's rising edge (same logic as SV Estimator/pressure calibration)
trig = cal_trigger(1) ~= 0;
if trig && ~prevTrig
    calActive = true;  calStart = t;  pmin = p;  pmax = p;
end
prevTrig = trig;
if calActive
    if t - calStart <= cal_window_s
        pmin = min(pmin, p);  pmax = max(pmax, p);
    else
        calActive = false;
        ok = (pmax - pmin) > 1;     % a sensor that never moved keeps its training scaling
        fmin(ok) = pmin(ok);  fmax(ok) = pmax(ok);
    end
end

% --- gyro bias while standing still (D3), then frozen
if t < bias_end_s && t >= bias_end_s - BIAS_LEN_S && any(gyro ~= 0)
    biasSum = biasSum + gyro;  biasN = biasN + 1;
elseif t >= bias_end_s && biasN > 0
    bias = biasSum / biasN;
end
gyro_c = gyro - bias;

% --- IMU dropout check (the raw values, before the gate, must keep changing)
rawNow = [imu(7:9), imu(10:12)];
if isequal(rawNow, prevImu)
    sameCount = sameCount + 1;
else
    sameCount = 0;
end
prevImu = rawNow;

% --- shoe-frame, gravity-removed accel (port of tools/imu_linear_accel.py).
% Before bias_end_s the gyro has no bias removed yet; the gravity pull (1 s)
% clears that within a few seconds, long before anyone walks.
[lin_acc, imu_started] = rt_imu_linear_accel(racc, gyro_c, DT);

[xf, ready] = rt_feature_core(p, [lin_acc, gyro_c], double(sv), fmin, fmax);

% No SV range check (Andy, 2026-10-23): SV only comes up after the Heel_Strike
% calibration, and the estimate should not wait for it.
valid = ready && imu_started && sameCount < STALE_MS && t >= bias_end_s;
x = [xf, double(valid)];
end
