clear; close all; clc;

%% 路径与配置
matlab_dir = fileparts(mfilename('fullpath'));
project_root = fileparts(matlab_dir);
config_path = fullfile(project_root, 'config', 'project_config.json');

if ~isfile(config_path)
    error('找不到项目配置文件：%s', config_path);
end

config = jsondecode(fileread(config_path));
if config.episode_count < 300 || config.episode_count > 2000
    error('episode_count 必须位于 300～2000，当前值为 %d。', ...
          config.episode_count);
end

%% 生成数据集
output_path = fullfile(project_root, 'data', 'processed', ...
                       'box_dataset.mat');
fprintf('开始生成 %d 条推箱子轨迹...\n', config.episode_count);
generate_box_dataset(config, output_path);

%% 完成信息
file_info = dir(output_path);
fprintf('数据集已保存：%s\n', output_path);
fprintf('文件大小：%.2f MB\n', file_info.bytes/1024/1024);
