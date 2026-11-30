function make_bif_estimator_timing_model()
%MAKE_BIF_ESTIMATOR_TIMING_MODEL  Separate Speedgoat app that runs the REAL 10 ms estimator (rt_bif_estimator with the
% fast nets and the trained weights) on a synthetic walk, to read its task execution time (TET).
% The synthetic FSRs step every 1.1 s, so the walk is detected after ~5.5 s and the nets run on every tick after that
% (they run during the calibration walk too). Profile >= 40 s and read the TET after t = 10 s.
% It does NOT touch AFO. Loading it REPLACES the app on the Speedgoat: reload AFO afterwards.
%   rt_bif_make_params(fullfile(pwd, 'export_h32'), 32);   % once
%   make_bif_estimator_timing_model
%   tg = slrealtime; connect(tg); load(tg, 'bif_est_timing');
%   startProfiler(tg); start(tg); pause(40); stop(tg); stopProfiler(tg);
here = fileparts(mfilename('fullpath'));
addpath(here); cd(here);
assert(isfile(fullfile(here, rt_bif_params_file())), 'Run rt_bif_make_params first.');
mdl = 'bif_est_timing';
if bdIsLoaded(mdl), close_system(mdl, 0); end
if isfile(fullfile(here, [mdl '.slx'])), delete(fullfile(here, [mdl '.slx'])); end
new_system(mdl);
add_block('simulink/Sources/Clock', [mdl '/Clock']);
add_block('simulink/User-Defined Functions/MATLAB Function', [mdl '/est']);
add_block('simulink/Sinks/Terminator', [mdl '/Out']);
ch = find(sfroot, '-isa', 'Stateflow.EMChart', 'Path', [mdl '/est']);
ch.Script = sprintf(['function y = est(t)\n' ...
    '%% synthetic walk: one step every 1.1 s, 0.65 s stance, heel then toe cells\n' ...
    'ph = mod(t, 1.1) / 0.65;\n' ...
    'shape = max(0, sin(pi * min(ph, 1)));\n' ...
    'heel = shape * max(0, 1 - ph);  toe = shape * min(ph, 1);\n' ...
    'fsr = 900 * [toe, heel, toe, toe, 0.5 * shape, toe, heel, toe] .* (ph <= 1);\n' ...
    'acc = 0.3 + 0.2 * sin(2 * pi * t / 1.1);\n' ...
    '[M, valid, stance, dbg] = rt_bif_estimator(fsr, acc, true, 75, false, false);\n' ...
    'y = M + valid + stance + sum(dbg);\n']);
add_line(mdl, 'Clock/1', 'est/1');
add_line(mdl, 'est/1', 'Out/1');
set_param(mdl, 'SystemTargetFile', 'speedgoat.tlc', 'SolverType', 'Fixed-step', ...
    'Solver', 'FixedStepDiscrete', 'FixedStep', '0.01', 'StopTime', 'Inf');
save_system(mdl, fullfile(here, [mdl '.slx']));
slbuild(mdl);
fprintf('Built %s. Profile >= 40 s; read the TET after t = 10 s (budget 10 ms, aim < 3 ms).\n', mdl);
end
