function [floor_on, slack_thr, slack_ms, floor_nm, cut_on, jam_apnm, jam_ms, fb_sel, seq] = ...
    settings_guard_gate_5436(pkt, n_bytes, floor_on0, slack_thr0, slack_ms0, floor_nm0, cut_on0, jam_apnm0, jam_ms0, fb_sel0)
%SETTINGS_GUARD_GATE_5436  Torque-guard settings from the OMEN page on UDP 5436 (run 16, Andy Nov 23).
%   Packet '<12f' (48 bytes, little-endian float32), 1-based here (JSON index = this - 1):
%     1 magic 4136, 2 version 1, 3 seq,
%     4 slack_floor_on (0/1)          5 slack_thr_nm (-5 .. -0.05)     6 slack_ms (whole 1-500)
%     7 slack_floor_nm (0-3)          8 jam_cut_on (0/1)               9 jam_apnm (1-50 A per N*m)
%    10 jam_ms (whole 10-2000)       11 fb_filter (0 = 12 Hz as before, 1 = 45 Hz)   12 reserved
%   A packet counts only when n_bytes == 48, magic and version match. Each field is taken only
%   if valid; otherwise it keeps its value in use. HELD FOREVER (no timeout). Until a field has
%   had a valid value it follows its init input (constants, setparam works before the first packet).
%   seq = last accepted packet's seq (0 = none yet).
%#codegen
persistent s h sq
if isempty(s)
    s = zeros(1, 8); h = false(1, 8); sq = 0;
end
init = double([floor_on0, slack_thr0, slack_ms0, floor_nm0, cut_on0, jam_apnm0, jam_ms0, fb_sel0]);
if double(n_bytes) == 48 && numel(pkt) >= 12
    p = double(pkt(:)');
    if p(1) == 4136 && p(2) == 1
        if isfinite(p(3)), sq = p(3); end
        v = p(4:11);
        ok = false(1, 8);
        ok(1) = v(1) == 0 || v(1) == 1;
        ok(2) = inr(v(2), -5, -0.05);
        ok(3) = inr(v(3), 1, 500) && v(3) == round(v(3));
        ok(4) = inr(v(4), 0, 3);
        ok(5) = v(5) == 0 || v(5) == 1;
        ok(6) = inr(v(6), 1, 50);
        ok(7) = inr(v(7), 10, 2000) && v(7) == round(v(7));
        ok(8) = v(8) == 0 || v(8) == 1;
        for i = 1:8
            if ok(i), s(i) = v(i); h(i) = true; end
        end
    end
end
out = init;
for i = 1:8
    if h(i), out(i) = s(i); end
end
floor_on = out(1); slack_thr = out(2); slack_ms = out(3); floor_nm = out(4);
cut_on = out(5); jam_apnm = out(6); jam_ms = out(7); fb_sel = out(8); seq = sq;
end

function t = inr(x, lo, hi)
t = isfinite(x) && x >= lo && x <= hi;
end
