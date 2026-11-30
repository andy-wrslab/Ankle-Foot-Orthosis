function [Controlword, drive_enabled, state_code] = drive_enable_logic(Stateword)
%DRIVE_ENABLE_LOGIC  CiA-402 enable / fault-reset sequencer for the AMC drive.
%   Drop-in replacement for the "Motor Initliazation" Stateflow chart in AFO.slx
%   (same input: Stateword after Switch4; same output: Controlword).
%   Proposal only (STO thread, Nov 19 2026). Not in the model yet.
%
%   Input  Stateword : drive statusword 6041h, or 999 when the Motor button is
%                      OFF or the stall latch has tripped (Switch4 in AFO.slx).
%   Output Controlword   : 6040h value to send (double, same as the old chart).
%          drive_enabled : 1 only while the drive reports Operation Enabled AND
%                          the operator has armed it. Use it to reset/hold the
%                          torque PI and to force Target Velocity = 0 otherwise.
%          state_code    : for the log / UDP bus (see codes below).
%
%   Why: the old chart compared exact statusword values (1632/1576/1569/1571),
%   so bit 10 "target reached" and bit 9 "remote" had to match. With STO
%   engaged at power-up the drive sits in Fault as 0x228 (bit 10 off, because
%   the PI keeps commanding a velocity the drive cannot reach), which matches
%   none of them, so the chart never sends a Fault Reset. This version decodes
%   the CiA-402 state with the standard masks and ignores bits 4 and 7-15.
%
%   Safety: STO itself is untouched (hardware). This logic never re-enables the
%   motor just because STO was released. A Fault Reset and the enable sequence
%   only run after a fresh Motor OFF -> ON (a rising edge of the request). Any
%   fault, STO, quick stop or drop out of Operation Enabled disarms it; the
%   operator must press Motor OFF -> ON again.
%
%   state_code: 0 idle (Motor OFF), 1 waiting for drive (not ready / no EtherCAT),
%               2 resetting fault, 3 enabling, 4 ENABLED,
%               5 stopped: fault/STO still present after reset (release STO, press Motor again),
%               6 stopped: dropped out while running (STO / fault / quick stop),
%               7 stopped: enable timed out

%#codegen
TS            = 0.001;   % chart sample time [s] (model base rate)
RESET_PULSE   = 0.010;   % Fault Reset bit 7 high time [s]
RESET_GAP     = 0.050;   % bit 7 low time between pulses [s]
RESET_TRIES   = 3;       % pulses before giving up
ENABLE_TMO    = 1.0;     % max time from arm to Operation Enabled [s]

persistent armed prevReq phase tPhase tries tArm stopCode
if isempty(armed)
    armed = 0; prevReq = 0; phase = 0; tPhase = 0; tries = 0; tArm = 0; stopCode = 0;
end

sw  = uint16(0);
req = 0;
if Stateword ~= 999 && Stateword >= 0 && Stateword <= 65535
    sw  = uint16(Stateword);
    req = 1;
end

% ---- CiA-402 state decode (bits 0-3, 5, 6 only; masks 0x4F = 79, 0x6F = 111) ----
% 0x00 not ready, 0x40 switch-on disabled, 0x21 ready, 0x23 switched on,
% 0x27 operation enabled, 0x07 quick stop, 0x0F fault reaction, 0x08 fault
m4F = bitand(sw, uint16(79));
m6F = bitand(sw, uint16(111));
isNotReady  = (m4F == 0);
isSOD       = (m4F == 64);
isRTSO      = (m6F == 33);
isSwOn      = (m6F == 35);
isOpEn      = (m6F == 39);
isQuickStop = (m6F == 7);
isFaultReac = (m4F == 15);
isFault     = (m4F == 8);

Controlword   = 0;
drive_enabled = 0;

% ---- arming: only on a fresh Motor OFF -> ON ----
if req == 0
    armed = 0; phase = 0; tries = 0; stopCode = 0;
elseif prevReq == 0
    armed = 1; phase = 0; tPhase = 0; tries = 0; tArm = 0; stopCode = 0;
end
prevReq = req;

if armed == 0
    Controlword = 0;                       % Disable Voltage (old chart's first word too)
    if req == 0
        state_code = 0;
    else
        state_code = stopCode;             % 5/6/7 until Motor OFF
    end
    return
end

tArm   = tArm + TS;
tPhase = tPhase + TS;

if isFault || isFaultReac
    if phase == 4                          % was running: STO / fault while enabled
        armed = 0; stopCode = 6; state_code = 6; Controlword = 0; return
    end
    if isFaultReac
        Controlword = 0; state_code = 2; return   % wait for Fault state
    end
    if phase ~= 2
        phase = 2; tPhase = 0;
    end
    % pulse bit 7: high RESET_PULSE, low RESET_GAP, repeat RESET_TRIES times
    if tPhase <= RESET_PULSE
        Controlword = 128;
    elseif tPhase < RESET_PULSE + RESET_GAP
        Controlword = 0;
    else
        tries = tries + 1;
        if tries >= RESET_TRIES
            armed = 0; stopCode = 5; state_code = 5; Controlword = 0; return
        end
        tPhase = 0; Controlword = 128;
    end
    state_code = 2;
    return
end

if isOpEn
    phase = 4; Controlword = 15; drive_enabled = 1; state_code = 4;
    return
end

if phase == 4 || isQuickStop
    % left Operation Enabled without a fault bit (e.g. drive-side disable)
    armed = 0; stopCode = 6; state_code = 6; Controlword = 0; return
end

if tArm > ENABLE_TMO
    armed = 0; stopCode = 7; state_code = 7; Controlword = 0; return
end

phase = 3; state_code = 3;
if isSOD
    Controlword = 6;                       % Shutdown  -> Ready to Switch On
elseif isRTSO
    Controlword = 7;                       % Switch On -> Switched On
elseif isSwOn
    Controlword = 15;                      % Enable Operation
elseif isNotReady
    Controlword = 0; state_code = 1;       % drive booting / EtherCAT not OP yet
    tArm = tArm - TS;                      % don't time out while the drive boots
else
    Controlword = 0;
end
end
