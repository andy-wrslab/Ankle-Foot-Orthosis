function E = console_udp_layout()
%CONSOLE_UDP_LAYOUT  The 48 values on the console packet, UDP 5433 (Round 1, Nov 19 2026;
%   columns 12-14 Bi-LSTM state added Nov 23, Andy's card "Yes, 15 floats";
%   columns 15-17 added in run 14 (settings over UDP 5434, Andy Nov 23) so the page can
%   adopt the device's settings after a link stall; columns 18-30 added in run 15
%   (Advanced settings over UDP 5435: 11 values in use, their seq, spring stiffness);
%   columns 31-43 added in run 16 (torque guard: slack/jam flags, slack counts, the 8
%   guard settings in use from UDP 5436, their seq); column 44 = standing-still fade time in use
%   (run 16, 5435 field 15)); columns 45-46 = assist ramp step in use and ramp cap, 47-48 = swing zero fade
%   time in use and swing gain (run 16g).
%   Packet: UDP to 192.168.7.15:5433 every 10 ms, N = 49 little-endian float32 ('<49f').
%   Column 0 = model time (same clock as main bus 5431 column 0).
%   Columns 1-17 = the rows below, in order (column = row number).
%   Columns 1-4 and 15-17 are the values IN USE after the 5434 settings gate,
%   columns 18-28 the values in use after the 5435 Advanced gate (29 = its seq);
%   column 30 = spring stiffness (read-only, not settable over UDP);
%   columns 35-42 the torque-guard settings in use after the 5436 gate (43 = its seq).
%   index = element of a vector signal (0 = the whole scalar signal), e.g. BIF_Dbg(8).
%   These are the values the console shows that the main bus 5431 does not carry.
%   Main bus 5431 (31 floats) and 5432 are NOT changed (Andy Nov 19).
%   make_afo_r1 builds the packet from this table and writes console_udp_layout.json
%   (same table, for the webapp parser). Values are the 1 ms signals sampled every 10 ms.

