function result = simulate_tcn_rbf_pd(scenario, config, runner)
% SIMULATE_TCN_RBF_PD TCN估计主体，在线RBF只估计剩余残差。
result = simulate_controller_core('TCN+RBF+PD', scenario, config, runner);
end
