function [cmd_swing, swing_gain, swing_flag] = swing_gain_zero(cmd, p_all, heel, fade_ms)
%SWING_GAIN_ZERO  0 Nm assistance in swing with a fade-out at toe-off (run 16g, Andy Nov 30 4:28 PM: "we need to
%   update the assistance so it provide absolutely 0 during swing. so we command 0 torque during swing, but with
%   a fade out"; decision card: variant A, "0 Nm, slack floor off in swing"; study round1\swing16h). 1 ms.
%   cmd       final torque command after the Assist Ramp and the standstill fade (MATLAB Function7 [Torque_Command])
%   p_all     the 8 insole cells, 12 Hz (as on the 5431 bus)
%   heel      Heel_Strike (Heel Strike 4477, 1 ms pulse)
%   fade_ms   5436 index 11: -1 = off (gain 1, flag 0: exactly the command as before); 0 = hard cut; 1..300 ms
%   Toe-off (detector iv of the study): pSum12 = max(p[2 7]) + 1.5*max(p[1 3 4 5 6 8]) drops below 15 % of the
%   previous stride's peak pSum12, only once >= 30 % of the previous stride (heel strike to heel strike, clamped
%   0.8..2.0 s) has passed and < 2.5 s after the heel strike. swing_flag = 1 from toe-off to the next heel strike.
%   swing_gain = 1 -> 0 linearly over fade_ms after toe-off, 0 until the heel strike, 1 again AT the heel strike
%   (no fade-in: the command is ~0 there). cmd_swing = cmd * swing_gain. The PI integrator is not touched.
%#codegen
persistent prevPk curPk prevT since flag tFlag hPrev started
if isempty(prevPk)
    prevPk = 0; curPk = 0; prevT = 1.2; since = 0; flag = false; tFlag = 0; hPrev = false; started = false;
end
p = double(p_all(:)');
ps = max(p([2 7])) + 1.5 * max(p([1 3 4 5 6 8]));
h = double(heel) > 0.5;
if h && ~hPrev                                   % heel strike: close the stride, clear swing, gain 1 at once
    if started
        prevPk = curPk;
        prevT = min(2.0, max(0.8, since / 1000));
    end
    started = true;  curPk = 0;  since = 0;  flag = false;  tFlag = 0;
else
    since = since + 1;
end
hPrev = h;
if isfinite(ps), curPk = max(curPk, ps); end
f = double(fade_ms);
if f < 0 || ~isfinite(f)                         % -1 = off: the command passes through unchanged
    swing_gain = 1;  swing_flag = 0;  cmd_swing = cmd;
    flag = false;  tFlag = 0;
    return
end
if ~flag && started && prevPk > 0 && since >= floor(0.30 * prevT * 1000) && since < 2500 && ps < 0.15 * prevPk
    flag = true;  tFlag = 0;                     % toe-off
elseif flag
    tFlag = tFlag + 1;
end
if flag
    if f <= 0
        swing_gain = 0;
    else
        swing_gain = max(0, 1 - tFlag / f);
    end
else
    swing_gain = 1;
end
swing_flag = double(flag);
cmd_swing = cmd * swing_gain;
end
