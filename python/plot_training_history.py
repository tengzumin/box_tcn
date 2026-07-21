"""从JSON训练日志重新生成损失曲线。"""

from pathlib import Path
import json
import matplotlib.pyplot as plt

ROOT = Path(__file__).resolve().parents[1]
history = json.loads((ROOT / "models/training_history.json").read_text("utf-8"))
plt.figure(figsize=(7.2, 4.5))
plt.semilogy(history["train_loss"], label="Training")
plt.semilogy(history["validation_loss"], label="Validation")
plt.xlabel("Epoch")
plt.ylabel("Normalized MSE")
plt.grid(True, alpha=0.35)
plt.legend()
plt.tight_layout()
output = ROOT / "results/figures/tcn_training_loss.png"
output.parent.mkdir(parents=True, exist_ok=True)
plt.savefig(output, dpi=180)
print(output)
