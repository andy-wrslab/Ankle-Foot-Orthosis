function [cmd_out, fb, slack, jam, n_slack, n_slack_stride, tau45] = torque_guard_swing(cmd, tau12, tau_raw, i_act, ...
    drive_en, motor, heel, floor_on, slack_thr, slack_ms, floor_nm, cut_on, jam_apnm, jam_ms, fb_sel, swing_flag)
%TORQUE_GUARD_SWING  torque_guard.m (run 16) + swing_flag (run 16g, Andy Nov 30, variant A "0 Nm, slack floor off
%   in swing"): while swing_flag = 1 the slack floor does not act and new slack events are not counted (the
%   slack flag itself still shows). swing_flag = 0 always (5436 swing_fade_ms = -1) = torque_guard.m exactly.
%TORQUE_GUARD  Slack floor, jam cut and PI feedback select (run 16, Andy Nov 23; T05 trial:
%   6-9 Hz ringing, -2.7 Nm slack at each swing transition, cable off the pulley, jam at the
%   -40 A limit, 13.7 Nm release spike). Called every 1 ms.
%   cmd      torque command after the safety check (N*m)      tau12  actual torque, 12 Hz path (N*m)
%   tau_raw  unfiltered actual torque (N*m)                   i_act  actual motor current (A)
%   drive_en 1 = drive enabled                                motor  Motor command (START_STOP)
%   heel     heel strike (rising edge = new stride)
%   Settings (from the 5436 gate): floor_on, slack_thr (N*m, < 0), slack_ms, floor_nm, cut_on,
%   jam_apnm (A per N*m), jam_ms, fb_sel (0 = 12 Hz feedback as before, 1 = 45 Hz).
%   The detectors use the torque the PI sees (fb).
%   Slack: drive enabled and fb < slack_thr for more than slack_ms -> slack = 1 until fb > 0 (or
%     the drive is disabled); each new slack event counts once. With floor_on the command is
%     max(cmd, floor_nm) while slack = 1.
%   Jam: drive enabled and |i_act| / max(|fb|, 1 N*m) > jam_apnm for more than jam_ms -> jam = 1,
%     LATCHED until Motor OFF -> ON. With cut_on the command is 0 while jam = 1 (overrides the floor).
%   n_slack = slack events since app start; n_slack_stride = events in the last completed stride.
%   tau45 = tau_raw through a 2nd-order Butterworth, 45 Hz at 1 kHz (always computed, logged).
%#codegen
persistent z1 z2 tS slackOn tJ jamOn motorPrev heelPrev nTot nCur nLast
if isempty(z1)
    z1 = 0; z2 = 0; tS = 0; slackOn = false; tJ = 0; jamOn = false;
    motorPrev = 0; heelPrev = 0; nTot = 0; nCur = 0; nLast = 0;
end
% 45 Hz low-pass (transposed direct form II)
b0 = 0.01658193166930305; b1 = 0.0331638633386061; b2 = 0.01658193166930305;
a1 = -1.604130179275962;  a2 = 0.6704579059531742;
x = double(tau_raw);
if ~isfinite(x), x = 0; end
tau45 = b0 * x + z1;
z1 = b1 * x - a1 * tau45 + z2;
z2 = b2 * x - a2 * tau45;

if double(fb_sel) == 1
    fb = tau45;
else
    fb = double(tau12);
end
en = double(drive_en) > 0.5;

% stride bookkeeping
h = double(heel) > 0.5;
if h && ~(heelPrev > 0.5)
    nLast = nCur; nCur = 0;
end
heelPrev = double(h);

% slack
if en && fb < double(slack_thr)
    tS = tS + 1;
else
    tS = 0;
end
if ~slackOn && tS > double(slack_ms)
    slackOn = true;
    if ~(double(swing_flag) > 0.5)                  % run 16g: count slack events in stance only
        nTot = nTot + 1; nCur = nCur + 1;
    end
end
if slackOn && (fb > 0 || ~en)
    slackOn = false;
end

% jam (latched until Motor OFF -> ON)
m = double(motor) > 0.5;
if m && ~(motorPrev > 0.5)
    jamOn = false; tJ = 0;
end
motorPrev = double(m);
ratio = abs(double(i_act)) / max(abs(fb), 1);
if en && ratio > double(jam_apnm)
    tJ = tJ + 1;
else
    tJ = 0;
end
if tJ > double(jam_ms)
    jamOn = true;
end

cmd_out = double(cmd);
if slackOn && double(floor_on) > 0.5 && ~(double(swing_flag) > 0.5)   % run 16g: no floor in swing
    cmd_out = max(cmd_out, double(floor_nm));
end
if jamOn && double(cut_on) > 0.5
    cmd_out = 0;
end
slack = double(slackOn);
jam = double(jamOn);
n_slack = nTot;
n_slack_stride = nLast;
end
