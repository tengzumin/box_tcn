"""将最佳TCN导出为固定[1,L,4]输入的ONNX模型。"""

from __future__ import annotations

from pathlib import Path
import sys

import onnx
import torch

PROJECT_ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
from tcn_model import LightweightTCN


def main() -> None:
    checkpoint_path = PROJECT_ROOT / "models/tcn_best.pt"
    if not checkpoint_path.is_file():
        raise FileNotFoundError("未找到tcn_best.pt，请先运行train_tcn.py")
    checkpoint = torch.load(checkpoint_path, map_location="cpu", weights_only=True)
    model = LightweightTCN(**checkpoint["model_config"])
    model.load_state_dict(checkpoint["model_state_dict"])
    model.eval()

    sequence_length = int(checkpoint["sequence_length"])
    feature_count = int(checkpoint["feature_count"])
    example = torch.zeros(1, sequence_length, feature_count, dtype=torch.float32)
    output_path = PROJECT_ROOT / "models/tcn_disturbance.onnx"
    torch.onnx.export(
        model, example, output_path,
        input_names=["input_sequence"],
        output_names=["disturbance_normalized"],
        opset_version=17,
        do_constant_folding=True,
        dynamo=False,
    )
    onnx_model = onnx.load(output_path)
    onnx.checker.check_model(onnx_model)
    print(f"ONNX导出并检查成功：{output_path}")


if __name__ == "__main__":
    main()
