"""训练轻量级TCN并保存最佳权重、标准化参数、日志和测试指标。"""

from __future__ import annotations

import json
import random
from pathlib import Path
import sys
import time

import matplotlib.pyplot as plt
import numpy as np
from sklearn.metrics import mean_absolute_error, mean_squared_error, r2_score
import torch
from torch import nn
from torch.utils.data import DataLoader

PROJECT_ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))

from dataset import (EpisodeWindowDataset, compute_train_normalization,
                     load_episode_data, save_normalization, split_episode_indices)
from tcn_model import LightweightTCN, count_parameters


def set_seed(seed: int) -> None:
    random.seed(seed)
    np.random.seed(seed)
    torch.manual_seed(seed)
    if torch.cuda.is_available():
        torch.cuda.manual_seed_all(seed)


def evaluate(model, loader, device, target_mean, target_std):
    model.eval()
    predictions, targets = [], []
    total_loss = 0.0
    criterion = nn.MSELoss(reduction="sum")
    with torch.no_grad():
        for x_batch, y_batch in loader:
            x_batch = x_batch.to(device)
            y_batch = y_batch.to(device)
            output = model(x_batch)
            total_loss += criterion(output, y_batch).item()
            predictions.append(output.cpu().numpy())
            targets.append(y_batch.cpu().numpy())
    pred_norm = np.concatenate(predictions)
    target_norm = np.concatenate(targets)
    pred = pred_norm * target_std + target_mean
    target = target_norm * target_std + target_mean
    return total_loss / len(loader.dataset), pred, target


def regression_metrics(target: np.ndarray, prediction: np.ndarray) -> dict:
    return {
        "rmse": float(np.sqrt(mean_squared_error(target, prediction))),
        "mae": float(mean_absolute_error(target, prediction)),
        "r2": float(r2_score(target, prediction)),
        "max_absolute_error": float(np.max(np.abs(target - prediction))),
    }


