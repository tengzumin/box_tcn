function result = simulate_controller_core(method, scenario, config, runner)
% SIMULATE_CONTROLLER_CORE 四种控制方法共享的真实动力学和传感器流程。
% 控制器直接输出控制力；已知实际质量用于PD项，摩擦和风力真值不
% 提供给控制器或扰动估计器。

%% 方法开关
use_tcn = contains(method, 'TCN');
use_rbf = contains(method, 'RBF');
if use_tcn && isempty(runner)
    error('%s需要已初始化的ONNX runner。', method);
end

%% 参数和RBF中心
dt = config.dt_sim;
sample_ratio = round(config.sample_time/dt);
N = numel(scenario.t) - 1;
rbf_config = config.rbf;
[center_error, center_velocity] = meshgrid( ...
    rbf_config.center_axis, rbf_config.center_axis);
centers = [center_error(:), center_velocity(:)];
weights = zeros(size(centers, 1), 1);
phi_previous = zeros(size(weights));

%% 初始化和预分配
x = zeros(1, N+1);
v = zeros(1, N+1);
acceleration = zeros(1, N+1);
u_command = zeros(1, N+1);
F_control = zeros(1, N+1);
D_true = zeros(1, N+1);
D_hat = zeros(1, N+1);
D_tcn = zeros(1, N+1);
D_rbf = zeros(1, N+1);
weight_norm = zeros(1, N+1);
D_measure_filter = 0;
input_window = [];
inference_times = [];
delayed_measure = [0, 0];
previous_sample_velocity = 0;
control_sample_count = 0;

u_command_current = 0;
D_tcn_current = 0;
D_rbf_current = 0;
D_hat_current = 0;
filter_gain = dt/(rbf_config.filter_time_constant + dt);

%% 显式Euler闭环仿真
for k = 1:N
    x_measure_now = x(k) + scenario.position_noise(k);
    v_measure_now = v(k) + scenario.velocity_noise(k);
    if config.communication_delay_samples == 1 && k > sample_ratio
        x_measure = delayed_measure(1);
        v_measure = delayed_measure(2);
    else
        x_measure = x_measure_now;
        v_measure = v_measure_now;
    end
    error_measure = scenario.x_ref(k) - x_measure;

    if mod(k-1, sample_ratio) == 0
        delayed_measure = [x_measure_now, v_measure_now];
        % 先用上一控制周期已经测得的信息更新RBF，避免代数环。
        if use_rbf && any(phi_previous)
            if use_tcn
                residual_measure = D_measure_filter - D_tcn_current;
            else
                residual_measure = D_measure_filter;
            end
            residual_error = residual_measure - D_rbf_current;
            weights_dot = rbf_config.learning_rate*phi_previous ...
                *residual_error/(1 + phi_previous.'*phi_previous) ...
                - rbf_config.weight_leak*weights;
            weights = weights + config.sample_time*weights_dot;
            weights = max(-rbf_config.weight_limit, ...
                          min(rbf_config.weight_limit, weights));
        end

        if control_sample_count == 0
            acceleration_previous = 0;
        else
            acceleration_previous = ( ...
                v_measure - previous_sample_velocity)/config.sample_time;
        end
        previous_sample_velocity = v_measure;
        control_sample_count = control_sample_count + 1;

        % 四维输入：[e(k), v(k), m*a(k-1), u(k-1)]。
        if use_tcn
            new_feature = [error_measure, v_measure, ...
                scenario.m_actual*acceleration_previous, u_command_current];
            input_window = build_tcn_input_window( ...
                input_window, new_feature, config.sequence_length);
            if size(input_window, 1) == config.sequence_length
                inference_start = tic;
                D_tcn_current = predict_tcn_onnx(runner, input_window);
                inference_times(end+1, 1) = toc(inference_start); %#ok<AGROW>
            else
                D_tcn_current = 0;
            end
        end

        if use_rbf
            rbf_input = [error_measure/rbf_config.error_scale, ...
                         v_measure/rbf_config.velocity_scale];
            center_difference = centers - rbf_input;
            phi = exp(-sum(center_difference.^2, 2) ...
                      /(2*rbf_config.width^2));
            D_rbf_current = weights.'*phi;
            phi_previous = phi;
        end

        % 四种方法统一使用最直接、无限幅的力控制律：
        % u=m*(Kp*e-Kd*v)-D_hat。
        D_hat_current = D_tcn_current + D_rbf_current;
        u_command_current = scenario.m_actual*( ...
            config.Kp*error_measure - config.Kd*v_measure) ...
            - D_hat_current;
    end

    % 控制力直接作用于箱体；b和风力仅在被控对象动力学中使用。
    acceleration(k) = (u_command_current ...
        - scenario.b_actual*v(k) + scenario.F_wind(k))/scenario.m_actual;

    % 总扰动力定义 D = m*a - u = -b*v + F_wind，单位为N。
    D_true(k) = scenario.m_actual*acceleration(k) - u_command_current;
    acceleration_measure = acceleration(k) + scenario.acceleration_noise(k);
    D_measure_raw = scenario.m_actual*acceleration_measure ...
        - u_command_current;
    D_measure_filter = D_measure_filter ...
        + filter_gain*(D_measure_raw - D_measure_filter);

    v(k+1) = v(k) + dt*acceleration(k);
    x(k+1) = x(k) + dt*v(k);
    u_command(k) = u_command_current;
    F_control(k) = u_command_current;
    D_tcn(k) = D_tcn_current;
    D_rbf(k) = D_rbf_current;
    D_hat(k) = D_hat_current;
    weight_norm(k) = norm(weights);
end

%% 补齐末端记录
u_command(end) = u_command(end-1);
F_control(end) = F_control(end-1);
acceleration(end) = (u_command(end) ...
    - scenario.b_actual*v(end) + scenario.F_wind(end))/scenario.m_actual;
D_true(end) = scenario.m_actual*acceleration(end) - u_command(end);
D_tcn(end) = D_tcn(end-1);
D_rbf(end) = D_rbf(end-1);
D_hat(end) = D_hat(end-1);
weight_norm(end) = weight_norm(end-1);

result.method = method;
result.t = scenario.t;
result.x_ref = scenario.x_ref;
result.x = x;
result.v = v;
result.acceleration = acceleration;
result.u_command = u_command;
result.F_control = F_control;
result.D_true = D_true;
result.D_hat = D_hat;
result.D_tcn = D_tcn;
result.D_rbf = D_rbf;
result.weight_norm = weight_norm;
result.inference_times = inference_times;
result.controller_sample_time = config.sample_time;
result.tcn_warmup_time = (config.sequence_length - 1)*config.sample_time;

end
