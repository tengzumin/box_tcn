function scenario = build_single_test_case(config, case_config)
% BUILD_SINGLE_TEST_CASE 根据可调参数构造一个可复现的公平测试工况。

validateattributes(case_config.m_actual, {'numeric'}, ...
    {'scalar', 'real', 'finite', 'positive'}, mfilename, 'm_actual');
validateattributes(case_config.b_actual, {'numeric'}, ...
    {'scalar', 'real', 'finite', 'nonnegative'}, mfilename, 'b_actual');
validateattributes(case_config.x_reference, {'numeric'}, ...
    {'scalar', 'real', 'finite'}, mfilename, 'x_reference');
validateattributes(case_config.wind_type, {'numeric'}, ...
    {'scalar', 'integer', '>=', 1, '<=', 9}, mfilename, 'wind_type');
validateattributes(case_config.wind_amplitude, {'numeric'}, ...
    {'scalar', 'real', 'finite', 'nonnegative'}, mfilename, 'wind_amplitude');
validateattributes(case_config.wind_base_frequency, {'numeric'}, ...
    {'scalar', 'real', 'finite', 'positive'}, mfilename, ...
    'wind_base_frequency');
validateattributes(case_config.random_seed, {'numeric'}, ...
    {'scalar', 'integer', 'nonnegative'}, mfilename, 'random_seed');

dt = config.dt_sim;
t = (0:round(config.Tend/dt))*dt;
[F_wind, wind_parameters] = generate_random_wind(t, ...
    case_config.wind_type, case_config.wind_amplitude, ...
    case_config.wind_base_frequency, case_config.random_seed);

% 四种控制器共用完全相同的噪声数组，保证比较公平。
rng(case_config.random_seed + 99, 'twister');
scenario.name = char(string(case_config.name));
scenario.m_actual = case_config.m_actual;
scenario.b_actual = case_config.b_actual;
scenario.t = t;
scenario.x_ref = case_config.x_reference*ones(size(t));
scenario.F_wind = F_wind;
scenario.wind_parameters = wind_parameters;
scenario.position_noise = config.position_noise_std*randn(size(t));
scenario.velocity_noise = config.velocity_noise_std*randn(size(t));
scenario.acceleration_noise = config.acceleration_noise_std*randn(size(t));

end
