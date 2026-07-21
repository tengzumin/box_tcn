# TCN+RBF+PD 推箱子总扰动估计

这是一个一维、完美传感器、直接力控制的简单PD推箱子仿真。项目比较四种方法：

1. PD；
2. RBF+PD；
3. TCN+PD；
4. TCN+RBF+PD（RBF只学习TCN剩余残差）。

同学的 `push_box_lstm` 仅用于核对输入信息口径，本项目没有修改它。

## 统一物理模型

箱体动力学与总扰动力定义为

$$
m\ddot x=u-b\dot x+F_{\mathrm{wind}}=u+D,
\qquad D=m\ddot x-u=-b\dot x+F_{\mathrm{wind}}.
$$

实际质量 $m$ 已知。理论中的 $u$、MATLAB 的 `u_command` 和 `F_control` 都是直接施加到箱体上的实际控制力，单位均为 N；没有名义质量、名义PD力、一阶执行器或加速度指令换算。

四种方法使用同一组 $K_p,K_d$，控制律统一为

$$
u=m(K_pe-K_dv)-\hat D,
\qquad e=x_{\mathrm{ref}}-x.
$$

控制力、TCN输出、RBF输出和总扰动估计均不做幅值限幅或变化率限制。RBF内部仍保留权值泄漏、归一化更新和单权值投影，以避免自适应参数数值发散。

## TCN输入与时序

训练和在线推理的每一帧输入严格统一为

$$
z_k=[e(k),\ v(k),\ m a(k-1),\ u(k-1)]^T.
$$

- $a(k-1)$ 由上一控制周期首尾速度之差除以 $T_s=0.01\,\mathrm{s}$ 得到，是上一周期平均加速度；第一个采样点设为0。
- $u(k-1)$ 是上一周期实际施加的控制力，不是纯PD力或名义控制力。
- 完美传感器下，$m a(k-1)-u(k-1)$ 给出上一拍总扰动，因此TCN做的是“上一拍扰动到当前扰动”的一步预测，不应描述成只靠位置状态的盲估计。
- 输入不读取当前扰动、当前加速度、未来数据、真实风力或摩擦系数。

当前模型使用40个真实采样点、4个因果残差卷积块、通道 `[20,20,20,20]`、卷积核3、扩张率 `[1,2,4,8]`，共8921个可训练参数。启动时不重复首帧；积累满40帧前令 $\hat D_{\mathrm{TCN}}=0$，满窗后才开始推理。

这个改动修复了旧输入 `[x,v,e,u_{k-1}]` 的训练—闭环分布不一致：旧训练中的上一拍控制力几乎总是纯PD力，但在线控制力包含上一拍TCN补偿，网络输出会经输入反馈到自身并形成约13.8 Hz振荡。

## 目录

```text
TCN+RBF+PD/
├─ config/project_config.json
├─ data/box_dataset.mat
├─ matlab/
│  ├─ main_01_generate_dataset.m
│  ├─ main_02_run_comparison.m
│  ├─ comparison_case_config.m
│  ├─ validate_controller_bank.m
│  └─ 其余仿真、指标、绘图和ONNX接口文件
├─ models/
│  ├─ tcn_best.pt
│  ├─ tcn_disturbance.onnx
│  ├─ normalization.json
│  └─ candidate_20/candidate_40对应的归档文件
├─ python/
└─ results/
   ├─ figures/
   └─ metrics/
```

各MATLAB文件的输入输出和公式见 [MATLAB_M文件详细说明.md](MATLAB_M文件详细说明.md)，理论推导见 [TCN_RBF_PD控制器与李雅普诺夫稳定性推导.md](TCN_RBF_PD控制器与李雅普诺夫稳定性推导.md)。

## 环境与运行

Windows环境使用项目内 `TCN0` Python。若尚未创建环境：

```powershell
.\setup_tcn0_windows.ps1
```

重新生成1000条数据：

```matlab
cd('C:/Users/35326/Desktop/postgraduation/0/Mcode/box/TCN+RBF+PD/matlab');
main_01_generate_dataset
```

重新训练、导出并检查ONNX：

