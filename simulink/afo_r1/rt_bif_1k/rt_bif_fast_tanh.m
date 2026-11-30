function y = rt_bif_fast_tanh(x)
%RT_BIF_FAST_TANH  tanh by a 13/6 rational approximation (Eigen's float tanh), max error 2.6e-7.
% Much cheaper than libm tanh/exp on the Speedgoat Atom. sigmoid(x) = 0.5 + 0.5 * tanh(0.5 x).
%#codegen
c = single(7.90531110763549805);
x = min(max(x, -c), c);
x2 = x .* x;
p = x .* (single(4.89352455891786e-03) + x2 .* (single(6.37261928875436e-04) + x2 .* (single(1.48572235717979e-05) ...
    + x2 .* (single(5.12229709037114e-08) + x2 .* (single(-8.60467152213735e-11) + x2 .* (single(2.00018790482477e-13) ...
    + x2 .* single(-2.76076847742355e-16)))))));
q = single(4.89352518554385e-03) + x2 .* (single(2.26843463243900e-03) + x2 .* (single(1.18534705686654e-04) ...
    + x2 .* single(1.19825839466702e-06)));
y = p ./ q;
end
