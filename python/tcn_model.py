"""轻量级严格因果TCN。输入尺寸为[batch, sequence, feature]。"""

from __future__ import annotations

from typing import Sequence

import torch
from torch import nn
import torch.nn.functional as F


class CausalConv1d(nn.Module):
    """只在左侧填充，因此输出在时刻k看不到k之后的信息。"""

    def __init__(self, in_channels: int, out_channels: int, kernel_size: int,
                 dilation: int) -> None:
        super().__init__()
        self.left_padding = (kernel_size - 1) * dilation
        self.conv = nn.Conv1d(
            in_channels, out_channels, kernel_size, dilation=dilation, padding=0
        )

    def forward(self, x: torch.Tensor) -> torch.Tensor:
        return self.conv(F.pad(x, (self.left_padding, 0)))


class TemporalBlock(nn.Module):
    def __init__(self, in_channels: int, out_channels: int, kernel_size: int,
                 dilation: int, dropout: float) -> None:
        super().__init__()
        self.conv1 = CausalConv1d(in_channels, out_channels, kernel_size, dilation)
        self.conv2 = CausalConv1d(out_channels, out_channels, kernel_size, dilation)
        self.activation = nn.ReLU()
        self.dropout = nn.Dropout(dropout)
        self.residual = (
            nn.Identity() if in_channels == out_channels
            else nn.Conv1d(in_channels, out_channels, kernel_size=1)
        )

    def forward(self, x: torch.Tensor) -> torch.Tensor:
        residual = self.residual(x)
        y = self.dropout(self.activation(self.conv1(x)))
        y = self.dropout(self.activation(self.conv2(y)))
        return self.activation(y + residual)


class LightweightTCN(nn.Module):
    def __init__(self, input_dim: int = 4, channels: Sequence[int] = (16, 16, 16),
                 kernel_size: int = 3, dilations: Sequence[int] = (1, 2, 4),
                 dropout: float = 0.08) -> None:
        super().__init__()
        if len(channels) != len(dilations):
            raise ValueError("channels与dilations长度必须一致")
        blocks = []
        current_channels = input_dim
        for output_channels, dilation in zip(channels, dilations):
            blocks.append(TemporalBlock(
                current_channels, output_channels, kernel_size, dilation, dropout
            ))
            current_channels = output_channels
        self.network = nn.Sequential(*blocks)
        self.output_layer = nn.Linear(current_channels, 1)

    def forward(self, input_sequence: torch.Tensor) -> torch.Tensor:
        if input_sequence.ndim != 3:
            raise ValueError("TCN输入必须为[batch, sequence, feature]")
        x = input_sequence.transpose(1, 2)
        y = self.network(x)
        return self.output_layer(y[:, :, -1]).squeeze(-1)


def count_parameters(model: nn.Module) -> tuple[int, int]:
    total = sum(parameter.numel() for parameter in model.parameters())
    trainable = sum(
        parameter.numel() for parameter in model.parameters() if parameter.requires_grad
    )
    return total, trainable
