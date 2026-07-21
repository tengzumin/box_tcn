function D_tcn = predict_tcn_onnx(runner, input_window)
% PREDICT_TCN_ONNX 将L×4 MATLAB数组交给长期持有的Python Runner。

if size(input_window, 1) < 1 || size(input_window, 2) ~= 4
    error('TCN输入窗口必须为L×4，实际为%d×%d。', ...
          size(input_window, 1), size(input_window, 2));
end
if any(~isfinite(input_window), 'all')
    error('TCN输入窗口包含NaN或Inf。');
end

% R2022b通过嵌套Python list可靠地传递二维数组。
python_rows = py.list;
for row = 1:size(input_window, 1)
    python_rows.append(py.list(num2cell(input_window(row, :))));
end

try
    D_tcn = double(runner.predict(python_rows));
catch exception
    error('ONNX推理失败：%s', exception.message);
end

if ~isfinite(D_tcn)
    error('ONNX返回了NaN或Inf。');
end

end
