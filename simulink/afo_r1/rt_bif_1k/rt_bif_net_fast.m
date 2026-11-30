function y = rt_bif_net_fast(Gf, Gb, newest, N)
%RT_BIF_NET_FAST  One 1-layer Bi-LSTM + head over cached gate inputs (single precision, fast tanh/sigmoid).
%   Gf, Gb   4H x W rings of the forward / backward gate inputs Ws*x + bs of the last W rows
%   newest   column of the newest row in the rings (1..W); the oldest is the next column (wrapping)
%   N        the net's struct from rt_bif_params_h<H>.mat (fields *_s, Whh_*_s, y_mean, y_sd)
% Same maths as rt_bilstm_net (PyTorch gate order i, f, g, o; head = backward state after the oldest row),
% to ~1e-6 (single precision + rational tanh; checked in NumPy on the export's test windows).
%#codegen
W = size(Gf, 2);
H = size(N.Whh_f_s, 2);
half = single(0.5);
% forward: oldest -> newest
h = zeros(H, 1, 'single');  c = zeros(H, 1, 'single');
for k = 1:W
    col = mod(newest + k - 1, W) + 1;
    [h, c] = step(Gf(:, col), N.Whh_f_s, h, c, H, half);
end
hf = h;
% backward: newest -> oldest
h = zeros(H, 1, 'single');  c = zeros(H, 1, 'single');
for k = 1:W
    col = mod(newest - k + W, W) + 1;
    [h, c] = step(Gb(:, col), N.Whh_b_s, h, c, H, half);
end
a = N.W1_s * [hf; h] + N.b1_s;
a = max(a, single(0));
y = double(N.W2_s * a + N.b2_s) * N.y_sd + N.y_mean;
end

function [h, c] = step(gx, Whh, h, c, H, half)
g = gx;
for j = 1:H                                 % g += Whh * h, column by column (contiguous)
    g = g + Whh(:, j) * h(j);
end
t = rt_bif_fast_tanh([half * g(1:2*H); g(2*H+1:3*H); half * g(3*H+1:4*H)]);
i = half + half * t(1:H);
f = half + half * t(H+1:2*H);
gg = t(2*H+1:3*H);
o = half + half * t(3*H+1:4*H);
c = f .* c + i .* gg;
h = o .* rt_bif_fast_tanh(c);
end
