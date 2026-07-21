function result = simulate_pd(scenario, config)
% SIMULATE_PD 基础PD：D_hat=0。
result = simulate_controller_core('PD', scenario, config, []);
end
