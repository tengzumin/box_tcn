function [F_wind, wind_parameters] = generate_random_wind( ...
    t, wind_type, wind_amplitude, base_frequency, random_seed)
% GENERATE_RANDOM_WIND 生成九类可复现的一维风力，单位为N。

rng(random_seed, 'twister');
phase_1 = 2*pi*rand;
phase_2 = 2*pi*rand;
F_wind = zeros(size(t));

switch wind_type
    case 1  % 单频正弦风
        F_wind = wind_amplitude*sin(2*pi*base_frequency*t + phase_1);
    case 2  % 多频正弦风
        F_wind = wind_amplitude*(0.65*sin(2*pi*base_frequency*t + phase_1) ...
            + 0.35*sin(2*pi*1.9*base_frequency*t + phase_2));
    case 3  % 单个平滑阵风
        F_wind = smooth_gust(t, 2.0 + 2.0*rand, 1.0 + rand, wind_amplitude);
    case 4  % 正负阵风组合
        F_wind = smooth_gust(t, 2.0, 1.2, wind_amplitude) ...
               + smooth_gust(t, 6.0, 1.0, -0.8*wind_amplitude);
    case 5  % 恒定偏置风，平滑加载
        ramp = min(t/0.8, 1);
        ramp = 0.5 - 0.5*cos(pi*ramp);
        F_wind = wind_amplitude*(2*(rand > 0.5)-1).*ramp;
    case 6  % 低频随机风
        knot_t = linspace(t(1), t(end), 24);
        knot_value = wind_amplitude*(2*rand(size(knot_t))-1);
        F_wind = interp1(knot_t, knot_value, t, 'pchip');
    case 7  % 周期风与阵风混合
        F_wind = 0.65*wind_amplitude*sin(2*pi*base_frequency*t + phase_1) ...
               + smooth_gust(t, 5.0, 1.2, 0.7*wind_amplitude);
    case 8  % 短时间无风，其后出现周期风
        active = t >= 2.0;
        F_wind(active) = wind_amplitude*sin( ...
            2*pi*base_frequency*(t(active)-2.0) + phase_1);
    case 9  % 测试专用：训练中未见的频率和双阵风组合
        F_wind = 0.55*wind_amplitude*sin(2*pi*base_frequency*t + phase_1) ...
               + 0.25*wind_amplitude*cos(2*pi*2.7*base_frequency*t + phase_2) ...
               + smooth_gust(t, 4.2, 0.65, 0.65*wind_amplitude) ...
               + smooth_gust(t, 7.4, 0.50, -0.55*wind_amplitude);
    otherwise
        error('wind_type 必须是 1～9，当前值为 %d。', wind_type);
end

peak_value = max(abs(F_wind));
if peak_value > wind_amplitude && peak_value > 0
    F_wind = F_wind*(wind_amplitude/peak_value);
end

wind_parameters.type = wind_type;
wind_parameters.amplitude = wind_amplitude;
wind_parameters.base_frequency = base_frequency;
wind_parameters.random_seed = random_seed;
wind_parameters.phase_1 = phase_1;
wind_parameters.phase_2 = phase_2;

end

function gust = smooth_gust(t, start_time, duration, amplitude)
gust = zeros(size(t));
active = t >= start_time & t <= start_time + duration;
phase = (t(active) - start_time)/duration;
gust(active) = 0.5*amplitude*(1 - cos(2*pi*phase));
end
