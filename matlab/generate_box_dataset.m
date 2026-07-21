function generate_box_dataset(config, output_path)
% GENERATE_BOX_DATASET 生成按完整 episode 划分的TCN训练数据。

%% 尺寸和预分配
episode_count = config.episode_count;
sample_count = round(config.Tend/config.sample_time) + 1;
feature_count = config.feature_count;

features = zeros(episode_count, sample_count, feature_count, 'single');
targets = zeros(episode_count, sample_count, 'single');
references = zeros(episode_count, sample_count, 'single');
times = single((0:sample_count-1)*config.sample_time);

mass_actual = zeros(episode_count, 1, 'single');
friction_actual = zeros(episode_count, 1, 'single');
wind_type = zeros(episode_count, 1, 'uint8');
wind_amplitude = zeros(episode_count, 1, 'single');
wind_frequency = zeros(episode_count, 1, 'single');
wind_peak = zeros(episode_count, 1, 'single');
reference_type = zeros(episode_count, 1, 'uint8');
split_code = zeros(episode_count, 1, 'uint8'); % 0训练、1验证、2测试
episode_seed = zeros(episode_count, 1, 'uint32');
is_ood = false(episode_count, 1);

train_end = floor(0.80*episode_count);
validation_end = floor(0.90*episode_count);
rng(config.random_seed, 'twister');

%% 逐条生成完整轨迹
for episode = 1:episode_count
    seed = config.random_seed + 1009*episode;
    episode_seed(episode) = seed;

    if episode <= train_end
        split_code(episode) = 0;
    elseif episode <= validation_end
        split_code(episode) = 1;
    else
        split_code(episode) = 2;
    end

    % 一半测试episode同时使用未见风型和范围外物理参数。
    if split_code(episode) == 2 && mod(episode, 2) == 0
        is_ood(episode) = true;
        params.m_actual = random_uniform( ...
            config.dataset_generation.ood_mass_range);
        params.b_actual = random_uniform( ...
            config.dataset_generation.ood_friction_range);
        params.reference_range = ...
            config.dataset_generation.ood_reference_range;
        params.wind_type = 9;
        params.wind_amplitude = random_uniform( ...
            config.dataset_generation.ood_wind_amplitude_range);
        params.base_frequency = random_uniform( ...
            config.dataset_generation.ood_wind_frequency_range);
    else
        params.m_actual = random_uniform(config.mass_range);
        params.b_actual = random_uniform(config.friction_range);
        params.reference_range = config.reference_range;
        params.wind_type = randi(8);
        params.wind_amplitude = random_uniform( ...
            config.dataset_generation.wind_amplitude_range);
        params.base_frequency = random_uniform( ...
            config.dataset_generation.wind_frequency_range);
    end
    params.reference_type = randi(4);

    episode_data = simulate_box_episode(params, config, seed);
    features(episode, :, :) = single(episode_data.features);
    targets(episode, :) = single(episode_data.D_label);
    references(episode, :) = single(episode_data.x_ref);
    mass_actual(episode) = params.m_actual;
    friction_actual(episode) = params.b_actual;
    wind_type(episode) = params.wind_type;
    wind_amplitude(episode) = params.wind_amplitude;
    wind_frequency(episode) = params.base_frequency;
    wind_peak(episode) = max(abs(episode_data.F_wind));
    reference_type(episode) = params.reference_type;

    if mod(episode, 50) == 0 || episode == episode_count
        fprintf('  已完成 %d/%d 条轨迹\n', episode, episode_count);
    end
end

%% 保存
output_dir = fileparts(output_path);
if ~isfolder(output_dir)
    mkdir(output_dir);
end

feature_names = {'position_error', 'velocity', ...
                 'previous_inertial_force', 'previous_control_force'};
target_name = 'total_disturbance_force';
save(output_path, 'features', 'targets', 'references', 'times', ...
     'mass_actual', 'friction_actual', 'wind_type', ...
     'wind_amplitude', 'wind_frequency', 'wind_peak', ...
     'reference_type', 'split_code', 'is_ood', 'episode_seed', ...
     'feature_names', 'target_name', 'config', '-v7');

end

function value = random_uniform(range_value)
value = range_value(1) + diff(range_value)*rand;
end
