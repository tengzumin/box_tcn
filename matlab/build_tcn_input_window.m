function input_window = build_tcn_input_window( ...
    input_window, new_feature, sequence_length)
% BUILD_TCN_INPUT_WINDOW 因果地移入当前特征，不使用任何未来信息。

if numel(new_feature) ~= 4
    error(['new_feature必须包含[e, v, m*a_previous, ' ...
           'u_previous]四个元素。']);
end
validateattributes(sequence_length, {'numeric'}, ...
    {'scalar', 'integer', 'positive'}, mfilename, 'sequence_length');
if isempty(input_window)
    input_window = reshape(new_feature, 1, 4);
elseif size(input_window, 2) ~= 4 || ...
        size(input_window, 1) > sequence_length
    error('已有TCN窗口尺寸不合法。');
elseif size(input_window, 1) < sequence_length
    input_window(end+1, :) = reshape(new_feature, 1, 4);
else
    input_window(1:end-1, :) = input_window(2:end, :);
    input_window(end, :) = reshape(new_feature, 1, 4);
end

end
