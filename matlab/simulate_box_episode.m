function data = simulate_box_episode(params, config, random_seed)
% SIMULATE_BOX_EPISODE 用PD激励真实箱体并记录一条训练轨迹。
% 网络输入仅含测量状态、误差和上一控制量；真实参数只用于动力学和标签。

%% 时间和参考轨迹
dt = config.dt_sim;
N = round(config.Tend/dt);
sample_ratio = round(config.sample_time/dt);
sample_count = round(config.Tend/config.sample_time) + 1;
t_sim = (0:N)*dt;
t_sample = (0:sample_count-1)*config.sample_time;

rng(random_seed, 'twister');
x_ref = build_reference(t_sample, params.reference_type, ...
                        params.reference_range);
[F_wind, ~] = generate_random_wind(t_sim, params.wind_type, ...
    params.wind_amplitude, params.base_frequency, random_seed + 17);

%% 初始化
features = zeros(sample_count, config.feature_count);
D_label = zeros(1, sample_count);
x = 0;
v = 0;
u_command = 0;
sample_index = 1;
delayed_measure = [0, 0];
previous_sample_velocity = 0;

position_noise = config.position_noise_std*randn(1, N+1);
velocity_noise = config.velocity_noise_std*randn(1, N+1);

%% 显式Euler仿真循环
for k = 1:N+1
    x_measure_now = x + position_noise(k);
    v_measure_now = v + velocity_noise(k);

    if mod(k-1, sample_ratio) == 0
        if config.communication_delay_samples == 1 && sample_index > 1
            x_measure = delayed_measure(1);
            v_measure = delayed_measure(2);
        else
            x_measure = x_measure_now;
            v_measure = v_measure_now;
        end
        delayed_measure = [x_measure_now, v_measure_now];
        reference_now = x_ref(sample_index);
        error_measure = reference_now - x_measure;

        if sample_index == 1
            acceleration_previous = 0;
        else
            acceleration_previous = ( ...
                v_measure - previous_sample_velocity)/config.sample_time;
        end

        % 四维输入与LSTM物理口径一致；只使用当前可获得的信息。
        % 后两维之差 m*a(k-1)-u(k-1) 是上一拍总扰动力。
        features(sample_index, :) = [error_measure, v_measure, ...
            params.m_actual*acceleration_previous, u_command];
        previous_sample_velocity = v_measure;

        % 已知实际质量用于计算PD控制力；摩擦和风力仍未知。
        u_new = params.m_actual*( ...
            config.Kp*error_measure - config.Kd*v_measure);
        u_command = u_new;

        acceleration_true = (u_command ...
            - params.b_actual*v + F_wind(k))/params.m_actual;
        D_label(sample_index) = params.m_actual*acceleration_true ...
            - u_command;
        sample_index = sample_index + 1;
    end

    if k > N
        break;
    end

    % 控制器输出直接作为箱体所受控制力，不经过额外执行器模型。
    acceleration_true = (u_command ...
        - params.b_actual*v + F_wind(k))/params.m_actual;
    v = v + dt*acceleration_true;
    x = x + dt*v;
end

data.features = features;
data.D_label = D_label;
data.x_ref = x_ref;
data.F_wind = F_wind;

end

function x_ref = build_reference(t, reference_type, reference_range)
% 四类参考：单阶跃、多段阶跃、平滑正弦和缓慢变化轨迹。

base = reference_range(1) + diff(reference_range)*rand;
switch reference_type
    case 1
        x_ref = base*ones(size(t));
    case 2
        x_ref = base*ones(size(t));
        value_2 = reference_range(1) + diff(reference_range)*rand;
        value_3 = reference_range(1) + diff(reference_range)*rand;
        x_ref(t >= 3.0) = value_2;
        x_ref(t >= 6.5) = value_3;
    case 3
        center = mean(reference_range);
        amplitude = 0.6 + 1.0*rand;
        frequency = 0.06 + 0.08*rand;
        x_ref = center + amplitude*sin(2*pi*frequency*t + 2*pi*rand);
    otherwise
        start_value = reference_range(1) + diff(reference_range)*rand;
        end_value = reference_range(1) + diff(reference_range)*rand;
        blend = 0.5 - 0.5*cos(pi*t/max(t));
        x_ref = start_value + (end_value - start_value)*blend;
end

end
