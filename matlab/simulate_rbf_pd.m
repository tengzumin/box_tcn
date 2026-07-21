function result = simulate_rbf_pd(scenario, config)
% SIMULATE_RBF_PD 在线RBF估计完整未知总扰动。
result = simulate_controller_core('RBF+PD', scenario, config, []);
end
