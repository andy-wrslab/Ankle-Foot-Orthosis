function [side, weight, bif_mass, mode, fixk, gyro_req, seq] = settings_gate_5434(pkt, n_bytes, side0, weight0, mass0, mode0, k0, gyro0)
%SETTINGS_GATE_5434  Settings packet from the OMEN page on UDP 5434 (run 14, Andy Nov 23:
%   "everything based on UDP, except for file log saving").
%   Packet '<8f' (32 bytes, little-endian float32):
%     1 magic 4134, 2 version 1, 3 seq, 4 side (-1 keep / 0 left / 1 right),
%     5 body_mass_kg (20-200; drives weight AND BIF_mass_kg), 6 assist_mode (1 RL / 3 fixed K),
%     7 fixed_k_pct (0-10), 8 gyro_cal_request (counter; a change re-runs the 5 s gyro bias).
%   A packet counts only when n_bytes == 32, magic and version match. Each field is taken
%   only if valid; otherwise that field keeps its last value. Values are HELD FOREVER
%   (no timeout, Andy: the device keeps its settings through a link stall).
%   Until a field has had a valid value, it follows its init input (the old constants
%   'Left 0/Right 1', weight, BIF_mass_kg, Constant4, Constant10, Gyro_Cal_Request), so
%   setparam on those still works before the first packet.
%   seq = last accepted packet's seq (0 = none yet).
%#codegen
persistent s_side s_mass s_mode s_k s_gyro s_seq hSide hMass hMode hK hGyro
if isempty(s_side)
    s_side = -1; s_mass = 0; s_mode = 3; s_k = 0; s_gyro = 0; s_seq = 0;
    hSide = false; hMass = false; hMode = false; hK = false; hGyro = false;
end
if double(n_bytes) == 32 && numel(pkt) >= 8
    p = double(pkt(:)');
    if p(1) == 4134 && p(2) == 1
        if isfinite(p(3)), s_seq = p(3); end
        if p(4) == 0 || p(4) == 1, s_side = p(4); hSide = true; end
        if isfinite(p(5)) && p(5) >= 20 && p(5) <= 200, s_mass = p(5); hMass = true; end
        if p(6) == 1 || p(6) == 3, s_mode = p(6); hMode = true; end
        if isfinite(p(7)) && p(7) >= 0 && p(7) <= 10, s_k = p(7); hK = true; end
        if isfinite(p(8)), s_gyro = p(8); hGyro = true; end
    end
end
side = pick(hSide, s_side, side0);
weight = pick(hMass, s_mass, weight0);
bif_mass = pick(hMass, s_mass, mass0);
mode = pick(hMode, s_mode, mode0);
fixk = pick(hK, s_k, k0);
gyro_req = pick(hGyro, s_gyro, gyro0);
seq = s_seq;
end

function y = pick(have, v, v0)
if have, y = v; else, y = double(v0); end
end
