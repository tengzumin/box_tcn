"""用至少100个测试窗口验证PyTorch和ONNX Runtime输出一致。"""

from __future__ import annotations

import json
from pathlib import Path
import sys

import numpy as np
import onnxruntime as ort
import torch

PROJECT_ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
from dataset import (EpisodeWindowDataset, load_episode_data,
                     split_episode_indices)
from tcn_model import LightweightTCN


def main() -> None:
    model_path = PROJECT_ROOT / "models/tcn_disturbance.onnx"
    checkpoint_path = PROJECT_ROOT / "models/tcn_best.pt"
    normalization_path = PROJECT_ROOT / "models/normalization.json"
    for path in (model_path, checkpoint_path, normalization_path):
        if not path.is_file():
            raise FileNotFoundError(f"缺少文件：{path}")

    norm_raw = json.loads(normalization_path.read_text("utf-8"))
    normalization = {
        "input_mean": np.asarray(norm_raw["input_mean"], dtype=np.float32),
        "input_std": np.asarray(norm_raw["input_std"], dtype=np.float32),
        "target_mean": np.float32(norm_raw["target_mean"]),
        "target_std": np.float32(norm_raw["target_std"]),
    }
    data = load_episode_data(PROJECT_ROOT / "data/processed/box_dataset.mat")
    _, _, test_ids = split_episode_indices(data["split_code"])
    checkpoint = torch.load(checkpoint_path, map_location="cpu", weights_only=True)
    dataset = EpisodeWindowDataset(
        data["features"], data["targets"], test_ids,
        int(checkpoint["sequence_length"]), normalization
    )
    model = LightweightTCN(**checkpoint["model_config"])
    model.load_state_dict(checkpoint["model_state_dict"])
    model.eval()
    session = ort.InferenceSession(
        str(model_path), providers=["CPUExecutionProvider"]
    )

    rng = np.random.default_rng(20260715)
    indices = rng.choice(len(dataset), size=min(200, len(dataset)), replace=False)
    maximum_error = 0.0
    for index in indices:
        input_window, _ = dataset[int(index)]
        batch = input_window.numpy()[None, ...].astype(np.float32)
        with torch.no_grad():
            pytorch_output = float(model(torch.from_numpy(batch)).item())
        onnx_output = float(session.run(
            ["disturbance_normalized"], {"input_sequence": batch}
        )[0].reshape(-1)[0])
        maximum_error = max(maximum_error, abs(pytorch_output - onnx_output))

    print(f"比较窗口数：{len(indices)}")
    print(f"PyTorch/ONNX最大绝对误差：{maximum_error:.3e}")
    if maximum_error >= 1.0e-5:
        raise RuntimeError("ONNX一致性误差超过1e-5")


if __name__ == "__main__":
    main()
