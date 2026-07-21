"""检查TCN训练、ONNX导出和CPU部署所需环境。"""

from __future__ import annotations

import importlib
import platform
import sys


def main() -> None:
    packages = [
        "numpy", "scipy", "matplotlib", "torch", "onnx",
        "onnxruntime", "sklearn",
    ]
    print(f"Python: {sys.version.split()[0]}")
    print(f"Executable: {sys.executable}")
    print(f"Platform: {platform.platform()}")
    for name in packages:
        module = importlib.import_module(name)
        version = getattr(module, "__version__", "unknown")
        print(f"{name}: {version}")

    import onnxruntime as ort
    import torch

    print(f"CUDA available: {torch.cuda.is_available()}")
    print(f"ONNX Runtime providers: {ort.get_available_providers()}")
    if "CPUExecutionProvider" not in ort.get_available_providers():
        raise RuntimeError("ONNX Runtime缺少CPUExecutionProvider。")


if __name__ == "__main__":
    main()
