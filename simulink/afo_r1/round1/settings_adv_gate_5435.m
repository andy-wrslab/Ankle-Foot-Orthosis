function [sv_min, sv_max, step_up, step_dn, win_up, win_dn, a_thr, min_cyc, kp, ki, p_thr, fade_ms, ramp_step, seq] = ...
    settings_adv_gate_5435(pkt, n_bytes, sv_min0, sv_max0, step_up0, step_dn0, win_up0, win_dn0, ...
    a_thr0, min_cyc0, kp0, ki0, p_thr0, fade_ms0, ramp_step0)
%SETTINGS_ADV_GATE_5435  Advanced settings from the OMEN page on UDP 5435 (run 15, Andy Nov 23:
%   "isn't these from UDP as well", after "everything based on UDP, except for file log saving").
%   Packet '<16f' (64 bytes, little-endian float32), 1-based here (JSON index = this - 1):
%     1 magic 4135, 2 version 1, 3 seq,
%     4 SV_Target_min (m/s, 0.2-2.0)     5 SV_Target_max (m/s, 0.2-2.0)   [min < max, else both kept]
%     6 target step up (m/s, 0-0.5)      7 target step down (m/s, 0-0.5)
%     8 step-up window (strides, whole 1-60)   9 step-down window (strides, whole 1-60)
%    10 high-assist level (0-10)         11 high-assist strides (whole 0-200)
%    12 torque P gain (0.05-3)           13 torque I gain (0-5)
%    14 standing-still cutoff threshold_pressure (raw pSum counts, 0-5000; 0 = cutoff off, as in the original AFO model, Andy Nov 23)
%    15 assist_ramp_step (%/strike, 0-10; 0 = no ramp; assistance fade-in after Assist ON; run 16g, Andy Nov 24).
%       Was 'reserved (spring echo, ignored)' before run 16g: a page that still sends 0 here turns the ramp OFF.
%    16 standing-still fade time fade_ms (ms, 0-1000; 0 = hard cut as before; run 16, Andy Nov 23)
%   A packet counts only when n_bytes == 64, magic and version match. Each field is taken
%   only if valid; otherwise that field keeps its value in use. Values are HELD FOREVER
%   (no timeout). Until a field has had a valid value it follows its init input (the old
%   root constants, so setparam on them still works before the first packet).
%   seq = last accepted packet's seq (0 = none yet).
%#codegen
persistent s h sq
if isempty(s)
    s = zeros(1, 13); h = false(1, 13); sq = 0;
end
init = double([sv_min0, sv_max0, step_up0, step_dn0, win_up0, win_dn0, a_thr0, min_cyc0, kp0, ki0, p_thr0, fade_ms0, ramp_step0]);
cur = init;
for i = 1:13
    if h(i), cur(i) = s(i); end
end
if double(n_bytes) == 64 && numel(pkt) >= 16
    p = double(pkt(:)');
    if p(1) == 4135 && p(2) == 1
        if isfinite(p(3)), sq = p(3); end
        v = [p(4:14), p(16), p(15)];     % run 16g: p(15) = assist_ramp_step (was reserved), p(16) = fade_ms
        ok = false(1, 13);
        ok(1)  = inr(v(1), 0.2, 2.0);
        ok(2)  = inr(v(2), 0.2, 2.0);
        ok(3)  = inr(v(3), 0, 0.5);
        ok(4)  = inr(v(4), 0, 0.5);
        ok(5)  = inr(v(5), 1, 60) && v(5) == round(v(5));
        ok(6)  = inr(v(6), 1, 60) && v(6) == round(v(6));
        ok(7)  = inr(v(7), 0, 10);
        ok(8)  = inr(v(8), 0, 200) && v(8) == round(v(8));
        ok(9)  = inr(v(9), 0.05, 3);
        ok(10) = inr(v(10), 0, 5);
        ok(11) = inr(v(11), 0, 5000);
        ok(12) = inr(v(12), 0, 1000);
        ok(13) = inr(v(13), 0, 10);
        newMin = cur(1);  if ok(1), newMin = v(1); end
        newMax = cur(2);  if ok(2), newMax = v(2); end
        if ~(newMin < newMax), ok(1) = false; ok(2) = false; end
        for i = 1:13
            if ok(i), s(i) = v(i); h(i) = true; end
        end
    end
end
out = init;
for i = 1:13
    if h(i), out(i) = s(i); end
end
sv_min = out(1); sv_max = out(2); step_up = out(3); step_dn = out(4);
win_up = out(5); win_dn = out(6); a_thr = out(7); min_cyc = out(8);
kp = out(9); ki = out(10); p_thr = out(11); fade_ms = out(12); ramp_step = out(13); seq = sq;
end

function t = inr(x, lo, hi)
t = isfinite(x) && x >= lo && x <= hi;
end
