function [imu_out, imu_ok, bad_count] = imu_check(imu_in)
%IMU_CHECK  One 1 kHz step of the IMU sanity check (Round 1, Nov 19 2026).
%   Sits right after Sensor Readings, before the Goto 'IMU_all', so the SV
%   Estimator, pack_data (GPR features) and the future Bi-LSTM all get the
%   checked IMU. The raw IMU is still logged/sent on the bus as before.
%
%   imu_in    1x12 [ax ay az yaw pitch roll wx wy wz r_ax r_ay r_az] from the Teensy
%             (linear accel g, Euler rad, gyro rad/s, raw accel g incl. gravity)
%   imu_out   1x12 last good sample (held while the input is bad or frozen)
%   imu_ok    1 when the current sample is good AND the IMU has been good for
%             RECOVER_S; 0 otherwise (bad value, frozen stream, startup)
%   bad_count number of rejected samples since the app started (mod 2^24,
%             so it stays exact as a single on the bus)
%
%   A sample is bad if any value is NaN/Inf, |gyro| > 35 rad/s (2000 dps
%   range = 34.9), |raw accel| > 16 g or < 0.2 g (all-zero = not streaming),
%   |linear accel| > 16 g, or |Euler| > 7 rad. It is "frozen" if the gyro and
%   raw accel have not changed for STALE_S (the YEI updates every ~4 ms).
%   Note: a byte-slipped packet can still look sane; the Teensy fix
%   (branch imu-resync-20261119) is what removes those at the source.
%#codegen

TS        = 0.001;   % model base rate [s]
STALE_S   = 0.020;   % unchanged this long = frozen stream
RECOVER_S = 0.020;   % good this long before imu_ok returns
GYRO_MAX  = 35;      % rad/s
RACC_MAX  = 16;      % g
RACC_MIN  = 0.2;     % g
LIN_MAX   = 16;      % g
ANG_MAX   = 7;       % rad

persistent last prevRaw staleT goodT badTotal
if isempty(last)
    last = zeros(1, 12);
    prevRaw = zeros(1, 6);
    staleT = 0;
    goodT = 0;
    badTotal = 0;
end

x = reshape(double(imu_in(1:12)), 1, 12);
raw = x(7:12);

sane = all(isfinite(x));
if sane
    racc = sqrt(sum(x(10:12) .^ 2));
    sane = sqrt(sum(x(7:9) .^ 2)) <= GYRO_MAX && racc <= RACC_MAX && racc >= RACC_MIN ...
        && sqrt(sum(x(1:3) .^ 2)) <= LIN_MAX && all(abs(x(4:6)) <= ANG_MAX);
end

if sane
    if isequal(raw, prevRaw)
        staleT = staleT + TS;
    else
        staleT = 0;
        prevRaw = raw;
    end
end

fresh = sane && staleT < STALE_S;
if fresh
    last = x;
    goodT = goodT + TS;
else
    goodT = 0;
    badTotal = mod(badTotal + 1, 16777216);
end

imu_out = last;
imu_ok = double(fresh && goodT >= RECOVER_S);
bad_count = badTotal;
end
