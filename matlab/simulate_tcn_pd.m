function result = simulate_tcn_pd(scenario, config, runner)
% SIMULATE_TCN_PD TCN先验估计总扰动，不使用在线RBF。
result = simulate_controller_core('TCN+PD', scenario, config, runner);
end
