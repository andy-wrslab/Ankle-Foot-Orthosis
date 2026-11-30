function snap_afo_r1(outDir)
%SNAP_AFO_R1  Print AFO_r1 root and the subsystems round 1 touched to PNG (for layout review).
here = fileparts(mfilename('fullpath'));
afo = fileparts(here);
if nargin < 1, outDir = fullfile(here, 'snaps'); end
if ~isfolder(outDir), mkdir(outDir); end
mdl = 'AFO_r1';
load_system(fullfile(afo, [mdl '.slx']));
load_system(fullfile(afo, 'AFO.slx'));            % read-only, for comparison
systems = {'AFO', mdl, [mdl '/Controller'], [mdl '/Console UDP 5433'], [mdl '/Sensor Readings'], [mdl '/SV Estimator'], [mdl '/Bi-LSTM Estimator']};
for i = 1:numel(systems)
    f = fullfile(outDir, [strrep(systems{i}, '/', '__') '.png']);
    print(['-s' systems{i}], '-dpng', '-r200', f);
    fprintf('wrote %s\n', f);
end
end
