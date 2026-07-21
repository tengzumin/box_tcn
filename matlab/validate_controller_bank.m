function [validation_metrics, acceptance] = validate_controller_bank()
% VALIDATE_CONTROLLER_BANK 在固定ID/OOD工况上验证估计和控制性能。

matlab_dir = fileparts(mfilename('fullpath'));
project_root = fileparts(matlab_dir);
config = jsondecode(fileread(fullfile( ...
    project_root, 'config', 'project_config.json')));
runner = initialize_onnx_runner(project_root);

cases = [ ...
    make_case('current', 'ID', 1.1, 0.8, 5, 1, 3, 0.28, 3101), ...
    make_case('id_low', 'ID', 0.6, 0.05, 2, 1, 0.5, 0.10, 4101), ...
    make_case('id_high', 'ID', 1.8, 3.5, 8, 2, 12, 5.0, 4102), ...
    make_case('id_gust', 'ID', 1.2, 1.5, 6, 4, 8, 1.0, 4103), ...
    make_case('id_random', 'ID', 0.9, 2.5, 4, 6, 6, 1.0, 4104), ...
    make_case('id_delayed', 'ID', 1.5, 0.4, 7, 8, 10, 3.0, 4105), ...
    make_case('ood_closed_loop', 'OOD', 2.0, 4.2, 9, 9, 14, 7.0, 9109)];

fields = {'PD', 'RBF_PD', 'TCN_PD', 'TCN_RBF_PD'};
display_names = {'PD', 'RBF+PD', 'TCN+PD', 'TCN+RBF+PD'};
validation_metrics = table();
results_by_case = struct();

for case_index = 1:numel(cases)
    scenario = build_single_test_case(config, cases(case_index));
    results.PD = simulate_pd(scenario, config);
    results.RBF_PD = simulate_rbf_pd(scenario, config);
    results.TCN_PD = simulate_tcn_pd(scenario, config, runner);
    results.TCN_RBF_PD = simulate_tcn_rbf_pd(scenario, config, runner);

    for method_index = 1:numel(fields)
        row = struct2table(calculate_metrics( ...
            results.(fields{method_index})));
        row.case_name = string(cases(case_index).name);
        row.case_domain = string(cases(case_index).domain);
        row.method = string(display_names{method_index});
        row = movevars(row, {'case_name', 'case_domain', 'method'}, ...
            'Before', 1);
        validation_metrics = [validation_metrics; row]; %#ok<AGROW>
    end

    result_field = matlab.lang.makeValidName(cases(case_index).name);
    results_by_case.(result_field) = results;
    if strcmp(cases(case_index).domain, 'OOD')
        plot_comparison_results(results, validation_metrics( ...
            validation_metrics.case_name == string(cases(case_index).name), :), ...
            cases(case_index).name, fullfile(project_root, 'results', 'figures'));
    end
end

acceptance = evaluate_acceptance(validation_metrics);
metrics_dir = fullfile(project_root, 'results', 'metrics');
writetable(validation_metrics, fullfile( ...
    metrics_dir, 'validation_bank_metrics.csv'));
save(fullfile(metrics_dir, 'validation_bank_results.mat'), ...
    'validation_metrics', 'acceptance', 'results_by_case', 'cases', ...
    'config', '-v7.3');

disp(validation_metrics(:, {'case_name', 'method', ...
    'position_rmse_after_5s', 'disturbance_rmse_after_warmup', ...
    'disturbance_correlation_after_warmup', ...
    'disturbance_high_frequency_rms', ...
    'control_high_frequency_rms', 'all_signals_finite'}));
disp(acceptance);

end

function item = make_case(name, domain, mass, friction, reference, ...
    wind_type, amplitude, frequency, seed)
item.name = name;
item.domain = domain;
item.m_actual = mass;
item.b_actual = friction;
item.x_reference = reference;
item.wind_type = wind_type;
item.wind_amplitude = amplitude;
item.wind_base_frequency = frequency;
item.random_seed = seed;
end

function acceptance = evaluate_acceptance(metrics)
current = metrics(metrics.case_name == "current", :);
rbf = current(current.method == "RBF+PD", :);
tcn = current(current.method == "TCN+PD", :);
combo = current(current.method == "TCN+RBF+PD", :);

acceptance.current_tcn_beats_rbf = ...
    tcn.disturbance_rmse_after_warmup < ...
    rbf.disturbance_rmse_after_warmup;
acceptance.current_combo_beats_rbf = ...
    combo.disturbance_rmse_after_warmup <= ...
    rbf.disturbance_rmse_after_warmup;
acceptance.current_tcn_correlation = ...
    tcn.disturbance_correlation_after_warmup >= 0.95;
acceptance.current_tcn_high_frequency = ...
    tcn.disturbance_high_frequency_rms <= 0.2;
acceptance.current_control_ripple = ...
    combo.control_high_frequency_rms <= ...
    1.1*rbf.control_high_frequency_rms;
acceptance.current_position = ...
    combo.position_rmse_after_5s <= rbf.position_rmse_after_5s;

id_names = unique(metrics.case_name(metrics.case_domain == "ID"));
id_passes = 0;
for index = 1:numel(id_names)
    rows = metrics(metrics.case_name == id_names(index), :);
    rbf_row = rows(rows.method == "RBF+PD", :);
    combo_row = rows(rows.method == "TCN+RBF+PD", :);
    id_passes = id_passes + double( ...
        combo_row.disturbance_rmse_after_warmup <= ...
        rbf_row.disturbance_rmse_after_warmup);
end
acceptance.id_pass_count = id_passes;
acceptance.id_bank = id_passes >= 5;

ood = metrics(metrics.case_domain == "OOD", :);
ood_rbf = ood(ood.method == "RBF+PD", :);
ood_combo = ood(ood.method == "TCN+RBF+PD", :);
acceptance.ood_finite = all(ood.all_signals_finite);
acceptance.ood_position = ...
    ood_combo.position_rmse_after_5s <= ood_rbf.position_rmse_after_5s;

logical_fields = {'current_tcn_beats_rbf', ...
    'current_combo_beats_rbf', 'current_tcn_correlation', ...
    'current_tcn_high_frequency', 'current_control_ripple', ...
    'current_position', 'id_bank', 'ood_finite', 'ood_position'};
values = false(size(logical_fields));
for index = 1:numel(logical_fields)
    values(index) = acceptance.(logical_fields{index});
end
acceptance.all_passed = all(values);
end