def main() -> None:
    config = json.loads((PROJECT_ROOT / "config/project_config.json").read_text("utf-8"))
    seed = int(config["random_seed"])
    set_seed(seed)
    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    print(f"训练设备：{device}")

    data = load_episode_data(PROJECT_ROOT / "data/processed/box_dataset.mat")
    train_ids, val_ids, test_ids = split_episode_indices(data["split_code"])
    test_id_ids = test_ids[~data["is_ood"][test_ids]]
    test_ood_ids = test_ids[data["is_ood"][test_ids]]
    if min(len(test_id_ids), len(test_ood_ids)) == 0:
        raise ValueError("测试集必须同时包含范围内和分布外episode")
    print(
        f"episode划分：train={len(train_ids)}, val={len(val_ids)}, "
        f"test={len(test_ids)} (ID={len(test_id_ids)}, OOD={len(test_ood_ids)})"
    )

    normalization = compute_train_normalization(
        data["features"], data["targets"], train_ids
    )
    normalization_path = PROJECT_ROOT / "models/normalization.json"
    save_normalization(normalization, normalization_path)

    sequence_length = int(config["sequence_length"])
    datasets = {
        "train": EpisodeWindowDataset(data["features"], data["targets"], train_ids,
                                      sequence_length, normalization),
        "validation": EpisodeWindowDataset(data["features"], data["targets"], val_ids,
                                           sequence_length, normalization),
        "test": EpisodeWindowDataset(data["features"], data["targets"], test_ids,
                                     sequence_length, normalization),
        "test_in_distribution": EpisodeWindowDataset(
            data["features"], data["targets"], test_id_ids,
            sequence_length, normalization
        ),
        "test_ood": EpisodeWindowDataset(
            data["features"], data["targets"], test_ood_ids,
            sequence_length, normalization
        ),
    }
    training = config["training"]
    batch_size = int(training["batch_size"])
    loaders = {
        name: DataLoader(ds, batch_size=batch_size, shuffle=(name == "train"),
                         num_workers=0, pin_memory=torch.cuda.is_available())
        for name, ds in datasets.items()
    }

    model_config = {
        "input_dim": int(config["feature_count"]),
        "channels": training["channels"],
        "kernel_size": int(training["kernel_size"]),
        "dilations": training["dilations"],
        "dropout": float(training["dropout"]),
    }
    model = LightweightTCN(**model_config).to(device)
    total_parameters, trainable_parameters = count_parameters(model)
    print(f"参数总量：{total_parameters}，可训练参数：{trainable_parameters}")
    if not 1000 <= total_parameters <= 10000:
        raise RuntimeError("TCN参数量不在要求的1000～10000范围内")

    optimizer = torch.optim.AdamW(
        model.parameters(), lr=float(training["learning_rate"]),
        weight_decay=float(training["weight_decay"])
    )
    scheduler = torch.optim.lr_scheduler.ReduceLROnPlateau(
        optimizer, mode="min", factor=0.5, patience=3, min_lr=1.0e-6
    )
    criterion = nn.MSELoss()
    history = {"train_loss": [], "validation_loss": [], "learning_rate": []}
    best_loss = float("inf")
    stale_epochs = 0
    model_path = PROJECT_ROOT / "models/tcn_best.pt"
    model_path.parent.mkdir(parents=True, exist_ok=True)

    for epoch in range(1, int(training["max_epochs"]) + 1):
        start_time = time.perf_counter()
        model.train()
        loss_sum = 0.0
        for x_batch, y_batch in loaders["train"]:
            x_batch = x_batch.to(device)
            y_batch = y_batch.to(device)
            optimizer.zero_grad(set_to_none=True)
            prediction = model(x_batch)
            loss = criterion(prediction, y_batch)
            loss.backward()
            torch.nn.utils.clip_grad_norm_(model.parameters(), max_norm=5.0)
            optimizer.step()
            loss_sum += loss.item() * x_batch.shape[0]

        train_loss = loss_sum / len(datasets["train"])
        validation_loss, _, _ = evaluate(
            model, loaders["validation"], device,
            float(normalization["target_mean"]), float(normalization["target_std"])
        )
        scheduler.step(validation_loss)
        learning_rate = optimizer.param_groups[0]["lr"]
        history["train_loss"].append(train_loss)
        history["validation_loss"].append(validation_loss)
        history["learning_rate"].append(learning_rate)
        elapsed = time.perf_counter() - start_time
        print(f"Epoch {epoch:03d}: train={train_loss:.6f}, "
              f"val={validation_loss:.6f}, lr={learning_rate:.2e}, {elapsed:.1f}s")

        if validation_loss < best_loss - 1.0e-6:
            best_loss = validation_loss
            stale_epochs = 0
            torch.save({
                "model_state_dict": model.state_dict(),
                "model_config": model_config,
                "sequence_length": sequence_length,
                "feature_count": int(config["feature_count"]),
                "best_validation_loss": best_loss,
            }, model_path)
        else:
            stale_epochs += 1
            if stale_epochs >= int(training["early_stopping_patience"]):
                print("触发Early Stopping。")
                break

    history_path = PROJECT_ROOT / "models/training_history.json"
    history_path.write_text(json.dumps(history, indent=2), encoding="utf-8")
    checkpoint = torch.load(model_path, map_location=device, weights_only=True)
    model.load_state_dict(checkpoint["model_state_dict"])

    split_metrics = {}
    predictions_by_split = {}
    for name in (
        "train", "validation", "test", "test_in_distribution", "test_ood"
    ):
        _, prediction, target = evaluate(
            model, loaders[name], device,
            float(normalization["target_mean"]), float(normalization["target_std"])
        )
        split_metrics[name] = regression_metrics(target, prediction)
        predictions_by_split[name] = (prediction, target)
        print(f"{name}: {split_metrics[name]}")

    metrics_dir = PROJECT_ROOT / "results/metrics"
    figures_dir = PROJECT_ROOT / "results/figures"
    metrics_dir.mkdir(parents=True, exist_ok=True)
    figures_dir.mkdir(parents=True, exist_ok=True)
    (metrics_dir / "tcn_test_metrics.json").write_text(
        json.dumps(split_metrics, indent=2), encoding="utf-8"
    )

    plt.figure(figsize=(7.2, 4.5))
    plt.semilogy(history["train_loss"], label="Training")
    plt.semilogy(history["validation_loss"], label="Validation")
    plt.xlabel("Epoch")
    plt.ylabel("Normalized MSE")
    plt.grid(True, alpha=0.35)
    plt.legend()
    plt.tight_layout()
    plt.savefig(figures_dir / "tcn_training_loss.png", dpi=180)
    plt.close()

    test_prediction, test_target = predictions_by_split["test"]
    show_count = min(2500, len(test_target))
    plt.figure(figsize=(10, 4.5))
    plt.plot(test_target[:show_count], "r", linewidth=1.0, label="True D")
    plt.plot(test_prediction[:show_count], "b--", linewidth=1.0, label="TCN")
    plt.xlabel("Test window")
    plt.ylabel("Total disturbance force (N)")
    plt.grid(True, alpha=0.35)
    plt.legend()
    plt.tight_layout()
    plt.savefig(figures_dir / "tcn_test_prediction.png", dpi=180)
    plt.close()

    model_size_kb = model_path.stat().st_size / 1024
    print(f"最佳模型：{model_path} ({model_size_kb:.1f} KB)")


if __name__ == "__main__":
    main()
