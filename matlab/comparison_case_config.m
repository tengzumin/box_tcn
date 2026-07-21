function case_config = comparison_case_config()
% COMPARISON_CASE_CONFIG 单工况可调参数。
% 运行 main_02_run_comparison.m 前，只需在本文件中修改参数。
%
% 风型编号：
%   1 单频正弦风        2 多频正弦风
%   3 单个平滑阵风      4 正负阵风组合
%   5 恒定偏置风        6 低频随机风
%   7 周期风与阵风混合  8 延迟出现的周期风
%   9 未见频率与双阵风组合

%% 工况名称、箱体参数和目标位置
case_config.name = 'single_case';
case_config.m_actual = 1.10;          % 实际质量，kg
case_config.b_actual = 0.80;          % 黏性摩擦系数，N/(m/s)
case_config.x_reference = 5.0;        % 恒定目标位置，m

%% 风扰参数
case_config.wind_type = 1;            % 风型编号，1～9
case_config.wind_amplitude = 3;     % 风力峰值上限，N
case_config.wind_base_frequency = 0.28; % 周期项基频，Hz
case_config.random_seed = 3101;       % 风扰及测量噪声随机种子

end
