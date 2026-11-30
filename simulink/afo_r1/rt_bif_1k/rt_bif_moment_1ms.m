function [M_Nmkg, stance, dbg1k] = rt_bif_moment_1ms(fsr, mass_kg, corr, reset)
%RT_BIF_MOMENT_1MS  1 kHz ankle-moment output of the small BIF estimator (v3, Nov 24 2026).
% The physics part (insole force -> nGRF_phys, scaled cells -> xCoP -> CoP_phys) is recomputed every 1 ms from the
% current insole sample; the three net corrections (dvGRF, dCoP, dM), the FSR scaling (low, top) and the state come
% from the latest 10 ms rt_bif_estimator tick (its 5th output corr, through a 10 ms -> 1 ms Rate Transition) and are
% held for 10 ms. At a 100 Hz tick with that tick's own corrections this equals rt_bif_estimator's moment exactly.
%   fsr      1x8 insole FSR p0..p7, the same bus signal as rt_bif_estimator gets (1 ms task, not held)
%   mass_kg  the same mass as rt_bif_estimator (BIF_mass_kg)
%   corr     1x22 [state, valid, dvGRF, dCoP, dM, out, low(1x8), top(1x8)] from rt_bif_estimator
%   reset    1 = clear state (tie to the estimator's reset)
% Outputs
%   M_Nmkg   ankle moment, N*m/kg (plantarflexion +); 0 when not valid or not in stance (stance judged every 1 ms)
%   stance   insole force > 20 N, this 1 ms sample
%   dbg1k    1x4 [M ungated, M_bio, vGRF (N/kg), xCoP (mm)]; non-finite entries are sent as 0
% States (from corr): 2 BIF = physics now + held corrections; 3 hold = last 1 ms BIF value;
% 4 physics-only fallback = M_bio now; 0/1/5 = 0.
%#codegen
P = coder.load(coder.const(rt_bif_params_file()), 'phys');
ph = P.phys;
STANCE_N = 20;
persistent last_x last_m
if isempty(last_x) || reset ~= 0
    last_x = zeros(1, 8);  last_m = 0;
end
x = double(fsr(:)');
if all(isfinite(x))
    last_x = x;
else
    x = last_x;                                  % hold the last finite sample (the 10 ms tick flags bad input)
end
c = double(corr(:)');
state = c(1);  valid = c(2) ~= 0;  dv = c(3);  dc = c(4);  dm = c(5);
low = c(7:14);  top = c(15:22);

force = sum(ph.a_kpa * max(x, 0) .^ ph.n) * ph.area_m2 * 1e3;      % N
ngrf_phys = force / max(double(mass_kg), 20);
stance = force > STANCE_N;
s = (x - low) ./ max(top - low, 1);
wgt = max(s, 0);  wgt(~isfinite(wgt)) = 0;
xcop = sum(wgt .* ph.cell_y_mm) / max(sum(wgt), ph.min_w);
cop_phys = -(ph.k * xcop + ph.b_mm) / 1000;
m_bio = -cop_phys * ngrf_phys;
vgrf = max(ngrf_phys + dv, 0);

if state == 2
    m = -(cop_phys + dc) * vgrf + dm;
    last_m = m;
elseif state == 3
    m = last_m;
elseif state == 4
    m = m_bio;
else
    m = 0;
end
if ~isfinite(m), m = 0; valid = false; end
if stance && valid
    M_Nmkg = m;
else
    M_Nmkg = 0;
end
dbg1k = [m, m_bio, vgrf, xcop];
dbg1k(~isfinite(dbg1k)) = 0;
end
