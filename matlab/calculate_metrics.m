function metrics = calculate_metrics(result)
% CALCULATE_METRICS 计算闭环位置、扰动估计、控制能量及推理时延。

error_position = result.x_ref - result.x;
after_5_seconds = result.t >= 5;
last_2_seconds = result.t >= result.t(end) - 2;
dt = result.t(2) - result.t(1);
sample_ratio = round(result.controller_sample_time/dt);
sample_indices = 1:sample_ratio:numel(result.t);
warmup_samples = result.t(sample_indices) >= result.tcn_warmup_time;
steady_samples = result.t(sample_indices) >= 5;

metrics.position_rmse = sqrt(mean(error_position.^2));
metrics.position_rmse_after_5s = sqrt(mean(error_position(after_5_seconds).^2));
metrics.position_mae_last_2s = mean(abs(error_position(last_2_seconds)));
metrics.maximum_position_error = max(abs(error_position));
metrics.maximum_overshoot = max(max(result.x - result.x_ref), 0);

if strcmp(result.method, 'PD')
    metrics.disturbance_rmse = NaN;
    metrics.disturbance_mae = NaN;
    metrics.disturbance_rmse_after_warmup = NaN;
    metrics.disturbance_mae_after_warmup = NaN;
    metrics.disturbance_correlation_after_warmup = NaN;
    metrics.disturbance_high_frequency_rms = NaN;
else
    disturbance_error = result.D_true - result.D_hat;
    metrics.disturbance_rmse = sqrt(mean(disturbance_error.^2));
    metrics.disturbance_mae = mean(abs(disturbance_error));
    true_sampled = result.D_true(sample_indices);
    estimate_sampled = result.D_hat(sample_indices);
    error_sampled = true_sampled(warmup_samples) ...
        - estimate_sampled(warmup_samples);
    metrics.disturbance_rmse_after_warmup = sqrt(mean(error_sampled.^2));
    metrics.disturbance_mae_after_warmup = mean(abs(error_sampled));
    true_warm = true_sampled(warmup_samples);
    estimate_warm = estimate_sampled(warmup_samples);
    if std(true_warm) > eps && std(estimate_warm) > eps
        correlation_matrix = corrcoef(true_warm, estimate_warm);
        metrics.disturbance_correlation_after_warmup = ...
            correlation_matrix(1, 2);
    else
        metrics.disturbance_correlation_after_warmup = NaN;
    end
    metrics.disturbance_high_frequency_rms = frequency_band_rms( ...
        error_sampled, result.controller_sample_time, 10);
end

metrics.control_energy = sum(result.F_control.^2)*dt;
metrics.maximum_control_force = max(abs(result.F_control));
control_sampled = result.F_control(sample_indices);
metrics.control_high_frequency_rms = frequency_band_rms( ...
    control_sampled(steady_samples), result.controller_sample_time, 10);
metrics.all_signals_finite = all(isfinite([ ...
    result.x, result.v, result.acceleration, result.F_control, ...
    result.D_true, result.D_hat]));

if isempty(result.inference_times)
    metrics.inference_mean_ms = NaN;
    metrics.inference_p95_ms = NaN;
    metrics.inference_max_ms = NaN;
else
    latency_ms = 1000*result.inference_times;
    metrics.inference_mean_ms = mean(latency_ms);
    metrics.inference_p95_ms = prctile(latency_ms, 95);
    metrics.inference_max_ms = max(latency_ms);
end

end

function value = frequency_band_rms(signal, sample_time, cutoff_frequency)
signal = signal(:) - mean(signal);
sample_count = numel(signal);
sample_frequency = 1/sample_time;
if sample_count < 2 || cutoff_frequency >= sample_frequency/2
    value = 0;
    return;
end
% 有限时段通常不包含整数个低频周期。直接截断FFT频点会把低频分量的
% 谱泄漏误计为高频纹波，因此使用能量归一化Hann窗再计算频带RMS。
window = 0.5 - 0.5*cos(2*pi*(0:sample_count-1)'/(sample_count-1));
spectrum = fft(signal.*window);
frequency = (0:sample_count-1)'*sample_frequency/sample_count;
selected = frequency >= cutoff_frequency ...
    & frequency <= sample_frequency - cutoff_frequency;
value = sqrt(sum(abs(spectrum(selected)).^2) ...
    /(sample_count*sum(window.^2)));
end