c = { ...
% name                    tag                             unit   description                                                                      index
'side',                   'TX_Side',                      '',    'side in use (Left 0/Right 1); -1 = unset at start, drive held disabled until 0 or 1', 0
'weight_kg',              'TX_Weight',                    'kg',  'body weight in use (moment x weight); build default until a valid 5434 mass', 0
'assist_mode',            'TX_Assist_Mode',               '',    'assist mode in use into the Multiport Switch: 1 = RL, 2 = ILC, 3 = fixed K', 0
'fixed_k_pct',            'TX_Fixed_K',                   '%',   'fixed-K assistance level in use', 0
'cmd_motor',              'START_STOP',                   '',    'control in [1] motor, as latched by the model', 0
'cmd_assist',             'Assistance_Signal',            '',    'control in [2] assist', 0
'cmd_k',                  'K_Signal',                     '',    'control in [3] k', 0
'cmd_calibrate_pressure', 'Pressure_Calibration_Trigger', '',    'control in [4] calibrate pressure', 0
'cmd_reset_sv',           'Reset_SV_Estimator',           '',    'control in [5] reset SV estimator', 0
'imu_ok',                 'IMU_OK',                       '',    '1 = IMU sample good and good for 20 ms', 0
'imu_bad_count',          'IMU_Bad_Count',                '',    'rejected IMU samples since app start', 0
'bif_valid',              'BIF_Valid',                    '',    '1 = Bi-LSTM estimate valid (calibrated, side and BIF_mass_kg set); 10 ms', 0
'bif_cal_progress',       'BIF_Dbg',                      '',    'Bi-LSTM 30 s calibration walk progress 0..1 (dbg element 8); 10 ms', 8
'bif_bias_ready',         'BIF_Bias_Ready',               '',    '1 = gyro bias measured (5 s standing after app start or Calibrate IMU); 1 ms', 0
'gyro_cal_request',       'SET_Gyro',                     '',    'gyro_cal_request counter in use; a change re-runs the 5 s gyro bias', 0
'settings_seq',           'SET_Seq',                      '',    'seq of the last accepted 5434 settings packet (0 = none yet)', 0
'bif_mass_kg',            'SET_BIFMass',                  'kg',  'body mass in use by the Bi-LSTM (0 = not set yet)', 0
'sv_target_min',          'ADV_SVMin',                    'm/s', 'min walking-speed target in use (SV_Target_min)', 0
'sv_target_max',          'ADV_SVMax',                    'm/s', 'max walking-speed target in use (SV_Target_max)', 0
'target_step_up',         'ADV_StepUp',                   'm/s', 'target step up in use (target_speed3)', 0
'target_step_down',       'ADV_StepDown',                 'm/s', 'target step down in use (target_speed4)', 0
'step_up_window',         'ADV_WinUp',                    'strides', 'step-up window in use (window_length)', 0
'step_down_window',       'ADV_WinDown',                  'strides', 'step-down window in use (window_length1)', 0
'high_assist_level',      'ADV_AssistThr',                '',    'high-assist level in use (assist_threshold, 0-10)', 0
'high_assist_strides',    'ADV_MinCycles',                'strides', 'high-assist strides in use (min_cycles)', 0
'torque_p_gain',          'ADV_P',                        '',    'torque PI P gain in use', 0
'torque_i_gain',          'ADV_I',                        '',    'torque PI I gain in use (a change resets the PI integrator)', 0
'standing_still_cutoff',  'ADV_PThresh',                  'counts', 'standing-still cutoff in use (threshold_pressure, pSum range over 0.7 s)', 0
'adv_seq',                'ADV_Seq',                      '',    'seq of the last accepted 5435 Advanced packet (0 = none yet)', 0
'spring_stiffness',       'ADV_Spring',                   'N*m/deg', 'spring stiffness (Spring Constant Nm/deg), read-only', 0
'slack_flag',             'GRD_Slack',                    '',    '1 = slack detected (torque < slack_thr for > slack_ms, drive enabled) until torque > 0', 0
'jam_flag',               'GRD_Jam',                      '',    '1 = jam detected, latched until Motor OFF -> ON', 0
'slack_count',            'GRD_SlackCount',               '',    'slack events since app start', 0
'slack_last_stride',      'GRD_SlackStride',              '',    'slack events in the last completed stride (heel strike to heel strike)', 0
'slack_floor_on',         'GRD_FloorOn',                  '',    'slack floor on (1) / off (0) in use', 0
'slack_thr_nm',           'GRD_SlackThr',                 'N*m', 'slack threshold in use', 0
'slack_ms',               'GRD_SlackMs',                  'ms',  'slack time in use', 0
'slack_floor_nm',         'GRD_FloorNm',                  'N*m', 'slack torque floor in use', 0
'jam_cut_on',             'GRD_CutOn',                    '',    'jam cut on (1) / off (0) in use', 0
'jam_apnm',               'GRD_JamApNm',                  'A/(N*m)', 'jam current-per-torque threshold in use', 0
'jam_ms',                 'GRD_JamMs',                    'ms',  'jam time in use', 0
'fb_filter',              'GRD_FbFilter',                 '',    'PI feedback in use: 0 = 12 Hz torque (as before), 1 = 45 Hz', 0
'guard_seq',              'GRD_Seq',                      '',    'seq of the last accepted 5436 guard packet (0 = none yet)', 0
'standstill_fade_ms',     'ADV_FadeMs',                   'ms',  'standing-still fade time in use (5435 field 15; 0 = hard cut)', 0
'assist_ramp_step',       'ADV_RampStep',                 '%/strike', 'assistance fade-in step in use after Assist ON (5435 field 14; 0 = no ramp; run 16g)', 0
'assist_ramp_cap',        'ASR_Cap',                      '%',   'assistance ramp ceiling now (0 while Assist/Motor off; rises by the step per heel strike; 10 = done; run 16g)', 0
'swing_fade_ms',          'GRD_SwingFadeMs',              'ms',  'swing zero fade-out time in use (5436 index 11; -1 = off, 0 = hard cut; run 16g)', 0
'swing_gain',             'SWG_Gain',                     '',    'swing zero gain now (1 in stance, fades to 0 after toe-off, 0 in swing; run 16g)', 0
};
E = cell2struct(c, {'name', 'tag', 'unit', 'description', 'index'}, 2);
end