```powershell
.\TCN0\python.exe .\python\train_tcn.py
.\TCN0\python.exe .\python\export_onnx.py
.\TCN0\python.exe .\python\verify_onnx.py
```

长时间训练时约每5分钟确认一次进度即可，不要用命令持续轮询。

单工况参数只在 `matlab/comparison_case_config.m` 中调整，包括实际质量、摩擦系数、风型、峰值、频率和随机种子。运行：

```matlab
main_02_run_comparison
```

该脚本只跑一个可配置工况。开头清理旧图，运行结束后不调用 `close all`，图窗会继续保留；同时刷新CSV、MAT、PNG和FIG。

固定验证库运行：

```matlab
validate_controller_bank
```

它覆盖当前工况、训练范围低/高边界、阵风、随机风、延迟周期风，以及严格OOD工况。

## 数据与训练结果

当前数据集包含1000个episode：800训练、100验证、100测试；测试集再分为50个ID和50个严格OOD episode。划分按完整episode完成，滑动窗口不会跨episode。

40点候选的离线结果为：

| 数据划分 | RMSE / N | MAE / N | $R^2$ |
|---|---:|---:|---:|
| 训练 | 0.05962 | 0.01089 | 0.99983 |
| 验证 | 0.05799 | 0.01024 | 0.99982 |
| 测试整体 | 1.00502 | 0.62114 | 0.97836 |
| ID测试 | 0.06919 | 0.01592 | 0.99981 |
| 严格OOD测试 | 1.41963 | 1.22635 | 0.96975 |

200个随机窗口的PyTorch/ONNX最大绝对输出差为 `4.768e-7`，满足小于 `1e-5` 的要求。

## 闭环结果

当前工况为 `m=1.1 kg`、`b=0.8 N/(m/s)`、正弦风峰值 `3 N`、频率 `0.28 Hz`。TCN指标从40帧真实窗口就绪后统计：

| 指标 | RBF+PD | TCN+PD | TCN+RBF+PD |
|---|---:|---:|---:|
| 5秒后位置RMSE / m | 0.014469 | **0.000511** | 0.003802 |
| 启动后扰动RMSE / N | 0.53994 | **0.006851** | 0.12951 |
| 启动后扰动相关系数 | 0.96541 | **约1.00000** | 0.99808 |
| 10 Hz以上扰动误差RMS / N | $2.74\times10^{-6}$ | $6.13\times10^{-5}$ | $6.05\times10^{-5}$ |
| 10 Hz以上控制力纹波RMS / N | $2.72\times10^{-6}$ | $6.49\times10^{-5}$ | $6.26\times10^{-5}$ |

高频RMS使用能量归一化Hann窗计算，避免把有限时段的低频谱泄漏误判为10 Hz以上振荡。旧版约13.8 Hz、数牛顿量级的自激已经消失。

验收库中，融合方法在6/6个ID工况的扰动RMSE均优于纯RBF；严格OOD `m=2,b=4.2,type=9,A=14,f=7 Hz` 的所有信号有限，5秒后位置RMSE由纯RBF的 `0.006731 m` 降为 `0.001884 m`。OOD融合扰动RMSE为 `1.4666 N`，相关系数为 `0.98484`。

唯一未满足的预设条件是“当前融合控制高频纹波不超过纯RBF的1.1倍”。融合的绝对纹波只有 $6.26\times10^{-5}\,\mathrm N$，但纯RBF基线仅 $2.72\times10^{-6}\,\mathrm N$，相对比值仍超过1.1。为遵守原始估计直接参与控制、不加滤波和限幅的约束，代码没有为通过该相对指标而额外平滑输出。

最终结果以 `results/metrics/comparison_metrics.csv` 和 `validation_bank_metrics.csv` 为准。

## 指标与注意事项

除位置RMSE、控制能量和最大控制力外，项目还计算：TCN启动后扰动RMSE/MAE/相关系数、10 Hz以上扰动误差RMS、10 Hz以上控制力纹波RMS，以及全信号非有限值检查。

当前位置、速度和加速度测量噪声均为0，即使用完美传感器。在线RBF用低通后的上一周期 $ma-u$ 更新权值，低通只属于RBF学习信号；TCN和RBF的最终输出本身不经过输出低通、幅值限制或变化率限制。
