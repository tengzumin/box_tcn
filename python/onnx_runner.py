"""供MATLAB长期持有的ONNX Runtime推理对象。"""

from __future__ import annotations

import json
from pathlib import Path
import time

import numpy as np
import onnxruntime as ort


class TCNOnnxRunner:
    def __init__(self, model_path: str, normalization_path: str):
        model_path = Path(model_path)
        normalization_path = Path(normalization_path)
        if not model_path.is_file():
            raise FileNotFoundError(f"ONNX模型不存在：{model_path}")
        if not normalization_path.is_file():
            raise FileNotFoundError(f"标准化文件不存在：{normalization_path}")
        normalization = json.loads(normalization_path.read_text("utf-8"))
        self.input_mean = np.asarray(normalization["input_mean"], dtype=np.float32)
        self.input_std = np.asarray(normalization["input_std"], dtype=np.float32)
        self.target_mean = np.float32(normalization["target_mean"])
        self.target_std = np.float32(normalization["target_std"])
        self.session = ort.InferenceSession(
            str(model_path), providers=["CPUExecutionProvider"]
        )
        actual_shape = self.session.get_inputs()[0].shape
        if len(actual_shape) != 3 or actual_shape[0] != 1 or actual_shape[2] != 4:
            raise ValueError(f"ONNX输入尺寸应为[1,L,4]，实际为{actual_shape}")
        self.sequence_length = int(actual_shape[1])
        self.feature_count = int(actual_shape[2])

    def predict(self, input_window) -> float:
        array = np.asarray(input_window, dtype=np.float32)
        if array.shape == (1, self.sequence_length, self.feature_count):
            array = array[0]
        if array.shape != (self.sequence_length, self.feature_count):
            raise ValueError(
                f"input_window应为[{self.sequence_length},4]，实际为{array.shape}"
            )
        if not np.all(np.isfinite(array)):
            raise ValueError("input_window包含NaN或Inf")
        normalized = (array - self.input_mean) / self.input_std
        output = self.session.run(
            ["disturbance_normalized"],
            {"input_sequence": normalized[None, ...].astype(np.float32)},
        )[0]
        value = float(output.reshape(-1)[0] * self.target_std + self.target_mean)
        if not np.isfinite(value):
            raise FloatingPointError("ONNX输出为NaN或Inf")
        return value

    def warmup(self, repeat: int = 5) -> float:
        dummy = np.zeros((self.sequence_length, self.feature_count), dtype=np.float32)
        start = time.perf_counter()
        for _ in range(int(repeat)):
            self.predict(dummy)
        return (time.perf_counter() - start) / max(int(repeat), 1)
