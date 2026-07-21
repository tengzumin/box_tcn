clear; close all; clc;

%% 路径、项目配置和单工况参数
matlab_dir = fileparts(mfilename('fullpath'));
project_root = fileparts(matlab_dir);
config_path = fullfile(project_root, 'config', 'project_config.json');
if ~isfile(config_path)
    error('找不到项目配置文件：%s', config_path);
end

config = jsondecode(fileread(config_path));
case_config = comparison_case_config();
scenario = build_single_test_case(config, case_config);
runner = initialize_onnx_runner(project_root); % 整个实验只初始化一次

figures_dir = fullfile(project_root, 'results', 'figures');
metrics_dir = fullfile(project_root, 'results', 'metrics');
if ~isfolder(figures_dir), mkdir(figures_dir); end
if ~isfolder(metrics_dir), mkdir(metrics_dir); end

%% 四种方法在同一个工况下闭环对比
% PD:          u = m*(Kp*e - Kd*v)
% RBF+PD:      u = m*(Kp*e - Kd*v) - D_rbf
% TCN+PD:      u = m*(Kp*e - Kd*v) - D_tcn
% TCN+RBF+PD:  u = m*(Kp*e - Kd*v) - D_tcn - D_rbf_residual
fprintf('\n===== %s：m=%.2f kg, b=%.2f, 风型=%d, 风幅值=%.2f N =====\n', ...
    scenario.name, scenario.m_actual, scenario.b_actual, ...
    scenario.wind_parameters.type, scenario.wind_parameters.amplitude);

results.PD = simulate_pd(scenario, config);
results.RBF_PD = simulate_rbf_pd(scenario, config);
results.TCN_PD = simulate_tcn_pd(scenario, config, runner);
results.TCN_RBF_PD = simulate_tcn_rbf_pd(scenario, config, runner);

%% 汇总指标
fields = {'PD', 'RBF_PD', 'TCN_PD', 'TCN_RBF_PD'};
display_names = {'PD', 'RBF+PD', 'TCN+PD', 'TCN+RBF+PD'};
metrics = table();
for method_index = 1:numel(fields)
    metric_values = calculate_metrics(results.(fields{method_index}));
    metric_row = struct2table(metric_values);
    metric_row.case_name = string(scenario.name);
    metric_row.method = string(display_names{method_index});
    metric_row = movevars(metric_row, {'case_name', 'method'}, 'Before', 1);
    metrics = [metrics; metric_row]; %#ok<AGROW>
end

disp(metrics(:, {'method', 'position_rmse_after_5s', ...
    'disturbance_rmse_after_warmup', ...
    'disturbance_correlation_after_warmup', ...
    'disturbance_high_frequency_rms', ...
    'control_high_frequency_rms', 'control_energy', ...
    'maximum_control_force', 'all_signals_finite'}));
plot_comparison_results(results, metrics, scenario.name, figures_dir);

%% 保存本次单工况指标和完整日志
csv_path = fullfile(metrics_dir, 'comparison_metrics.csv');
mat_path = fullfile(metrics_dir, 'comparison_metrics.mat');
writetable(metrics, csv_path);
save(mat_path, 'metrics', 'results', 'scenario', 'case_config', 'config', ...
    '-v7.3');
fprintf('\n指标CSV：%s\n', csv_path);
fprintf('指标MAT：%s\n', mat_path);
