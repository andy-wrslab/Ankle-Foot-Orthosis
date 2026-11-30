function test_afo_r1()
%TEST_AFO_R1  Desktop checks for the Round 1 fixes (no Speedgoat needed).
%   cd C:\Users\Andy\Desktop\AFO\round1
%   test_afo_r1
% 1. imu_check: NaN, out-of-range, frozen stream, recovery.
% 2. NaN guard: round1 rt_features keeps the GPR features finite after NaN/1e38 IMU.
% 3. drive_enable_logic: STO power-up lockout scenarios with a simple drive model.
% 4. Console UDP 5433 layout is consistent; AFO_r1 compiles; main bus 5431/5432 unchanged (31 floats);
%    GPR removed; Bi-LSTM runs at 1 ms / 10 ms and drives estimated_ankle_moment.

here = fileparts(mfilename('fullpath'));
afo = fileparts(here);
addpath(fullfile(afo, 'rt_gpr'));
addpath(fullfile(afo, 'rt_bif_1k'));   % run 16e: v3 estimator + 1 ms moment block
addpath(here);                         % round1 copies shadow rt_gpr
assert(contains(which('rt_features'), 'round1'), 'round1\rt_features.m is not first on the path');
nFail = 0;

% ------------------------------------------------------------------ 1
clear imu_check
good = [0 0 0, 0.1 -0.1 0.2, 0.01 0.02 0.03, 0.10 0.20 0.97];
ok = zeros(1, 200); outs = zeros(200, 12);
for k = 1:200
    x = good;  x(7) = x(7) + 1e-4 * k;                 % keep it changing
    if k == 50, x(8) = NaN; end                        % one NaN
    if k >= 80 && k < 85, x(10:12) = 1e38; end         % garbage burst
    if k >= 120 && k < 150, x = outs(119, :); end      % frozen 30 ms
    [o, ok(k)] = imu_check(x);
    outs(k, :) = o;
end
nFail = nFail + check(all(isfinite(outs(:))), 'imu_check output always finite');
nFail = nFail + check(ok(50) == 0 && ok(85 + 25) == 1, 'imu_check drops on NaN/garbage and recovers after 20 ms');
nFail = nFail + check(ok(140) == 0 && ok(149 + 25) == 1, 'imu_check flags a 30 ms frozen stream, then recovers');
nFail = nFail + check(ok(30) == 1, 'imu_check ok after start-up');

% ------------------------------------------------------------------ 2
clear rt_features rt_feature_core rt_imu_linear_accel
p = 100 * ones(1, 8);
bad = 0;
for k = 1:15000                                         % 15 s: past the 10 s bias window
    imu = good;  imu(7:9) = 0.01 * sin(k / 100);
    if k == 12000, imu(10) = NaN; end
    if k >= 12100 && k < 12110, imu(7:12) = 1e38; end
    x = rt_features(p, imu, 1.0, 0, 30, 10);
    bad = bad + any(~isfinite(x));
end
nFail = nFail + check(bad == 0, 'GPR features stay finite after NaN and 1e38 IMU samples');

% ------------------------------------------------------------------ 3
nFail = nFail + check(stoScenario(true), 'Motor ON before STO release: recovers after Motor OFF->ON');
nFail = nFail + check(stoScenario(false), 'Normal start (STO released first): enables');
nFail = nFail + check(settingsGateScenario(), 'settings gate 5434: init values until valid packets, per-field validation, held, seq echo');
nFail = nFail + check(advGateScenario(), 'Advanced gate 5435: init values until valid packets, ranges, whole-number windows, min < max, held, seq echo');
nFail = nFail + check(guardGateScenario(), 'guard gate 5436: init values until valid packets, ranges, 0/1 switches, held, seq echo');
nFail = nFail + check(fadeScenario(), 'standing-still fade: same cut as before with fade 0, linear 200 ms ramp out/in, continues mid-ramp, threshold 0 never cuts, assist off = 0');
nFail = nFail + check(torqueGuardScenario(), 'torque guard: slack floor after 20 ms, release at torque > 0, floor off, drive off, jam cut latched until Motor OFF->ON, 45 Hz feedback, stride count');

% ------------------------------------------------------------------ 4
E = console_udp_layout();
N = numel(E) + 1;                                       % + model time
advNames = {'sv_target_min', 'sv_target_max', 'target_step_up', 'target_step_down', 'step_up_window', ...
    'step_down_window', 'high_assist_level', 'high_assist_strides', 'torque_p_gain', 'torque_i_gain', ...
    'standing_still_cutoff', 'adv_seq', 'spring_stiffness'};
grdNames = {'slack_flag', 'jam_flag', 'slack_count', 'slack_last_stride', 'slack_floor_on', 'slack_thr_nm', ...
    'slack_ms', 'slack_floor_nm', 'jam_cut_on', 'jam_apnm', 'jam_ms', 'fb_filter', 'guard_seq'};
nFail = nFail + check(numel(unique({E.name})) == numel(E) && N == 49 && isequal({E(31:43).name}, grdNames) && strcmp(E(44).name, 'standstill_fade_ms') && strcmp(E(45).name, 'assist_ramp_step') && strcmp(E(46).name, 'assist_ramp_cap') && strcmp(E(47).name, 'swing_fade_ms') && strcmp(E(48).name, 'swing_gain') ...
    && isequal({E(12:14).name}, {'bif_valid', 'bif_cal_progress', 'bif_bias_ready'}) && E(13).index == 8 ...
    && isequal({E(15:17).name}, {'gyro_cal_request', 'settings_seq', 'bif_mass_kg'}) ...
    && isequal({E(18:30).name}, advNames), ...
    sprintf('console UDP layout: %d unique values + time = %d floats', numel(E), N));
% ------------------------------------------------------------------ run 16g: Assist Ramp (assist_ramp.m), named tests
R = rampTests(afo, here);
for i = 1:size(R, 1), nFail = nFail + check(R{i, 2}, [R{i, 1} ': ' R{i, 3}]); end
% ------------------------------------------------------------------ run 16g: swing zero (Andy Nov 30, variant A), named tests
R = swingTests(afo, here);
for i = 1:size(R, 1), nFail = nFail + check(R{i, 2}, [R{i, 1} ': ' R{i, 3}]); end

