function [level_out, cap, ramping] = assist_ramp(latched, assist, motor, heel, ramp_step)
%ASSIST_RAMP  Assistance fade-in after Assist ON (run 16g, Andy Nov 24 4:00 PM: "a fade in for assistance
%   level ... only 1 or 0.5 per step when turning it on ... not during the test, but only when turning the
%   assistance on. off should still be immediate off"; 4:04 PM: the fade-in is done "when it meet the
%   assistance, not the initial one it read when assistance is turned on").
%   Called every 1 ms between the LATCHED assistance level (MATLAB Function2, latched at each heel strike in
%   every mode; its NEW value arrives on the same tick as the strike) and Product1. Nothing feeds the capped
%   value back: RL-AAN / the latch keep updating on their own.
%   latched   assistance level in use (%), as latched at heel strike (live)
%   assist    Assistance_Signal (5431 cmd_assist)       motor  START_STOP (5431 cmd_motor)
%   heel      Heel_Strike (1 ms pulse)                  ramp_step  % per strike (5435 index 14), 0 = no ramp
%   level_out level to apply; cap = ramp ceiling (%); ramping = 1 while the ramp is active
%   on = assist && motor. While not on: cap = 0, re-armed (ramping = ramp_step > 0), level_out = latched
%   (the torque is already 0 through the Assistance_Signal gate in MATLAB Function7: OFF stays immediate).
%   While on and ramping, at each heel-strike rising edge cap += ramp_step and the ramp is done if cap >= the
%   LIVE latched level (including 0: Andy Nov 24 card, level 0 counts as met). While ramping level_out =
%   min(latched, cap); after that level_out = latched (later level / K changes apply at once). Only Assist OFF or Motor OFF re-arms it (NOT the
%   standing-still fade, a stall or a jam cut: none of them is an input here). ramp_step <= 0: no ramp (16f).
%#codegen
CAP_MAX = 10;                % assistance levels are 0..10 %
persistent c r hPrev
if isempty(c)
    c = 0; r = false; hPrev = false;
end
step = double(ramp_step);
on = double(assist) > 0.5 && double(motor) > 0.5;
h = double(heel) > 0.5;
rise = h && ~hPrev;
hPrev = h;
L = double(latched);
if ~on
    c = 0;
    r = step > 0;
    level_out = L;
else
    if step <= 0
        r = false;
    end
    if r && rise
        c = min(c + step, CAP_MAX);
        if c >= L
            r = false;                       % done at this strike: cap met the live level (0 included)
        end
    end
    if r
        level_out = min(L, c);
    else
        level_out = L;
    end
end
cap = c;
ramping = double(r);
end
