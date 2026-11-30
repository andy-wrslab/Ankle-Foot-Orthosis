function make_afo_r1(sideOverride)
%MAKE_AFO_R1  Build AFO_r1.slx = AFO.slx + the Round 1 safety fixes (Nov 19 2026).
%   cd C:\Users\Andy\Desktop\AFO\round1
%   make_afo_r1            % side constant built as -1 (unset), Andy Nov 19
%   make_afo_r1([])        % keep AFO.slx's side value instead
%
% AFO.slx is NOT changed. The copy AFO_r1.slx (next to it) gets:
%   1. Drive enable logic (STO power-up lockout): the "Motor Initliazation"
%      Stateflow chart is replaced by a MATLAB Function calling
%      drive_enable_logic.m (same input = Stateword after Switch4, same output =
%      Controlword), plus Goto tags Drive_Enabled and Drive_State.
%   2. PI windup (gains unchanged): Controller gets a 6th input drive_enabled.
%      - PID reset becomes LEVEL: reset while the drive is not enabled, and
%        still on a Motor button change or an I-gain change (as before).
%      - Target Velocity forced to 0 while the drive is not enabled.
%      - int32 conversion saturates instead of wrapping.
%   3. IMU check: imu_check.m between Sensor Readings (IMU out, Goto13 now tag
%      IMU_raw) and a new Goto 'IMU_all', in its own small area, so the SV
%      Estimator and the Bi-LSTM get finite, held values.
%      Goto tags IMU_OK and IMU_Bad_Count. The raw IMU on the bus/log is unchanged.
%      This folder's rt_features/rt_feature_core/rt_imu_linear_accel copies
%      (isfinite guards) shadow the rt_gpr ones via the model InitFcn.
%   4. Logging on: Controlword, drive_enabled, drive state, imu_ok, PI output.
%   5. Console UDP: small packet to 192.168.7.15:5433 every 10 ms, model time
%      + the 17 values in console_udp_layout.m (also console_udp_layout.json),
%      in its own area; one Rate Transition per source rate (settings, 5430
%      commands at 100 ms, IMU check at 1 ms), not one per value (Andy Nov 19).
%      Main bus 5431 and 5432 are NOT changed (Andy Nov 19).
%   6. GPR removed (Andy Nov 19); the small BIF Bi-LSTM (AFO\rt_bif_1k since run 16e) drives
%      estimated_ankle_moment instead, in the same 'Ankle Moment Estimator' area.
%      Needs rt_bif_1k\rt_bif_params_h32.mat. Run 16e (Andy Nov 24 "is the 1kHz ready? if so,
%      add it to the build"): moment at 1 kHz (physics every 1 ms + net corrections held 10 ms). Not for the Speedgoat until the Speedgoat
%      timing of the real estimator is in.
%   6c. Met 3 out of the heel group (run 13).
%   7. Settings over UDP 5434 (run 14, Andy Nov 23: "everything based on UDP, except
%      for file log saving"): side, body mass, assist mode, fixed K and the gyro-cal
%      counter come from a '<8f' packet through settings_gate_5434.m, held forever.
%      settings_udp_layout.json is written next to console_udp_layout.json.
%   8. Advanced settings over UDP 5435 (run 15, Andy Nov 23: "isn't these from UDP as
%      well"): the 11 Advanced constants (speed target min/max/steps/windows, high-assist
%      level/strides, torque P/I, standing-still cutoff) come from a '<16f' packet through
%      settings_adv_gate_5435.m, held forever; 5433 echoes them + seq + spring stiffness
%      (read-only). settings_adv_udp_layout.json is written next to the other layouts.
%   9. Torque guard (run 16, Andy Nov 23, after the T05 slack/jam/spike trial): torque_guard.m
%      between the safety check and the PI: slack floor, jam cut (latched until Motor
%      OFF->ON), PI feedback 12 Hz (default, as before) or 45 Hz. Settings over UDP 5436
%      ('<12f', settings_guard_gate_5436.m, held); flags, counts and settings echoed on 5433.
%   8d. Run 16f (Andy Nov 24, after 16c stopped on a 1 ms overload with ~4300 false heel strikes):
%      heel strike with hysteresis + 600 ms refractory; calibration rejected if its range < 100;
%      Overload Options (max 20 overloads, TET logged) at 1 ms and 10 ms; the Winter test path,
%      the unused 5430 receiver and the SV median buffer (circBuffer1) removed.
%
% Layout (Andy Nov 19 'make sure the layout is clean'): every new block is placed
% at a fixed spot with straight or single-bend lines; nothing overlaps. The side
% constant moved into the Motor Initialization area (same block, same name/path).
% Logged signals use a custom logging name (same names as run 9) and no line
% label, so no signal text runs into the next block.
%
% No PI output limit (Andy Nov 19: not added). PID LimitOutput/anti-windup
% stay as in AFO.slx; windup is handled by the level reset while disabled.
%
% Blocks are found by SID and checked by name, so the script stops if AFO.slx
% has changed since Nov 19. Run in desktop MATLAB only; it does not touch the
% Speedgoat.

arguments
    sideOverride double = -1     % Andy Nov 19: build with side UNSET (-1) so the drive stays off until it is set; [] keeps AFO.slx's value
end

here = fileparts(mfilename('fullpath'));
afo  = fileparts(here);
srcMdl = 'AFO';
mdl = 'AFO_r1';                    % short: EtherCAT needs 'xpcEtherCAT_<model>' <= 63 chars
src = fullfile(afo, [srcMdl '.slx']);
dst = fullfile(afo, [mdl '.slx']);
if isfile(dst)
    error('make_afo_r1:exists', '%s already exists. Rename or move it, then run again.', dst);
end
if bdIsLoaded(mdl)
    error('make_afo_r1:loaded', '%s is open. Close it (bdclose(''%s'')) and run again.', mdl, mdl);
end
copyfile(src, dst);
load_system(dst);
cleanup = onCleanup(@() fprintf('Done with %s (left open if no error).\n', mdl)); %#ok<NASGU>

blk = @(sid, name) checkedBlock(mdl, sid, name);
chartOld = blk('2607', 'Motor Initliazation');
sw4      = blk('2359', 'Switch4');
ecatInit = blk('1953', 'EtherCAT Initialization');
ctrl     = blk('2231', 'Controller');
add1     = blk('2238', 'Add1');
pid      = blk('2246', 'PID Controller');
gain1    = blk('2602', 'Gain1');
dtc1     = blk('2239', 'Data Type Conversion1');
sensors  = blk('2258', 'Sensor Readings');
gotoImu  = blk('4222', 'Goto13');
mInport  = blk('2235', 'Motor Switch');

% ---------------------------------------------------------------- 1. enable logic
pos = get_param(chartOld, 'Position');
oldPh = get_param(chartOld, 'PortHandles');
inLine  = get_param(oldPh.Inport(1), 'Line');
outLine = get_param(oldPh.Outport(1), 'Line');
assert(inLine > 0 && outLine > 0, 'make_afo_r1:lines', 'Motor Initliazation is not wired as expected.');
srcPort = get_param(inLine, 'SrcPortHandle');
dstPorts = get_param(outLine, 'DstPortHandle');
delete_line(inLine);
delete_line(outLine);
delete_block(chartOld);

del = [mdl '/Drive Enable Logic'];
% layout (Andy Nov 19 'make sure the layout is clean'): where the chart was, sized
% so Stateword lines up with Switch4's output and Controlword with EtherCAT's input
s4 = get_param(sw4, 'Position');
q = get_param(getfield(get_param(sw4, 'PortHandles'), 'Outport'), 'Position'); %#ok<GFLD>
dpos = [s4(3) + 20, q(2) - 21, s4(3) + 130, q(2) + 63];   % 2 in at 1/4, 3/4; 3 out at 1/6, 1/2, 5/6
add_block('simulink/User-Defined Functions/MATLAB Function', del, 'Position', dpos);
setScript(del, strjoin({ ...
    'function [Controlword, drive_enabled, state_code] = fcn(Stateword, side)', ...
    '% CiA-402 enable / fault-reset sequencer (round1/drive_enable_logic.m).', ...
    '% Stateword = drive statusword, or 999 when Motor is OFF / stall latched (Switch4).', ...
    '% side = ''Left 0/Right 1'' constant. Any other value counts as Motor OFF, so the', ...
    '% drive cannot be enabled until the side is set (wrong side = inverted feedback).', ...
    '% drive_enabled = 1 only in Operation Enabled after a fresh Motor OFF->ON.', ...
    '% state_code: 0 idle, 1 waiting, 2 fault reset, 3 enabling, 4 ENABLED,', ...
    '%             5 fault/STO after reset, 6 dropped while running, 7 enable timeout.', ...
    'sw = double(Stateword);', ...
    'if ~(double(side) == 0 || double(side) == 1), sw = 999; end', ...
    '[Controlword, drive_enabled, state_code] = drive_enable_logic(sw);'}, newline));
nph = get_param(del, 'PortHandles');
wire(mdl, srcPort, nph.Inport(1));
% EtherCAT Initialization (+ its Stateword Goto and display) moved up so Controlword is straight
q = get_param(nph.Outport(1), 'Position');
ec = get_param(ecatInit, 'Position');
dy = q(2) - (ec(2) + ec(4)) / 2;
goto6 = blk('4526', 'Goto6');
moveBy({ecatInit, goto6, blk('1952', 'Display7')}, [0 dy]);
alignToSource(goto6);
rerouteBlock(ecatInit);
rerouteBlock(goto6);
for k = 1:numel(dstPorts)
    wire(mdl, nph.Outport(1), dstPorts(k), dpos(3) + 15);
end
% side: the 'Left 0/Right 1' constant moves into this area (bottom left) and feeds
% Goto TX_Side; Drive Enable Logic and Triggered Subsystem6 read it with From blocks
% (same signal, no long line across the areas).
sideC = blk('4944', 'Left 0/Right 1');
assert(strcmp(get_param(sideC, 'BlockType'), 'Constant'), 'make_afo_r1:side', 'Left 0/Right 1 is not a Constant.');
sideV = str2double(get_param(sideC, 'Value'));
if ~isequal(sideOverride, [])
    set_param(sideC, 'Value', num2str(sideOverride));
    sideV = sideOverride;
end
sidePh = get_param(sideC, 'PortHandles');
sl = get_param(sidePh.Outport(1), 'Line');
assert(sl > 0, 'make_afo_r1:side', 'Left 0/Right 1 is not wired.');
tsDst = get_param(sl, 'DstPortHandle');
delete_line(sl);
for k = 1:numel(tsDst)
    q = get_param(tsDst(k), 'Position');
    fr = [mdl '/From_TX_Side_' num2str(k)];
    add_block('simulink/Signal Routing/From', fr, 'GotoTag', 'TX_Side', 'ShowName', 'off', ...
        'Position', [q(1) - 80, q(2) - 8, q(1) - 10, q(2) + 8]);
    wire(mdl, getfield(get_param(fr, 'PortHandles'), 'Outport'), tsDst(k)); %#ok<GFLD>
end
mi = annotationBox(mdl, 'Motor Initialization');
set_param(sideC, 'Position', [mi(1) + 125, mi(4) - 36, mi(1) + 165, mi(4) - 16]);
gs = [mdl '/Goto_TX_Side'];
add_block('simulink/Signal Routing/Goto', gs, 'GotoTag', 'TX_Side', 'ShowName', 'off', ...
    'Position', [mi(1) + 195, mi(4) - 34, mi(1) + 275, mi(4) - 18]);
wire(mdl, sidePh.Outport(1), getfield(get_param(gs, 'PortHandles'), 'Inport')); %#ok<GFLD>
fr = [mdl '/From_TX_Side_enable'];
add_block('simulink/Signal Routing/From', fr, 'GotoTag', 'TX_Side', 'ShowName', 'off', ...
    'Position', [s4(1) - 10, dpos(4) + 12, s4(1) + 60, dpos(4) + 28]);
wire(mdl, getfield(get_param(fr, 'PortHandles'), 'Outport'), nph.Inport(2), dpos(1) - 12); %#ok<GFLD>
fprintf('Side constant (Left 0/Right 1) = %g\n', sideV);
if ~(sideV == 0 || sideV == 1)
    fprintf('  Not 0/1: the drive stays disabled until side is set to 0 or 1.\n');
end
% drive_enabled / state_code -> Gotos stacked under EtherCAT Initialization
gEn = [mdl '/Goto_Drive_Enabled'];  gSt = [mdl '/Goto_Drive_State'];
add_block('simulink/Signal Routing/Goto', gEn, 'GotoTag', 'Drive_Enabled', 'ShowName', 'off', ...
    'Position', [dpos(3) + 35, dpos(4) + 21, dpos(3) + 145, dpos(4) + 37]);
add_block('simulink/Signal Routing/Goto', gSt, 'GotoTag', 'Drive_State', 'ShowName', 'off', ...
    'Position', [dpos(3) + 35, dpos(4) + 49, dpos(3) + 145, dpos(4) + 65]);
wire(mdl, nph.Outport(2), getfield(get_param(gEn, 'PortHandles'), 'Inport'), dpos(3) + 22); %#ok<GFLD>
wire(mdl, nph.Outport(3), getfield(get_param(gSt, 'PortHandles'), 'Inport'), dpos(3) + 10); %#ok<GFLD>
% Motor Initialization area 64 down (free space: only Product2/Memory of Stall Check,
% which straddled the old border) so the two Gotos clear the border and EtherCAT's name
set_param(findAnnotation(mdl, 'Motor Initialization'), 'Position', mi + [0 0 0 64]);
logPort(nph.Outport(1), 'ControlWord');
logPort(nph.Outport(2), 'drive_enabled');
logPort(nph.Outport(3), 'drive_state');

% ---------------------------------------------------------------- 2. PI windup
% 2a. new Controller input 6 = drive_enabled, fed from Goto Drive_Enabled.
% Inside the Controller it goes to a local Goto 'drive_en' and is read with two
% From blocks (NOT gate, Target Velocity gate): straight lines, no long branches.
mpos = get_param(mInport, 'Position');
apos = get_param(add1, 'Position');
ny = apos(4) + 29;                               % row of the drive_enabled path, below Add1
inEn = [ctrl '/drive_enabled'];
add_block('simulink/Sources/In1', inEn, 'Port', '6', 'Position', [mpos(1), ny - 7, mpos(3), ny + 7]);
gIn = [ctrl '/Goto_drive_en'];
add_block('simulink/Signal Routing/Goto', gIn, 'GotoTag', 'drive_en', 'ShowName', 'off', ...
    'Position', [mpos(3) + 40, ny - 8, mpos(3) + 120, ny + 8]);
wire(ctrl, getfield(get_param(inEn, 'PortHandles'), 'Outport'), getfield(get_param(gIn, 'PortHandles'), 'Inport')); %#ok<GFLD>
fEn = [mdl '/From_Drive_Enabled'];
f12 = get_param(blk('4915', 'From12'), 'Position');
cph = get_param(ctrl, 'PortHandles');
q = get_param(cph.Inport(5), 'Position');
add_block('simulink/Signal Routing/From', fEn, 'GotoTag', 'Drive_Enabled', 'ShowName', 'off', ...
    'Position', [f12(1), q(2) + 20, f12(1) + 110, q(2) + 38]);
wire(mdl, getfield(get_param(fEn, 'PortHandles'), 'Outport'), cph.Inport(6)); %#ok<GFLD>
% the Controller's 6 sources (From/Constant) line up with its 6 inputs, one right
% edge for all (From blocks 140 wide, Constants keep their width)
srcBs = zeros(1, 6);  R = -inf;
for k = 1:6
    srcBs(k) = get_param(get_param(cph.Inport(k), 'Line'), 'SrcBlockHandle');
    p = get_param(srcBs(k), 'Position');  R = max(R, p(3));
end
for k = 1:6
    q = get_param(cph.Inport(k), 'Position');
    p = get_param(srcBs(k), 'Position');
    isC = strcmp(get_param(srcBs(k), 'BlockType'), 'Constant');
    w = p(3) - p(1);  if ~isC, w = 140; end
    hh = 10 + 2 * isC;
    set_param(srcBs(k), 'Position', round([R - w, q(2) - hh, R, q(2) + hh]));
    rerouteBlock(srcBs(k));
end

% 2b. PID reset: level, = (Motor change OR I change) OR NOT drive_enabled
pidPh = get_param(pid, 'PortHandles');
rstLine = get_param(pidPh.Inport(4), 'Line');
assert(rstLine > 0, 'make_afo_r1:pidreset', 'PID reset input is not wired.');
assert(get_param(rstLine, 'SrcPortHandle') == getfield(get_param(add1, 'PortHandles'), 'Outport'), ...
    'make_afo_r1:pidreset', 'PID reset is not driven by Add1 any more.');
delete_line(rstLine);
a1ph = get_param(add1, 'PortHandles');
q = get_param(a1ph.Outport(1), 'Position');  a1y = q(2);
notEn = [ctrl '/not_enabled'];
orRst = [ctrl '/reset_or'];
fN = [ctrl '/From_drive_en_not'];
add_block('simulink/Signal Routing/From', fN, 'GotoTag', 'drive_en', 'ShowName', 'off', ...
    'Position', [apos(1) - 95, ny - 8, apos(1) - 15, ny + 8]);
add_block('simulink/Logic and Bit Operations/Logical Operator', notEn, 'Operator', 'NOT', ...
    'Position', [apos(1), ny - 10, apos(1) + 25, ny + 10]);
H = 2 * (ny - a1y);                               % OR inputs at 1/4 and 3/4: Add1 row and NOT row
add_block('simulink/Logic and Bit Operations/Logical Operator', orRst, 'Operator', 'OR', ...
    'Inputs', '2', 'Position', [apos(3) + 45, round(a1y - H / 4), apos(3) + 65, round(a1y - H / 4) + round(H)]);
nph2 = get_param(notEn, 'PortHandles');
oph  = get_param(orRst, 'PortHandles');
wire(ctrl, a1ph.Outport(1), oph.Inport(1));
wire(ctrl, getfield(get_param(fN, 'PortHandles'), 'Outport'), nph2.Inport(1)); %#ok<GFLD>
wire(ctrl, nph2.Outport(1), oph.Inport(2));
wire(ctrl, oph.Outport(1), pidPh.Inport(4), apos(3) + 95);
set_param(pid, 'ExternalReset', 'level');

% 2c. no output limit (Andy Nov 19); just log the PI output
logPort(pidPh.Outport(1), 'PI_with_switch');

% 2d. Target Velocity = 0 while the drive is not enabled; saturate, don't wrap
g1ph = get_param(gain1, 'PortHandles');
tvLine = get_param(g1ph.Outport(1), 'Line');
assert(get_param(tvLine, 'DstPortHandle') == getfield(get_param(dtc1, 'PortHandles'), 'Inport'), ...
    'make_afo_r1:tv', 'Gain1 does not feed Data Type Conversion1 any more.');
delete_line(tvLine);
gpos = get_param(gain1, 'Position');
q = get_param(g1ph.Outport(1), 'Position');  gy = q(2);
tvSw = [ctrl '/tv_gate'];
zero = [ctrl '/tv_zero'];
fT = [ctrl '/From_drive_en_tv'];
% switch inputs at gy, gy + 40, gy + 80 (Gain1, drive_en, 0)
add_block('simulink/Signal Routing/Switch', tvSw, 'Criteria', 'u2 > Threshold', 'Threshold', '0.5', ...
    'Position', [gpos(3) + 40, gy - 20, gpos(3) + 90, gy + 100]);
add_block('simulink/Signal Routing/From', fT, 'GotoTag', 'drive_en', 'ShowName', 'off', ...
    'Position', [gpos(1) - 20, gy + 32, gpos(1) + 70, gy + 48]);
add_block('simulink/Sources/Constant', zero, 'Value', '0', 'Position', [gpos(1) + 10, gy + 65, gpos(1) + 60, gy + 95]);
sph = get_param(tvSw, 'PortHandles');
zph = get_param(zero, 'PortHandles');
dph = get_param(dtc1, 'PortHandles');
wire(ctrl, g1ph.Outport(1), sph.Inport(1));
wire(ctrl, getfield(get_param(fT, 'PortHandles'), 'Outport'), sph.Inport(2)); %#ok<GFLD>
wire(ctrl, zph.Outport(1), sph.Inport(3));
% int32 conversion + EtherCAT Target Velocity move down to the switch output row
q = get_param(sph.Outport(1), 'Position');
d1 = get_param(dtc1, 'Position');
pdo = [ctrl '/EtherCAT PDO Transmit - Target Torque'];
moveBy({dtc1, pdo}, [0, q(2) - (d1(2) + d1(4)) / 2]);
rerouteBlock(pdo);
wire(ctrl, sph.Outport(1), dph.Inport(1));
set_param(dtc1, 'SaturateOnIntegerOverflow', 'on');

% ---------------------------------------------------------------- 3. IMU check
% Sensor Readings out 4 keeps its Goto13 (now tag IMU_raw). The check runs in its
% own small area: From IMU_raw -> IMU Check -> Goto IMU_all (same tag the SV
% Estimator and the Bi-LSTM read), IMU_OK, IMU_Bad_Count.
sph2 = get_param(sensors, 'PortHandles');
imuLine = get_param(sph2.Outport(4), 'Line');
assert(imuLine > 0, 'make_afo_r1:imu', 'Sensor Readings out 4 (IMU_all) is not wired.');
imuDst = get_param(imuLine, 'DstPortHandle');
gph = get_param(gotoImu, 'PortHandles');
assert(isequal(imuDst, gph.Inport(1)) && strcmp(get_param(gotoImu, 'GotoTag'), 'IMU_all'), ...
    'make_afo_r1:imu', 'Sensor Readings out 4 does not feed Goto13 (IMU_all) only.');
set_param(gotoImu, 'GotoTag', 'IMU_raw');
iBox = [-4470, 410, -4010, 560];                   % free space below the SV target logic
addArea(mdl, 'IMU Check (round 1)', iBox);
y0 = iBox(2) + 75;
ic = [mdl '/IMU Check'];
add_block('simulink/User-Defined Functions/MATLAB Function', ic, ...
    'Position', [iBox(1) + 170, y0 - 45, iBox(1) + 280, y0 + 45]);    % 3 outputs 30 apart
setScript(ic, strjoin({ ...
    'function [imu_out, imu_ok, bad_count] = fcn(imu_in)', ...
    '% IMU sanity check, every 1 ms (round1/imu_check.m): finite, range, frozen stream.', ...
    '% imu_out holds the last good sample; imu_ok = 0 while bad or frozen.', ...
    '[imu_out, imu_ok, bad_count] = imu_check(double(imu_in));'}, newline));
% From placed after setScript: Simulink re-sizes the block when the ports change
q = get_param(getfield(get_param(ic, 'PortHandles'), 'Inport'), 'Position'); %#ok<GFLD>
fr = [mdl '/From_IMU_raw'];
add_block('simulink/Signal Routing/From', fr, 'GotoTag', 'IMU_raw', 'ShowName', 'off', ...
    'Position', [iBox(1) + 20, q(2) - 8, iBox(1) + 120, q(2) + 8]);
icph = get_param(ic, 'PortHandles');
wire(mdl, getfield(get_param(fr, 'PortHandles'), 'Outport'), icph.Inport(1)); %#ok<GFLD>
iTag = {'IMU_all', 'IMU_OK', 'IMU_Bad_Count'};
for k = 1:3
    q = get_param(icph.Outport(k), 'Position');
    g = [mdl '/Goto_' iTag{k}];
    add_block('simulink/Signal Routing/Goto', g, 'GotoTag', iTag{k}, 'ShowName', 'off', ...
        'Position', [q(1) + 40, q(2) - 8, q(1) + 160, q(2) + 8]);
    wire(mdl, icph.Outport(k), getfield(get_param(g, 'PortHandles'), 'Inport')); %#ok<GFLD>
end
logPort(icph.Outport(2), 'imu_ok');
logPort(icph.Outport(3), 'imu_bad_count');

% ---------------------------------------------------------------- 5. console UDP 5433
% Andy Nov 19: main bus 5431 and 5432 are NOT changed. The values the
% console needs that the main bus does not carry go on a small packet to
% 192.168.7.15:5433 every 10 ms: column 0 = model time (same clock as main
% bus column 0, to line the two streams up), columns 1-14 = console_udp_layout.m.
% Nov 23 (Andy's card "Yes, 15 floats"): columns 12-14 = Bi-LSTM valid, calibration
% progress (BIF_Dbg element 8) and gyro bias ready, so the page shows them without Signals.
% Run 14: columns 15-17 = gyro_cal_request, last accepted 5434 seq, bif_mass_kg in use,
% so the page can adopt the device's settings after a link stall (Andy Nov 23).
ph = @(b) get_param(b, 'PortHandles');
cMode = blk('4529', 'Constant4');    % assistance mode: 1 = RL, 3 = fixed K
cFixK = blk('4285', 'Constant10');   % fixed-K assistance level
% taps: TX_Assist_Mode just above Constant4 (top of the column), TX_Fixed_K just
% below Constant10 (bottom of the column), clear of the lines into the Multiport Switch
c4 = get_param(cMode, 'Position');  c10 = get_param(cFixK, 'Position');
tapGoto(mdl, 'Goto_TX_Assist_Mode', 'TX_Assist_Mode', cMode, [c4(3) + 20, c4(2) - 25, c4(3) + 140, c4(2) - 9]);
tapGoto(mdl, 'Goto_TX_Fixed_K', 'TX_Fixed_K', cFixK, [c10(3) + 20, c10(4) + 6, c10(3) + 115, c10(4) + 22]);

% weight: Gain 'weight' (55) -> Constant 'weight' x Product, same value and
% place, so the value in use is a signal the console packet can echo.
% (Tune it with setparam on 'AFO_r1/weight', parameter 'Value'.)
wG = blk('3982', 'weight');
assert(strcmp(get_param(wG, 'BlockType'), 'Gain'), 'make_afo_r1:weight', 'weight is not a Gain.');
wVal = get_param(wG, 'Gain');
wPh = get_param(wG, 'PortHandles');
wIn = get_param(wPh.Inport(1), 'Line');  wOut = get_param(wPh.Outport(1), 'Line');
assert(wIn > 0 && wOut > 0, 'make_afo_r1:weight', 'weight Gain is not wired.');
wSrc = get_param(wIn, 'SrcPortHandle');  wDst = get_param(wOut, 'DstPortHandle');
wPos = get_param(wG, 'Position');
delete_line(wIn); delete_line(wOut); delete_block(wG);
q = get_param(wSrc, 'Position');  py = q(2);       % 'percentage' output row
wP = [mdl '/weight_product'];
% in 1 = weight (from above), in 2 = assistance (straight from 'percentage')
add_block('simulink/Math Operations/Product', wP, 'Inputs', '2', ...
    'Position', [wPos(1) + 5, py - 15, wPos(1) + 65, py + 5]);
wc = [mdl '/weight'];
add_block('simulink/Sources/Constant', wc, 'Value', wVal, ...
    'Position', [wPos(1) - 65, py - 45, wPos(1) - 25, py - 25]);
wpPh = get_param(wP, 'PortHandles');  wcPh = get_param(wc, 'PortHandles');
wire(mdl, wSrc, wpPh.Inport(2));
wire(mdl, wcPh.Outport(1), wpPh.Inport(1), wPos(1) - 10);
for k = 1:numel(wDst), wire(mdl, wpPh.Outport(1), wDst(k), wPos(1) + 85); end
tapGoto(mdl, 'Goto_TX_Weight', 'TX_Weight', wc, [wPos(1) + 10, py - 43, wPos(1) + 90, py - 27]);

E = console_udp_layout();
nE = numel(E);
N = nE + 1;                                   % + model time in column 0
% 5b. root: 'Console UDP 5433' in its own area below the 5430 receiver, one From
% per value lined up with its inport (names hidden)
cBox = [-5164, 400, -4670, 400 + 80 + 30 * nE];    % bottom of the root; the 5434 and 5435 areas sit below it
addArea(mdl, 'Console UDP 5433 (to the OMEN, every 10 ms)', cBox);
ce = [mdl '/Console UDP 5433'];
add_block('built-in/Subsystem', ce, 'Position', [cBox(1) + 290, cBox(2) + 40, cBox(1) + 440, cBox(2) + 40 + 30 * nE]);
% inside: 17 x (In [-> Selector] -> single), in 6 groups by source rate, each group
% -> Mux (none for a 1-row group) -> ONE Rate Transition to 10 ms: settings (cols 1-4,
% constants), 5430 commands (cols 5-9, 100 ms), IMU check (cols 10-11, 1 ms), Bi-LSTM
% 10 ms (cols 12-13), gyro bias ready (col 14, 1 ms), 5434 settings echo (cols 15-17,
% 1 ms). Since run 14 the settings group (cols 1-4) is 1 ms too. Run 15: 5435 Advanced echo
% (cols 18-29, 1 ms) and spring stiffness (col 30, a constant). A Rate Transition takes one
% input rate, so one for all does not compile (run 10b). Then Mux with model
% time -> Byte Packing -> UDP Send. Rows 40 apart (Simulink snaps Mux ports to 5 px); the
% last Mux has its inputs D apart and each group is centred on its input, so the
% group outputs and t_model sit exactly on the inputs of the last Mux (all lines straight).
grp = {1:4, 5:9, 10:11, 12:13, 14, 15:17, 18:29, 30, 31:48};    % run 16: 44 (fade_ms, 1 ms) joins the 1 ms guard group; run 16g: 45-48 (assist ramp, swing zero; 1 ms)
gNm = {'rt_settings', 'rt_commands_5430', 'rt_imu_check', 'rt_bilstm_10ms', 'rt_bias_ready', 'rt_settings_5434', ...
       'rt_settings_5435', 'rt_spring', 'rt_guard_5436'};
assert(isequal([grp{:}], 1:nE), 'make_afo_r1:console', ...
    'console_udp_layout changed: update the console groups in make_afo_r1.');
D = 380;                                             % last-Mux input spacing (fits the 12-row group; run 16g: 320 -> 380 for the 18-row 1 ms group)
rowY = zeros(1, nE);
for gi = 1:numel(grp)
    n = numel(grp{gi});
    rowY(grp{gi}) = D * (gi - 0.5) + 40 * ((1:n) - (n + 1) / 2);    % group centre on last-Mux input gi + 1
end
mx = [ce '/Mux'];                                    % t_model at -D/2, group gi at D*(gi - 0.5)
add_block('simulink/Signal Routing/Mux', mx, 'Inputs', num2str(numel(grp) + 1), 'DisplayOption', 'bar', ...
    'Position', [470, -D, 475, -D + D * (numel(grp) + 1)]);
mph = ph(mx);
for gi = 1:numel(grp)
    rows = grp{gi};
    oneRow = numel(rows) == 1;                       % 1-row group: no Mux, single -> Rate Transition
    if ~oneRow
        mv = [ce '/Mux_' gNm{gi}(4:end)];
        add_block('simulink/Signal Routing/Mux', mv, 'Inputs', num2str(numel(rows)), 'DisplayOption', 'bar', ...
            'Position', [240, rowY(rows(1)) - 20, 245, rowY(rows(end)) + 20]);
        mvph = ph(mv);
    end
    for j = 1:numel(rows)
        c = rows(j);  y = rowY(c);
        ip = [ce '/' E(c).name];
        dt = [ce '/single_' E(c).name];
        add_block('simulink/Sources/In1', ip, 'Port', num2str(c), 'Position', [0, y - 7, 30, y + 7]);
        add_block('simulink/Signal Attributes/Data Type Conversion', dt, 'OutDataTypeStr', 'single', ...
            'ShowName', 'off', 'Position', [100, y - 10, 170, y + 10]);
        if E(c).index > 0
            % one element of a vector signal (BIF_Dbg(8) = calibration progress)
            sl = [ce '/pick_' E(c).name];
            add_block('simulink/Signal Routing/Selector', sl, 'NumberOfDimensions', '1', 'InputPortWidth', '-1', ...
                'IndexOptionArray', {'Index vector (dialog)'}, 'IndexParamArray', {num2str(E(c).index)}, ...
                'ShowName', 'off', 'Position', [45, y - 10, 85, y + 10]);
            wire(ce, getfield(ph(ip), 'Outport'), getfield(ph(sl), 'Inport')); %#ok<GFLD>
            wire(ce, getfield(ph(sl), 'Outport'), getfield(ph(dt), 'Inport')); %#ok<GFLD>
        else
            wire(ce, getfield(ph(ip), 'Outport'), getfield(ph(dt), 'Inport')); %#ok<GFLD>
        end
        if ~oneRow, wire(ce, getfield(ph(dt), 'Outport'), mvph.Inport(j)); end %#ok<GFLD>
    end
    if oneRow
        grpOut = getfield(ph(dt), 'Outport'); %#ok<GFLD>
    else
        grpOut = mvph.Outport(1);
    end
    q = get_param(grpOut, 'Position');  vy = q(2);
    rt = [ce '/' gNm{gi}];
    add_block('simulink/Signal Attributes/Rate Transition', rt, 'OutPortSampleTime', '0.01', ...
        'Position', [320, vy - 15, 365, vy + 15]);
    wire(ce, grpOut, getfield(ph(rt), 'Inport')); %#ok<GFLD>
    wire(ce, getfield(ph(rt), 'Outport'), mph.Inport(gi + 1)); %#ok<GFLD>
end
ck = [ce '/t_model'];  ckd = [ce '/single_t_model'];
q = get_param(mph.Inport(1), 'Position');  ty = q(2);
add_block('simulink/Sources/Digital Clock', ck, 'SampleTime', '0.01', 'Position', [265, ty - 10, 295, ty + 10]);
add_block('simulink/Signal Attributes/Data Type Conversion', ckd, 'OutDataTypeStr', 'single', ...
    'ShowName', 'off', 'Position', [340, ty - 10, 410, ty + 10]);
wire(ce, getfield(ph(ck), 'Outport'), getfield(ph(ckd), 'Inport')); %#ok<GFLD>
wire(ce, getfield(ph(ckd), 'Outport'), mph.Inport(1)); %#ok<GFLD>
q = get_param(mph.Outport(1), 'Position');  oy = q(2);
% packing + UDP send: copies of the existing blocks in Sensor Readings
bp = [ce '/Byte Packing'];  add_block([sensors '/Byte Packing2'], bp, 'Position', [620, oy - 25, 720, oy + 25]);
us = [ce '/UDP Send 5433']; add_block([sensors '/UDP Send2'], us, 'Position', [800, oy - 20, 970, oy + 60]);
wc = [ce '/width'];         add_block([sensors '/Constant2'], wc, 'Position', [730, oy + 30, 760, oy + 50]);
set_param(us, 'toAddress', '''192.168.7.15''', 'toPort', '5433', 'sampleTime', '-1');
set_param(wc, 'Value', num2str(4 * N));
uph = ph(us);
wire(ce, mph.Outport(1), getfield(ph(bp), 'Inport')); %#ok<GFLD>
wire(ce, getfield(ph(bp), 'Outport'), uph.Inport(1)); %#ok<GFLD>
wire(ce, getfield(ph(wc), 'Outport'), uph.Inport(2)); %#ok<GFLD>
set_param(mph.Outport(1), 'Name', 'console_packet');
cph2 = ph(ce);
for c = 1:nE
    q = get_param(cph2.Inport(c), 'Position');
    fr = [mdl '/From_' E(c).tag];
    add_block('simulink/Signal Routing/From', fr, 'GotoTag', E(c).tag, 'ShowName', 'off', ...
        'Position', [q(1) - 250, q(2) - 9, q(1) - 40, q(2) + 9]);
    wire(mdl, getfield(ph(fr), 'Outport'), cph2.Inport(c)); %#ok<GFLD>
end
writeLayoutJson(E, fullfile(here, 'console_udp_layout.json'));
fprintf('Console UDP: %d floats (%d bytes) to 192.168.7.15:5433 every 10 ms. 5431/5432 unchanged.\n', N, 4 * N);

% ---------------------------------------------------------------- 6. Bi-LSTM replaces the GPR
% Andy Nov 19: "remove GPR from r1"; card: the Bi-LSTM drives torque. The GPR
% blocks in the 'Ankle Moment Estimator' area are deleted (pack_data features +
% MATLAB Function4 GPR + their From/Constant/conversion inputs). The Goto
% 'estimated_ankle_moment' (Goto18, mN*m/kg) stays and is fed by the Bi-LSTM block,
% so everything downstream (MATLAB Function2, x weight, Saturation1, safety) is unchanged.
% Commented-out Subsystem1 (dead, kept per Andy) is only moved inside the area.
gprSids = {'4202', 'MATLAB Function4'; '4226', 'pack_data'; '4298', 'Data Type Conversion13'; ...
    '4286', '2'; '4287', '4'; '4288', '5'; '4289', '6'; '4294', '7'; '4237', '1'; '4238', '3'; ...
    '4220', 'From8'; '4223', 'From15'; '4224', 'From18'; '4225', 'From23'};
gpr = cellfun(@(s, n) blk(s, n), gprSids(:, 1), gprSids(:, 2), 'UniformOutput', false);
goto18 = blk('4227', 'Goto18');
assert(strcmp(get_param(goto18, 'GotoTag'), 'estimated_ankle_moment'), 'make_afo_r1:gpr', 'Goto18 is not estimated_ankle_moment.');
% every line touching the GPR set must stay inside the set (plus Goto18)
gh = cellfun(@(b) get_param(b, 'Handle'), [gpr; {goto18}]);
for i = 1:numel(gpr)
    lh = get_param(gpr{i}, 'LineHandles');
    L = [lh.Inport(:); lh.Outport(:)];
    for l = L(L > 0)'
        sb = get_param(l, 'SrcBlockHandle');  db = get_param(l, 'DstBlockHandle');
        ends = [sb; db(:)];  ends = ends(ends > 0);
        assert(all(ismember(ends, gh)), 'make_afo_r1:gpr', ...
            'A GPR block (%s) connects outside the GPR set; AFO.slx changed? Stopping.', gpr{i});
    end
end
for i = 1:numel(gpr)
    lh = get_param(gpr{i}, 'LineHandles');
    L = [lh.Inport(:); lh.Outport(:)];
    for l = L(L > 0)'
        if ishandle(l), delete_line(l); end
    end
end
for i = 1:numel(gpr), delete_block(gpr{i}); end
areaBox = annotationBox(mdl, 'Ankle Moment Estimator');
set_param(blk('4559', 'Subsystem1'), 'Position', [areaBox(3) - 120, areaBox(2) + 30, areaBox(3) - 20, areaBox(2) + 72]);
fprintf('GPR removed (%d blocks); estimated_ankle_moment now comes from the Bi-LSTM.\n', numel(gpr));

% 6b. Bi-LSTM estimator
% Small BIF Bi-LSTM estimator (AFO\rt_bif, Bi-LSTM thread, Nov 19). Output 1 =
% estimated_ankle_moment (mN*m/kg, 1 ms; since run 16e from BIF Moment 1ms, before that held
% from the 10 ms task, now out 6 'moment_100hz' for comparison); valid, stance,
% dbg, bias_ready go to Gotos BIF_* and the log.
% 1 ms:  rt_bif_imu_1ms(r_a = IMU_all(10:12), gyro = IMU_all(7:9), IMU_OK, reset, bias NaN = self-cal 5 s)
%        reset = one 1 ms pulse whenever the tunable constant Gyro_Cal_Request changes value
%        (page button, Andy Nov 23): clears the IMU front end only and re-measures the gyro
%        bias over the next 5 s (stand still); BIF_Bias_Ready drops to 0 and back to 1.
%        The 10 ms estimator (30 s pressure calibration, walk detector) is NOT reset.
% 10 ms: rt_bif_estimator(p_all, |a|, imu_good, BIF_mass_kg, Pressure_Calibration_Trigger, reset 0)
% Side: trained on LEFT wear; works for the right as is (Andy Nov 19: the insole
% doesn't need flipping; the IMU enters only as |a|). side not 0/1 -> not valid.
% BIF_mass_kg is its own tunable constant = standing mass WITH the AFO and backpack
% (plate mass), not the old 'weight'. Built as 0 = unset -> valid = 0 until > 20 kg.
% Do NOT load on the Speedgoat until the real-estimator Speedgoat timing is in, and
% keep Assistance at 0 for a first shadow trial (Bi-LSTM thread).
% run 16e: v3 estimator + 1 ms moment block from AFO\rt_bif_1k (Bi-LSTM thread, README_1k.md)
assert(isfile(fullfile(afo, 'rt_bif_1k', 'rt_bif_params_h32.mat')), 'make_afo_r1:bif', ...
    'rt_bif_1k\rt_bif_params_h32.mat missing: run rt_bif_make_params(fullfile(afo,''rt_bif'',''export_h32''), 32) in rt_bif_1k first.');
% placed where the GPR was, inside the 'Ankle Moment Estimator' area
bs = [mdl '/Bi-LSTM Estimator'];
add_block('built-in/Subsystem', bs, 'Position', [areaBox(1) + 240, areaBox(2) + 30, areaBox(1) + 440, areaBox(4) - 40]);
% port numbers follow the rows top to bottom (run 10b: was 3 4 5 6 1 2)
bin = {'p_all', 'body_mass_kg', 'calib_trigger', 'side', 'IMU_all', 'IMU_OK', 'gyro_cal_request'};
% inside layout: one row per estimator input, 60 apart, all lines straight.
% Rows: p_all 30, body_mass_kg 90, calib_trigger 150, side 210 (from the inports),
% acc_mag_g 270, imu_good 330 (from the 1 ms IMU block below); bias_ready 390.
% The 1 ms IMU block's 3 inputs (IMU_all, IMU_OK, gyro_cal_request) sit on its 3 output rows.
f2 = [bs '/BIF Estimator 10ms'];
add_block('simulink/User-Defined Functions/MATLAB Function', f2, 'Position', [560, 0, 740, 360]);
f1 = [bs '/BIF IMU 1ms'];
add_block('simulink/User-Defined Functions/MATLAB Function', f1, 'Position', [140, 240, 300, 420]);
inY = [30, 90, 150, 210, 270, 330, 390];          % p_all, body_mass_kg, calib_trigger, side, IMU_all, IMU_OK, gyro_cal_request
for k = 1:numel(bin)
    add_block('simulink/Sources/In1', [bs '/' bin{k}], 'Port', num2str(k), ...
        'Position', [0, inY(k) - 7, 30, inY(k) + 7]);
end
setScript(f1, strjoin({ ...
    'function [acc_mag_g, imu_good, bias_ready] = fcn(IMU_all, imu_ok, gyro_cal_request)', ...
    '% 1 ms IMU front end of the small BIF Bi-LSTM (rt_bif/rt_bif_imu_1ms.m).', ...
    '% IMU_all = [ax ay az yaw pitch roll wx wy wz r_ax r_ay r_az] after IMU Check.', ...
    '% Gyro bias self-calibrates over the first 5 s after app start (stand still), and again', ...
    '% over 5 s after every change of gyro_cal_request (page button; stand still).', ...
    'persistent last_req', ...
    'req = double(gyro_cal_request);', ...
    'if isempty(last_req), last_req = req; end', ...
    'reset = req ~= last_req;', ...
    'last_req = req;', ...
    'imu = double(IMU_all(:)'');', ...
    '[acc_mag_g, imu_good, bias_ready] = rt_bif_imu_1ms(imu(10:12), imu(7:9), double(imu_ok), reset, NaN(1, 3));'}, newline));
setScript(f2, strjoin({ ...
    'function [M_Nmkg, valid, stance, dbg, corr] = fcn(p_all, body_mass_kg, calib_trigger, side, acc_mag_g, imu_good)', ...
    '% 10 ms small BIF Bi-LSTM ankle moment (rt_bif/rt_bif_estimator.m). Drives estimated_ankle_moment.', ...
    '% Rate: inherited 10 ms from the Rate Transitions in front of it.', ...
    '% M_Nmkg N*m/kg (0 outside stance / not valid); dbg 1x10, see rt_bif_estimator.m.', ...
    '% corr 1x22 (v3) feeds the 1 ms moment block (BIF Moment 1ms) through a 10 ms -> 1 ms Rate Transition.', ...
    '[M_Nmkg, valid, stance, dbg, corr] = rt_bif_estimator(double(p_all(:)''), double(acc_mag_g), double(imu_good), ...', ...
    '    double(body_mass_kg), double(calib_trigger), 0);', ...
    '% Needs the side set (0 left / 1 right) and BIF_mass_kg set: otherwise not valid, M = 0.', ...
    'if ~((double(side) == 0 || double(side) == 1) && double(body_mass_kg) > 20)', ...
    '    M_Nmkg = 0;  valid = false;  corr(2) = 0;', ...
    'end'}, newline));
f1ph = ph(f1);  f2ph = ph(f2);
bph = @(k) getfield(ph([bs '/' bin{k}]), 'Outport'); %#ok<GFLD>
wire(bs, bph(5), f1ph.Inport(1));
wire(bs, bph(6), f1ph.Inport(2));
wire(bs, bph(7), f1ph.Inport(3));
% 10 ms inputs: zero-order-hold Rate Transitions (1 ms -> 10 ms), one per row
rtSrc = {bph(1), bph(2), bph(3), bph(4), f1ph.Outport(1), f1ph.Outport(2)};
rtNm  = {'p_all', 'body_mass_kg', 'calib_trigger', 'side', 'acc_mag_g', 'imu_good'};
for k = 1:6
    r = [bs '/rt10_' rtNm{k}];
    y = 30 + 60 * (k - 1);
    add_block('simulink/Signal Attributes/Rate Transition', r, 'OutPortSampleTime', '0.01', ...
        'ShowName', 'off', 'Position', [440, y - 15, 480, y + 15]);
    rp = ph(r);
    wire(bs, rtSrc{k}, rp.Inport(1));
    wire(bs, rp.Outport(1), f2ph.Inport(k));
end
% run 16e outputs (Andy Nov 24): out 1 = 1 kHz moment from BIF Moment 1ms (drives torque);
% the old 100 Hz path (x1000, Rate Transition to 1 ms) stays as out 6 for comparison (log only).
% Rows (f2 outputs): M 36, valid 108, stance 180, dbg 252, corr 324; f1 bias_ready 390;
% BIF Moment 1ms below at 470..650 (rows corr 500, p_all 560, mass 620). Outports at x 1290.
xo = 1290;
f2o = arrayfun(@(k) get_param(f2ph.Outport(k), 'Position'), 1:5, 'UniformOutput', false);
% out 6: 100 Hz moment (as before run 16e), mN*m/kg, held at 1 ms
gk = [bs '/to_mNmkg'];  rk = [bs '/rt1_moment'];
y = f2o{1}(2);
add_block('simulink/Math Operations/Gain', gk, 'Gain', '1000', 'Position', [790, y - 15, 850, y + 15]);
add_block('simulink/Signal Attributes/Rate Transition', rk, 'OutPortSampleTime', '0.001', ...
    'ShowName', 'off', 'Position', [890, y - 15, 930, y + 15]);
o = [bs '/moment_100hz'];
add_block('simulink/Sinks/Out1', o, 'Port', '6', 'Position', [xo, y - 7, xo + 30, y + 7]);
wire(bs, f2ph.Outport(1), getfield(ph(gk), 'Inport')); %#ok<GFLD>
wire(bs, getfield(ph(gk), 'Outport'), getfield(ph(rk), 'Inport')); %#ok<GFLD>
wire(bs, getfield(ph(rk), 'Outport'), getfield(ph(o), 'Inport')); %#ok<GFLD>
bout = {'valid', 'stance', 'dbg'};
for k = 2:4
    o = [bs '/' bout{k - 1}];
    q = f2o{k};
    add_block('simulink/Sinks/Out1', o, 'Port', num2str(k), 'Position', [xo, q(2) - 7, xo + 30, q(2) + 7]);
    wire(bs, f2ph.Outport(k), getfield(ph(o), 'Inport')); %#ok<GFLD>
end
o = [bs '/bias_ready'];
q = get_param(f1ph.Outport(3), 'Position');
add_block('simulink/Sinks/Out1', o, 'Port', '5', 'Position', [xo, q(2) - 7, xo + 30, q(2) + 7]);
wire(bs, f1ph.Outport(3), getfield(ph(o), 'Inport')); %#ok<GFLD>
% 1 kHz moment (rt_bif_1k/rt_bif_moment_1ms.m): corr through a deterministic 10 ms -> 1 ms
% Rate Transition (corrections from the previous 10 ms tick, held), p_all and mass at 1 ms.
f3 = [bs '/BIF Moment 1ms'];
add_block('simulink/User-Defined Functions/MATLAB Function', f3, 'Position', [900, 470, 1060, 650]);
setScript(f3, strjoin({ ...
    'function [M_Nmkg, stance, dbg1k] = fcn(corr, p_all, body_mass_kg)', ...
    '% 1 ms ankle moment of the small BIF (rt_bif_1k/rt_bif_moment_1ms.m, run 16e). Drives estimated_ankle_moment.', ...
    '% Physics from the current insole sample every 1 ms; dvGRF/dCoP/dM, FSR scaling and state from corr', ...
    '% (BIF Estimator 10ms output 5, held 10 ms). M_Nmkg N*m/kg, 0 outside stance / not valid; dbg1k 1x4.', ...
    '[M_Nmkg, stance, dbg1k] = rt_bif_moment_1ms(double(p_all(:)''), double(body_mass_kg), double(corr(:)''), 0);'}, newline));
f3ph = ph(f3);
rc = [bs '/rt1_corr'];
y = f2o{5}(2);
add_block('simulink/Signal Attributes/Rate Transition', rc, 'OutPortSampleTime', '0.001', ...
    'ShowName', 'off', 'Position', [790, y - 15, 830, y + 15]);
wire(bs, f2ph.Outport(5), getfield(ph(rc), 'Inport')); %#ok<GFLD>
wire(bs, getfield(ph(rc), 'Outport'), f3ph.Inport(1), 865); %#ok<GFLD>
% p_all and body_mass_kg (1 ms, not held) reach f3 through local Goto/From pairs
gT = {'BIF_p_all_1ms', 'BIF_mass_1ms'};
for k = 1:2
    q = get_param(bph(k), 'Position');
    g = [bs '/Goto_' gT{k}];
    add_block('simulink/Signal Routing/Goto', g, 'GotoTag', gT{k}, 'TagVisibility', 'local', ...
        'ShowName', 'off', 'Position', [60, q(2) + 20, 170, q(2) + 36]);
    wire(bs, bph(k), getfield(ph(g), 'Inport'), 45); %#ok<GFLD>
    q = get_param(f3ph.Inport(k + 1), 'Position');
    fr = [bs '/From_' gT{k}];
    add_block('simulink/Signal Routing/From', fr, 'GotoTag', gT{k}, 'ShowName', 'off', ...
        'Position', [740, q(2) - 8, 860, q(2) + 8]);
    wire(bs, getfield(ph(fr), 'Outport'), f3ph.Inport(k + 1)); %#ok<GFLD>
end
% out 1: 1 kHz M x 1000 = mN*m/kg (GPR units) -> estimated_ankle_moment
g1 = [bs '/to_mNmkg_1k'];
q = get_param(f3ph.Outport(1), 'Position');
add_block('simulink/Math Operations/Gain', g1, 'Gain', '1000', 'Position', [1110, q(2) - 15, 1170, q(2) + 15]);
o = [bs '/estimated_ankle_moment'];
add_block('simulink/Sinks/Out1', o, 'Port', '1', 'Position', [xo, q(2) - 7, xo + 30, q(2) + 7]);
wire(bs, f3ph.Outport(1), getfield(ph(g1), 'Inport')); %#ok<GFLD>
wire(bs, getfield(ph(g1), 'Outport'), getfield(ph(o), 'Inport')); %#ok<GFLD>
% 1 ms stance: not used outside (the moment is already gated) -> Terminator
q = get_param(f3ph.Outport(2), 'Position');
t = [bs '/stance_1ms_term'];
add_block('simulink/Sinks/Terminator', t, 'ShowName', 'off', 'Position', [1110, q(2) - 10, 1130, q(2) + 10]);
wire(bs, f3ph.Outport(2), getfield(ph(t), 'Inport')); %#ok<GFLD>
% out 7: dbg1k 1x4 [M ungated, M_bio, vGRF, xCoP] (log only)
q = get_param(f3ph.Outport(3), 'Position');
o = [bs '/dbg1k'];
add_block('simulink/Sinks/Out1', o, 'Port', '7', 'Position', [xo, q(2) - 7, xo + 30, q(2) + 7]);
wire(bs, f3ph.Outport(3), getfield(ph(o), 'Inport')); %#ok<GFLD>
% root: From blocks aligned with the inports, Gotos + logging on the outputs
bsph = ph(bs);
bTag = {'p_all', '#BIF_mass_kg', 'Pressure_Calibration_Trigger', 'TX_Side', 'IMU_all', 'IMU_OK', '#Gyro_Cal_Request'};
% Gyro_Cal_Request: the page bumps its Value (setparam) to re-run the 5 s gyro bias; built 0
bVal = containers.Map({'#BIF_mass_kg', '#Gyro_Cal_Request'}, {'0', '0'});
for k = 1:numel(bTag)
    q = get_param(bsph.Inport(k), 'Position');
    if bTag{k}(1) == '#'
        % tunable constant (setparam AFO_r1/BIF_mass_kg Value): 0 = unset
        fr = [mdl '/' bTag{k}(2:end)];
        add_block('simulink/Sources/Constant', fr, 'Value', bVal(bTag{k}), ...
            'Position', [q(1) - 160, q(2) - 10, q(1) - 40, q(2) + 10]);
    else
        fr = [mdl '/BIF_From_' bin{k}];
        add_block('simulink/Signal Routing/From', fr, 'GotoTag', bTag{k}, 'ShowName', 'off', ...
            'Position', [q(1) - 225, q(2) - 8, q(1) - 35, q(2) + 8]);
    end
    add_line(mdl, getfield(ph(fr), 'Outport'), bsph.Inport(k)); %#ok<GFLD>
end
% out 1 -> the existing Goto18 'estimated_ankle_moment', moved next to the port
q = get_param(bsph.Outport(1), 'Position');
set_param(goto18, 'Position', [q(1) + 35, q(2) - 8, q(1) + 225, q(2) + 8]);
add_line(mdl, bsph.Outport(1), getfield(ph(goto18), 'Inport')); %#ok<GFLD>
logPort(bsph.Outport(1), 'estimated_ankle_moment');
oTag = {'BIF_Valid', 'BIF_Stance', 'BIF_Dbg', 'BIF_Bias_Ready'};
oLog = {'bif_valid', 'bif_stance', 'bif_dbg', 'bif_bias_ready'};
for k = 1:numel(oTag)
    q = get_param(bsph.Outport(k + 1), 'Position');
    g = [mdl '/Goto_' oTag{k}];
    add_block('simulink/Signal Routing/Goto', g, 'GotoTag', oTag{k}, 'ShowName', 'off', ...
        'Position', [q(1) + 40, q(2) - 8, q(1) + 170, q(2) + 8]);
    add_line(mdl, bsph.Outport(k + 1), getfield(ph(g), 'Inport')); %#ok<GFLD>
    logPort(bsph.Outport(k + 1), oLog{k});
end
% run 16e: out 6 (100 Hz moment) and out 7 (dbg1k) are logged only
tNm = {'', '', '', '', '', 'estimated_ankle_moment_100hz', 'bif_dbg1k'};
for k = 6:7
    q = get_param(bsph.Outport(k), 'Position');
    t = [mdl '/Term_' tNm{k}];
    add_block('simulink/Sinks/Terminator', t, 'ShowName', 'off', 'Position', [q(1) + 40, q(2) - 7, q(1) + 54, q(2) + 7]);
    add_line(mdl, bsph.Outport(k), getfield(ph(t), 'Inport')); %#ok<GFLD>
    logPort(bsph.Outport(k), tNm{k});
end
set_param(findAnnotation(mdl, 'Ankle Moment Estimator'), 'Text', 'Ankle Moment Estimator (Bi-LSTM, BIF, 1 kHz)');
fprintf('Bi-LSTM drives estimated_ankle_moment (mN*m/kg). Do not load on target before the Speedgoat timing; first trial at Assistance 0.\n');

% ---------------------------------------------------------------- 6c. Met 3 out of the heel group
% Andy Nov 23 (decision card): Met 3 (p_all element 8 = p7, Teensy Force19) is a
% forefoot cell, not a heel cell. The SV Estimator scripts build
%   pSum = max(heel) + 1.5 * max(forefoot)
% with heel = [2 7 8] and forefoot = [1 3 4 5 6] (MATLAB indices into p_all).
% New grouping: heel = [2 7] (Heel medial, Heel lateral), forefoot = [1 3 4 5 6 8].
% Same edit in the three live scripts (Heel Strike, SV_Estimator, pressure
% calibration) and the unwired SV_Estimator1 copy, so they stay identical.
% pSum feeds the Safety Check, so it follows. The Bi-LSTM uses the 8 cells
% separately (no grouping) and is NOT changed. UDP 5431/5432/5433, params, logging unchanged.
heelOld = '\[2 7 8\]';                         heelNew = '[2 7]';
toeOld  = '\[1[ ,]+3[ ,]+4[ ,]+5[ ,]+6\]';      toeNew  = '[1 3 4 5 6 8]';
grpBlk = {'4477', 'Heel Strike'; '4445', 'SV_Estimator'; '4452', 'pressure calibration'; '5080', 'SV_Estimator1'};
for k = 1:size(grpBlk, 1)
    gp = blk(grpBlk{k, 1}, grpBlk{k, 2});
    chart = sfroot().find('-isa', 'Stateflow.EMChart', 'Path', gp);
    assert(numel(chart) == 1, 'make_afo_r1:met3', 'No MATLAB Function block at %s', gp);
    sc = chart.Script;
    nH = numel(regexp(sc, heelOld));  nT = numel(regexp(sc, toeOld));
    assert(nH == 1 && nT == 1, 'make_afo_r1:met3', ...
        '%s: expected one heel [2 7 8] and one forefoot [1 3 4 5 6] group, found %d and %d. AFO.slx changed? Stopping.', gp, nH, nT);
    chart.Script = regexprep(regexprep(sc, heelOld, heelNew), toeOld, toeNew);
end
fprintf('Met 3 moved: pSum = max(p_all([2 7])) + 1.5*max(p_all([1 3 4 5 6 8])) in %d scripts.\n', size(grpBlk, 1));

% ---------------------------------------------------------------- 7. settings over UDP 5434
% Andy Nov 23: "everything based on UDP, except for file log saving", and the device
% keeps its settings through a link stall (no timeout; the page adopts the device's
% values from the 5433 echo). A '<8f' packet from the OMEN to 192.168.7.5:5434 goes
% through settings_gate_5434.m (1 ms). The six setting constants keep their names and
% values but move into the new area as the gate's initial values (so setparam on them
% still works until the first valid 5434 value for that field); where they were, a From
% block 'Use_SET_*' (same box, same lines) now reads the value in use:
%   'Left 0/Right 1' -> SET_Side, weight -> SET_Weight, BIF_mass_kg -> SET_BIFMass,
%   Constant4 -> SET_Mode, Constant10 -> SET_K, Gyro_Cal_Request -> SET_Gyro.
% 5431 control in, 5431/5432 out and the file log are NOT changed; the gate outputs are logged.
setC = { ...  % name at root,       tag,           gate in, log name
    'Left 0/Right 1',    'SET_Side',    3, 'set_side'; ...
    'weight',            'SET_Weight',  4, 'set_weight'; ...
    'BIF_mass_kg',       'SET_BIFMass', 5, 'set_bif_mass_kg'; ...
    'Constant4',         'SET_Mode',    6, 'set_assist_mode'; ...
    'Constant10',        'SET_K',       7, 'set_fixed_k_pct'; ...
    'Gyro_Cal_Request',  'SET_Gyro',    8, 'set_gyro_cal_request'};
esc = @(n) strrep(n, '/', '//');
setVal = cell(size(setC, 1), 1);
for k = 1:size(setC, 1)
    p = [mdl '/' esc(setC{k, 1})];
    assert(strcmp(get_param(p, 'BlockType'), 'Constant'), 'make_afo_r1:set', '%s is not a Constant.', p);
    setVal{k} = get_param(p, 'Value');
    tmp = sprintf('SETTMP_%d_r14', k);
    set_param(p, 'Name', tmp);
    replace_block(mdl, 'Name', tmp, 'simulink/Signal Routing/From', 'noprompt');
    fr = [mdl '/' tmp];
    assert(strcmp(get_param(fr, 'BlockType'), 'From'), 'make_afo_r1:set', 'replace_block did not make %s a From.', fr);
    set_param(fr, 'GotoTag', setC{k, 2}, 'ShowName', 'off');
    set_param(fr, 'Name', ['Use_' setC{k, 2}]);      % 'From_SET_*' names are the console's Froms
    widenFrom(mdl, [mdl '/Use_' setC{k, 2}], 7 * (numel(setC{k, 2}) + 2) + 12);
end
% 7b. the area, below the console area: receiver -> Byte Unpacking -> gate -> Gotos
sBox = [cBox(1), cBox(4) + 40, cBox(1) + 860, cBox(4) + 440];
addArea(mdl, 'Settings UDP 5434 (from the OMEN; held, no timeout)', sBox);
x0 = sBox(1);  y0 = sBox(2);
rcv = [mdl '/UDP Receive 5434'];
add_block([mdl '/UDP Receive2'], rcv, 'Position', [x0 + 20, y0 + 40, x0 + 195, y0 + 120]);
set_param(rcv, 'localPort', '5434', 'rcvWidth', '32', 'sampleTime', '0.001');
bu = [mdl '/Byte Unpacking 5434'];
add_block([mdl '/Byte Unpacking1'], bu, 'Position', [x0 + 260, y0 + 44, x0 + 325, y0 + 76]);
set_param(bu, 'MaskUnpackedDataTypes', '{''single''}', 'MaskUnpackedDataSizes', '{8}');
gt = [mdl '/Settings Gate 5434'];
add_block('simulink/User-Defined Functions/MATLAB Function', gt);
setScript(gt, strjoin({ ...
    'function [side, weight, bif_mass, mode, fixk, gyro_req, seq] = fcn(pkt, n_bytes, side0, weight0, mass0, mode0, k0, gyro0)', ...
    '% 5434 settings packet ''<8f'' -> values in use (round1/settings_gate_5434.m). Held, no timeout.', ...
    '[side, weight, bif_mass, mode, fixk, gyro_req, seq] = settings_gate_5434(pkt, n_bytes, side0, weight0, mass0, mode0, k0, gyro0);'}, newline));
set_param(gt, 'Position', [x0 + 470, y0 + 40, x0 + 640, y0 + 360]);    % 8 inputs 40 apart: rows y0+60 ... y0+340
gph = ph(gt);
rph = ph(rcv);
wire(mdl, rph.Outport(1), getfield(ph(bu), 'Inport')); %#ok<GFLD>
wire(mdl, getfield(ph(bu), 'Outport'), gph.Inport(1)); %#ok<GFLD>
wire(mdl, rph.Outport(2), gph.Inport(2));
for k = 1:size(setC, 1)
    q = get_param(gph.Inport(setC{k, 3}), 'Position');
    c = [mdl '/' esc(setC{k, 1})];
    add_block('simulink/Sources/Constant', c, 'Value', setVal{k}, ...
        'Position', [x0 + 300, q(2) - 10, x0 + 420, q(2) + 10]);
    wire(mdl, getfield(ph(c), 'Outport'), gph.Inport(setC{k, 3})); %#ok<GFLD>
end
oTag = {'SET_Side', 'SET_Weight', 'SET_BIFMass', 'SET_Mode', 'SET_K', 'SET_Gyro', 'SET_Seq'};
oLog = {'set_side', 'set_weight', 'set_bif_mass_kg', 'set_assist_mode', 'set_fixed_k_pct', 'set_gyro_cal_request', 'set_seq'};
for k = 1:numel(oTag)
    q = get_param(gph.Outport(k), 'Position');
    g = [mdl '/Goto_' oTag{k}];
    add_block('simulink/Signal Routing/Goto', g, 'GotoTag', oTag{k}, 'ShowName', 'off', ...
        'Position', [q(1) + 40, q(2) - 8, q(1) + 170, q(2) + 8]);
    add_line(mdl, gph.Outport(k), getfield(ph(g), 'Inport')); %#ok<GFLD>
    logPort(gph.Outport(k), oLog{k});
end
writeSettingsJson(fullfile(here, 'settings_udp_layout.json'));
fprintf('Settings UDP 5434: ''<8f'' gate, held (no timeout); 6 constants -> From SET_* (initial values in the new area).\n');

% ---------------------------------------------------------------- 8. Advanced settings over UDP 5435
% Andy Nov 23 ("isn't these from UDP as well"): the page's Advanced settings go over UDP
% too, the same way as 5434. A '<16f' packet from the OMEN to 192.168.7.5:5435 goes through
% settings_adv_gate_5435.m (1 ms; per-field ranges, min < max for the speed target, held,
% no timeout). The 11 constants keep their names and values as the gate's initial values
% in the new area; where they were, a From 'Use_ADV_*' reads the value in use.
% P and I take effect at once, as with setparam before; an I change still resets the PI
% integrator for one step (the Controller's own rule, kept). Spring stiffness is not
% settable; a Goto tap on it feeds the 5433 echo (col 30).
advC = { ...  % SID,  name at root,        tag,             log name
    '4991', 'SV_Target_min',      'ADV_SVMin',     'adv_sv_target_min'; ...
    '4535', 'SV_Target_max',      'ADV_SVMax',     'adv_sv_target_max'; ...
    '4996', 'target_speed3',      'ADV_StepUp',    'adv_target_step_up'; ...
    '4994', 'target_speed4',      'ADV_StepDown',  'adv_target_step_down'; ...
    '5042', 'window_length',      'ADV_WinUp',     'adv_step_up_window'; ...
    '5044', 'window_length1',     'ADV_WinDown',   'adv_step_down_window'; ...
    '5073', 'assist_threshold',   'ADV_AssistThr', 'adv_high_assist_level'; ...
    '5072', 'min_cycles',         'ADV_MinCycles', 'adv_high_assist_strides'; ...
    '2469', 'P',                  'ADV_P',         'adv_torque_p'; ...
    '2468', 'I',                  'ADV_I',         'adv_torque_i'; ...
    '4921', 'threshold_pressure', 'ADV_PThresh',   'adv_standing_still_cutoff'};
nA = size(advC, 1);
advVal = cell(nA, 1);
for k = 1:nA
    p = checkedBlock(mdl, advC{k, 1}, advC{k, 2});
    assert(strcmp(get_param(p, 'BlockType'), 'Constant'), 'make_afo_r1:adv', '%s is not a Constant.', p);
    advVal{k} = get_param(p, 'Value');
    if strcmp(advC{k, 2}, 'P'), advVal{k} = '0.45'; end   % run 16d (Andy Nov 24 "make them the default"): P 0.45
    if strcmp(advC{k, 2}, 'I'), advVal{k} = '0.55'; end   % run 16d: I 0.55
    tmp = sprintf('ADVTMP_%d_r15', k);
    set_param(p, 'Name', tmp);
    replace_block(mdl, 'Name', tmp, 'simulink/Signal Routing/From', 'noprompt');
    fr = [mdl '/' tmp];
    assert(strcmp(get_param(fr, 'BlockType'), 'From'), 'make_afo_r1:adv', 'replace_block did not make %s a From.', fr);
    set_param(fr, 'GotoTag', advC{k, 3}, 'ShowName', 'off');
    set_param(fr, 'Name', ['Use_' advC{k, 3}]);
    widenFrom(mdl, [mdl '/Use_' advC{k, 3}], 7 * (numel(advC{k, 3}) + 2) + 12);
end
% spring stiffness: Goto tap for the echo (value and lines unchanged)
spr = checkedBlock(mdl, '2395', 'Spring Constant Nm/deg');
% no 12 px spot next to it (From50 above, From_TX_Side_1 below, Triggered Subsystem6 right): the
% Goto goes into the free band at the top of Motor Initialization, fed by a branch that drops
% down the 20 px corridor between the spring and Triggered Subsystem6 (run 15)
spOut = get_param(getfield(get_param(spr, 'PortHandles'), 'Outport'), 'Position'); %#ok<GFLD>
gSp = [mdl '/Goto_ADV_Spring'];
add_block('simulink/Signal Routing/Goto', gSp, 'GotoTag', 'ADV_Spring', 'ShowName', 'off', ...
    'Position', [spOut(1) + 20, spOut(2) + 80, spOut(1) + 130, spOut(2) + 96]);
gSpIn = get_param(getfield(get_param(gSp, 'PortHandles'), 'Inport'), 'Position'); %#ok<GFLD>
l = add_line(mdl, getfield(get_param(spr, 'PortHandles'), 'Outport'), getfield(get_param(gSp, 'PortHandles'), 'Inport')); %#ok<GFLD>
set_param(l, 'Points', [spOut; spOut(1) + 7, spOut(2); spOut(1) + 7, gSpIn(2); gSpIn]);    % branch down the corridor
% 8b. the area, below the 5434 area: receiver -> Byte Unpacking -> gate -> Gotos
aBox = [sBox(1), sBox(4) + 40, sBox(1) + 860, sBox(4) + 720];    % run 16g: +40 for the ramp-step input
addArea(mdl, 'Advanced settings UDP 5435 (from the OMEN; held, no timeout)', aBox);
x0 = aBox(1);  y0 = aBox(2);
rcv = [mdl '/UDP Receive 5435'];
add_block([mdl '/UDP Receive2'], rcv, 'Position', [x0 + 20, y0 + 40, x0 + 195, y0 + 120]);
set_param(rcv, 'localPort', '5435', 'rcvWidth', '64', 'sampleTime', '0.001');
bu = [mdl '/Byte Unpacking 5435'];
add_block([mdl '/Byte Unpacking1'], bu, 'Position', [x0 + 260, y0 + 44, x0 + 325, y0 + 76]);
set_param(bu, 'MaskUnpackedDataTypes', '{''single''}', 'MaskUnpackedDataSizes', '{16}');
gt = [mdl '/Advanced Gate 5435'];
add_block('simulink/User-Defined Functions/MATLAB Function', gt);
setScript(gt, strjoin({ ...
    'function [sv_min, sv_max, step_up, step_dn, win_up, win_dn, a_thr, min_cyc, kp, ki, p_thr, fade_ms, ramp_step, seq] = fcn(pkt, n_bytes, sv_min0, sv_max0, step_up0, step_dn0, win_up0, win_dn0, a_thr0, min_cyc0, kp0, ki0, p_thr0, fade_ms0, ramp_step0)', ...
    '% 5435 Advanced settings packet ''<16f'' -> values in use (round1/settings_adv_gate_5435.m). Held, no timeout.', ...
    '[sv_min, sv_max, step_up, step_dn, win_up, win_dn, a_thr, min_cyc, kp, ki, p_thr, fade_ms, ramp_step, seq] = settings_adv_gate_5435(pkt, n_bytes, sv_min0, sv_max0, step_up0, step_dn0, win_up0, win_dn0, a_thr0, min_cyc0, kp0, ki0, p_thr0, fade_ms0, ramp_step0);'}, newline));
set_param(gt, 'Position', [x0 + 470, y0 + 40, x0 + 640, y0 + 40 + 40 * (nA + 4)]);    % 15 inputs 40 apart: rows y0+60 ... y0+620 (run 16g: + ramp step)
gph = ph(gt);
rph = ph(rcv);
wire(mdl, rph.Outport(1), getfield(ph(bu), 'Inport')); %#ok<GFLD>
wire(mdl, getfield(ph(bu), 'Outport'), gph.Inport(1)); %#ok<GFLD>
wire(mdl, rph.Outport(2), gph.Inport(2));
for k = 1:nA
    q = get_param(gph.Inport(k + 2), 'Position');
    c = [mdl '/' advC{k, 2}];
    add_block('simulink/Sources/Constant', c, 'Value', advVal{k}, ...
        'Position', [x0 + 300, q(2) - 10, x0 + 420, q(2) + 10]);
    wire(mdl, getfield(ph(c), 'Outport'), gph.Inport(k + 2)); %#ok<GFLD>
end
% run 16: standing-still fade time (new, no old constant): init constant on the last input
q = get_param(gph.Inport(nA + 3), 'Position');
c = [mdl '/standstill_fade_ms'];
add_block('simulink/Sources/Constant', c, 'Value', '200', 'Position', [x0 + 300, q(2) - 10, x0 + 420, q(2) + 10]);
wire(mdl, getfield(ph(c), 'Outport'), gph.Inport(nA + 3)); %#ok<GFLD>
% run 16g: assistance fade-in step after Assist ON (5435 field 14), default 1 %/strike
q = get_param(gph.Inport(nA + 4), 'Position');
c = [mdl '/assist_ramp_step'];
add_block('simulink/Sources/Constant', c, 'Value', '1', 'Position', [x0 + 300, q(2) - 10, x0 + 420, q(2) + 10]);
wire(mdl, getfield(ph(c), 'Outport'), gph.Inport(nA + 4)); %#ok<GFLD>
oTag = [advC(:, 3)', {'ADV_FadeMs', 'ADV_RampStep', 'ADV_Seq'}];
oLog = [advC(:, 4)', {'adv_standstill_fade_ms', 'adv_assist_ramp_step', 'adv_seq'}];
for k = 1:numel(oTag)
    q = get_param(gph.Outport(k), 'Position');
    g = [mdl '/Goto_' oTag{k}];
    add_block('simulink/Signal Routing/Goto', g, 'GotoTag', oTag{k}, 'ShowName', 'off', ...
        'Position', [q(1) + 40, q(2) - 8, q(1) + 170, q(2) + 8]);
    add_line(mdl, gph.Outport(k), getfield(ph(g), 'Inport')); %#ok<GFLD>
    logPort(gph.Outport(k), oLog{k});
end
% 8c. standing-still cutoff with a fade (run 16, Andy Nov 23 "we should have a fade").
% MATLAB Function7 keeps its standing test (pSum range over 0.7 s < threshold_pressure) but now
% calls round1/torque_safety_fade.m: the torque is multiplied by a gain that ramps 1 -> 0 while
% standing and 0 -> 1 otherwise over fade_ms (5435 field 15, default 200 ms; 0 = hard cut as
% before). New input 7 = fade_ms (From ADV_FadeMs); new outputs 2 = standing, 3 = gain (logged).
mf7 = checkedBlock(mdl, '4939', 'MATLAB Function7');
p0 = get_param(mf7, 'Position');
setScript(mf7, strjoin({ ...
    'function [torque_cmd, standing, gain] = torque_safety_cmd(assistive_torque, psum, actual_angle, assist_signal, angle_threshold, p_threshold, fade_ms)', ...
    '% run 16: standing-still cutoff with a fade (round1/torque_safety_fade.m). Standing = pSum range over the last 0.7 s < p_threshold (0 = never).', ...
    '% gain ramps to 0 while standing and back to 1 otherwise over fade_ms (0 = hard cut, the old behaviour). torque_cmd = gain * assist_signal * assistive_torque.', ...
    '[torque_cmd, standing, gain] = torque_safety_fade(assistive_torque, psum, actual_angle, assist_signal, angle_threshold, p_threshold, fade_ms);'}, newline));
% 7 inputs at the old pitch: grow the block by one input pitch so inputs 1-6 stay on their rows
pitch = (p0(4) - p0(2)) / 6;
set_param(mf7, 'Position', [p0(1), p0(2), p0(3), round(p0(4) + pitch)]);
mph = ph(mf7);
assert(numel(mph.Inport) == 7 && numel(mph.Outport) == 3, 'make_afo_r1:fade', 'MATLAB Function7 ports did not update.');
q = get_param(mph.Inport(7), 'Position');
uf = [mdl '/Use_ADV_FadeMs'];
add_block('simulink/Signal Routing/From', uf, 'GotoTag', 'ADV_FadeMs', 'ShowName', 'off', ...
    'Position', [q(1) - 148, q(2) - 7, q(1) - 58, q(2) + 7]);    % run 16c layout fix: >= 8 px from Use_ADV_PThresh (above-right)
wire(mdl, getfield(ph(uf), 'Outport'), mph.Inport(7)); %#ok<GFLD>
% output 1 (torque_cmd) still feeds Goto14 [Torque_Command]: put Goto14 on output 1's new row
g14 = checkedBlock(mdl, '4914', 'Goto14');
gp = get_param(g14, 'Position');  hh = round((gp(4) - gp(2)) / 2);
q = get_param(mph.Outport(1), 'Position');
set_param(g14, 'Position', [gp(1), q(2) - hh, gp(3), q(2) + hh]);
ssTag = {'SS_Standing', 'SS_Gain'};  ssLog = {'standstill_standing', 'standstill_gain'};
for k = 1:2
    q = get_param(mph.Outport(k + 1), 'Position');
    g = [mdl '/Goto_' ssTag{k}];
    add_block('simulink/Signal Routing/Goto', g, 'GotoTag', ssTag{k}, 'ShowName', 'off', ...
        'Position', [gp(1), q(2) - 8, gp(3), q(2) + 8]);
    add_line(mdl, mph.Outport(k + 1), getfield(ph(g), 'Inport')); %#ok<GFLD>
    logPort(mph.Outport(k + 1), ssLog{k});
end
writeAdvJson(fullfile(here, 'settings_adv_udp_layout.json'));
fprintf('Advanced UDP 5435: ''<16f'' gate, held (no timeout); %d constants -> From ADV_* (initial values in the new area); spring tapped; standing-still fade_ms (default 200) in field 15.\n', nA);

% ---------------------------------------------------------------- 9. torque guard + settings over UDP 5436
% Andy Nov 23 (T05: 6-9 Hz ringing with P 0.6 / I 0.8 at 7 %, -2.7 Nm slack at each swing
% transition, cable off the pulley, jam at the -40 A limit, 13.7 Nm release spike).
% 'Torque Guard 5436' (1 ms) = settings_guard_gate_5436.m + torque_guard.m:
%   - slack floor: fb < slack_thr for > slack_ms with the drive enabled -> command >= slack_floor_nm
%     until fb > 0 (slack_floor_on, default ON);
%   - jam cut: |I| / max(|fb|, 1 Nm) > jam_apnm for > jam_ms with the drive enabled -> command 0,
%     latched until Motor OFF->ON (jam_cut_on, default ON);
%   - PI feedback: fb_filter 0 = Torque_Actual (12 Hz, as before, DEFAULT), 1 = Unfiltered_Torque
%     through a 45 Hz 2nd-order Butterworth. P/I unchanged.
% The Controller now reads Torque_Feedback (From52) and Torque_Command_Guarded (From12);
% Torque_Actual / Torque_Command themselves are unchanged (main bus, log, other users).
% Actual Current (Sensor Readings 'Gain') gets a global Goto 'Actual_Current'.
gCur = blk('2603', 'Gain');
gc = [sensors '/Goto_Actual_Current'];
% no 12 px spot next to the Gain (Demand/Actual Current rows, Mux4): the Goto goes into the free
% band above the drive rows (above Mux4), fed by a branch up from the Actual Current line;
% it crosses the Gain1 (Demand Current) line once (run 16 layout fix, moved once)
gOut = get_param(getfield(get_param(gCur, 'PortHandles'), 'Outport'), 'Position'); %#ok<GFLD>
add_block('simulink/Signal Routing/Goto', gc, 'GotoTag', 'Actual_Current', 'ShowName', 'off', ...
    'Position', [gOut(1) + 15, gOut(2) - 123, gOut(1) + 145, gOut(2) - 107]);
gcIn = get_param(getfield(get_param(gc, 'PortHandles'), 'Inport'), 'Position'); %#ok<GFLD>
lc = add_line(sensors, getfield(get_param(gCur, 'PortHandles'), 'Outport'), getfield(get_param(gc, 'PortHandles'), 'Inport')); %#ok<GFLD>
set_param(lc, 'Points', [gOut; gOut(1) + 8, gOut(2); gOut(1) + 8, gcIn(2); gcIn]);
set_param(gc, 'TagVisibility', 'global');
set_param(blk('1981', 'From52'), 'GotoTag', 'Torque_Feedback');
set_param(blk('4915', 'From12'), 'GotoTag', 'Torque_Command_Guarded');
grdC = { ...  % init constant name,  value, gate in
    'slack_floor_on',  '1',    3; ...
    'slack_thr_nm',    '-0.5', 4; ...
    'slack_ms',        '20',   5; ...
    'slack_floor_nm',  '0.5',  6; ...
    'jam_cut_on',      '1',    7; ...
    'jam_apnm',        '7.5',  8; ...    % run 16d: 7.5 A/Nm / 150 ms (T05/T06 replay: 5/100 tripped 19x in T06 walking/standing)
    'jam_ms',          '150',  9; ...
    'fb_filter',       '0',    10; ...
    'swing_fade_ms',   '100',  11};    % run 16g (Andy Nov 30, variant A): 5436 [11]; -1 = off, 0 = hard cut, 1..300 ms
grdF = { ...  % From tag (signal),  gate in
    'Torque_Command_Swing', 12; ...    % run 16g: [Torque_Command] x swing_gain (8e 'Swing Gain'); -1 = unchanged
    'Torque_Actual',      13; ...
    'Unfiltered_Torque',  14; ...
    'Actual_Current',     15; ...
    'Drive_Enabled',      16; ...
    'START_STOP',         17; ...
    'Heel_Strike',        18; ...
    'SWG_Flag',           19};         % run 16g: no slack floor / no slack count while swing_flag = 1
gBox = [aBox(1), aBox(4) + 40, aBox(1) + 980, aBox(4) + 920];    % run 16g: +80 for 2 more guard inputs
addArea(mdl, 'Torque guard + settings UDP 5436 (slack floor, jam cut, PI feedback; held, no timeout)', gBox);
x0 = gBox(1);  y0 = gBox(2);
rcv = [mdl '/UDP Receive 5436'];
add_block([mdl '/UDP Receive2'], rcv, 'Position', [x0 + 20, y0 + 40, x0 + 195, y0 + 120]);
set_param(rcv, 'localPort', '5436', 'rcvWidth', '48', 'sampleTime', '0.001');
bu = [mdl '/Byte Unpacking 5436'];
add_block([mdl '/Byte Unpacking1'], bu, 'Position', [x0 + 260, y0 + 44, x0 + 325, y0 + 76]);
set_param(bu, 'MaskUnpackedDataTypes', '{''single''}', 'MaskUnpackedDataSizes', '{12}');
gt = [mdl '/Torque Guard 5436'];
add_block('simulink/User-Defined Functions/MATLAB Function', gt);
setScript(gt, strjoin({ ...
    'function [cmd_g, fb, slack, jam, n_slack, n_stride, tau45, floor_on, slack_thr, slack_ms, floor_nm, cut_on, jam_apnm, jam_ms, fb_sel, swing_fade_ms, seq] = fcn(pkt, n_bytes, floor_on0, slack_thr0, slack_ms0, floor_nm0, cut_on0, jam_apnm0, jam_ms0, fb_sel0, swing_fade_ms0, cmd, tau12, tau_raw, i_act, drive_en, motor, heel, swing_flag)', ...
    '% run 16/16g: 5436 settings packet ''<12f'' (round1/settings_guard_gate_5436_swing.m, held; [11] swing_fade_ms) + slack floor / jam cut / feedback select (round1/torque_guard_swing.m: no floor and no slack count in swing), 1 ms.', ...
    '[floor_on, slack_thr, slack_ms, floor_nm, cut_on, jam_apnm, jam_ms, fb_sel, swing_fade_ms, seq] = settings_guard_gate_5436_swing(pkt, n_bytes, floor_on0, slack_thr0, slack_ms0, floor_nm0, cut_on0, jam_apnm0, jam_ms0, fb_sel0, swing_fade_ms0);', ...
    '[cmd_g, fb, slack, jam, n_slack, n_stride, tau45] = torque_guard_swing(cmd, tau12, tau_raw, i_act, drive_en, motor, heel, floor_on, slack_thr, slack_ms, floor_nm, cut_on, jam_apnm, jam_ms, fb_sel, swing_flag);'}, newline));
set_param(gt, 'Position', [x0 + 520, y0 + 40, x0 + 690, y0 + 40 + 40 * 19]);    % 19 inputs 40 apart: rows y0+60 ... y0+780 (run 16g: + swing_fade_ms0, swing_flag)
gph = ph(gt);
rph = ph(rcv);
wire(mdl, rph.Outport(1), getfield(ph(bu), 'Inport')); %#ok<GFLD>
wire(mdl, getfield(ph(bu), 'Outport'), gph.Inport(1)); %#ok<GFLD>
wire(mdl, rph.Outport(2), gph.Inport(2));
for k = 1:size(grdC, 1)
    q = get_param(gph.Inport(grdC{k, 3}), 'Position');
    c = [mdl '/' grdC{k, 1}];
    add_block('simulink/Sources/Constant', c, 'Value', grdC{k, 2}, ...
        'Position', [x0 + 340, q(2) - 10, x0 + 470, q(2) + 10]);
    wire(mdl, getfield(ph(c), 'Outport'), gph.Inport(grdC{k, 3})); %#ok<GFLD>
end
for k = 1:size(grdF, 1)
    q = get_param(gph.Inport(grdF{k, 2}), 'Position');
    f = [mdl '/Guard_' grdF{k, 1}];
    if strcmp(grdF{k, 1}, 'START_STOP')
        % Motor command is a 100 ms signal (5431 control): one Rate Transition to 1 ms
        add_block('simulink/Signal Routing/From', f, 'GotoTag', grdF{k, 1}, 'ShowName', 'off', ...
            'Position', [x0 + 230, q(2) - 9, x0 + 380, q(2) + 9]);
        rt = [mdl '/Guard_RT_START_STOP'];
        add_block('simulink/Signal Attributes/Rate Transition', rt, 'OutPortSampleTime', '0.001', ...
            'ShowName', 'off', 'Position', [x0 + 420, q(2) - 12, x0 + 470, q(2) + 12]);
        wire(mdl, getfield(ph(f), 'Outport'), getfield(ph(rt), 'Inport')); %#ok<GFLD>
        wire(mdl, getfield(ph(rt), 'Outport'), gph.Inport(grdF{k, 2})); %#ok<GFLD>
    else
        add_block('simulink/Signal Routing/From', f, 'GotoTag', grdF{k, 1}, 'ShowName', 'off', ...
            'Position', [x0 + 290, q(2) - 9, x0 + 470, q(2) + 9]);
        wire(mdl, getfield(ph(f), 'Outport'), gph.Inport(grdF{k, 2})); %#ok<GFLD>
    end
end
oTag = {'Torque_Command_Guarded', 'Torque_Feedback', 'GRD_Slack', 'GRD_Jam', 'GRD_SlackCount', 'GRD_SlackStride', ...
        'GRD_Tau45', 'GRD_FloorOn', 'GRD_SlackThr', 'GRD_SlackMs', 'GRD_FloorNm', 'GRD_CutOn', 'GRD_JamApNm', ...
        'GRD_JamMs', 'GRD_FbFilter', 'GRD_SwingFadeMs', 'GRD_Seq'};
oLog = {'grd_torque_cmd', 'grd_torque_fb', 'grd_slack', 'grd_jam', 'grd_slack_count', 'grd_slack_last_stride', ...
        'grd_torque_45hz', 'grd_slack_floor_on', 'grd_slack_thr_nm', 'grd_slack_ms', 'grd_slack_floor_nm', ...
        'grd_jam_cut_on', 'grd_jam_apnm', 'grd_jam_ms', 'grd_fb_filter', 'grd_swing_fade_ms', 'grd_seq'};
for k = 1:numel(oTag)
    q = get_param(gph.Outport(k), 'Position');
    g = [mdl '/Goto_' oTag{k}];
    add_block('simulink/Signal Routing/Goto', g, 'GotoTag', oTag{k}, 'ShowName', 'off', ...
        'Position', [q(1) + 40, q(2) - 8, q(1) + 230, q(2) + 8]);
    add_line(mdl, gph.Outport(k), getfield(ph(g), 'Inport')); %#ok<GFLD>
    logPort(gph.Outport(k), oLog{k});
end
writeGuardJson(fullfile(here, 'settings_guard_udp_layout.json'));
fprintf('Torque guard 5436: ''<12f'' gate, held; slack floor ON, jam cut ON, PI feedback 12 Hz (default); Controller reads Torque_Feedback / Torque_Command_Guarded.\n');

% ---------------------------------------------------------------- 8d. run 16f
% Andy Nov 24 (card 10:47 "Bench start + rebuild"; 10:53 "remove the winter thing"; 10:54 "remove 5430
% if you think nothing uses it"; 11:38 "Build 16f, remove median buffer"). 16c stopped after 71 min on
% STO: "Overload limit (0) exceeded in 0.001s (tid=0)". A standing pressure calibration (range ~11) put
% the heel-strike threshold inside the noise -> ~4300 false strikes, each running the SV estimator's
% stride code, while circBuffer1 insertion-sorted 362 values every 1 ms for a Display.
% 8d-1. Heel Strike (SID 4477): re-arm hysteresis 20 + 600 ms refractory; no strikes before calibration.
hsB = blk('4477', 'Heel Strike');
setScript(hsB, strjoin({ ...
    'function heelStrike = heelStrike_detect(is_active, data_filtered, thr_sum)', ...
    '%HEELSTRIKE_DETECT  Heel strike on the insole pressure sum (run 16f, Nov 24 2026).', ...
    '%   pSum = max(p([2 7])) + 1.5*max(p([1 3 4 5 6 8])). A strike = pSum rises to >= thr_sum, only if', ...
    '%   (a) re-armed: pSum fell below thr_sum - HYST since the last strike (16c T01: noise around a standing', ...
    '%   threshold fired ~4300 strikes; real swings drop >= 44 below thr at p5), and (b) >= REFRACT_MS since', ...
    '%   the last strike (shortest real stride T05/T06 = 1.006 s). thr_sum <= 0 (never calibrated) -> none.', ...
    '%#codegen', ...
    'HYST = 20;            % pSum counts (as 16f; 16g prep tried 10: the T05 216.2 s swing dipped only 3.2 below thr, so 10 did not help)', ...
    'REFRACT_MS = 600;     % 1 ms ticks', ...
    'pressure = data_filtered(1:8);', ...
    'pHeel = max(pressure([2 7]));', ...
    'pToe  = max(pressure([1 3 4 5 6 8]));', ...
    'pSum  = double(pHeel + 1.5 * pToe);', ...
    'thr = double(thr_sum);', ...
    'persistent armed sinceLast', ...
    'if isempty(armed), armed = false; sinceLast = REFRACT_MS; end', ...
    'if sinceLast < REFRACT_MS, sinceLast = sinceLast + 1; end', ...
    'heelStrike = false;', ...
    'if thr > 0', ...
    '    if pSum < thr - HYST', ...
    '        armed = true;', ...
    '    elseif armed && pSum >= thr', ...
    '        armed = false;                       % the rising edge is used up either way (as in AFO)', ...
    '        if is_active && sinceLast >= REFRACT_MS', ...
    '            heelStrike = true;', ...
    '            sinceLast = 0;', ...
    '        end', ...
    '    end', ...
    'else', ...
    '    armed = false;', ...
    'end', ...
    'end'}, newline));
% 8d-2. pressure calibration (SID 4452): threshold only from an accepted 30 s window (range >= 100);
% new output 2 cal_ok -> Terminator, logged 'pressure_cal_ok'. Output 1 keeps its wiring (Goto4).
pcB = blk('4452', 'pressure calibration');
setScript(pcB, strjoin({ ...
    'function [thr_sum_out, cal_ok] = pressure_heel_Calib(trigger, data_filtered, thr_percentage, t, check_window_t)', ...
    '%PRESSURE_HEEL_CALIB  Heel-strike threshold from a calibration walk (run 16f, Nov 24 2026).', ...
    '%   Rising edge of trigger (page Calibrate, 5431) starts a check_window_t (30 s) window tracking min/max of', ...
    '%   pSum. At the end the threshold min + thr_percentage*(max - min) is ACCEPTED only if max - min >= MIN_RANGE,', ...
    '%   else the previous threshold is kept (16c T01: standing calibration, range ~11 -> ~4300 false strikes;', ...
    '%   walking calibrations 540-800). The threshold no longer moves live during the window. 0 before the first', ...
    '%   accepted calibration (no strikes), as before. cal_ok: 0 never accepted, 1 accepted, -1 rejected, 2 calibrating.', ...
    '%#codegen', ...
    'MIN_RANGE = 100;      % pSum counts', ...
    'pressure_all = data_filtered(1:8);', ...
    'p1 = max(pressure_all([2 7]));  p2 = max(pressure_all([1 3 4 5 6 8]));', ...
    'pressure = double(p1 + 1.5 * p2);', ...
    'persistent min_val max_val isActive startTime prevTrig thr status', ...
    'if isempty(min_val)', ...
    '    min_val = 0; max_val = 0; isActive = false; startTime = 0; prevTrig = false; thr = 0; status = 0;', ...
    'end', ...
    'currTrig = (trigger ~= 0);  isRising = currTrig && ~prevTrig;', ...
    'if isRising, isActive = true; startTime = t; min_val = pressure; max_val = pressure; status = 2; end', ...
    'if isActive', ...
    '    if (t - startTime) <= check_window_t', ...
    '        min_val = min(min_val, pressure);  max_val = max(max_val, pressure);', ...
    '    else', ...
    '        isActive = false;', ...
    '        if max_val - min_val >= MIN_RANGE', ...
    '            thr = min_val + double(thr_percentage) * (max_val - min_val);', ...
    '            status = 1;', ...
    '        else', ...
    '            status = -1;', ...
    '        end', ...
    '    end', ...
    'end', ...
    'thr_sum_out = thr;', ...
    'cal_ok = status;', ...
    'prevTrig = currTrig;', ...
    'end'}, newline));
svSys = get_param(pcB, 'Parent');
pcPh = ph(pcB);
assert(numel(pcPh.Outport) == 2, 'make_afo_r1:16f', 'pressure calibration: expected 2 outputs after the script change');
q = get_param(pcPh.Outport(2), 'Position');
tCal = [svSys '/Term_pressure_cal_ok'];
add_block('simulink/Sinks/Terminator', tCal, 'ShowName', 'off', 'Position', [q(1) + 30, q(2) - 7, q(1) + 44, q(2) + 7]);
add_line(svSys, pcPh.Outport(2), getfield(ph(tCal), 'Inport')); %#ok<GFLD>
logPort(pcPh.Outport(2), 'pressure_cal_ok');
% 8d-4. Winter test path (Clock -> MATLAB Function5 -> Gain9 -> winterAnkleFastSmooth -> Gain2) into the
% unselected input of Manual Switch1 (root, sw 0 -> Product1) and Manual Switch11 (Controller, sw 1 -> PID).
% Each switch is replaced by a line from its selected source to its destinations (name/logging copied).
ctrl = blk('2231', 'Controller');
dropSwitch(mdl, blk('5076', 'Manual Switch1'), '0', ...
    {blk('5107', 'Clock'), blk('5109', 'MATLAB Function5'), blk('5108', 'Gain9'), ...
     blk('5110', 'winterAnkleFastSmooth'), blk('5111', 'Gain2')});
dropSwitch(ctrl, blk('2627', 'Manual Switch11'), '1', ...
    {blk('5102', 'Clock'), blk('5104', 'MATLAB Function5'), blk('5103', 'Gain9'), ...
     blk('5105', 'winterAnkleFastSmooth'), blk('5106', 'Gain2')});
% 8d-5. unused 5430 receiver: UDP Receive2 -> Byte Unpacking1 -> DTC3 -> Demux1 -> 5 Gotos without a From.
% (Its copies made above for 5434/5435/5436 stay.) UDP Receive1 (5431 control) is not touched.
d5430 = {blk('4970', 'UDP Receive2'), blk('4963', 'Byte Unpacking1'), blk('4981', 'Data Type Conversion3'), ...
         blk('4964', 'Demux1'), blk('4976', 'Goto15'), blk('4975', 'Goto7'), blk('4974', 'Goto5'), ...
         blk('4973', 'Goto2'), blk('4972', 'Goto1')};
assert(strcmp(get_param(d5430{1}, 'localPort'), '5430'), 'make_afo_r1:16f', 'UDP Receive2 is not the 5430 receiver');
for k = 5:numel(d5430)
    tg = get_param(d5430{k}, 'GotoTag');
    F = find_system(mdl, 'LookUnderMasks', 'all', 'FollowLinks', 'on', 'IncludeCommented', 'on', 'BlockType', 'From', 'GotoTag', tg);
    assert(isempty(F), 'make_afo_r1:16f', 'Goto %s (%s) has a From; 5430 chain is used. Stopping.', d5430{k}, tg);
end
removeDead(mdl, d5430);
% 8d-6. SV median buffer: circBuffer1 (copies + insertion-sorts 362 values every 1 ms) -> Display1 only.
cb1 = blk('4435', 'circBuffer1');
dCb = {cb1, blk('4434', 'Display1'), blk('4438', 'Constant2'), blk('4439', 'Constant11')};
cbIn = get_param(cb1, 'PortConnectivity');
for k = 1:numel(cbIn)                       % From blocks that feed only circBuffer1 go too
    if isempty(cbIn(k).SrcBlock) || cbIn(k).SrcBlock < 0, continue; end
    sb = cbIn(k).SrcBlock;
    if strcmp(get_param(sb, 'BlockType'), 'From') && onlyFeeds(sb, cb1), dCb{end + 1} = getfullname(sb); end %#ok<AGROW>
end
removeDead(svSys, dCb);
% 8d-3. Overload Options (slrealtimetgmanagement): up to 20 overloads per task before the app stops
% (was 0: the first late tick stopped 16c), and the task TET is logged, at 1 ms and 10 ms.
load_system('slrealtimetgmanagement');
tBox = [gBox(1), gBox(4) + 40, gBox(1) + 700, gBox(4) + 300];
addArea(mdl, 'Timing (run 16f): overload tolerance 20 per task, TET logged', tBox);
x0 = tBox(1);  y0 = tBox(2);
ooRate = {'1ms', 'Drive_Enabled'; '10ms', 'BIF_Valid'};     % TID: any signal of the task's rate
for k = 1:2
    yk = y0 + 50 + 110 * (k - 1);
    fr = [mdl '/OO_TID_' ooRate{k, 1}];
    add_block('simulink/Signal Routing/From', fr, 'GotoTag', ooRate{k, 2}, 'ShowName', 'off', ...
        'Position', [x0 + 30, yk + 28, x0 + 190, yk + 46]);
    oo = [mdl '/Overload Options ' ooRate{k, 1}];
    add_block('slrealtimetgmanagement/Overload Options', oo, 'Position', [x0 + 260, yk, x0 + 395, yk + 74]);
    set_param(oo, 'maxOverloadSrc', 'Tunable Parameter', 'maxOverload', '20', 'startupDurSrc', 'Tunable Parameter', ...
        'startupDur', '1', 'TETFlag', 'on');
    oph = ph(oo);
    if numel(oph.Outport) ~= 2, Simulink.Block.eval(oo); oph = ph(oo); end   % mask init adds the TET port
    assert(numel(oph.Inport) == 1 && numel(oph.Outport) == 2, 'make_afo_r1:16f', '%s: expected 1 input / 2 outputs with TET on', oo);
    wire(mdl, getfield(ph(fr), 'Outport'), oph.Inport(1)); %#ok<GFLD>
    lgN = {['overload_count_' ooRate{k, 1}], ['tet_' ooRate{k, 1}]};
    for o = 1:2
        q = get_param(oph.Outport(o), 'Position');
        t = [mdl '/Term_' lgN{o}];
        add_block('simulink/Sinks/Terminator', t, 'ShowName', 'off', 'Position', [x0 + 470, q(2) - 7, x0 + 484, q(2) + 7]);
        wire(mdl, oph.Outport(o), getfield(ph(t), 'Inport')); %#ok<GFLD>
        logPort(oph.Outport(o), lgN{o});
    end
end
fprintf('Run 16f: heel strike hysteresis 20 / refractory 600 ms, calibration range >= 100 (pressure_cal_ok), Overload Options 1 ms + 10 ms (max 20, TET logged), Winter path, 5430 receiver and circBuffer1 removed.\n');

% ---------------------------------------------------------------- 8e. run 16g
% The file log only records File Log blocks (Mux3 31 cols, Mux4 7 cols in Sensor Readings); port logging
% (logPort) never reaches the file. 8e-1: a third File Log in the Timing area, 1 ms, single, columns from
% the table below. Mux3 / Mux4 are not touched. fl3Extra adds 8 diagnostic columns (Andy to decide).
fl3Extra = false;                                  % <- Andy: true adds guard slack/jam, standstill gain, BIF M 100 Hz, bif_dbg1k
if strcmp(getenv('AFO_FL3_EXTRA'), '1'), fl3Extra = true; end    % test override only
fl3 = { ...  % column name,                  Goto tag (source),   source rate (s), width
    'tet_1ms',                      'TIM_Tet_1ms',       0.001, 1; ...
    'overload_count_1ms',           'TIM_Ovl_1ms',       0.001, 1; ...
    'tet_10ms',                     'TIM_Tet_10ms',      0.01,  1; ...
    'overload_count_10ms',          'TIM_Ovl_10ms',      0.01,  1; ...
    'pressure_cal_ok',              'Pressure_Cal_Ok',   0.001, 1; ...
    'assist_ramp_cap',              'ASR_Cap',           0.001, 1; ...    % 8e-3 Assist Ramp
    'assist_ramp_active',           'ASR_Active',        0.001, 1; ...
    'assist_level_applied',         'Assistance_Level_Ramped', 0.001, 1; ...    % the capped level Product1 uses
    'swing_gain',                   'SWG_Gain',          0.001, 1; ...    % 8e-4 Swing Gain (run 16g, swing zero)
    'swing_flag',                   'SWG_Flag',          0.001, 1};
if fl3Extra
    fl3 = [fl3; { ...
    'grd_slack',                    'GRD_Slack',         0.001, 1; ...
    'grd_jam',                      'GRD_Jam',           0.001, 1; ...
    'standstill_gain',              'SS_Gain',           0.001, 1; ...
    'estimated_ankle_moment_100hz', 'BIF_M100',          0.001, 1; ...
    'bif_dbg1k',                    'BIF_Dbg1k',         0.001, 4}];
end
% sources: Overload Options outputs (Terminators -> Gotos), pressure calibration out 2 (Terminator ->
% global Goto); with fl3Extra the Bi-LSTM out 6/7 Terminators -> Gotos. GRD_* / SS_Gain Gotos exist.
toGoto = @(sys, term, tag, vis) termToGoto(sys, term, tag, vis);
toGoto(mdl, [mdl '/Term_tet_1ms'], 'TIM_Tet_1ms', 'local');
toGoto(mdl, [mdl '/Term_overload_count_1ms'], 'TIM_Ovl_1ms', 'local');
toGoto(mdl, [mdl '/Term_tet_10ms'], 'TIM_Tet_10ms', 'local');
toGoto(mdl, [mdl '/Term_overload_count_10ms'], 'TIM_Ovl_10ms', 'local');
toGoto(svSys, [svSys '/Term_pressure_cal_ok'], 'Pressure_Cal_Ok', 'global');
if fl3Extra
    toGoto(mdl, [mdl '/Term_estimated_ankle_moment_100hz'], 'BIF_M100', 'local');
    toGoto(mdl, [mdl '/Term_bif_dbg1k'], 'BIF_Dbg1k', 'local');
end
nC = size(fl3, 1);
tA = findAnnotation(mdl, 'Timing (run 16f)');
tBox = get_param(tA, 'Position');
tBox(3) = tBox(1) + 1180;  tBox(4) = max(tBox(4), tBox(2) + 60 + 40 * nC);
set_param(tA, 'Position', tBox, 'Text', 'Timing (run 16f/16g): overload tolerance 20 per task, TET + calibration status in File Log Timing');
x0 = tBox(1);  y0 = tBox(2);
mx = [mdl '/Mux_Timing'];
add_block('simulink/Signal Routing/Mux', mx, 'Inputs', num2str(nC), 'ShowName', 'off', ...
    'Position', [x0 + 960, y0 + 40, x0 + 965, y0 + 40 + 40 * nC]);
mph = ph(mx);
for k = 1:nC
    q = get_param(mph.Inport(k), 'Position');
    fr = [mdl '/FL3_' fl3{k, 1}];
    add_block('simulink/Signal Routing/From', fr, 'GotoTag', fl3{k, 2}, 'ShowName', 'off', ...
        'Position', [x0 + 620, q(2) - 9, x0 + 770, q(2) + 9]);
    src = getfield(ph(fr), 'Outport'); %#ok<GFLD>
    if fl3{k, 3} > 0.001                           % 10 ms -> 1 ms, held
        rt = [mdl '/FL3_RT_' fl3{k, 1}];
        add_block('simulink/Signal Attributes/Rate Transition', rt, 'OutPortSampleTime', '0.001', ...
            'ShowName', 'off', 'Position', [x0 + 790, q(2) - 12, x0 + 830, q(2) + 12]);
        wire(mdl, src, getfield(ph(rt), 'Inport')); %#ok<GFLD>
        src = getfield(ph(rt), 'Outport'); %#ok<GFLD>
    end
    cs = [mdl '/FL3_single_' fl3{k, 1}];
    add_block('simulink/Signal Attributes/Data Type Conversion', cs, 'OutDataTypeStr', 'single', ...
        'ShowName', 'off', 'Position', [x0 + 860, q(2) - 10, x0 + 920, q(2) + 10]);
    wire(mdl, src, getfield(ph(cs), 'Inport')); %#ok<GFLD>
    wire(mdl, getfield(ph(cs), 'Outport'), mph.Inport(k)); %#ok<GFLD>
end
load_system('slrealtimeloglib');
fl = [mdl '/File Log Timing'];
yc = y0 + 40 + 20 * nC;
add_block('slrealtimeloglib/File Log', fl, 'Position', [x0 + 1030, yc - 29, x0 + 1130, yc + 29]);
set_param(fl, 'decimation', '1', 'inputProcessing', 'Elements as channels (sample based)');
wire(mdl, mph.Outport(1), getfield(ph(fl), 'Inport')); %#ok<GFLD>
% 8e-2. cleanup (Andy Nov 24 11:50 "also the median thing"): circBuffer2 (same 2-sample mean as circBuffer,
% read by nothing), SV Estimator out 4 'SV_mean' + root Goto19 [SV_mean] (no From), SV Estimator/Goto14 [SV]
% (local, no From since 16f). SV keeps reaching bus col 1 and SV_error via out 2 -> root Goto10 [SV].
removeDead(mdl, {blk('4989', 'Goto19')});
cb2 = blk('4986', 'circBuffer2');
dSv = {cb2, blk('4987', 'SV_mean'), blk('4421', 'Goto14')};
assert(strcmp(get_param(dSv{2}, 'Port'), '4'), 'make_afo_r1:16g', 'SV_mean is not SV Estimator out 4');
cbIn = get_param(cb2, 'PortConnectivity');
for k = 1:numel(cbIn)                       % From blocks that feed only circBuffer2 go too
    if isempty(cbIn(k).SrcBlock) || cbIn(k).SrcBlock < 0, continue; end
    sb = cbIn(k).SrcBlock;
    if strcmp(get_param(sb, 'BlockType'), 'From') && onlyFeeds(sb, cb2), dSv{end + 1} = getfullname(sb); end %#ok<AGROW>
end
removeDead(svSys, dSv);
svPh = ph(get_param(svSys, 'Handle'));
svOut = {'pSum', 'Goto4'; 'SV_estimated', 'Goto10'; 'Heel_Strike', 'Goto9'};
assert(numel(svPh.Outport) == size(svOut, 1), 'make_afo_r1:16g', 'SV Estimator: expected %d outputs', size(svOut, 1));
for k = 1:size(svOut, 1)
    op = find_system(svSys, 'SearchDepth', 1, 'BlockType', 'Outport', 'Port', num2str(k));
    d = get_param(get_param(svPh.Outport(k), 'Line'), 'DstBlockHandle');
    assert(strcmp(get_param(op{1}, 'Name'), svOut{k, 1}) && strcmp(get_param(d(1), 'Name'), svOut{k, 2}), ...
        'make_afo_r1:16g', 'SV Estimator out %d is %s -> %s, expected %s -> %s', k, get_param(op{1}, 'Name'), ...
        get_param(d(1), 'Name'), svOut{k, 1}, svOut{k, 2});
end
% 8e-3. Assist Ramp (Andy Nov 24 4:00 PM: "a fade in for assistance level ... only 1 or 0.5 per step when
% turning it on ... not during the test, but only when turning the assistance on. off should still be
% immediate off"; 4:04 PM: done "when it meet the assistnace"). round1/assist_ramp.m between the LATCHED
% level (Goto11 [Assistance_Level] from MATLAB Function2, latched at each heel strike in every mode) and
% Product1: From34 now reads [Assistance_Level_Ramped]. Applied = min(live latched level, cap), cap +=
% ramp_step per heel strike (5435 index 14, default 1 %/strike) until cap >= the live level. Nothing feeds
% the ramped value back to RL-AAN / the latch. Bus col 27 (From28) keeps showing the latched level.
rBox = [tBox(3) + 40, tBox(2), tBox(3) + 40 + 900, tBox(2) + 320];
addArea(mdl, 'Assist ramp (run 16g): fade-in after Assist ON, ramp_step in % per heel strike (5435 index 14)', rBox);
x0 = rBox(1);  y0 = rBox(2);
ar = [mdl '/Assist Ramp'];
add_block('simulink/User-Defined Functions/MATLAB Function', ar);
setScript(ar, strjoin({ ...
    'function [level_out, cap, ramping] = fcn(latched, assist, motor, heel, ramp_step)', ...
    '% run 16g: assistance fade-in after Assist ON (round1/assist_ramp.m), 1 ms. Off stays immediate (Assistance_Signal gate in MATLAB Function7).', ...
    '[level_out, cap, ramping] = assist_ramp(latched, assist, motor, heel, ramp_step);'}, newline));
set_param(ar, 'Position', [x0 + 440, y0 + 40, x0 + 620, y0 + 240]);    % 5 inputs 40 apart: rows y0+60 ... y0+220
arph = ph(ar);
arIn = {'Assistance_Level', 0; 'Assistance_Signal', 1; 'START_STOP', 1; 'Heel_Strike', 0; 'ADV_RampStep', 0};   % tag, 100 ms -> RT
for k = 1:size(arIn, 1)
    q = get_param(arph.Inport(k), 'Position');
    fr = [mdl '/AR_' arIn{k, 1}];
    add_block('simulink/Signal Routing/From', fr, 'GotoTag', arIn{k, 1}, 'ShowName', 'off', ...
        'Position', [x0 + 30, q(2) - 9, x0 + 230, q(2) + 9]);
    if arIn{k, 2}                                   % 5431 commands are 100 ms: one Rate Transition to 1 ms
        rt = [mdl '/AR_RT_' arIn{k, 1}];
        add_block('simulink/Signal Attributes/Rate Transition', rt, 'OutPortSampleTime', '0.001', ...
            'ShowName', 'off', 'Position', [x0 + 300, q(2) - 12, x0 + 350, q(2) + 12]);
        wire(mdl, getfield(ph(fr), 'Outport'), getfield(ph(rt), 'Inport')); %#ok<GFLD>
        wire(mdl, getfield(ph(rt), 'Outport'), arph.Inport(k)); %#ok<GFLD>
    else
        wire(mdl, getfield(ph(fr), 'Outport'), arph.Inport(k)); %#ok<GFLD>
    end
end
arOut = {'Assistance_Level_Ramped', 'assist_level_applied'; 'ASR_Cap', 'assist_ramp_cap'; 'ASR_Active', 'assist_ramp_active'};
for k = 1:size(arOut, 1)
    q = get_param(arph.Outport(k), 'Position');
    g = [mdl '/Goto_' arOut{k, 1}];
    add_block('simulink/Signal Routing/Goto', g, 'GotoTag', arOut{k, 1}, 'ShowName', 'off', ...
        'Position', [x0 + 670, q(2) - 8, x0 + 860, q(2) + 8]);
    add_line(mdl, arph.Outport(k), getfield(ph(g), 'Inport')); %#ok<GFLD>
    logPort(arph.Outport(k), arOut{k, 2});
end
f34 = blk('4527', 'From34');
assert(strcmp(get_param(f34, 'GotoTag'), 'Assistance_Level'), 'make_afo_r1:16g', 'From34 is not [Assistance_Level]');
d34 = get_param(get_param(getfield(get_param(f34, 'PortHandles'), 'Outport'), 'Line'), 'DstBlockHandle'); %#ok<GFLD>
assert(strcmp(get_param(d34, 'Name'), 'Product1'), 'make_afo_r1:16g', 'From34 does not feed Product1');
set_param(f34, 'GotoTag', 'Assistance_Level_Ramped');
% 8e-4. Swing zero (Andy Nov 30 4:28 PM: "we need to update the assistance so it provide absolutely 0 during swing.
% so we command 0 torque during swing, but with a fade out"; decision card: variant A, "0 Nm, slack floor off in
% swing"; study round1\swing16h). round1/swing_gain_zero.m between MATLAB Function7's [Torque_Command] (assist ramp
% + standstill fade + Assistance_Signal already in) and the Torque Guard (reads [Torque_Command_Swing]): toe-off =
% 12 Hz pSum < 15 % of the previous stride's peak, >= 30 % of the previous stride; gain 1 -> 0 over swing_fade_ms
% (5436 [11], default 100; -1 = off = unchanged; 0 = hard cut), 0 until heel strike, 1 at the heel strike.
% swing_fade_ms comes from the guard's gate through a 1 ms Unit Delay (the guard reads this block's flag: no loop).
wBox = [rBox(3) + 40, rBox(2), rBox(3) + 40 + 900, rBox(2) + 280];
addArea(mdl, 'Swing zero (run 16g): 0 Nm in swing, fade-out swing_fade_ms after toe-off (5436 index 11)', wBox);
x0 = wBox(1);  y0 = wBox(2);
sg = [mdl '/Swing Gain'];
add_block('simulink/User-Defined Functions/MATLAB Function', sg);
setScript(sg, strjoin({ ...
    'function [cmd_swing, swing_gain, swing_flag] = fcn(cmd, p_all, heel, fade_ms)', ...
    '% run 16g: 0 Nm in swing with a fade-out after toe-off (round1/swing_gain_zero.m), 1 ms. fade_ms -1 = off (command unchanged).', ...
    '[cmd_swing, swing_gain, swing_flag] = swing_gain_zero(cmd, p_all, heel, fade_ms);'}, newline));
set_param(sg, 'Position', [x0 + 440, y0 + 40, x0 + 620, y0 + 200]);    % 4 inputs 40 apart: rows y0+60 ... y0+180
sgph = ph(sg);
sgIn = {'Torque_Command', 0; 'p_all', 0; 'Heel_Strike', 0; 'GRD_SwingFadeMs', 1};   % tag, 1 = through a 1 ms Unit Delay
for k = 1:size(sgIn, 1)
    q = get_param(sgph.Inport(k), 'Position');
    fr = [mdl '/SG_' sgIn{k, 1}];
    add_block('simulink/Signal Routing/From', fr, 'GotoTag', sgIn{k, 1}, 'ShowName', 'off', ...
        'Position', [x0 + 30, q(2) - 9, x0 + 230, q(2) + 9]);
    if sgIn{k, 2}
        ud = [mdl '/SG_Delay_' sgIn{k, 1}];
        add_block('simulink/Discrete/Unit Delay', ud, 'InitialCondition', '100', 'SampleTime', '0.001', ...
            'ShowName', 'off', 'Position', [x0 + 300, q(2) - 15, x0 + 340, q(2) + 15]);
        wire(mdl, getfield(ph(fr), 'Outport'), getfield(ph(ud), 'Inport')); %#ok<GFLD>
        wire(mdl, getfield(ph(ud), 'Outport'), sgph.Inport(k)); %#ok<GFLD>
    else
        wire(mdl, getfield(ph(fr), 'Outport'), sgph.Inport(k)); %#ok<GFLD>
    end
end
sgOut = {'Torque_Command_Swing', 'torque_cmd_swing'; 'SWG_Gain', 'swing_gain'; 'SWG_Flag', 'swing_flag'};
for k = 1:size(sgOut, 1)
    q = get_param(sgph.Outport(k), 'Position');
    g = [mdl '/Goto_' sgOut{k, 1}];
    add_block('simulink/Signal Routing/Goto', g, 'GotoTag', sgOut{k, 1}, 'ShowName', 'off', ...
        'Position', [x0 + 670, q(2) - 8, x0 + 860, q(2) + 8]);
    add_line(mdl, sgph.Outport(k), getfield(ph(g), 'Inport')); %#ok<GFLD>
    logPort(sgph.Outport(k), sgOut{k, 2});
end
fprintf('Run 16g: File Log Timing (%d columns: %s); circBuffer2, SV_mean, Goto19, Goto14 removed; Assist Ramp feeds Product1; Swing Gain feeds the Torque Guard.\n', ...
    size(fl3, 1), strjoin(fl3(:, 1)', ', '));

% ---------------------------------------------------------------- 4. path
% round1 first, so its guarded rt_* copies shadow the ones in rt_gpr
set_param(mdl, 'InitFcn', [ ...
    'addpath(fullfile(fileparts(get_param(bdroot, ''FileName'')), ''rt_gpr''));' newline ...
    'addpath(fullfile(fileparts(get_param(bdroot, ''FileName'')), ''rt_bif_1k''));' newline ...
    'addpath(fullfile(fileparts(get_param(bdroot, ''FileName'')), ''round1''));']);

save_system(mdl);
fprintf('Saved %s\n', dst);
fprintf('Next: open it, Ctrl+D to update the diagram, then run test_afo_r1.\n');
end

% ======================================================================
function path = checkedBlock(mdl, sid, name)
path = Simulink.ID.getFullName([mdl ':' sid]);
actual = get_param(path, 'Name');
if ~strcmp(actual, name)
    error('make_afo_r1:block', 'SID %s is "%s", expected "%s". AFO.slx changed; stopping.', sid, actual, name);
end
end

function dropSwitch(sys, sw, selSw, dead)
% run 16f: replace Manual Switch sw (sw = selSw selects input 1 for '1', input 2 for '0') by a line
% from its selected source to all its destinations; then remove the dead chain feeding the other input.
assert(strcmp(get_param(sw, 'sw'), selSw), 'make_afo_r1:16f', '%s: sw is %s, expected %s', sw, get_param(sw, 'sw'), selSw);
p = get_param(sw, 'PortHandles');
selIn = 1 + strcmp(selSw, '0');  deadIn = 3 - selIn;
lSel = get_param(p.Inport(selIn), 'Line');  lOut = get_param(p.Outport(1), 'Line');
src = get_param(lSel, 'SrcPortHandle');
srcName = get_param(lSel, 'Name');
dst = get_param(lOut, 'DstPortHandle');  dst = dst(dst > 0);
outName = get_param(lOut, 'Name');
logS = {get_param(p.Outport(1), 'DataLogging'), get_param(p.Outport(1), 'DataLoggingNameMode'), get_param(p.Outport(1), 'DataLoggingName')};
deadSrc = getfullname(get_param(get_param(p.Inport(deadIn), 'Line'), 'SrcBlockHandle'));
assert(any(strcmp(dead, deadSrc)), 'make_afo_r1:16f', '%s: unselected input comes from %s, not the Winter chain', sw, deadSrc);
delete_line(lSel);  delete_line(lOut);  delete_line(get_param(p.Inport(deadIn), 'Line'));
delete_block(sw);
for d = dst(:)'
    l = wire(sys, src, d);
    nm = outName; if isempty(nm), nm = srcName; end
    if ~isempty(nm), set_param(l, 'Name', nm); end
end
if strcmp(logS{1}, 'on')   % the switch output was logged: log the source port the same way
    set_param(src, 'DataLogging', 'on', 'DataLoggingNameMode', logS{2}, 'DataLoggingName', logS{3});
end
removeDead(sys, dead);
end

function termToGoto(sys, term, tag, vis)
% run 16g: replace a Terminator by a Goto (same row, 110 px wide) on the same source port
assert(strcmp(get_param(term, 'BlockType'), 'Terminator'), 'make_afo_r1:16g', '%s is not a Terminator', term);
l = get_param(getfield(get_param(term, 'PortHandles'), 'Inport'), 'Line'); %#ok<GFLD>
src = get_param(l, 'SrcPortHandle');
p = get_param(term, 'Position');
delete_line(l);  delete_block(term);
g = [sys '/Goto_' tag];
c = (p(2) + p(4)) / 2;
add_block('simulink/Signal Routing/Goto', g, 'GotoTag', tag, 'TagVisibility', vis, 'ShowName', 'off', ...
    'Position', [p(1), c - 8, p(1) + 110, c + 8]);
wire(sys, src, getfield(get_param(g, 'PortHandles'), 'Inport')); %#ok<GFLD>
end

function removeDead(sys, blocks)
% run 16f: delete blocks after checking every output goes only into the same set (or to sinks inside it)
for i = 1:numel(blocks)
    assert(onlyFeeds(get_param(blocks{i}, 'Handle'), blocks), 'make_afo_r1:16f', ...
        '%s feeds a block outside the dead set; not removed. Stopping.', blocks{i});
end
for i = 1:numel(blocks)
    lh = get_param(blocks{i}, 'LineHandles');
    L = [lh.Inport(:); lh.Outport(:)];
    for l = L(L > 0)'
        if ishandle(l), delete_line(l); end
    end
end
for i = 1:numel(blocks), delete_block(blocks{i}); end
end

function ok = onlyFeeds(h, set)
% true if every output line of block h goes only to blocks in set (paths or a single path / handle)
if ~iscell(set), set = {getfullname(set)}; end
setH = cellfun(@(b) get_param(b, 'Handle'), set);
ok = true;
p = get_param(h, 'PortHandles');
for o = p.Outport(:)'
    l = get_param(o, 'Line');
    if l < 0, continue; end
    d = get_param(l, 'DstBlockHandle');
    ok = ok && all(ismember(d(d > 0), setH));
end
end

function setScript(blockPath, script)
chart = sfroot().find('-isa', 'Stateflow.EMChart', 'Path', blockPath);
assert(numel(chart) == 1, 'make_afo_r1:chart', 'No MATLAB Function block at %s', blockPath);
chart.Script = script;
end

function l = wire(sys, sp, dp, xb)
% Line from port sp to port dp. Straight when the ports line up; otherwise one
% vertical segment at x = xb (or halfway when xb is not given).
l = add_line(sys, sp, dp);
a = get_param(sp, 'Position');  b = get_param(dp, 'Position');
if abs(a(2) - b(2)) > 0.5
    if nargin < 4 || isempty(xb), xb = round((a(1) + b(1)) / 2); end
    set_param(l, 'Points', [a; xb, a(2); xb, b(2); b]);
end
end

function g = tapGoto(sys, name, tag, srcBlock, pos)
% Goto at pos fed by a branch of srcBlock's (single) output line.
g = [sys '/' name];
add_block('simulink/Signal Routing/Goto', g, 'GotoTag', tag, 'ShowName', 'off', 'Position', pos);
sp = getfield(get_param(srcBlock, 'PortHandles'), 'Outport'); %#ok<GFLD>
add_line(sys, sp, getfield(get_param(g, 'PortHandles'), 'Inport'), 'autorouting', 'smart'); %#ok<GFLD>
end

function moveBy(blocks, d)
for i = 1:numel(blocks)
    p = get_param(blocks{i}, 'Position');
    set_param(blocks{i}, 'Position', p + [d(1) d(2) d(1) d(2)]);
end
end

function rerouteBlock(b)
% re-route every line on block b (after a move) so no stale bends are left
lh = get_param(b, 'LineHandles');
L = [lh.Inport(:); lh.Outport(:)];
L = L(L > 0);
if ~isempty(L)
    try
        Simulink.BlockDiagram.routeLine(L);
    catch err
        fprintf('  (route %s: %s)\n', get_param(b, 'Name'), err.message);
    end
end
end

function addArea(sys, text, pos)
% area in the style of the existing ones (same colours). R2024b: AnnotationType
% is read-only after creation, so make it as a built-in Area block.
A = find_system(sys, 'SearchDepth', 1, 'FindAll', 'on', 'Type', 'annotation');
ref = A(arrayfun(@(h) strcmp(get_param(h, 'AnnotationType'), 'area_annotation'), A));
h = add_block('built-in/Area', [sys '/' text], 'Position', pos);
if ~isempty(ref)
    try
        set_param(h, 'ForegroundColor', get_param(ref(1), 'ForegroundColor'));
        set_param(h, 'BackgroundColor', get_param(ref(1), 'BackgroundColor'));
    catch err
        fprintf('  (area colour %s: %s)\n', text, err.message);
    end
end
end

function logPort(ph, name)
% log under 'name' (same names as run 9) without putting a label on the line
set_param(ph, 'DataLogging', 'on');
set_param(ph, 'DataLoggingNameMode', 'Custom', 'DataLoggingName', name);
end

function alignToSource(b)
% move block b up/down so its first input sits on its source port's row
ip = getfield(get_param(b, 'PortHandles'), 'Inport'); %#ok<GFLD>
l = get_param(ip(1), 'Line');
if l <= 0, return; end
a = get_param(get_param(l, 'SrcPortHandle'), 'Position');
c = get_param(ip(1), 'Position');
moveBy({b}, [0, a(2) - c(2)]);
end

function widenFrom(sys, b, w)
% widen a From block so its tag shows: left edge first, else right edge (run 15);
% if neither has room it stays as it is (cosmetic only) and says so
if widenLeft(sys, b, w) || widenRight(sys, b, w), return; end
fprintf('  (%s: no room to widen to %d px; tag text clipped)\n', get_param(b, 'Name'), w);
end

function ok = widenLeft(sys, b, w)
% widen block b to width w by moving its left edge, only if that keeps >= 10 px from
% every other block at this level and stays inside the area box that holds it
p = get_param(b, 'Position');
ok = p(3) - p(1) >= w;
if ok, return; end
cand = [p(3) - w, p(2), p(3), p(4)];
if ~roomFor(sys, b, p, cand), return; end
set_param(b, 'Position', cand);
ok = true;
end

function ok = widenRight(sys, b, w)
% same, moving the right edge; also needs the output line's next point >= 10 px to the right
p = get_param(b, 'Position');
ok = p(3) - p(1) >= w;
if ok, return; end
cand = [p(1), p(2), p(1) + w, p(4)];
if ~roomFor(sys, b, p, cand), return; end
lh = get_param(b, 'LineHandles');
if ~isempty(lh.Outport) && lh.Outport(1) > 0
    pts = get_param(lh.Outport(1), 'Points');
    if size(pts, 1) >= 2 && cand(3) + 10 > pts(2, 1), return; end
end
set_param(b, 'Position', cand);
ok = true;
end

function ok = roomFor(sys, b, p, cand)
% cand keeps >= 10 px from every other block at this level, and the edge that moves stays
% >= 10 px inside the area holding p
ok = false;
B = setdiff(find_system(sys, 'SearchDepth', 1, 'Type', 'block'), {sys, b});
for i = 1:numel(B)
    r = get_param(B{i}, 'Position');
    if cand(1) < r(3) + 10 && r(1) < cand(3) + 10 && cand(2) < r(4) + 10 && r(2) < cand(4) + 10, return; end
end
A = find_system(sys, 'SearchDepth', 1, 'FindAll', 'on', 'Type', 'annotation');
for h = A(:)'
    if ~strcmp(get_param(h, 'AnnotationType'), 'area_annotation'), continue; end
    r = get_param(h, 'Position');
    inOld = p(1) >= r(1) && p(3) <= r(3) && p(2) >= r(2) && p(4) <= r(4);
    if inOld && ((cand(1) < p(1) && cand(1) < r(1) + 10) || (cand(3) > p(3) && cand(3) > r(3) - 10)), return; end
end
ok = true;
end

function pos = freeSpot(sys, b, wh)
% a wh(1) x wh(2) spot next to block b with >= 12 px to every block at this level
% (right-below, right-above, below, above, left-below); the first one if none is free
p = get_param(b, 'Position');
xy = [p(3) + 20, p(4) + 8; p(3) + 20, p(2) - 8 - wh(2); p(1), p(4) + 12; p(1), p(2) - 12 - wh(2); ...
      p(1) - 20 - wh(1), p(4) + 8];
B = setdiff(find_system(sys, 'SearchDepth', 1, 'Type', 'block'), {sys});
R = cell2mat(cellfun(@(x) get_param(x, 'Position'), B, 'UniformOutput', false));
pos = [xy(1, :), xy(1, :) + wh];
for i = 1:size(xy, 1)
    c = [xy(i, :), xy(i, :) + wh];
    hit = c(1) < R(:, 3) + 12 & R(:, 1) < c(3) + 12 & c(2) < R(:, 4) + 12 & R(:, 2) < c(4) + 12;
    if ~any(hit), pos = c; return; end
end
fprintf('  (no free spot next to %s; Goto placed right-below)\n', get_param(b, 'Name'));
end

function writeSettingsJson(file)
f = @(i, n, u, d) struct('index', i, 'name', n, 'unit', u, 'rule', d);
fields = [f(0, 'magic', '', 'must be 4134'), ...
    f(1, 'version', '', 'must be 1'), ...
    f(2, 'seq', '', 'any finite; echoed as 5433 column 16 (settings_seq)'), ...
    f(3, 'side', '', '0 left / 1 right; anything else (e.g. -1) keeps the value in use'), ...
    f(4, 'body_mass_kg', 'kg', '20..200 sets weight AND BIF_mass_kg; else keep'), ...
    f(5, 'assist_mode', '', '1 RL / 3 fixed K; else keep'), ...
    f(6, 'fixed_k_pct', '%', '0..10; else keep'), ...
    f(7, 'gyro_cal_request', '', 'counter, any finite; a CHANGE re-runs the 5 s gyro bias (send the echoed value to keep)')];
st = struct('port', 5434, 'to', '192.168.7.5', 'format', '<8f', 'bytes', 32, ...
    'note', ['Settings from the OMEN page to AFO_r1 (run 14). Packet accepted only with magic and version; ' ...
    'each field taken only if valid, else the value in use is kept. Held forever, no timeout. ' ...
    'Values in use are echoed on 5433 (cols 1-4 side, weight, assist_mode, fixed_k_pct; 15 gyro_cal_request; ' ...
    '16 settings_seq; 17 bif_mass_kg).'], 'fields', fields);
fid = fopen(file, 'w');
fprintf(fid, '%s', jsonencode(st, 'PrettyPrint', true));
fclose(fid);
end

function writeAdvJson(file)
f = @(i, n, u, d) struct('index', i, 'name', n, 'unit', u, 'rule', d);
fields = [f(0, 'magic', '', 'must be 4135'), ...
    f(1, 'version', '', 'must be 1'), ...
    f(2, 'seq', '', 'any finite; echoed as 5433 column 29 (adv_seq)'), ...
    f(3, 'sv_target_min', 'm/s', '0.2..2.0 and < sv_target_max in use after this packet, else min and max both keep'), ...
    f(4, 'sv_target_max', 'm/s', '0.2..2.0 and > sv_target_min (same rule)'), ...
    f(5, 'target_step_up', 'm/s', '0..0.5; else keep'), ...
    f(6, 'target_step_down', 'm/s', '0..0.5; else keep'), ...
    f(7, 'step_up_window', 'strides', 'whole number 1..60; else keep'), ...
    f(8, 'step_down_window', 'strides', 'whole number 1..60; else keep'), ...
    f(9, 'high_assist_level', '', '0..10; else keep'), ...
    f(10, 'high_assist_strides', 'strides', 'whole number 0..200; else keep'), ...
    f(11, 'torque_p_gain', '', '0.05..3 (default 0.45); else keep; takes effect at once'), ...
    f(12, 'torque_i_gain', '', '0..5 (default 0.55); else keep; takes effect at once, a change resets the PI integrator for one step'), ...
    f(13, 'standing_still_cutoff', 'counts', '0..5000 (threshold_pressure; 0 = cutoff off); else keep'), ...
    f(14, 'assist_ramp_step', '%/strike', '0..10 (default 1); 0 = no ramp; assistance rises by this much per heel strike after Assist ON; else keep'), ...
    f(15, 'standstill_fade_ms', 'ms', '0..1000 (default 200); torque fades out/in over this time when the standing-still cutoff engages/releases; 0 = hard cut as before; else keep')];
st = struct('port', 5435, 'to', '192.168.7.5', 'format', '<16f', 'bytes', 64, ...
    'note', ['Advanced settings from the OMEN page to AFO_r1 (run 15). Packet accepted only with magic and version; ' ...
    'each field taken only if valid, else the value in use is kept. Held forever, no timeout. ' ...
    'Values in use are echoed on 5433 columns 18-28 in this order, 29 adv_seq, 30 spring_stiffness, 44 standstill_fade_ms, 45 assist_ramp_step.'], 'fields', fields);
fid = fopen(file, 'w');
fprintf(fid, '%s', jsonencode(st, 'PrettyPrint', true));
fclose(fid);
end

function writeGuardJson(file)
f = @(i, n, u, d) struct('index', i, 'name', n, 'unit', u, 'rule', d);
fields = [f(0, 'magic', '', 'must be 4136'), ...
    f(1, 'version', '', 'must be 1'), ...
    f(2, 'seq', '', 'any finite; echoed as 5433 column 43 (guard_seq)'), ...
    f(3, 'slack_floor_on', '', '0 or 1 (default 1); else keep'), ...
    f(4, 'slack_thr_nm', 'N*m', '-5..-0.05 (default -0.5); else keep'), ...
    f(5, 'slack_ms', 'ms', 'whole number 1..500 (default 20); else keep'), ...
    f(6, 'slack_floor_nm', 'N*m', '0..3 (default 0.5); else keep'), ...
    f(7, 'jam_cut_on', '', '0 or 1 (default 1); else keep'), ...
    f(8, 'jam_apnm', 'A/(N*m)', '1..50 (default 7.5); else keep'), ...
    f(9, 'jam_ms', 'ms', 'whole number 10..2000 (default 150); else keep'), ...
    f(10, 'fb_filter', '', '0 = 12 Hz torque as before (default), 1 = 45 Hz; else keep'), ...
    f(11, 'swing_fade_ms', 'ms', '-1 = off (as before 16g); 0 = hard cut; 1..300 (default 100): torque fades to 0 Nm over this time after toe-off, 0 in swing, back at heel strike; else keep')];
st = struct('port', 5436, 'to', '192.168.7.5', 'format', '<12f', 'bytes', 48, ...
    'note', ['Torque-guard settings from the OMEN page to AFO_r1 (run 16). Packet accepted only with magic and version; ' ...
    'each field taken only if valid, else the value in use is kept. Held forever, no timeout. ' ...
    'Flags and values in use are echoed on 5433 columns 31-43; 47 swing_fade_ms, 48 swing_gain (run 16g).'], 'fields', fields);
fid = fopen(file, 'w');
fprintf(fid, '%s', jsonencode(st, 'PrettyPrint', true));
fclose(fid);
end

function writeLayoutJson(E, file)
cols = struct('name', 't_model', 'tag', '', 'unit', 's', ...
    'description', 'model time, same clock as main bus 5431 column 0', 'column', 0);
for k = 1:numel(E)
    cols(k + 1) = struct('name', E(k).name, 'tag', E(k).tag, 'unit', E(k).unit, ...
        'description', E(k).description, 'column', k);
end
st = struct('port', 5433, 'format', sprintf('<%df', numel(cols)), 'period_ms', 10, ...
    'note', 'console values not on the main bus; 5431 and 5432 unchanged', 'columns', cols);
fid = fopen(file, 'w');
fprintf(fid, '%s', jsonencode(st, 'PrettyPrint', true));
fclose(fid);
end

function a = findAnnotation(mdl, startText)
% area annotation at the root whose text starts with startText
A = find_system(mdl, 'SearchDepth', 1, 'FindAll', 'on', 'Type', 'annotation');
a = [];
for h = A(:)'
    t = get_param(h, 'Text');
    if startsWith(strtrim(t), startText), a = h; return; end
end
error('make_afo_r1:area', 'No annotation "%s" at the root.', startText);
end

function box = annotationBox(mdl, startText)
box = get_param(findAnnotation(mdl, startText), 'Position');
end
