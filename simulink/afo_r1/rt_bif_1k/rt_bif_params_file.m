function f = rt_bif_params_file()
%RT_BIF_PARAMS_FILE  Which parameter file the real-time BIF functions load (compile-time constant).
% Main model = 1 x 32. To switch to the 1 x 64 backup, change this line and rebuild.
%#codegen
f = 'rt_bif_params_h32.mat';
end