mdl = 'AFO_r1';
if isfile(fullfile(afo, [mdl '.slx']))
    load_system(fullfile(afo, [mdl '.slx']));
    try
        set_param(mdl, 'SimulationCommand', 'update');
        nFail = nFail + check(true, 'AFO_r1 update diagram');
        ce = [mdl '/Console UDP 5433'];
        w = str2double(get_param([ce '/width'], 'Value'));
        nFail = nFail + check(w == 4 * N, sprintf('console UDP width %d bytes', w));
        nFail = nFail + check(strcmp(get_param([ce '/UDP Send 5433'], 'toPort'), '5433'), 'console UDP goes to port 5433');
        % main bus untouched: Mux3 13 inputs, both width constants 124
        mux3 = Simulink.ID.getFullName([mdl ':4280']);
        w31 = get_param(Simulink.ID.getFullName([mdl ':4330']), 'Value');
        w32 = get_param(Simulink.ID.getFullName([mdl ':4279']), 'Value');
        nFail = nFail + check(strcmp(get_param(mux3, 'Inputs'), '13') && strcmp(w31, '124') && strcmp(w32, '124'), ...
            'main bus 5431/5432 unchanged (Mux3 13 inputs, width 124 bytes)');
        feval(mdl, [], [], [], 'compile');
        cw = get_param([ce '/Mux'], 'CompiledPortWidths');
        bw = get_param(mux3, 'CompiledPortWidths');
        side = get_param([mdl '/Left 0//Right 1'], 'Value');
        bs = [mdl '/Bi-LSTM Estimator'];
        grdT = get_param([mdl '/Torque Guard 5436'], 'CompiledSampleTime');
        mf7T = get_param([mdl '/MATLAB Function7'], 'CompiledSampleTime');
        est = get_param([bs '/BIF Estimator 10ms'], 'CompiledSampleTime');
        imuT = get_param([bs '/BIF IMU 1ms'], 'CompiledSampleTime');
        m1kT = get_param([bs '/BIF Moment 1ms'], 'CompiledSampleTime');
        ooB = find_system(mdl, 'SearchDepth', 1, 'ReferenceBlock', 'slrealtimetgmanagement/Overload Options');   % run 16f
        ooT = cellfun(@(b) get_param(b, 'CompiledSampleTime'), ooB, 'UniformOutput', false);
        fl3T = [];  fl3W = [];  m4W = get_param([mdl '/Sensor Readings/Mux4'], 'CompiledPortWidths');   % run 16g
        rampT = [NaN NaN];  swgT = [NaN NaN];
        if getSimulinkBlockHandle([mdl '/Swing Gain']) > 0, swgT = get_param([mdl '/Swing Gain'], 'CompiledSampleTime'); end
        if getSimulinkBlockHandle([mdl '/Assist Ramp']) > 0, rampT = get_param([mdl '/Assist Ramp'], 'CompiledSampleTime'); end
        if getSimulinkBlockHandle([mdl '/File Log Timing']) > 0
            fl3T = get_param([mdl '/File Log Timing'], 'CompiledSampleTime');
            fl3W = get_param([mdl '/Mux_Timing'], 'CompiledPortWidths');
        end
        shw = get_param(bs, 'CompiledPortWidths');
        feval(mdl, [], [], [], 'term');
        nFail = nFail + check(isequal(grdT, [0.001 0]), sprintf('torque guard runs at %g s', grdT(1)));
        nFail = nFail + check(isequal(mf7T, [0.001 0]), sprintf('standing-still fade (MATLAB Function7) runs at %g s (the ramp assumes 1 ms)', mf7T(1)));
        nFail = nFail + check(isequal(est, [0.01 0]) && isequal(imuT, [0.001 0]), ...
            sprintf('Bi-LSTM rates: IMU %g s, estimator %g s', imuT(1), est(1)));
        nFail = nFail + check(isequal(shw.Inport, [8 1 1 1 12 1 1]) && isequal(shw.Outport, [1 1 1 10 1 1 4]), ...
            'Bi-LSTM port widths (in 8/1/1/1/12/1/1, out 1/1/1/10/1/1/4)');
        % run 16e: 1 kHz moment
        nFail = nFail + check(isequal(m1kT, [0.001 0]), sprintf('BIF Moment 1ms runs at %g s', m1kT(1)));
        okP = contains(which('rt_bif_estimator'), 'rt_bif_1k') && contains(which('rt_bif_moment_1ms'), 'rt_bif_1k') ...
            && nargout('rt_bif_estimator') == 5;
        nFail = nFail + check(okP, 'rt_bif_estimator v3 (5 outputs) and rt_bif_moment_1ms come from rt_bif_1k');
        o1 = get_param(getfield(get_param([bs '/estimated_ankle_moment'], 'PortHandles'), 'Inport'), 'Line'); %#ok<GFLD>
        s1 = get_param(get_param(o1, 'SrcBlockHandle'), 'Name');
        i1 = get_param(getfield(get_param([bs '/' s1], 'PortHandles'), 'Inport'), 'Line'); %#ok<GFLD>
        o6 = get_param(getfield(get_param([bs '/moment_100hz'], 'PortHandles'), 'Inport'), 'Line'); %#ok<GFLD>
        ic = get_param(getfield(get_param([bs '/BIF Moment 1ms'], 'PortHandles'), 'Inport'), 'Line'); %#ok<GFLD>
        rcS = get_param(get_param(ic{1}, 'SrcBlockHandle'), 'Name');
        nFail = nFail + check(strcmp(s1, 'to_mNmkg_1k') && strcmp(get_param(get_param(i1, 'SrcBlockHandle'), 'Name'), 'BIF Moment 1ms') ...
            && strcmp(get_param(get_param(o6, 'SrcBlockHandle'), 'Name'), 'rt1_moment') ...
            && strcmp(rcS, 'rt1_corr') && strcmp(get_param([bs '/rt1_corr'], 'OutPortSampleTime'), '0.001'), ...
            'estimated_ankle_moment = 1000 x BIF Moment 1ms (corr via rt1_corr 10 ms -> 1 ms); 100 Hz moment kept as out 6');
        nFail = nFail + check(strcmp(get_param([mdl '/Gyro_Cal_Request'], 'Value'), '0'), 'Gyro_Cal_Request built as 0');
        nFail = nFail + check(strcmp(get_param([mdl '/BIF_mass_kg'], 'Value'), '0'), 'BIF_mass_kg built as 0 (unset: Bi-LSTM not valid until set)');
        g18 = Simulink.ID.getFullName([mdl ':4227']);
        l18 = get_param(getfield(get_param(g18, 'PortHandles'), 'Inport'), 'Line'); %#ok<GFLD>
        nFail = nFail + check(strcmp(get_param(get_param(l18, 'SrcBlockHandle'), 'Name'), 'Bi-LSTM Estimator') ...
            && strcmp(get_param(g18, 'GotoTag'), 'estimated_ankle_moment'), 'estimated_ankle_moment is driven by the Bi-LSTM');
        nFail = nFail + check(isempty(find_system(mdl, 'SearchDepth', 1, 'Name', 'pack_data')) ...
            && isempty(find_system(mdl, 'SearchDepth', 1, 'Name', 'MATLAB Function4')), 'GPR blocks removed');
        nFail = nFail + check(cw.Outport == N, sprintf('console packet is %d floats (layout %d)', cw.Outport, N));
        nFail = nFail + check(bw.Outport == 31, sprintf('main bus is %d floats (expected 31)', bw.Outport));
        nFail = nFail + check(strcmp(side, '-1'), ['side constant built as ' side]);
        % layout (Andy Nov 19): IMU path and console wiring as built, no new overlaps
        g13 = Simulink.ID.getFullName([mdl ':4222']);
        lic = get_param(getfield(get_param([mdl '/Goto_IMU_all'], 'PortHandles'), 'Inport'), 'Line'); %#ok<GFLD>
        nFail = nFail + check(strcmp(get_param(g13, 'GotoTag'), 'IMU_raw') ...
            && strcmp(get_param(get_param(lic, 'SrcBlockHandle'), 'Name'), 'IMU Check'), ...
            'IMU: Sensor Readings -> IMU_raw -> IMU Check -> IMU_all');
        nRT = numel(find_system(ce, 'SearchDepth', 1, 'BlockType', 'RateTransition'));
        nFail = nFail + check(nRT == 9, sprintf('console UDP uses %d Rate Transition(s) (9 expected: settings, 5430 commands, IMU check, Bi-LSTM 10 ms, bias ready, 5434 echo, 5435 echo, spring, 5436 guard)', nRT));
        % settings over UDP 5434 (run 14)
        rcv = [mdl '/UDP Receive 5434'];
        nFail = nFail + check(strcmp(get_param(rcv, 'localPort'), '5434') && strcmp(get_param(rcv, 'rcvWidth'), '32') ...
            && strcmp(get_param(rcv, 'sampleTime'), '0.001'), 'settings UDP receiver: 192.168.7.5:5434, 32 bytes, 1 ms');
        useTag = {'SET_Side', 'SET_Weight', 'SET_BIFMass', 'SET_Mode', 'SET_K', 'SET_Gyro'};
        okU = true;
        for k = 1:numel(useTag)
            u = [mdl '/Use_' useTag{k}];
            okU = okU && strcmp(get_param(u, 'BlockType'), 'From') && strcmp(get_param(u, 'GotoTag'), useTag{k});
            lh = get_param(u, 'LineHandles');
            okU = okU && lh.Outport(1) > 0;
        end
        initV = {'Left 0//Right 1', '-1'; 'weight', '55'; 'BIF_mass_kg', '0'; 'Constant4', '3'; 'Constant10', '5'; 'Gyro_Cal_Request', '0'};
        for k = 1:size(initV, 1)
            okU = okU && strcmp(get_param([mdl '/' initV{k, 1}], 'Value'), initV{k, 2});
        end
        nFail = nFail + check(okU, 'six settings read Use_SET_* (wired); init constants keep their names and build values');
        % Advanced settings over UDP 5435 (run 15)
        rcv = [mdl '/UDP Receive 5435'];
        nFail = nFail + check(strcmp(get_param(rcv, 'localPort'), '5435') && strcmp(get_param(rcv, 'rcvWidth'), '64') ...
            && strcmp(get_param(rcv, 'sampleTime'), '0.001'), 'Advanced UDP receiver: 192.168.7.5:5435, 64 bytes, 1 ms');
        advV = {'SV_Target_min', 'ADV_SVMin', '0.8'; 'SV_Target_max', 'ADV_SVMax', '1.5'; ...
            'target_speed3', 'ADV_StepUp', '0.04'; 'target_speed4', 'ADV_StepDown', '0.08'; ...
            'window_length', 'ADV_WinUp', '20'; 'window_length1', 'ADV_WinDown', '10'; ...
            'assist_threshold', 'ADV_AssistThr', '9'; 'min_cycles', 'ADV_MinCycles', '10'; ...
            'P', 'ADV_P', '0.45'; 'I', 'ADV_I', '0.55'; 'threshold_pressure', 'ADV_PThresh', '200'};
        okA = true;
        for k = 1:size(advV, 1)
            u = [mdl '/Use_' advV{k, 2}];
            okA = okA && strcmp(get_param(u, 'BlockType'), 'From') && strcmp(get_param(u, 'GotoTag'), advV{k, 2});
            lh = get_param(u, 'LineHandles');
            okA = okA && lh.Outport(1) > 0;
            okA = okA && strcmp(get_param([mdl '/' advV{k, 1}], 'Value'), advV{k, 3});
        end
        nFail = nFail + check(okA, 'eleven Advanced settings read Use_ADV_* (wired); init constants keep their names and build values');
        gs = [mdl '/Goto_ADV_Spring'];
        ls = get_param(getfield(get_param(gs, 'PortHandles'), 'Inport'), 'Line'); %#ok<GFLD>
        nFail = nFail + check(strcmp(get_param(get_param(ls, 'SrcBlockHandle'), 'Name'), 'Spring Constant Nm/deg') ...
            && strcmp(get_param(gs, 'GotoTag'), 'ADV_Spring'), 'spring stiffness tapped for the 5433 echo (ADV_Spring)');
        % torque guard + settings over UDP 5436 (run 16)
        rcv = [mdl '/UDP Receive 5436'];
        nFail = nFail + check(strcmp(get_param(rcv, 'localPort'), '5436') && strcmp(get_param(rcv, 'rcvWidth'), '48') ...
            && strcmp(get_param(rcv, 'sampleTime'), '0.001'), 'guard UDP receiver: 192.168.7.5:5436, 48 bytes, 1 ms');
        f52 = Simulink.ID.getFullName([mdl ':1981']);  f12 = Simulink.ID.getFullName([mdl ':4915']);
        okC = strcmp(get_param(f52, 'GotoTag'), 'Torque_Feedback') && strcmp(get_param(f12, 'GotoTag'), 'Torque_Command_Guarded');
        cph = get_param([mdl '/Controller'], 'PortHandles');
        okC = okC && get_param(get_param(get_param(cph.Inport(1), 'Line'), 'SrcBlockHandle'), 'Handle') == get_param(f52, 'Handle') ...
            && get_param(get_param(get_param(cph.Inport(5), 'Line'), 'SrcBlockHandle'), 'Handle') == get_param(f12, 'Handle');
        okC = okC && strcmp(get_param(Simulink.ID.getFullName([mdl ':2000']), 'GotoTag'), 'Torque_Actual') ...
            && strcmp(get_param(Simulink.ID.getFullName([mdl ':4914']), 'GotoTag'), 'Torque_Command');
        nFail = nFail + check(okC, 'Controller reads Torque_Feedback (in 1) and Torque_Command_Guarded (in 5); Torque_Actual / Torque_Command Gotos unchanged');
        gcur = [mdl '/Sensor Readings/Goto_Actual_Current'];
        nFail = nFail + check(strcmp(get_param(gcur, 'GotoTag'), 'Actual_Current') && strcmp(get_param(gcur, 'TagVisibility'), 'global'), ...
            'Actual Current tapped in Sensor Readings (global Goto Actual_Current)');
        grdV = {'slack_floor_on', '1'; 'slack_thr_nm', '-0.5'; 'slack_ms', '20'; 'slack_floor_nm', '0.5'; ...
            'jam_cut_on', '1'; 'jam_apnm', '7.5'; 'jam_ms', '150'; 'fb_filter', '0'};
        okV = true;
        for k = 1:size(grdV, 1), okV = okV && strcmp(get_param([mdl '/' grdV{k, 1}], 'Value'), grdV{k, 2}); end
        nFail = nFail + check(okV, 'guard defaults: floor ON -0.5 Nm / 20 ms / 0.5 Nm, jam cut ON 7.5 A/Nm / 150 ms, feedback 12 Hz');
        % standing-still fade (run 16): MATLAB Function7 in 7 = Use_ADV_FadeMs, out 1 -> Goto14 [Torque_Command] on its row
        mf7 = [mdl '/MATLAB Function7'];
        m7 = get_param(mf7, 'PortHandles');  lc = get_param(mf7, 'PortConnectivity');
        okF = numel(m7.Inport) == 7 && numel(m7.Outport) == 3 ...
            && strcmp(get_param(lc(7).SrcBlock, 'Name'), 'Use_ADV_FadeMs') ...
            && strcmp(get_param([mdl '/Use_ADV_FadeMs'], 'GotoTag'), 'ADV_FadeMs') ...
            && strcmp(get_param([mdl '/standstill_fade_ms'], 'Value'), '200') ...
            && strcmp(get_param([mdl '/Goto14'], 'GotoTag'), 'Torque_Command');
        l1 = get_param(m7.Outport(1), 'Line');
        okF = okF && l1 > 0 && strcmp(get_param(get_param(l1, 'DstBlockHandle'), 'Name'), 'Goto14');
        pts = get_param(l1, 'Points');
        okF = okF && all(abs(pts(:, 2) - pts(1, 2)) < 0.5);
        sc7 = sfroot().find('-isa', 'Stateflow.EMChart', 'Path', mf7);
        okF = okF && ~isempty(strfind(sc7.Script, 'torque_safety_fade(')); %#ok<STREMP>
        nFail = nFail + check(okF, 'standing-still fade: MATLAB Function7 calls torque_safety_fade, in 7 = Use_ADV_FadeMs (default 200 ms), out 1 -> Goto14 [Torque_Command] straight');
        % Met 3 out of the heel group (Andy Nov 23): heel [2 7], forefoot [1 3 4 5 6 8]
        okG = true;
        for gs = {'4477', '4445', '4452', '5080'}
            ch = sfroot().find('-isa', 'Stateflow.EMChart', 'Path', Simulink.ID.getFullName([mdl ':' gs{1}]));
            sc = ch.Script;
            sc = strjoin(regexprep(strsplit(sc, newline), '%.*$', ''), newline);   % code only (run 16f headers quote the groups)
            okG = okG && isempty(strfind(sc, '[2 7 8]')) && numel(strfind(sc, '([2 7])')) == 1 ...
                && numel(strfind(sc, '[1 3 4 5 6 8]')) == 1; %#ok<STREMP>
        end
        nFail = nFail + check(okG, 'pSum groups: heel [2 7], forefoot [1 3 4 5 6 8] in Heel Strike, SV_Estimator, pressure calibration, SV_Estimator1');
        % ---- run 16f (Andy Nov 24): false heel strikes, overload tolerance, dead paths removed
        hsP = Simulink.ID.getFullName([mdl ':4477']);  pcP = Simulink.ID.getFullName([mdl ':4452']);
        hsC = sfroot().find('-isa', 'Stateflow.EMChart', 'Path', hsP);  hsS = hsC.Script;
        pcC = sfroot().find('-isa', 'Stateflow.EMChart', 'Path', pcP);  pcS = pcC.Script;
        nFail = nFail + check(contains(hsS, 'HYST = 20;') && contains(hsS, 'REFRACT_MS = 600;'), ...
            'Heel Strike (4477): re-arm hysteresis HYST = 20 (as 16f), refractory REFRACT_MS = 600');
        pcPh = get_param(pcP, 'PortHandles');
        okC = contains(pcS, 'MIN_RANGE = 100;') && numel(pcPh.Outport) == 2 ...
            && strcmp(get_param(pcPh.Outport(2), 'DataLogging'), 'on') && strcmp(get_param(pcPh.Outport(2), 'DataLoggingName'), 'pressure_cal_ok') ...
            && any(strcmp(get_param(get_param(get_param(pcPh.Outport(2), 'Line'), 'DstBlockHandle'), 'BlockType'), {'Terminator', 'Goto'})) ...   % 16g: Goto Pressure_Cal_Ok
            && strcmp(get_param(get_param(get_param(pcPh.Outport(1), 'Line'), 'DstBlockHandle'), 'GotoTag'), 'p_sum_threshold');
        nFail = nFail + check(okC, 'pressure calibration (4452): MIN_RANGE = 100, 2 outputs (thr -> Goto p_sum_threshold, cal_ok logged pressure_cal_ok)');
        okO = numel(ooB) == 2;
        lgO = {};
        if okO
            rates = sort(cellfun(@(x) x(1), ooT(:)'));
            okO = all(abs(rates - [0.001 0.01]) < 1e-9);
            fprintf('      Overload Options rates: %s\n', mat2str(rates));
            for i = 1:2
                okO = okO && strcmp(get_param(ooB{i}, 'maxOverload'), '20') && strcmp(get_param(ooB{i}, 'TETFlag'), 'on');
                op = get_param(ooB{i}, 'PortHandles');
                for o = 1:numel(op.Outport)
                    if strcmp(get_param(op.Outport(o), 'DataLogging'), 'on'), lgO{end + 1} = get_param(op.Outport(o), 'DataLoggingName'); end %#ok<AGROW>
                end
            end
        end
        okO = okO && isempty(setxor(lgO, {'overload_count_1ms', 'tet_1ms', 'overload_count_10ms', 'tet_10ms'}));
        nFail = nFail + check(okO, 'Overload Options at 0.001 s and 0.01 s: maxOverload 20, TET on, logged overload_count_1ms/tet_1ms/overload_count_10ms/tet_10ms');
        gone = @(sys, n) isempty(find_system(sys, 'SearchDepth', 1, 'Name', n));
        okW = gone(mdl, 'winterAnkleFastSmooth') && gone(mdl, 'MATLAB Function5') && gone(mdl, 'Manual Switch1') ...
            && gone([mdl '/Controller'], 'winterAnkleFastSmooth') && gone([mdl '/Controller'], 'MATLAB Function5') ...
            && gone([mdl '/Controller'], 'Manual Switch11');
        lPI = get_param(getfield(get_param([mdl '/Controller/PID Controller'], 'PortHandles'), 'Outport'), 'Line'); %#ok<GFLD>
        okW = okW && strcmp(get_param(get_param(lPI, 'DstBlockHandle'), 'Name'), 'Gain1');
        nFail = nFail + check(okW, 'Winter test path gone (root + Controller: lookup, MATLAB Function5, Manual Switch1/11); PID -> Gain1 directly');
        U = find_system(mdl, 'LookUnderMasks', 'all', 'FollowLinks', 'on', 'MaskType', 'slrealtimeudpreceive');
        uP = cellfun(@(b) get_param(b, 'localPort'), U, 'UniformOutput', false);
        nFail = nFail + check(~any(strcmp(uP, '5430')) && strcmp(get_param([mdl '/UDP Receive1'], 'localPort'), '5431'), ...
            'no UDP receive on 5430; UDP Receive1 (5431 control) still there');
        nFail = nFail + check(gone([mdl '/SV Estimator'], 'circBuffer1') && gone([mdl '/SV Estimator'], 'Display1'), ...
            'SV median buffer (circBuffer1 + Display1) removed');
        nFail = nFail + check(heelCalScenarios(hsS, pcS), ...
            'heel strike + calibration scenarios: standing noise rejected (0 strikes), walking accepted (thr 156, 1 strike/stride), 2 crossings 0.3 s apart = 1 strike');
        % ---- run 16g: third File Log (Timing), Mux3/Mux4 unchanged, SV median leftovers removed
        base = {'TIM_Tet_1ms', 'TIM_Ovl_1ms', 'TIM_Tet_10ms', 'TIM_Ovl_10ms', 'Pressure_Cal_Ok', 'ASR_Cap', 'ASR_Active', 'Assistance_Level_Ramped', 'SWG_Gain', 'SWG_Flag'};
        extra = {'GRD_Slack', 'GRD_Jam', 'SS_Gain', 'BIF_M100', 'BIF_Dbg1k'};
        mxT = [mdl '/Mux_Timing'];  okL = getSimulinkBlockHandle([mdl '/File Log Timing']) > 0 && getSimulinkBlockHandle(mxT) > 0;
        tags = {};  nW = 0;
        if okL
            okL = strcmp(get_param([mdl '/File Log Timing'], 'ReferenceBlock'), 'slrealtimeloglib/File Log') ...
                && strcmp(get_param([mdl '/File Log Timing'], 'decimation'), '1');
            mp = get_param(mxT, 'PortHandles');
            for k = 1:numel(mp.Inport)               % Mux in k <- single <- [RT] <- From tag
                b = get_param(get_param(mp.Inport(k), 'Line'), 'SrcBlockHandle');
                okL = okL && strcmp(get_param(b, 'OutDataTypeStr'), 'single');
                while ~strcmp(get_param(b, 'BlockType'), 'From')
                    b = get_param(get_param(getfield(get_param(b, 'PortHandles'), 'Inport'), 'Line'), 'SrcBlockHandle'); %#ok<GFLD>
                end
                tags{end + 1} = get_param(b, 'GotoTag'); %#ok<AGROW>
            end
            nW = fl3W.Outport(1);
            okL = okL && isequal(fl3T, [0.001 0]) && ...
                ((isequal(tags, base) && nW == 10) || (isequal(tags, [base extra]) && nW == 18));
        end
        fprintf('      File Log Timing: %d columns, tags %s\n', nW, strjoin(tags, ', '));
        nFail = nFail + check(okL, 'File Log Timing at 0.001 s, single: tet_1ms, overload_count_1ms, tet_10ms, overload_count_10ms (10 ms -> 1 ms held), pressure_cal_ok, assist_ramp_cap, assist_ramp_active, assist_level_applied, swing_gain, swing_flag (10 by default; the 8 extra columns from col 11 if fl3Extra)');
        nFail = nFail + check(isequal(bw.Outport, 31) && isequal(m4W.Outport, 7) && strcmp(get_param(mux3, 'Inputs'), '13') ...
            && strcmp(get_param([mdl '/Sensor Readings/Mux4'], 'Inputs'), '7'), 'File Logs Mux3 (13 inputs, 31 wide) and Mux4 (7 inputs, 7 wide) unchanged');
        svS = [mdl '/SV Estimator'];
        okS = gone(svS, 'circBuffer2') && gone(svS, 'SV_mean') && gone(svS, 'Goto14') && gone(mdl, 'Goto19');
        sp = get_param(svS, 'PortHandles');
        okS = okS && numel(sp.Outport) == 3;
        d2 = get_param(get_param(sp.Outport(2), 'Line'), 'DstBlockHandle');
        okS = okS && strcmp(get_param(d2(1), 'GotoTag'), 'SV');
        f35 = find_system(mdl, 'SearchDepth', 1, 'BlockType', 'From', 'GotoTag', 'SV');
        dd = cellfun(@(f) getfullname(get_param(get_param(getfield(get_param(f, 'PortHandles'), 'Outport'), 'Line'), 'DstBlockHandle')), f35, 'UniformOutput', false); %#ok<GFLD>
        okS = okS && any(strcmp(dd, [mdl '/Sensor Readings'])) && any(strcmp(dd, [mdl '/Sum']));
        nFail = nFail + check(okS, 'circBuffer2, SV_mean (+ Goto19) and Goto14 removed; SV Estimator out 2 -> Goto10 [SV] -> bus col 1 (Sensor Readings) and SV_error (Sum)');
        % run 16g Assist Ramp in the model: inputs, outputs, Product1, no feedback, echo + file log
        ar = [mdl '/Assist Ramp'];
        okR = getSimulinkBlockHandle(ar) > 0;
        inTags = {};
        if okR
            ap = get_param(ar, 'PortHandles');
            for k = 1:numel(ap.Inport)
                b = get_param(get_param(ap.Inport(k), 'Line'), 'SrcBlockHandle');
                while ~strcmp(get_param(b, 'BlockType'), 'From')
                    b = get_param(get_param(getfield(get_param(b, 'PortHandles'), 'Inport'), 'Line'), 'SrcBlockHandle'); %#ok<GFLD>
                end
                inTags{end + 1} = get_param(b, 'GotoTag'); %#ok<AGROW>
            end
            arS = sfroot().find('-isa', 'Stateflow.EMChart', 'Path', ar);
            okR = isequal(inTags, {'Assistance_Level', 'Assistance_Signal', 'START_STOP', 'Heel_Strike', 'ADV_RampStep'}) ...
                && contains(arS.Script, 'assist_ramp(') && numel(ap.Outport) == 3;
            oT = arrayfun(@(o) get_param(get_param(get_param(o, 'Line'), 'DstBlockHandle'), 'GotoTag'), ap.Outport, 'UniformOutput', false);
            okR = okR && isequal(oT(:)', {'Assistance_Level_Ramped', 'ASR_Cap', 'ASR_Active'});
            f34 = Simulink.ID.getFullName([mdl ':4527']);
            okR = okR && strcmp(get_param(f34, 'GotoTag'), 'Assistance_Level_Ramped') ...
                && strcmp(get_param(get_param(get_param(getfield(get_param(f34, 'PortHandles'), 'Outport'), 'Line'), 'DstBlockHandle'), 'Name'), 'Product1'); %#ok<GFLD>
            rdr = find_system(mdl, 'LookUnderMasks', 'all', 'FollowLinks', 'on', 'BlockType', 'From', 'GotoTag', 'Assistance_Level_Ramped');
            rdrN = cellfun(@(b) get_param(b, 'Name'), rdr, 'UniformOutput', false);
            okR = okR && isempty(setdiff(rdrN, {'From34', 'FL3_assist_level_applied'})) && any(strcmp(rdrN, 'From34'));   % Product1 + File Log only: no feedback to RL-AAN / the latch
            g11 = find_system(mdl, 'SearchDepth', 1, 'BlockType', 'Goto', 'GotoTag', 'Assistance_Level');
            mf2 = get_param(get_param(getfield(get_param(g11{1}, 'PortHandles'), 'Inport'), 'Line'), 'SrcBlockHandle'); %#ok<GFLD>
            okR = okR && strcmp(get_param(mf2, 'Name'), 'MATLAB Function2');   % latch -> Goto -> From -> Assist Ramp: no delay in between
        end
        nFail = nFail + check(okR, 'Assist Ramp: in Assistance_Level (MATLAB Function2, same tick) / Assistance_Signal / START_STOP / Heel_Strike / ADV_RampStep; out -> Assistance_Level_Ramped (read only by From34 -> Product1 and the File Log), ASR_Cap, ASR_Active');
        nFail = nFail + check(isequal(rampT, [0.001 0]), sprintf('Assist Ramp runs at %g s', rampT(1)));
        okE = strcmp(E(45).tag, 'ADV_RampStep') && strcmp(E(46).tag, 'ASR_Cap') && numel(tags) >= 8 && isequal(tags(6:8), {'ASR_Cap', 'ASR_Active', 'Assistance_Level_Ramped'});
        nFail = nFail + check(okE, 'echo_and_log: 5433 col 45 assist_ramp_step [ADV_RampStep], col 46 assist_ramp_cap [ASR_Cap]; Mux_Timing cols 6/7/8 = assist_ramp_cap / assist_ramp_active / assist_level_applied');
        % run 16g swing zero in the model
        sgB = [mdl '/Swing Gain'];  okW = getSimulinkBlockHandle(sgB) > 0;
        if okW
            sp = get_param(sgB, 'PortHandles');  tg = {};
            for k = 1:numel(sp.Inport)
                b = get_param(get_param(sp.Inport(k), 'Line'), 'SrcBlockHandle');
                while ~strcmp(get_param(b, 'BlockType'), 'From'), b = get_param(get_param(getfield(get_param(b, 'PortHandles'), 'Inport'), 'Line'), 'SrcBlockHandle'); end %#ok<GFLD>
                tg{end + 1} = get_param(b, 'GotoTag'); %#ok<AGROW>
            end
            oT = arrayfun(@(o) get_param(get_param(get_param(o, 'Line'), 'DstBlockHandle'), 'GotoTag'), sp.Outport, 'UniformOutput', false);
            sgS = sfroot().find('-isa', 'Stateflow.EMChart', 'Path', sgB);
            grS = sfroot().find('-isa', 'Stateflow.EMChart', 'Path', [mdl '/Torque Guard 5436']);
            okW = isequal(tg, {'Torque_Command', 'p_all', 'Heel_Strike', 'GRD_SwingFadeMs'}) && isequal(oT(:)', {'Torque_Command_Swing', 'SWG_Gain', 'SWG_Flag'}) ...
                && contains(sgS.Script, 'swing_gain_zero(') && contains(grS.Script, 'torque_guard_swing(') && contains(grS.Script, 'settings_guard_gate_5436_swing(') ...
                && strcmp(get_param([mdl '/Guard_Torque_Command_Swing'], 'GotoTag'), 'Torque_Command_Swing') && strcmp(get_param([mdl '/Guard_SWG_Flag'], 'GotoTag'), 'SWG_Flag') ...
                && strcmp(get_param([mdl '/swing_fade_ms'], 'Value'), '100') && isequal(swgT, [0.001 0]);
        end
        nFail = nFail + check(okW, 'Swing Gain (1 ms): in Torque_Command / p_all / Heel_Strike / GRD_SwingFadeMs (1 ms delay) -> Torque_Command_Swing (Torque Guard input), SWG_Gain, SWG_Flag; guard calls the swing helpers; swing_fade_ms default 100');
        nFail = nFail + check(strcmp(E(47).tag, 'GRD_SwingFadeMs') && strcmp(E(48).tag, 'SWG_Gain') && numel(tags) >= 10 && isequal(tags(9:10), {'SWG_Gain', 'SWG_Flag'}), ...
            '5433 packs 49 floats: col 47 swing_fade_ms [GRD_SwingFadeMs], col 48 swing_gain [SWG_Gain]; Mux_Timing cols 9/10 = swing_gain / swing_flag');
        nFail = nFail + check(strcmp(get_param([mdl '/From_BIF_Dbg'], 'GotoTag'), 'BIF_Dbg') ...
            && strcmp(get_param([ce '/pick_bif_cal_progress'], 'IndexParamArray'), '8'), ...
            'console col 13 = BIF_Dbg element 8 (calibration progress)');
        afoMdl = 'AFO';
        if ~bdIsLoaded(afoMdl), load_system(fullfile(afo, [afoMdl '.slx'])); closeAfo = true; else, closeAfo = false; end
        for sysPair = {{mdl, afoMdl}, {[mdl '/Controller'], [afoMdl '/Controller']}, ...
                       {ce, ''}, {bs, ''}}
            sp = sysPair{1};
            newP = mapPairs(overlapPairs(sp{1}, 2));
            oldP = {};
            if ~isempty(sp{2}), oldP = overlapPairs(sp{2}, 2); end
            added = setdiff(newP, oldP);
            for i = 1:numel(added), fprintf('      overlap: %s\n', added{i}); end
            nFail = nFail + check(isempty(added), sprintf('layout: no new overlapping blocks in %s (%d overlaps already in AFO)', sp{1}, numel(oldP)));
            % clearance: no new pair of blocks closer than 8 px (cramped)
            newT = mapPairs(overlapPairs(sp{1}, -8));
            oldT = {};
            if ~isempty(sp{2}), oldT = overlapPairs(sp{2}, -8); end
            addedT = setdiff(setdiff(newT, oldT), added);
            for i = 1:numel(addedT), fprintf('      tight: %s\n', addedT{i}); end
            nFail = nFail + check(isempty(addedT), sprintf('layout: no new blocks closer than 8 px in %s', sp{1}));
        end
        if closeAfo, close_system(afoMdl, 0); end
    catch err
        nFail = nFail + check(false, ['AFO_r1 update diagram: ' err.message]);
    end
else
    fprintf('SKIP  AFO_r1.slx not built yet (run make_afo_r1 first)\n');
end

fprintf('\n%d check(s) failed.\n', nFail);
end

% ======================================================================
function ok = stoScenario(motorFirst)
% Simple CiA-402 drive: STO low -> Fault 0x228; a bit-7 rising edge with STO
% high clears to 0x260; then 6 -> 0x221, 7 -> 0x223, 15 -> 0x227.
clear drive_enable_logic
sw = uint16(0x228); prevCw = 0; sto = true; enabledSeen = false;
for k = 1:6000                                         % 6 s at 1 kHz
    t = k / 1000;
    if t >= 2, sto = false; end                         % STO released at 2 s
    if motorFirst
        motor = (t >= 0.5 && t < 3) || t >= 3.5;        % ON before release, then OFF->ON at 3/3.5 s
    else
        motor = t >= 2.5;
    end
    if motor, in = double(sw); else, in = 999; end
    [cw, en] = drive_enable_logic(in);
    % drive response to the controlword
    if sto
        sw = uint16(0x228);
    elseif sw == 0x228 && bitand(cw, 128) && ~bitand(prevCw, 128)
        sw = uint16(0x260);
    elseif sw ~= 0x228
        switch cw
            case 6,  if sw == 0x260, sw = uint16(0x221); end
            case 7,  if sw == 0x221, sw = uint16(0x223); end
            case 15, if sw == 0x223, sw = uint16(0x227); end
            case 0,  sw = uint16(0x260);
        end
    end
    prevCw = cw;
    if t < 2 && en, ok = false; return; end            % must never enable under STO
    enabledSeen = enabledSeen || (en && t > 2);
end
ok = enabledSeen && en == 1;
end

function P = overlapPairs(sys, m)
% names of block pairs whose rectangles overlap at one level: m = 2 -> overlap by
% more than 2 px; m = -8 -> closer than 8 px
B = find_system(sys, 'SearchDepth', 1, 'LookUnderMasks', 'all', 'FollowLinks', 'on', 'Type', 'block');
B = setdiff(B, {sys});
R = cell2mat(cellfun(@(b) get_param(b, 'Position'), B, 'UniformOutput', false));
nm = cellfun(@(b) strrep(get_param(b, 'Name'), newline, ' '), B, 'UniformOutput', false);
P = {};
for i = 1:numel(B)
    for j = i + 1:numel(B)
        if R(i, 1) < R(j, 3) - m && R(j, 1) < R(i, 3) - m && R(i, 2) < R(j, 4) - m && R(j, 2) < R(i, 4) - m
            pr = sort({nm{i}, nm{j}});
            P{end + 1} = [pr{1} ' | ' pr{2}]; %#ok<AGROW>
        end
    end
end
end

function P = mapPairs(P)
% run 14: the From blocks that replaced the setting constants sit in the constants' boxes;
% compare them with AFO under the old names
m = containers.Map({'Use_SET_Side', 'Use_SET_Weight', 'Use_SET_Mode', 'Use_SET_K', ...
                    'Use_ADV_SVMin', 'Use_ADV_SVMax', 'Use_ADV_StepUp', 'Use_ADV_StepDown', 'Use_ADV_WinUp', ...
                    'Use_ADV_WinDown', 'Use_ADV_AssistThr', 'Use_ADV_MinCycles', 'Use_ADV_P', 'Use_ADV_I', 'Use_ADV_PThresh'}, ...
                   {'Left 0/Right 1', 'weight', 'Constant4', 'Constant10', ...
                    'SV_Target_min', 'SV_Target_max', 'target_speed3', 'target_speed4', 'window_length', ...
                    'window_length1', 'assist_threshold', 'min_cycles', 'P', 'I', 'threshold_pressure'});
for i = 1:numel(P)
    nm = strsplit(P{i}, ' | ');
    for j = 1:numel(nm)
        if isKey(m, nm{j}), nm{j} = m(nm{j}); end
    end
    nm = sort(nm);
    P{i} = [nm{1} ' | ' nm{2}];
end
end

function ok = settingsGateScenario()
% settings_gate_5434: [side, weight, bif_mass, mode, fixk, gyro, seq]
clear settings_gate_5434
init = {-1, 55, 0, 3, 5, 0};
g = @(pkt, n, i) callGate(pkt, n, i);
none = single(zeros(1, 8));
ok = true;
y = g(none, 0, init);                    ok = ok && isequal(y, [-1 55 0 3 5 0 0]);    % no packet: init values
y = g(none, 0, {0, 60, 0, 3, 5, 0});     ok = ok && isequal(y, [0 60 0 3 5 0 0]);     % init follows setparam before UDP
y = g(single([4133 1 1 0 83 1 4 2]), 32, init); ok = ok && isequal(y, [-1 55 0 3 5 0 0]);  % bad magic
y = g(single([4134 2 1 0 83 1 4 2]), 32, init); ok = ok && isequal(y, [-1 55 0 3 5 0 0]);  % bad version
y = g(single([4134 1 7 0 83 1 4 2]), 24, init); ok = ok && isequal(y, [-1 55 0 3 5 0 0]);  % short packet
y = g(single([4134 1 7 0 83 1 4 2]), 32, init); ok = ok && isequal(y, [0 83 83 1 4 2 7]);  % accepted
y = g(single([4134 1 8 -1 5 2 11 NaN]), 32, init); ok = ok && isequal(y, [0 83 83 1 4 2 8]); % all fields invalid: keep, seq 8
y = g(none, 0, {1, 99, 99, 1, 1, 9});    ok = ok && isequal(y, [0 83 83 1 4 2 8]);    % link stall + setparam: held
y = g(single([4134 1 9 1 200 3 0 3]), 32, init); ok = ok && isequal(y, [1 200 200 3 0 3 9]); % edges accepted
y = g(single([4134 1 10 1 200.5 3 10.5 3]), 32, init); ok = ok && isequal(y, [1 200 200 3 0 3 10]); % just out of range: keep
clear settings_gate_5434
end

function ok = advGateScenario()
% settings_adv_gate_5435: [sv_min sv_max step_up step_dn win_up win_dn a_thr min_cyc kp ki p_thr fade_ms ramp_step seq]
clear settings_adv_gate_5435
base = [0.8 1.5 0.04 0.08 20 10 9 10 0.6 0.8 200 200 1];
init = num2cell(base);
none = single(zeros(1, 16));
pk = @(seq, v) single([4135 1 seq v(1:11) v(13) v(12)]);      % run 16g: index 14 = ramp_step (v(13)), 15 = fade_ms (v(12))
sv = @(v) double(single(v));                               % values as they arrive in float32
eq = @(y, e) numel(y) == numel(e) && max(abs(y - e)) < 1e-9;
v1 = [1.0 1.6 0.05 0.1 15 12 8 5 0.7 0.9 300 150 2];
ok = true;
y = callAdv(none, 0, init);                ok = ok && eq(y, [base 0]);                    % no packet: init values
i2 = init; i2{9} = 0.5;
y = callAdv(none, 0, i2);                  ok = ok && eq(y, [base(1:8) 0.5 base(10:13) 0]); % init follows setparam before UDP
p = pk(5, v1); p(1) = 4134;
y = callAdv(p, 64, init);                  ok = ok && eq(y, [base 0]);                    % bad magic (5434's)
p = pk(5, v1); p(2) = 2;
y = callAdv(p, 64, init);                  ok = ok && eq(y, [base 0]);                    % bad version
y = callAdv(pk(5, v1), 32, init);          ok = ok && eq(y, [base 0]);                    % short packet
y = callAdv(pk(5, v1), 64, init);          ok = ok && eq(y, [sv(v1) 5]);                  % accepted
bad = [2.5 3 0.6 -0.1 0 61 11 201 0.01 6 -1 1001 10.5];
y = callAdv(pk(6, bad), 64, init);         ok = ok && eq(y, [sv(v1) 6]);                  % every field out of range: keep, seq 6
frac = [1.0 1.6 0.05 0.1 15.5 12.5 8 5.5 0.7 0.9 300 NaN NaN];
y = callAdv(pk(7, frac), 64, init);        ok = ok && eq(y, [sv(v1) 7]);                  % windows/strides not whole: keep
y = callAdv(pk(8, [1.7 1.6 v1(3:13)]), 64, init);  ok = ok && eq(y, [sv(v1) 8]);          % min >= max: both keep
y = callAdv(pk(9, [1.7 1.9 v1(3:13)]), 64, init);  ok = ok && eq(y, [sv([1.7 1.9 v1(3:13)]) 9]); % both move together
y = callAdv(pk(10, [NaN 1.65 v1(3:13)]), 64, init); ok = ok && eq(y, [sv([1.7 1.9 v1(3:13)]) 10]); % max 1.65 < min in use 1.7: keep
y = callAdv(none, 0, i2);                  ok = ok && eq(y, [sv([1.7 1.9 v1(3:13)]) 10]); % link stall + setparam: held
lo = [0.2 2.0 0 0 1 1 0 0 0.05 0 0 0 0];
y = callAdv(pk(11, lo), 64, init);         ok = ok && eq(y, [sv(lo) 11]);                 % low edges accepted
hi = [0.2 2.0 0.5 0.5 60 60 10 200 3 5 5000 1000 10];
y = callAdv(pk(12, hi), 64, init);         ok = ok && eq(y, [sv(hi) 12]);                 % high edges accepted
clear settings_adv_gate_5435
end

function ok = guardGateScenario()
% settings_guard_gate_5436: [floor_on slack_thr slack_ms floor_nm cut_on jam_apnm jam_ms fb_sel seq]
clear settings_guard_gate_5436
base = [1 -0.5 20 0.5 1 5 100 0];
init = num2cell(base);
none = single(zeros(1, 12));
pk = @(seq, v) single([4136 1 seq v 0]);
sv = @(v) double(single(v));
eq = @(y, e) numel(y) == numel(e) && max(abs(y - e)) < 1e-9;
v1 = [0 -1 30 1 0 8 200 1];
ok = true;
y = callGuardGate(none, 0, init);          ok = ok && eq(y, [base 0]);
p = pk(3, v1); p(1) = 4135;
y = callGuardGate(p, 48, init);            ok = ok && eq(y, [base 0]);              % 5435's magic
y = callGuardGate(pk(3, v1), 64, init);    ok = ok && eq(y, [base 0]);              % wrong length
y = callGuardGate(pk(3, v1), 48, init);    ok = ok && eq(y, [sv(v1) 3]);            % accepted
bad = [2 0 0.5 4 -1 0.5 5 2];
y = callGuardGate(pk(4, bad), 48, init);   ok = ok && eq(y, [sv(v1) 4]);            % every field invalid: keep
y = callGuardGate(none, 0, num2cell([1 -2 5 2 1 9 50 0])); ok = ok && eq(y, [sv(v1) 4]); % stall + setparam: held
edge = [1 -5 1 0 1 1 10 0];
y = callGuardGate(pk(5, edge), 48, init);  ok = ok && eq(y, [sv(edge) 5]);
edge = [1 -0.05 500 3 1 50 2000 1];
y = callGuardGate(pk(6, edge), 48, init);  ok = ok && eq(y, [sv(edge) 6]);
clear settings_guard_gate_5436
end

function y = callGuardGate(pkt, n, i)
[a1, a2, a3, a4, a5, a6, a7, a8, s] = settings_guard_gate_5436(pkt, n, i{:});
y = [a1 a2 a3 a4 a5 a6 a7 a8 s];
end

function ok = torqueGuardScenario()
% torque_guard(cmd, tau12, tau_raw, i_act, drive_en, motor, heel, settings...) -> [cmd_g fb slack jam n n_stride tau45]
d = {1, -0.5, 20, 0.5, 1, 5, 100, 0};          % defaults
ok = true;
clear torque_guard
for k = 1:20, y = tg(0, -1, -1, 0, 1, 1, 0, d); end
ok = ok && y(3) == 0 && y(1) == 0;              % 20 ms below -0.5: not yet
y = tg(0, -1, -1, 0, 1, 1, 0, d);  ok = ok && y(3) == 1 && y(1) == 0.5 && y(5) == 1;   % 21st ms: slack, floor 0.5
y = tg(2, -1, -1, 0, 1, 1, 0, d);  ok = ok && y(1) == 2;                               % floor is a minimum only
y = tg(0, 0.1, 0.1, 0, 1, 1, 0, d); ok = ok && y(3) == 0 && y(1) == 0;                 % torque > 0: released
clear torque_guard
dOff = d; dOff{1} = 0;
for k = 1:30, y = tg(0, -1, -1, 0, 1, 1, 0, dOff); end
ok = ok && y(3) == 1 && y(1) == 0;              % floor off: flag only
clear torque_guard
for k = 1:30, y = tg(0, -1, -1, 0, 0, 1, 0, d); end
ok = ok && y(3) == 0;                           % drive disabled: nothing
clear torque_guard
for k = 1:100, y = tg(3, 1, 1, 10, 1, 1, 0, d); end
ok = ok && y(4) == 0 && y(1) == 3;              % 10 A at 1 Nm for 100 ms: not yet
y = tg(3, 1, 1, 10, 1, 1, 0, d);   ok = ok && y(4) == 1 && y(1) == 0;                  % 101st ms: jam, command 0
for k = 1:10, y = tg(3, 1, 1, 0, 1, 1, 0, d); end
ok = ok && y(4) == 1 && y(1) == 0;              % latched after the current drops
y = tg(3, 1, 1, 0, 1, 0, 0, d);    y = tg(3, 1, 1, 0, 1, 1, 0, d);
ok = ok && y(4) == 0 && y(1) == 3;              % Motor OFF -> ON clears it
clear torque_guard
dCut = d; dCut{5} = 0;
for k = 1:102, y = tg(3, 1, 1, 10, 1, 1, 0, dCut); end
ok = ok && y(4) == 1 && y(1) == 3;              % cut off: flag only
clear torque_guard
for k = 1:100, y = tg(3, 4, 4, 15, 1, 1, 0, d); end
ok = ok && y(4) == 0;                           % 15 A at 4 Nm = 3.75 A/Nm: normal
clear torque_guard
dFb = d; dFb{8} = 1;
for k = 1:200, y = tg(0, 0, 2, 0, 1, 1, 0, dFb); end
ok = ok && abs(y(2) - 2) < 1e-6 && abs(y(7) - 2) < 1e-6;   % 45 Hz feedback settles on the raw torque
clear torque_guard
for k = 1:25, tg(0, -1, -1, 0, 1, 1, 0, d); end
tg(0, 0.1, 0.1, 0, 1, 1, 0, d);
for k = 1:25, tg(0, -1, -1, 0, 1, 1, 0, d); end
y = tg(0, 0.1, 0.1, 0, 1, 1, 1, d);
ok = ok && y(5) == 2 && y(6) == 2;              % 2 events, heel strike -> last stride count 2
clear torque_guard
end

function y = tg(cmd, t12, traw, i, en, mot, heel, s)
[a, b, c, d, e, f, g] = torque_guard(cmd, t12, traw, i, en, mot, heel, s{:});
y = [a b c d e f g];
end

function y = callAdv(pkt, n, i)
[a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11, a12, a13, s] = settings_adv_gate_5435(pkt, n, i{:});
y = [a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 a11 a12 a13 s];
end

function ok = fadeScenario()
% torque_safety_fade: [torque_cmd standing gain]; assistive torque 5 N*m, assist on
ok = true;
tol = 1e-9;
walk = repmat([1000 0], 1, 350);                      % pSum range 1000 over 0.7 s: walking
% fade 200 ms, threshold 200
clear torque_safety_fade
y = runFade(walk, 1, 200, 200);                       % 700 steps walking: gain 0 -> 1 in 200 ms, then 1
ok = ok && y(end, 2) == 0 && abs(y(200, 3) - 1) < tol && abs(y(199, 3) - 199 / 200) < tol && abs(y(end, 1) - 5) < tol;
y = runFade(500 * ones(1, 700), 1, 200, 200);         % standing: test true once the last walking sample leaves
ok = ok && all(y(1:699, 2) == 0) && y(700, 2) == 1 && abs(y(700, 3) - 0.995) < tol;
y = runFade(500 * ones(1, 100), 1, 200, 200);         % 100 ms later: gain 1 - 101/200
ok = ok && abs(y(end, 3) - 0.495) < tol && abs(y(end, 1) - 0.495 * 5) < tol;
y = runFade([2000 500 * ones(1, 99)], 1, 200, 200);   % walking again mid-ramp: up from 0.495, no jump
ok = ok && y(1, 2) == 0 && abs(y(1, 3) - 0.5) < tol && abs(y(100, 3) - 0.995) < tol;
y = runFade(500 * ones(1, 1400), 0, 200, 200);        % assist off: torque 0
ok = ok && all(y(:, 1) == 0) && y(end, 3) == 0;
% fade 0 = the old hard cut
clear torque_safety_fade
y = runFade(walk, 1, 200, 0);
ok = ok && all(abs(y(:, 1) - 5) < tol) && all(y(:, 3) == 1);
y = runFade(500 * ones(1, 700), 1, 200, 0);
ok = ok && all(y(1:699, 1) == 5) && y(700, 1) == 0 && y(700, 3) == 0;
% threshold 0: never standing
clear torque_safety_fade
y = runFade(500 * ones(1, 1500), 1, 0, 200);
ok = ok && all(y(:, 2) == 0) && abs(y(end, 1) - 5) < tol;
clear torque_safety_fade
end

function ok = heelCalScenarios(hsS, pcS)
% run 16f: the Heel Strike and pressure calibration scripts from the model, run as functions at 1 kHz
d = fullfile(tempdir, 'afo_r1_16f_test');
if ~isfolder(d), mkdir(d); end
fid = fopen(fullfile(d, 'heelStrike_detect.m'), 'w'); fwrite(fid, hsS); fclose(fid);
fid = fopen(fullfile(d, 'pressure_heel_Calib.m'), 'w'); fwrite(fid, pcS); fclose(fid);
addpath(d);  rehash;
c = onCleanup(@() rmpath(d));
ok = true;
% (a) standing noise pSum 17.8 +- 1.5 for 60 s, calibration at 5 s: rejected, thr 0, no strikes
rng(1);
[ns, thr, st] = runHS(17.8 + 1.5 * randn(1, 60000), 5);
ok = ok && ns == 0 && thr(end) == 0 && st(end) == -1 && any(st == 2);
% (b) walking-like pSum 20 -> 700 -> 20 at 0.75 Hz, calibration at 1 s: accepted thr 156, one strike per stride after the window
tt = (0:59999) / 1000;  ps = 360 - 340 * cos(2 * pi * 0.75 * tt);
[ns, thr, st, hs] = runHS(ps, 1);
up = find(ps(2:end) >= 156 & ps(1:end - 1) < 156) + 1;          % up-crossings of 156
nExp = sum(tt(up) > 31.001);
ok = ok && st(end) == 1 && abs(thr(end) - 156) < 1e-6 && ns == nExp && nExp >= 20 && all(tt(hs) > 31);
% (c) two up-crossings 0.3 s apart with a fixed threshold 156: one strike; a third one 1 s later: a second strike
clear heelStrike_detect
p = 20 * ones(1, 2000);  p(100:200) = 300;  p(400:500) = 300;  p(1400:1500) = 300;
n = 0;
for k = 1:numel(p)
    n = n + heelStrike_detect(true, [0 p(k) 0 0 0 0 0 0], 156);
end
ok = ok && n == 2;
clear heelStrike_detect pressure_heel_Calib
end

function [ns, thr, st, hs] = runHS(ps, tCal)
clear heelStrike_detect pressure_heel_Calib
n = numel(ps);  thr = zeros(1, n);  st = zeros(1, n);  hit = false(1, n);
for k = 1:n
    t = (k - 1) / 1000;
    x = [0 ps(k) 0 0 0 0 0 0];                   % pHeel = p2, pToe = 0 -> pSum = ps
    [thr(k), st(k)] = pressure_heel_Calib(t >= tCal && t < tCal + 0.1, x, 0.2, t, 30);
    hit(k) = heelStrike_detect(true, x, thr(k));
end
ns = sum(hit);  hs = find(hit);
end

function y = runFade(psum, assist, pthr, fade)
y = zeros(numel(psum), 3);
for k = 1:numel(psum)
    [a, b, c] = torque_safety_fade(5, psum(k), 0, assist, 0, pthr, fade);
    y(k, :) = [a b c];
end
end

function y = callGate(pkt, n, i)
[a, b, c, d, e, f, s] = settings_gate_5434(pkt, n, i{:});
y = [a b c d e f s];
end

function R = rampTests(afo, here)
% run 16g: named Assist Ramp tests (round1/assist_ramp.m) + the page's reference cases + a T05/T06 replay.
% A "stride" = a 1 ms heel-strike pulse with the latched level updated on the SAME tick (as MATLAB
% Function2 -> Goto -> From -> Assist Ramp in the model), then 999 ticks without a strike.
R = cell(0, 3);
% 1 Fixed K 5, step 1: 1..5, done at stride 5; then K 5 -> 7 applies at the next latch at once
[lv, ~, act] = rampStrides([5 5 5 5 5 7 7], 1);
R(end + 1, :) = {'ramp_fixedK5_step1', isequal(lv, [1 2 3 4 5 7 7]) && act(4) == 1 && act(5) == 0, ...
    sprintf('applied %s, done at stride %d; K 5->7 at once', mat2str(lv), find(act == 0, 1))};
% 2 step 0.5, K 5: done after 10 strides
[lv, ~, act] = rampStrides(5 * ones(1, 12), 0.5);
R(end + 1, :) = {'ramp_step05_K5', isequal(lv, [0.5:0.5:5 5 5]) && act(9) == 1 && act(10) == 0, ...
    sprintf('applied %s, done at stride %d', mat2str(lv), find(act == 0, 1))};
% 3 RL falling 8 7 6 5 5: 1 2 3 4 5, done at stride 5
[lv, ~, act] = rampStrides([8 7 6 5 5], 1);
R(end + 1, :) = {'ramp_RL_falling', isequal(lv, [1 2 3 4 5]) && act(4) == 1 && act(5) == 0, ...
    sprintf('applied %s, done at stride %d', mat2str(lv), find(act == 0, 1))};
% 4 RL rising 2 4 6 8 10 10 ...: applied = min(live level, cap), done only when cap >= live level
Ls = [2 4 6 8 10 10 10 10 10 10 10 10];
[lv, cp, act] = rampStrides(Ls, 1);
dn = find(act == 0, 1);
okR = ~isempty(dn) && isequal(lv(1:dn), min(Ls(1:dn), 1:dn)) && all(cp(1:dn - 1) < Ls(1:dn - 1)) && cp(dn) >= Ls(dn) ...
    && all(lv(dn:end) == Ls(dn:end));
R(end + 1, :) = {'ramp_RL_rising', okR, sprintf('applied %s, done at stride %d (cap %g >= level %g)', mat2str(lv), dn, cp(dn), Ls(dn))};
% 5 Assist off mid-ramp at the TORQUE level: MATLAB Function7 (torque_safety_fade) x Assistance_Signal is 0 on
%   the same tick; ON again restarts at cap 0
clear assist_ramp torque_safety_fade
L = 6;
assist_ramp(L, 0, 1, 0, 1);
for k = 1:300, tq(1, 1, 0, L, 1); end                   % ON; fade gain ramps to 1 (threshold 0: never standing)
for s = 1:3
    tq(1, 1, 1, L, 1);
    for k = 1:999, tq(1, 1, 0, L, 1); end
end
[t1, lvA] = tq(1, 1, 0, L, 1);
[t2, ~, cpOff] = tq(0, 1, 0, L, 1);                     % Assist OFF tick
[t3, lvOn, cpOn] = tq(1, 1, 0, L, 1);                   % ON again
[~, lv1] = tq(1, 1, 1, L, 1);                           % first strike after ON
ok5 = lvA == 3 && abs(t1 - 3) < 1e-9 && t2 == 0 && cpOff == 0 && t3 == 0 && lvOn == 0 && cpOn == 0 && lv1 == 1;
R(end + 1, :) = {'ramp_assist_off_midramp', ok5, sprintf('torque %.3g before OFF, %g on the OFF tick; ON again: applied %g (cap %g), first strike %g', ...
    t1, t2, lvOn, cpOn, lv1)};
clear torque_safety_fade
% 6 re-arm rules: Motor OFF re-arms; the standstill fade / stall / jam are not inputs (5 inputs only) and a
%   long standing period without strikes (where the standstill fade engages) does not touch the cap
[~, cA] = rampStrides([8 8 8], 1);
for k = 1:5000, [~, cB] = assist_ramp(8, 1, 1, 0, 1); end
[~, cM] = assist_ramp(8, 1, 0, 0, 1);                   % Motor OFF -> re-armed, cap 0
[~, ~, aM] = assist_ramp(8, 1, 1, 0, 1);
lvM = assist_ramp(8, 1, 1, 1, 1);
ok6 = cA(end) == 3 && cB == 3 && cM == 0 && aM == 1 && lvM == 1 && nargin('assist_ramp') == 5;
R(end + 1, :) = {'ramp_rearm_rules', ok6, sprintf('cap %g mid-ramp, %g after 5 s standing, %g at Motor OFF; Motor ON: first strike %g; %d inputs (no fade/stall/jam input)', ...
    cA(end), cB, cM, lvM, nargin('assist_ramp'))};
% 7 step 0 = 16f: applied = latched, immediately
[lv, ~, act] = rampStrides([8 6 3 9], 0);
R(end + 1, :) = {'ramp_step0_legacy', isequal(lv, [8 6 3 9]) && all(act == 0), sprintf('applied %s', mat2str(lv))};
% 8 no strikes: stays 0
clear assist_ramp
assist_ramp(7, 0, 1, 0, 1);
for k = 1:5000, lv8 = assist_ramp(7, 1, 1, 0, 1); end
R(end + 1, :) = {'ramp_no_strikes', lv8 == 0, sprintf('applied after 5 s ON without strikes: %g', lv8)};
% 9 5435 index 14 (p(15)) = ramp_step 0..10; negative / NaN / > 10 keep; index 15 fade unchanged
clear settings_adv_gate_5435
b9 = {0.8, 1.5, 0.04, 0.08, 20, 10, 9, 10, 0.45, 0.55, 200, 200, 1};
p9 = @(seq, r, f) single([4135 1 seq 0.8 1.5 0.04 0.08 20 10 9 10 0.45 0.55 200 r f]);
y0 = callAdvAll(single(zeros(1, 16)), 0, b9);
ya = callAdvAll(p9(1, 0.5, 300), 64, b9);  yb = callAdvAll(p9(2, -1, 250), 64, b9);  yc = callAdvAll(p9(3, NaN, 250), 64, b9);
yd = callAdvAll(p9(4, 10.5, 250), 64, b9);  ye = callAdvAll(p9(5, 0, 250), 64, b9);  yf = callAdvAll(p9(6, 10, 150), 64, b9);
ok9 = y0(13) == 1 && ya(13) == 0.5 && ya(12) == 300 && yb(13) == 0.5 && yb(12) == 250 && yc(13) == 0.5 && yd(13) == 0.5 ...
    && ye(13) == 0 && yf(13) == 10 && yf(12) == 150;
R(end + 1, :) = {'gate5435_idx14', ok9, sprintf('default %g; 0.5 taken; -1 / NaN / 10.5 keep %g / %g / %g; 0 and 10 taken (%g, %g); fade (idx 15) %g / %g / %g', ...
    y0(13), yb(13), yc(13), yd(13), ye(13), yf(13), ya(12), yb(12), yf(12))};
clear settings_adv_gate_5435
% ref: the page's reference vectors (AFO_app/test/fixtures/assist_ramp_cases.json, read from the copy in round1/run16g)
ref = jsondecode(fileread(fullfile(here, 'run16g', 'assist_ramp_cases.json')));
[nOk, nAll, msg, bad] = refCases(ref);
R(end + 1, :) = {'ramp_reference_cases', nOk == nAll && isempty(bad), sprintf('%d/%d identical (tol 1e-9; applied = 0 while Assist off, as the MATLAB Function7 gate does)%s', nOk, nAll, msg)};
% 11 replay T05 / T06 (round1/sim_small): heel strikes + latched K as logged. The 5431 Assist command is not in
%    the file, so Assist ON edges are SIMULATED 0.5 s before the first strike of each walking bout (bout =
%    strikes less than 3 s apart). Check: applied at stride k after ON <= min(step*k, latched K).
D = fullfile(afo, 'round1', 'sim_small');
txt = {};  ok11 = true;
for tr = {'T05', 'T06'}
    fid = fopen(fullfile(D, [tr{1} '_small.f32']));  a = reshape(fread(fid, inf, 'single=>double'), 20, []).';  fclose(fid);
    t = a(:, 1);  h = a(:, 12) > 0.5;  K = a(:, 13);
    rs = find(diff(h) == 1) + 1;
    gap = [inf; diff(t(rs))];
    bStart = find(gap > 3);
    for st = [1 0.5]
        worst = -inf;
        for bi = 1:numel(bStart)
            i1 = bStart(bi);  i2 = numel(rs);  if bi < numel(bStart), i2 = bStart(bi + 1) - 1; end
            idx = rs(i1:i2);
            clear assist_ramp
            assist_ramp(K(idx(1)), 0, 1, 0, st);  assist_ramp(K(idx(1)), 1, 1, 0, st);    % simulated ON edge
            for k = 1:numel(idx)
                lvk = assist_ramp(K(idx(k)), 1, 1, 1, st);  assist_ramp(K(idx(k)), 1, 1, 0, st);
                worst = max(worst, lvk - min(st * k, K(idx(k))));
                if k <= 4 && bi == 1, txt{end + 1} = sprintf('%s step %g stride %d (t %.2f s): K %g -> applied %g', tr{1}, st, k, t(idx(k)), K(idx(k)), lvk); end %#ok<AGROW>
            end
        end
        ok11 = ok11 && worst <= 1e-9;
        txt{end + 1} = sprintf('%s step %g: %d simulated ON edges (%d strikes), max(applied - min(step*k, K)) = %.3g', tr{1}, st, numel(bStart), numel(rs), worst); %#ok<AGROW>
    end
end
fprintf('      %s\n', txt{:});
R(end + 1, :) = {'replay_T05_T06_ramp', ok11, 'applied <= min(step x stride, K) after every simulated Assist ON edge, steps 1 and 0.5 (ON edges simulated: not in the log)'};
clear assist_ramp
end

function [lv, cp, act] = rampStrides(Ls, step)
% Assist + Motor ON (from OFF), then one heel strike per stride with the latched level Ls(k) on that tick
clear assist_ramp
assist_ramp(0, 0, 0, 0, step);
for k = 1:10, assist_ramp(0, 1, 1, 0, step); end
n = numel(Ls);  lv = zeros(1, n);  cp = zeros(1, n);  act = zeros(1, n);
for k = 1:n
    [lv(k), cp(k), act(k)] = assist_ramp(Ls(k), 1, 1, 1, step);
    for j = 1:999, assist_ramp(Ls(k), 1, 1, 0, step); end
end
end

function [t, lv, cp] = tq(assist, motor, heel, L, step)
% Assist Ramp -> Product1 (moment 1) -> MATLAB Function7 (torque_safety_fade: x Assistance_Signal; threshold 0, fade 200 ms)
[lv, cp] = assist_ramp(L, assist, motor, heel, step);
t = torque_safety_fade(lv, 0, 0, assist, 0, 0, 200);
end

function y = callAdvAll(pkt, n, i)
[a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11, a12, a13, s] = settings_adv_gate_5435(pkt, n, i{:});
y = [a1 a2 a3 a4 a5 a6 a7 a8 a9 a10 a11 a12 a13 s];
end

function [nOk, nAll, msg, bad] = refCases(ref)
if isstruct(ref), ref = num2cell(ref); end
nAll = numel(ref);  nOk = 0;  msg = '';  bad = {};
for c = 1:nAll
    C = ref{c};
    clear assist_ramp
    on = false;  L = 0;
    ev = C.events;  if ~iscell(ev), ev = num2cell(ev, 2); end
    exp_ = C.applied(:)';  got = zeros(1, numel(ev));
    assist_ramp(0, 0, 0, 0, C.step);
    for k = 1:numel(ev)
        e = ev{k};
        if ischar(e) && strcmp(e, 'on')
            on = true;  lvk = assist_ramp(L, 1, 1, 0, C.step);
        elseif ischar(e) && strcmp(e, 'off')
            on = false;  lvk = assist_ramp(L, 0, 1, 0, C.step);
        else
            if iscell(e), L = double(e{2}); else, L = double(e(2)); end
            lvk = assist_ramp(L, double(on), 1, 1, C.step);  assist_ramp(L, double(on), 1, 0, C.step);
        end
        got(k) = double(on) * lvk;              % applied torque level: 0 while Assist off (MATLAB Function7 gate)
    end
    if numel(got) == numel(exp_) && max(abs(got - exp_)) <= 1e-9
        nOk = nOk + 1;
    else
        bad{end + 1} = C.name; %#ok<AGROW>
    end
    if ~(numel(got) == numel(exp_) && max(abs(got - exp_)) <= 1e-9) && numel(bad) == 1
        k = find(abs(got - exp_) > 1e-9, 1);
        msg = sprintf('; FIRST MISMATCH "%s" event %d: expected %g, got %g (expected %s, got %s)', C.name, k, exp_(k), got(k), mat2str(exp_), mat2str(got));
    end
end
end

function R = swingTests(afo, here)
% run 16g swing zero (Andy Nov 30, variant A): named tests of swing_gain_zero.m, settings_guard_gate_5436_swing.m and
% torque_guard_swing.m. Synthetic stride: heel strike pulse at the start, pSum12 = 700 until 60 % of the stride, then
% 20 (p(2) carries it: pSum = max(p2,p7) + 1.5*max(rest) with the rest 0), stride 1.2 s.
R = cell(0, 3);
Ts = 1200;  st = @(k) 700 * (mod(k - 1, Ts) < 0.6 * Ts) + 20 * (mod(k - 1, Ts) >= 0.6 * Ts);
[g, fl, cs] = swingRun(@(k) st(k), 3 * Ts, 100, @(k) 1);
k2 = Ts + 1;  to = find(fl(k2:end) > 0.5, 1) + k2 - 1;        % toe-off in stride 2 (stride 1 sets the peak)
ok1 = ~isempty(to) && to == k2 + round(0.6 * Ts) && abs(g(to) - 1) < 1e-12 && abs(g(to + 50) - 0.5) < 1e-12 && g(to + 100) == 0;
R(end + 1, :) = {'swing_fade_1_to_0', ok1, sprintf('toe-off at %.0f %% of stride 2; gain %g / %g / %g at +0 / +50 / +100 ms', 100 * (to - k2) / Ts, g(to), g(to + 50), g(to + 100))};
hs3 = 2 * Ts + 1;
R(end + 1, :) = {'swing_gain_0_until_HS', all(g(to + 100:hs3 - 1) == 0) && all(fl(to:hs3 - 1) == 1), sprintf('gain 0 and flag 1 from +100 ms to the next heel strike (%d ticks)', hs3 - 1 - (to + 100) + 1)};
R(end + 1, :) = {'swing_gain_1_at_HS', g(hs3) == 1 && fl(hs3) == 0 && g(hs3 - 1) == 0, sprintf('gain %g -> %g at the heel-strike tick, flag %g', g(hs3 - 1), g(hs3), fl(hs3))};
% no trigger before 30 % of the stride: a dip to 20 at 10-25 % of stride 2 does nothing; the real drop at 60 % does
dip = @(k) (mod(k - 1, Ts) >= 0.10 * Ts && mod(k - 1, Ts) < 0.25 * Ts && k > Ts) * 20 + ~(mod(k - 1, Ts) >= 0.10 * Ts && mod(k - 1, Ts) < 0.25 * Ts && k > Ts) * st(k);
[~, fl2] = swingRun(dip, 3 * Ts, 100, @(k) 1);
early = any(fl2(Ts + 1:Ts + round(0.30 * Ts) - 1) > 0.5);  to2 = find(fl2(Ts + 1:end) > 0.5, 1) + Ts;
R(end + 1, :) = {'swing_no_trigger_before_30pct', ~early && to2 == k2 + round(0.6 * Ts), sprintf('dip at 10-25 %%: no flag; toe-off at %.0f %% of the stride', 100 * (to2 - k2) / Ts)};
% fade -1 = exactly the command as before (bit for bit), on a random command
rng(7);  cmdv = 5 * rand(1, 3 * Ts);
[g3, fl3, cs3] = swingRun(@(k) st(k), 3 * Ts, -1, @(k) cmdv(k));
R(end + 1, :) = {'swing_off_bitexact', isequal(cs3, cmdv) && all(g3 == 1) && all(fl3 == 0), 'fade_ms -1: cmd_swing == cmd (isequal), gain 1, flag 0 on all ticks'};
[g4, fl4] = swingRun(@(k) st(k), 3 * Ts, 0, @(k) 1);
t4 = find(fl4(k2:end) > 0.5, 1) + k2 - 1;
R(end + 1, :) = {'swing_fade0_hard_cut', g4(t4) == 0 && g4(t4 - 1) == 1, sprintf('fade_ms 0: gain %g the tick before, %g at the toe-off tick', g4(t4 - 1), g4(t4))};
% 5436 index 11 (1-based 12): -1 / 0 / 150 / 300 taken; -2 / 301 / NaN keep the last good value; other fields as the 16f gate
clear settings_guard_gate_5436_swing settings_guard_gate_5436
i8 = {1, -0.5, 20, 0.5, 1, 7.5, 150, 0};
pk = @(seq, v) single([4136 1 seq 1 -0.5 20 0.5 1 7.5 150 0 v]);
gs = @(p) callGuardSwing(p, [i8 {100}]);
y0 = gs(single(zeros(1, 12)));  ya = gs(pk(1, 150));  yb = gs(pk(2, -2));  yc = gs(pk(3, 301));  yd = gs(pk(4, NaN));
ye = gs(pk(5, -1));  yf = gs(pk(6, 0));  yg = gs(pk(7, 300));
old = callGuardGate16f(pk(7, 300), i8);
ok9 = y0(9) == 100 && ya(9) == 150 && yb(9) == 150 && yc(9) == 150 && yd(9) == 150 && ye(9) == -1 && yf(9) == 0 && yg(9) == 300 ...
    && isequal(yg([1:8 10]), old);
R(end + 1, :) = {'gate5436_idx11_swing_fade', ok9, sprintf('default %g; 150 taken; -2 / 301 / NaN keep %g / %g / %g; -1, 0, 300 taken; other 8 fields + seq = 16f gate', y0(9), yb(9), yc(9), yd(9))};
clear settings_guard_gate_5436_swing settings_guard_gate_5436
% slack floor: in stance fb < -0.5 for > 20 ms floors the command to 0.5; in swing it does not
c1 = guardRun(0);  c2 = guardRun(1);
R(end + 1, :) = {'slack_floor_stance_only', c1.floor && ~c2.floor && c2.slack, sprintf('stance: cmd %g (floor 0.5); swing: cmd %g, slack flag %d (shown, not acted on)', c1.cmd, c2.cmd, c2.slack)};
R(end + 1, :) = {'slack_count_stance_only', c1.n == 1 && c2.n == 0, sprintf('slack events counted: stance %d, swing %d', c1.n, c2.n)};
% swing_flag 0 = torque_guard.m bit for bit (random inputs)
clear torque_guard torque_guard_swing
rng(3);  okB = true;
for k = 1:3000
    a = {randn * 3, randn * 2, randn * 2, randn * 20, double(rand > 0.05), double(rand > 0.01), double(rand > 0.99), 1, -0.5, 20, 0.5, 1, 7.5, 150, double(rand > 0.5)};
    [o1{1:7}] = torque_guard(a{:});  [o2{1:7}] = torque_guard_swing(a{:}, 0);
    okB = okB && isequal(o1, o2);
end
R(end + 1, :) = {'guard_swing0_equals_16f', okB, '3000 random ticks: torque_guard_swing(..., swing_flag 0) == torque_guard (isequal on all 7 outputs)'};
clear torque_guard torque_guard_swing
% T05 / T06 replay: swing_gain_zero on round1/sim_small (12 Hz pressures, logged heel strikes) gives the same toe-offs as the
% swing16h study (Python, exported to swing16h/study_toeoffs.json), and the study's sim numbers (part3_sim.json) hold
S = jsondecode(fileread(fullfile(here, 'swing16h', 'study_toeoffs.json')));
P3 = jsondecode(fileread(fullfile(here, 'swing16h', 'part3_sim.json')));
fn = fieldnames(S);  txt = {};  okR = true;
for i = 1:numel(fn)
    w = S.(fn{i});
    fid = fopen(fullfile(afo, 'round1', 'sim_small', [w.trial '_small.f32']));  a = reshape(fread(fid, inf, 'single=>double'), 20, []).';  fclose(fid);
    t = a(:, 1);  m = t >= w.t0 - 1 & t <= w.t1;  t = t(m);  P = a(m, 3:10);  h = a(m, 12);
    clear swing_gain_zero
    fl = zeros(size(t));
    for k = 1:numel(t), [~, ~, fl(k)] = swing_gain_zero(1, P(k, :), h(k), 100); end
    tm = t(find(diff([0; fl]) > 0.5));
    st_ = w.toeoff_t(:);
    d = arrayfun(@(x) min(abs(tm - x)), st_);
    nMatch = sum(d <= 0.0015);
    okR = okR && nMatch >= numel(st_) - 1 && numel(tm) <= numel(st_) + 1;
    txt{end + 1} = sprintf('%s: study %d toe-offs, model %d, matched within 1.5 ms %d', fn{i}, numel(st_), numel(tm), nMatch); %#ok<AGROW>
end
k10 = P3.(matlab.lang.makeValidName('T06 walk_k10')).x1_00;
fA = fieldnames(k10);  A = k10.(fA{2});  C = k10.(fA{1});
okR = okR && abs(A.swing_mean - 0.23) < 0.03 && abs(C.swing_mean - 0.64) < 0.03 && A.jam_trips == 0;
fprintf('      %s\n', txt{:});
R(end + 1, :) = {'replay_T05_T06_swing', okR, sprintf('toe-offs match the swing16h study; study sim T06 k10 swing mean A %.3f vs today %.3f Nm, jam trips %d', A.swing_mean, C.swing_mean, A.jam_trips)};
end

function [g, fl, cs] = swingRun(pf, n, fade, cf)
clear swing_gain_zero
g = zeros(1, n);  fl = g;  cs = g;  Ts = 1200;
for k = 1:n
    h = double(mod(k - 1, Ts) == 0);
    [cs(k), g(k), fl(k)] = swing_gain_zero(cf(k), [0 pf(k) 0 0 0 0 0 0], h, fade);
end
end

function y = callGuardSwing(p, i)
[a1, a2, a3, a4, a5, a6, a7, a8, a9, s] = settings_guard_gate_5436_swing(p, 48, i{:});
y = [a1 a2 a3 a4 a5 a6 a7 a8 a9 s];
end

function y = callGuardGate16f(p, i)
[a1, a2, a3, a4, a5, a6, a7, a8, s] = settings_guard_gate_5436(p, 48, i{:});
y = [a1 a2 a3 a4 a5 a6 a7 a8 s];
end

function c = guardRun(swingFlag)
% 100 ticks of fb = -1 N*m with the drive enabled and a 0 N*m command: slack after 20 ms -> floor 0.5 (stance only)
clear torque_guard_swing
for k = 1:100
    [cmd, ~, sl, ~, nS] = torque_guard_swing(0, -1, -1, 0, 1, 1, 0, 1, -0.5, 20, 0.5, 1, 7.5, 150, 0, swingFlag);
end
c = struct('cmd', cmd, 'floor', cmd == 0.5, 'slack', sl, 'n', nS);
clear torque_guard_swing
end

function n = check(cond, msg)
if cond
    fprintf('PASS  %s\n', msg); n = 0;
else
    fprintf('FAIL  %s\n', msg); n = 1;
end
end
