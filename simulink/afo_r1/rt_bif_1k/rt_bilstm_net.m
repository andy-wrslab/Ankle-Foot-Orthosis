function y = rt_bilstm_net(Xwin, N)
%RT_BILSTM_NET  One Model C delta net: 1-layer Bi-LSTM over a past window + FC head.
%   Xwin  T x D raw inputs, oldest row first, newest (= now) last. T = 50 (0.5 s at 100 Hz).
%   N     the net's numbers, from coder.load (see rt_bilstm_make_params.m):
%         x_mean, x_sd     1 x D   input z-score (training stats)
%         Wih_f, Whh_f     4H x D, 4H x H  forward LSTM weights
%         b_f              4H x 1  forward bias (PyTorch bias_ih + bias_hh)
%         Wih_b, Whh_b, b_b        the same for the backward LSTM
%         head_hn          1 = head reads the backward state after the whole window
%                          (PyTorch h_n); 0 = after the newest sample only (PyTorch output[:, -1])
%         W1, b1, W2, b2   FC head: out = W2 * relu(W1 * [h_fwd; h_bwd] + b1) + b2.
%         hidden_fc        1 = as above; 0 = no hidden layer: W1/b1 are the output
%                          layer, no ReLU, and W2 = 1, b2 = 0.
%         y_mean, y_sd     output un-scaling
%   y     the net's output in its own units (e.g. delta CoP in mm)
%
% Causal: the window ends now, so nothing from the future is used. The backward
% LSTM just reads the same past window from newest to oldest. Both directions
% start from zero state every call, as in training, so the whole window is
% recomputed every tick.
%
% Gate order is PyTorch's: input, forget, cell (g), output.
%#codegen

H = size(N.Whh_f, 2);
T = size(Xwin, 1);
Z = (Xwin - N.x_mean) ./ N.x_sd;           % T x D, z-scored

% input part of all gates for all time steps at once (one matrix product)
Gf = N.Wih_f * Z' + N.b_f;                 % 4H x T
Gb = N.Wih_b * Z' + N.b_b;

% forward: oldest -> newest
h = zeros(H, 1);  c = zeros(H, 1);
for t = 1:T
    [h, c] = lstm_step(Gf(:, t), N.Whh_f, h, c, H);
end
h_fwd = h;

% backward: newest -> oldest
h = zeros(H, 1);  c = zeros(H, 1);
if N.head_hn
    t_last = 1;                            % whole window
else
    t_last = T;                            % newest sample only
end
for t = T:-1:t_last
    [h, c] = lstm_step(Gb(:, t), N.Whh_b, h, c, H);
end
h_bwd = h;

% FC head
a = N.W1 * [h_fwd; h_bwd] + N.b1;
if N.hidden_fc
    a = max(a, 0);                         % ReLU
end
out = N.W2 * a + N.b2;
y = out(1) * N.y_sd + N.y_mean;
end

function [h, c] = lstm_step(gx, Whh, h, c, H)
% one LSTM step; gx = input part of the gates (already includes the bias)
g = gx + Whh * h;
i  = 1 ./ (1 + exp(-g(1:H)));
f  = 1 ./ (1 + exp(-g(H+1:2*H)));
gg = tanh(g(2*H+1:3*H));
o  = 1 ./ (1 + exp(-g(3*H+1:4*H)));
c = f .* c + i .* gg;
h = o .* tanh(c);
end
