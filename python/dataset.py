"""MATLAB episode数据读取、训练集标准化和因果滑动窗口。"""

from __future__ import annotations

import json
from pathlib import Path
from typing import Dict, Iterable, Tuple

import numpy as np
from scipy.io import loadmat
import torch
from torch.utils.data import Dataset


def load_episode_data(mat_path: Path) -> Dict[str, np.ndarray]:
    if not mat_path.is_file():
        raise FileNotFoundError(
            f"数据集不存在：{mat_path}\n请先在MATLAB运行 main_01_generate_dataset.m"
        )
    raw = loadmat(mat_path, squeeze_me=False)
    required = ["features", "targets", "split_code", "is_ood"]
    missing = [name for name in required if name not in raw]
    if missing:
        raise KeyError(f"MAT文件缺少字段：{missing}")

    features = np.asarray(raw["features"], dtype=np.float32)
    targets = np.asarray(raw["targets"], dtype=np.float32)
    split_code = np.asarray(raw["split_code"]).reshape(-1).astype(np.int64)
    is_ood = np.asarray(raw["is_ood"]).reshape(-1).astype(bool)
    if features.ndim != 3 or features.shape[-1] != 4:
        raise ValueError(f"features应为[episode,time,4]，实际为{features.shape}")
    if targets.shape != features.shape[:2]:
        raise ValueError(
            f"targets尺寸{targets.shape}与features前两维{features.shape[:2]}不一致"
        )
    if split_code.size != features.shape[0]:
        raise ValueError("split_code数量与episode数量不一致")
    if is_ood.size != features.shape[0]:
        raise ValueError("is_ood数量与episode数量不一致")
    if np.any(is_ood & (split_code != 2)):
        raise ValueError("分布外episode只能位于测试集")
    return {
        "features": features,
        "targets": targets,
        "split_code": split_code,
        "is_ood": is_ood,
    }


def split_episode_indices(split_code: np.ndarray) -> Tuple[np.ndarray, ...]:
    train = np.flatnonzero(split_code == 0)
    validation = np.flatnonzero(split_code == 1)
    test = np.flatnonzero(split_code == 2)
    if min(len(train), len(validation), len(test)) == 0:
        raise ValueError("训练、验证、测试episode均必须非空")
    return train, validation, test


def compute_train_normalization(
    features: np.ndarray,
    targets: np.ndarray,
    train_indices: Iterable[int],
) -> Dict[str, np.ndarray]:
    train_indices = np.asarray(list(train_indices), dtype=np.int64)
    train_x = features[train_indices].reshape(-1, features.shape[-1])
    train_y = targets[train_indices].reshape(-1)
    input_mean = train_x.mean(axis=0, dtype=np.float64)
    input_std = train_x.std(axis=0, dtype=np.float64)
    target_mean = float(train_y.mean(dtype=np.float64))
    target_std = float(train_y.std(dtype=np.float64))
    input_std = np.maximum(input_std, 1.0e-6)
    target_std = max(target_std, 1.0e-6)
    return {
        "input_mean": input_mean.astype(np.float32),
        "input_std": input_std.astype(np.float32),
        "target_mean": np.float32(target_mean),
        "target_std": np.float32(target_std),
    }


def save_normalization(stats: Dict[str, np.ndarray], path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    serializable = {
        "input_mean": np.asarray(stats["input_mean"]).tolist(),
        "input_std": np.asarray(stats["input_std"]).tolist(),
        "target_mean": float(stats["target_mean"]),
        "target_std": float(stats["target_std"]),
        "feature_order": [
            "position_error", "velocity", "previous_inertial_force",
            "previous_control_force"
        ],
    }
    path.write_text(json.dumps(serializable, indent=2), encoding="utf-8")


class EpisodeWindowDataset(Dataset):
    """窗口只在单个episode内部滑动，绝不跨越episode边界。"""

    def __init__(
        self,
        features: np.ndarray,
        targets: np.ndarray,
        episode_indices: np.ndarray,
        sequence_length: int,
        normalization: Dict[str, np.ndarray],
    ) -> None:
        self.features = features
        self.targets = targets
        self.episodes = np.asarray(episode_indices, dtype=np.int64)
        self.sequence_length = int(sequence_length)
        self.windows_per_episode = features.shape[1] - self.sequence_length + 1
        if self.windows_per_episode <= 0:
            raise ValueError("sequence_length大于episode长度")
        self.input_mean = np.asarray(normalization["input_mean"], dtype=np.float32)
        self.input_std = np.asarray(normalization["input_std"], dtype=np.float32)
        self.target_mean = np.float32(normalization["target_mean"])
        self.target_std = np.float32(normalization["target_std"])

    def __len__(self) -> int:
        return len(self.episodes) * self.windows_per_episode

    def __getitem__(self, index: int):
        local_episode = index // self.windows_per_episode
        start = index % self.windows_per_episode
        episode = self.episodes[local_episode]
        stop = start + self.sequence_length
        x = self.features[episode, start:stop]
        y = self.targets[episode, stop - 1]
        x_norm = (x - self.input_mean) / self.input_std
        y_norm = (y - self.target_mean) / self.target_std
        return torch.from_numpy(x_norm.copy()), torch.tensor(y_norm, dtype=torch.float32)
