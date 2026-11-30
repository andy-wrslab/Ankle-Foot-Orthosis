function build_r1_run16g()
% Host-only build of AFO_r1 into round1\target_build_run16g. No target connect, no load.
afo = 'C:\Users\Andy\Desktop\AFO';
bd = fullfile(afo, 'round1', 'target_build_run16g');
assert(~isfolder(bd), 'target_build_run16g already exists');
mkdir(bd); cd(bd);
fprintf('start %s, pwd %s, MATLAB %s\n', datestr(now), pwd, version);
mdl = 'AFO_r1';
load_system(fullfile(afo, [mdl '.slx']));
fprintf('loaded %s\n', fullfile(afo, [mdl '.slx']));
fprintf('SystemTargetFile = %s\n', get_param(mdl, 'SystemTargetFile'));
names = {'P', 'I', 'threshold_pressure', 'slack_floor_on', 'slack_thr_nm', 'slack_ms', 'slack_floor_nm', 'jam_cut_on', 'jam_apnm', 'jam_ms', 'fb_filter'};
for i = 1:numel(names)
    fprintf('VALUE %-20s = %s\n', names{i}, get_param([mdl '/' names{i}], 'Value'));
end
fb = find_system(mdl, 'SearchDepth', 1, 'BlockType', 'Constant');
for i = 1:numel(fb)
    if contains(lower(get_param(fb{i}, 'Name')), 'fade')
        fprintf('VALUE %-20s = %s\n', get_param(fb{i}, 'Name'), get_param(fb{i}, 'Value'));
    end
end
fprintf('PreLoadFcn:\n%s\n---\nInitFcn:\n%s\n---\n', get_param(mdl, 'PreLoadFcn'), get_param(mdl, 'InitFcn'));
bsph = get_param([mdl '/Bi-LSTM Estimator'], 'PortHandles');
for k = 1:numel(bsph.Outport)
    fprintf('BIF out %d: signal name "%s", DataLogging %s\n', k, get_param(bsph.Outport(k), 'Name'), get_param(bsph.Outport(k), 'DataLogging'));
end
fprintf('InitFcn has rt_bif_1k: %d, plain rt_bif: %d\n', contains(get_param(mdl, 'InitFcn'), 'rt_bif_1k'), contains(get_param(mdl, 'InitFcn'), '''rt_bif'''));
Simulink.fileGenControl('set', 'CacheFolder', bd, 'CodeGenFolder', bd, 'createDir', true);
t0 = tic; ok = false;
try
    slbuild(mdl); ok = true;
catch err
    disp(getReport(err, 'extended'));
end
fprintf('build %s, %.1f s\n', mat2str(ok), toc(t0));
f = dir(fullfile(bd, '*.mldatx'));
for i = 1:numel(f)
    fprintf('MLDATX %s  %d B  %s\n', fullfile(f(i).folder, f(i).name), f(i).bytes, f(i).date);
end
Simulink.fileGenControl('reset');
close_system(mdl, 0);
fprintf('end %s\n', datestr(now));
end
