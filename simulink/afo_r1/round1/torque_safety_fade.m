function [torque_cmd, standing, gain] = torque_safety_fade(assistive_torque, psum, actual_angle, assist_signal, ...
    angle_threshold, p_threshold, fade_ms)
%TORQUE_SAFETY_FADE  Standing-still cutoff with a fade (run 16, Andy Nov 23: "we should have a fade").
%   Replaces the body of MATLAB Function7 (torque_safety_cmd). Called every 1 ms.
%   Standing test, unchanged from AFO.slx: standing = 1 when the insole pressure sum (pSum)
%   varied by less than p_threshold over the last 700 samples (0.7 s). p_threshold = 0 means
%   never standing (the cutoff is off, as in the original AFO model).
%   Fade: gain ramps linearly toward 0 while standing and toward 1 otherwise, by 1/fade_ms per
%   1 ms step, continuing from where it is if the test flips mid-ramp (no jumps).
%   fade_ms < 1 (0) = hard switch, which is exactly the old block:
%     torque_cmd = 0 when assist on and standing, else assist_signal * assistive_torque.
%   torque_cmd = gain * assist_signal * assistive_torque.
%   The old angle check was computed but never used in the output; it is left out.
%   actual_angle and angle_threshold stay as inputs so the block's wiring is unchanged.
%#codegen
persistent psum_buf psum_idx g
if isempty(psum_buf)
    psum_buf = zeros(1, 700);
    psum_idx = 0;
    g = 0;                    % start cut, as the old block did with its empty buffer
end
psum_idx = mod(psum_idx, numel(psum_buf)) + 1;
psum_buf(psum_idx) = double(psum);
standing = double(max(psum_buf) - min(psum_buf) < double(p_threshold));
target = 1 - standing;
f = double(fade_ms);
if ~(isfinite(f) && f >= 1)
    g = target;               % hard switch (old behaviour)
else
    step = 1 / f;             % 1 ms per call
    if g < target
        g = min(target, g + step);
    elseif g > target
        g = max(target, g - step);
    end
end
gain = g;
torque_cmd = g * double(assist_signal) * double(assistive_torque);
end
