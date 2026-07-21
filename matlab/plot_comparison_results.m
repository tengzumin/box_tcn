function plot_comparison_results(results, metrics_table, case_name, output_dir)
% PLOT_COMPARISON_RESULTS 绘制并保存七类对比图（PNG和FIG）。

if ~isfolder(output_dir)
    mkdir(output_dir);
end
t = results.PD.t;
colors = [0.45 0.45 0.45; 0.00 0.45 0.74; ...
          0.85 0.33 0.10; 0.49 0.18 0.56];
names = {'PD', 'RBF+PD', 'TCN+PD', 'TCN+RBF+PD'};
fields = {'PD', 'RBF_PD', 'TCN_PD', 'TCN_RBF_PD'};
prefix = regexprep(case_name, '[^a-zA-Z0-9_]', '_');
if isempty(prefix) || all(prefix == '_')
    prefix = 'single_case';
end
case_title = strrep(case_name, '_', ' ');

%% 图1：位置跟踪
figure('Color', 'w');
plot(t, results.PD.x_ref, 'r--', 'LineWidth', 1.5); hold on;
for index = 1:4
    plot(t, results.(fields{index}).x, 'Color', colors(index, :), ...
         'LineWidth', 1.3);
end
hold off; grid on; box on;
xlabel('Time (s)'); ylabel('位置 x (m)'); title([case_title '：位置跟踪']);
legend([{'目标位置'}, names], 'Location', 'best');
save_current_figure(output_dir, [prefix '_01_position_tracking']);

%% 图2：位置误差
figure('Color', 'w'); hold on;
for index = 1:4
    item = results.(fields{index});
    plot(t, item.x_ref-item.x, 'Color', colors(index, :), 'LineWidth', 1.25);
end
hold off; grid on; box on;
xlabel('Time (s)'); ylabel('位置误差 (m)'); title([case_title '：位置误差']);
legend(names, 'Location', 'best');
save_current_figure(output_dir, [prefix '_02_position_error']);

%% 图3：真实总扰动力与三种估计
% D=-b*v+F_wind会随各方法的速度变化，因此不能错误地
% 把PD轨迹的D_true当成其他控制器的真值；每个子图使用自己的真实D。
figure('Color', 'w');
estimator_fields = {'RBF_PD', 'TCN_PD', 'TCN_RBF_PD'};
estimator_names = {'RBF+PD', 'TCN+PD', 'TCN+RBF+PD'};
for index = 1:3
    item = results.(estimator_fields{index});
    subplot(3,1,index);
    plot(t, item.D_true, 'r', 'LineWidth', 1.25); hold on;
    plot(t, item.D_hat, 'b--', 'LineWidth', 1.25); hold off;
    grid on; box on; ylabel('D (N)');
    title([estimator_names{index} '：实际总扰动力与估计']);
    legend('实际总扰动力', '估计值', 'Location', 'best');
end
xlabel('Time (s)');
sgtitle([case_title '：总扰动力实际值与估计值']);
save_current_figure(output_dir, [prefix '_03_disturbance_estimation']);

%% 图4：扰动力估计误差
figure('Color', 'w'); hold on;
for index = 2:4
    item = results.(fields{index});
    plot(t, item.D_true-item.D_hat, 'Color', colors(index, :), 'LineWidth', 1.2);
end
hold off; grid on; box on;
xlabel('Time (s)'); ylabel('扰动估计误差 (N)');
title([case_title '：扰动力估计误差']);
legend('RBF+PD', 'TCN+PD', 'TCN+RBF+PD', 'Location', 'best');
save_current_figure(output_dir, [prefix '_04_disturbance_error']);

%% 图5：实际控制力
figure('Color', 'w'); hold on;
for index = 1:4
    plot(t, results.(fields{index}).F_control, ...
         'Color', colors(index, :), 'LineWidth', 1.2);
end
hold off; grid on; box on;
xlabel('Time (s)'); ylabel('控制力 F (N)'); title([case_title '：实际控制力']);
legend(names, 'Location', 'best');
save_current_figure(output_dir, [prefix '_05_control_force']);

%% 图6：RBF权值范数
figure('Color', 'w');
plot(t, results.RBF_PD.weight_norm, 'Color', colors(2, :), 'LineWidth', 1.4); hold on;
plot(t, results.TCN_RBF_PD.weight_norm, 'Color', colors(4, :), 'LineWidth', 1.4);
hold off; grid on; box on;
xlabel('Time (s)'); ylabel('||W||_2'); title([case_title '：RBF权值范数']);
legend('完整总扰动RBF', 'TCN残差RBF', 'Location', 'best');
save_current_figure(output_dir, [prefix '_06_rbf_weight_norm']);

%% 图7：指标柱状图
figure('Color', 'w');
metric_values = [metrics_table.position_rmse_after_5s, ...
                 metrics_table.position_mae_last_2s, ...
                 metrics_table.disturbance_rmse, ...
                 metrics_table.control_energy];
for index = 1:4
    subplot(2, 2, index);
    bar(metric_values(:, index), 'FaceColor', [0.00 0.45 0.74]);
    grid on; box on; xticks(1:4); xticklabels(names); xtickangle(18);
end
subplot(2,2,1); ylabel('m'); title('5秒后位置RMSE');
subplot(2,2,2); ylabel('m'); title('最后2秒位置MAE');
subplot(2,2,3); ylabel('N'); title('扰动力估计RMSE（PD无估计）');
text(1, 0, 'N/A', 'HorizontalAlignment', 'center', ...
     'VerticalAlignment', 'bottom');
subplot(2,2,4); ylabel('N^2·s'); title('控制能量');
sgtitle([case_title '：关键指标']);
save_current_figure(output_dir, [prefix '_07_metric_bars']);

end

function save_current_figure(output_dir, base_name)
exportgraphics(gcf, fullfile(output_dir, [base_name '.png']), 'Resolution', 180);
savefig(gcf, fullfile(output_dir, [base_name '.fig']));
end
