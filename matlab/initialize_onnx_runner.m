function runner = initialize_onnx_runner(project_root)
% INITIALIZE_ONNX_RUNNER 初始化一次Python环境和ONNX Runtime Session。

model_path = fullfile(project_root, 'models', 'tcn_disturbance.onnx');
normalization_path = fullfile(project_root, 'models', 'normalization.json');
python_dir = fullfile(project_root, 'python');
python_executable = fullfile(project_root, 'TCN0', 'python.exe');
if ~isfile(python_executable)
    python_executable = fullfile(project_root, 'TCN0', 'Scripts', 'python.exe');
end
if ~isfile(python_executable)
    python_executable = fullfile(project_root, 'TCN0', 'bin', 'python');
end

if ~isfile(model_path)
    error(['ONNX模型不存在：%s\n请先运行 python/train_tcn.py，' ...
           '再运行 python/export_onnx.py。'], model_path);
end
if ~isfile(normalization_path)
    error('标准化文件不存在：%s，请先训练TCN。', normalization_path);
end
if ~isfile(python_executable)
    error(['TCN0解释器不存在：%s\n请在项目根目录运行' ...
           ' setup_tcn0_windows.ps1。'], python_executable);
end

% Conda环境的onnxruntime依赖Library\bin中的DLL。MATLAB启动Python前显式
% 加入这些目录，避免出现onnxruntime_pybind11_state加载失败。
environment_root = fileparts(python_executable);
runtime_paths = {environment_root, fullfile(environment_root, 'Library', 'bin'), ...
                 fullfile(environment_root, 'Scripts')};
current_path = getenv('PATH');
for path_index = numel(runtime_paths):-1:1
    if isfolder(runtime_paths{path_index}) && ...
            ~contains(lower(current_path), lower(runtime_paths{path_index}))
        current_path = [runtime_paths{path_index} pathsep current_path]; %#ok<AGROW>
    end
end
setenv('PATH', current_path);
setenv('CONDA_PREFIX', environment_root);

environment = pyenv;
if environment.Status == "Loaded" && ...
        ~strcmpi(char(environment.Executable), python_executable)
    terminate(environment);
    environment = pyenv;
end
if environment.Status == "NotLoaded"
    pyenv('Version', python_executable, 'ExecutionMode', 'InProcess');
end

if int64(py.sys.path().count(python_dir)) == 0
    insert(py.sys.path(), int32(0), python_dir);
end

try
    module = py.importlib.import_module('onnx_runner');
    module = py.importlib.reload(module);
    runner = module.TCNOnnxRunner(model_path, normalization_path);
    warmup_time = double(runner.warmup(int32(5)));
    fprintf('ONNX Runtime已初始化，平均预热耗时 %.3f ms。\n', ...
            1000*warmup_time);
catch exception
    error(['MATLAB无法初始化ONNX Runtime。请确认TCN0包含numpy和onnxruntime，' ...
           '并运行 python/verify_onnx.py。\n原始错误：%s'], exception.message);
end

end
