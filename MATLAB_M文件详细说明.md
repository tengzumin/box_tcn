# TCN+RBF+PD MATLAB M 文件详细说明

本文档说明 `TCN+RBF+PD/matlab` 目录下每一个 `.m` 文件的作用、输入输出、主要流程、关键公式和参数含义。阅读顺序建议为：先看两个 `main_*.m` 入口和单工况配置，再看共用仿真核心，最后看数据集、风扰、TCN 接口、指标和绘图文件。

## 1. 阅读前必须明确的变量和单位

当前 MATLAB 程序采用的仿真动力学为

$$
m_{\mathrm{actual}}\ddot{x}
=u
-b_{\mathrm{actual}}\dot{x}+F_{\mathrm{wind}}.
$$

其中：

| 数学符号 | 对应代码字段 | 含义 | 单位 |
|---|---|---|---|
| $x$ | `x` | 箱体位置 | $\mathrm{m}$ |
| $v=\dot{x}$ | `v` | 箱体速度 | $\mathrm{m/s}$ |
| $a=\ddot{x}$ | `acceleration` | 箱体实际加速度 | $\mathrm{m/s^2}$ |
| $x_{\mathrm{ref}}$ | `x_ref` | 期望位置 | $\mathrm{m}$ |
| $e=x_{\mathrm{ref}}-x$ | `error` | 位置误差 | $\mathrm{m}$ |
| $u$ | `u_command` | 控制器直接输出的实际控制力 | $\mathrm{N}$ |
| $F_{\mathrm{control}}=u$ | `F_control` | 用于绘图和能量指标的控制力记录 | $\mathrm{N}$ |
| $F_{\mathrm{wind}}$ | `F_wind` | 外部风力 | $\mathrm{N}$ |
| $D_{\mathrm{true}}=m_{\mathrm{actual}}\ddot{x}-u$ | `D_true` | 总扰动力 $-b_{\mathrm{actual}}v+F_{\mathrm{wind}}$ | $\mathrm{N}$ |
| $\hat D$ | `D_hat` | 控制器对 $D_{\mathrm{true}}$ 的估计 | $\mathrm{N}$ |

因此，代码与理论统一使用力口径：$u$、$F_{\mathrm{wind}}$、$D_{\mathrm{true}}$ 和 $\hat D$ 的单位均为 $\mathrm{N}$。总扰动力只包含黏性摩擦力和外部风力，不包含质量失配或执行器动态。由于不同控制器产生的速度略有差异，各方法的摩擦扰动力也可能略有差异。

> 理论文档中的 $u$ 与 MATLAB 字段 `u_command`、`F_control` 表示同一个直接控制力，单位均为 $\mathrm{N}$。MATLAB 直接使用 $m\ddot{x}=u-b\dot{x}+F_w$，不附加其他执行器模型。

## 2. 两个主入口文件

### 2.1 `main_01_generate_dataset.m`——生成 TCN 训练数据

这是数据集生成入口，通常只在重新训练 TCN 前运行。

主要流程：

1. 确定项目根目录并读取 `config/project_config.json`；
2. 检查 `episode_count` 是否在 300～2000 之间；
3. 建立 `data/processed` 目录；
4. 调用 `generate_box_dataset` 批量生成闭环轨迹；
5. 将数据保存为 `data/processed/box_dataset.mat`；
6. 在命令行显示特征和标签的尺寸。

这个文件不写具体动力学，也不直接产生风扰；真正的单回合仿真由 `simulate_box_episode.m` 完成，风扰由 `generate_random_wind.m` 完成。

### 2.2 `main_02_run_comparison.m`——运行四种控制器公平对比

这是正常实验的主要入口，比较：

```text
PD
RBF+PD
TCN+PD
TCN+RBF+PD
```

主要流程：

1. 读取配置文件；
2. 调用 `initialize_onnx_runner`，只初始化一次 TCN 的 ONNX 推理器；
3. 读取 `comparison_case_config.m`，并由 `build_single_test_case` 生成唯一测试工况；
4. 对同一测试工况分别调用四个控制器包装函数；
5. 调用 `calculate_metrics` 计算位置、扰动估计、能量和推理时间指标；
6. 调用 `plot_comparison_results` 生成统一风格的图片；
7. 保存本次单工况的 `comparison_metrics.csv`、`comparison_metrics.mat` 和完整结果。

公平性来自：同一工况下四种方法共用同一个风力 $F_{\mathrm{wind}}$ 数组、同一组位置/速度/加速度噪声以及同一个通信延迟序列。

该入口只运行 `comparison_case_config.m` 中的一个工况。脚本只在开始时清理旧图，结束时不关闭图窗，因此交互式运行完成后图片会继续显示。

### 2.3 `validate_controller_bank.m`——固定ID/OOD验收

该函数在当前工况、训练范围低边界、高边界、阵风、随机风、延迟周期风和严格OOD工况上运行四种方法，刷新 `validation_bank_metrics.csv`、`validation_bank_results.mat` 以及OOD的PNG/FIG。验收内容包括启动后扰动误差和相关性、10 Hz以上扰动/控制纹波、位置RMSE、最大控制力、控制力平方积分和非有限值检查。

## 3. 测试工况与风扰文件

### 3.1 `comparison_case_config.m`——集中调整唯一测试工况

运行 `main_02_run_comparison.m` 前，直接修改该文件。最常用字段如下：

| 字段 | 默认值 | 含义 |
|---|---:|---|
| `m_actual` | $1.10\,\mathrm{kg}$ | 实际箱体质量 |
| `b_actual` | $0.80\,\mathrm{N/(m/s)}$ | 黏性摩擦系数 |
| `x_reference` | $5.0\,\mathrm{m}$ | 恒定目标位置 |
| `wind_type` | 1 | 风扰类型，范围 1～9 |
| `wind_amplitude` | $3.0\,\mathrm{N}$ | 风力峰值 |
| `wind_base_frequency` | $0.28\,\mathrm{Hz}$ | 周期项频率 |
| `random_seed` | 3101 | 风扰与测量噪声的复现种子 |

需要调整风扰或摩擦系数时，只修改这个文件，不需要进入主脚本或控制器核心。

### 3.2 `build_single_test_case.m`——建立唯一公平测试工况

输入：

```matlab
config, case_config
```

输出：

```matlab
scenario
```

`scenario` 是单个结构体，包含质量、摩擦、参考位置、完整风扰数组和完整噪声数组。函数先检查参数范围，再调用 `generate_random_wind`；噪声使用随机种子 $s_{\mathrm{noise}}=s+99$ 生成。把完整数组放进工况而不是在每个控制器内部重新随机生成，是为了保证四种方法受到完全相同的外部条件。

### 3.3 `generate_random_wind.m`——生成 9 类风扰

这是当前正常训练和测试使用的风扰文件。

函数接口：

```matlab
[F_wind, wind_parameters] = generate_random_wind( ...
    t, wind_type, wind_amplitude, base_frequency, random_seed)
```

输入参数：

| 参数 | 单位 | 作用 |
|---|---|---|
| $t$（代码字段：`t`） | $\mathrm{s}$ | 时间数组 |
| `wind_type` | 无量纲整数 | 选择 1～9 类风扰 |
| $A$（代码字段：`wind_amplitude`） | $\mathrm{N}$ | 期望最大风力幅值 |
| $f$（代码字段：`base_frequency`） | $\mathrm{Hz}$ | 基频 |
| `random_seed` | 无量纲整数 | 固定随机相位、随机符号、随机节点等 |

输出参数：

- $F_{\mathrm{wind}}$（代码字段 `F_wind`）：与 $t$ 等长的实际风力数组，单位 $\mathrm{N}$；
- `wind_parameters`：记录风型、幅值、基频、随机种子和随机相位，便于复现实验。

随机相位 $\phi_1$、$\phi_2$（代码字段 `phase_1`、`phase_2`）的单位为 $\mathrm{rad}$，范围为 $[0,2\pi)$。正弦项统一写成 $\sin(2\pi ft+\phi)$，所以 $f$ 的单位是 $\mathrm{Hz}$，而不是 $\mathrm{rad/s}$。

九类风扰的具体构成为：

#### 风型 1：单一正弦风

$$
F_{\mathrm{wind}}(t)=A\sin(2\pi ft+\phi_1).
$$

- 幅值：$A$，对应代码字段 `wind_amplitude`；
- 频率：$f$，对应代码字段 `base_frequency`；
- 相位：$\phi_1$，随机生成。

当前单工况使用这种风型。

#### 风型 2：双频复合风

$$
\begin{aligned}
F_{\mathrm{wind}}(t)
={}&0.65A\sin(2\pi ft+\phi_1)\\
&+0.35A\sin\!\left[2\pi(1.9f)t+\phi_2\right].
\end{aligned}
$$

- 第一项幅值：$0.65A$，频率：$f$；
- 第二项幅值：$0.35A$，频率：$1.9f$；
- 两项各自使用独立随机相位。

#### 风型 3：单次随机平滑阵风

- 开始时刻：$t_s=2+2r_1$，其中 $r_1\sim U(0,1)$，即 $2$～$4\,\mathrm{s}$；
- 持续时间：$T_g=1+r_2$，其中 $r_2\sim U(0,1)$，即 $1$～$2\,\mathrm{s}$；
- 峰值：$A$（其单位为 $\mathrm{N}$）；
- 此风型不使用 `base_frequency` 形成周期项。

阵风通过余弦窗平滑进入和退出。令 $\tau=(t-t_s)/T_g$，则有效区间内

$$
F_g(t)=\frac{A}{2}\left[1-\cos(2\pi\tau)\right],
\qquad 0\leq\tau\leq1.
$$

因此阵风开始和结束时均为 0，在中点 $\tau=0.5$ 达到峰值 $A$。

#### 风型 4：一正一负两次阵风

- 第一次：$2.0\,\mathrm{s}$ 开始，持续 $1.2\,\mathrm{s}$，峰值 $+A$；
- 第二次：$6.0\,\mathrm{s}$ 开始，持续 $1.0\,\mathrm{s}$，峰值 $-0.8A$；
- 不使用 `base_frequency` 形成周期项。

这种风型可通过 `comparison_case_config.m` 中的 `wind_type = 4` 选择。

#### 风型 5：平滑加载的恒定风偏置

- 稳态大小：随机选择 $+A$ 或 $-A$；
- 上升时间：$0.8\,\mathrm{s}$；
- 上升段用半余弦平滑函数，之后保持恒定；
- 不使用 `base_frequency`。

#### 风型 6：低频随机风

- 在整段时间内取 24 个随机节点；
- 每个节点的风力在 $[-A,A]$ 内均匀采样；
- 使用 PCHIP 分段三次插值连接节点；
- 没有单一明确频率，因此 `base_frequency` 不参与波形计算。

#### 风型 7：正弦风叠加阵风

$$
F_{\mathrm{periodic}}(t)=0.65A\sin(2\pi ft+\phi_1).
$$

并叠加：

- 阵风开始时刻：$5.0\,\mathrm{s}$；
- 持续时间：$1.2\,\mathrm{s}$；
- 阵风峰值：$0.7A$。

#### 风型 8：延迟出现的正弦风

- $0\leq t<2\,\mathrm{s}$：风力为 0；
- $t\geq2\,\mathrm{s}$：$F_{\mathrm{wind}}(t)=A\sin[2\pi f(t-2)+\phi_1]$；
- 幅值：$A$；
- 频率：$f$。

#### 风型 9：测试分布外复合风

$$
\begin{aligned}
F_1(t)&=0.55A\sin(2\pi ft+\phi_1),\\
F_2(t)&=0.25A\cos\!\left[2\pi(2.7f)t+\phi_2\right].
\end{aligned}
$$

再叠加两次短阵风：

- $4.2\,\mathrm{s}$ 开始，持续 $0.65\,\mathrm{s}$，峰值 $+0.65A$；
- $7.4\,\mathrm{s}$ 开始，持续 $0.50\,\mathrm{s}$，峰值 $-0.55A$。

这是专门用于考察网络分布外泛化能力的风型。

所有风型生成完后，代码都会检查 $\max_t|F_{\mathrm{wind}}(t)|$。如果多个分量叠加后的峰值超过 $A$，就整体等比例缩小：

$$
F_{\mathrm{wind}}(t)\leftarrow
F_{\mathrm{wind}}(t)\frac{A}{\max_t|F_{\mathrm{wind}}(t)|}.
$$

因此代码字段 `wind_amplitude` 表示最终波形的全局峰值上限，不一定等于每个组成项的幅值。

## 4. 数据集生成文件

### 4.1 `generate_box_dataset.m`——批量组织训练、验证和测试数据

函数接口：

```matlab
dataset = generate_box_dataset(config, output_path)
```

输出数据的主要字段：

| 字段 | 尺寸/内容 | 含义 |
|---|---|---|
| `features` | $N_{\mathrm{episode}}\times N_{\mathrm{sample}}\times4$ | TCN 输入特征 |
| `targets` | $N_{\mathrm{episode}}\times N_{\mathrm{sample}}$ | 总扰动力标签 |
| `references` | 每回合参考轨迹 | 位置指令 |
| `metadata` | 每回合参数 | 质量、摩擦、风型等 |
| `wind_amplitude` | 每回合1个数值 | 设定风幅值，单位 N |
| `wind_frequency` | 每回合1个数值 | 设定基频，单位 Hz |
| `split_code` | 0、1、2 | 训练、验证、测试划分 |
| `is_ood` | 逻辑值 | 是否为严格分布外测试回合 |

四维特征顺序固定为：

$$
\boldsymbol{s}_k=
\begin{bmatrix}
e_k & v_k & m_{\mathrm{actual}}a_{k-1} & u_{k-1}
\end{bmatrix}^{\!T}.
$$

其中 $e_k=x_{\mathrm{ref},k}-x_k$，$a_{k-1}$ 是由相邻控制采样点速度差计算的上一周期平均加速度，第一个采样点取0；$u_{k-1}$ 是上一周期实际施加在箱体上的直接控制力。完美传感器下，后两维可组成 $m a_{k-1}-u_{k-1}=D_{k-1}$，因此模型完成的是上一拍扰动的一步预测，不读取当前或未来扰动。监督标签为

$$
D_{\mathrm{label},k}
=m_{\mathrm{actual},k}a_{\mathrm{true},k}-u_k
=-b_{\mathrm{actual},k}v_k+F_{\mathrm{wind},k}.
$$

单位为 $\mathrm{N}$。

数据集按完整回合划分，避免同一条轨迹同时进入训练集和测试集：

- 80%：训练集，`split_code=0`；
- 10%：验证集，`split_code=1`；
- 10%：测试集，`split_code=2`。

当前1000条数据对应800条训练、100条验证和100条测试。测试集中50条保持在训练范围内，另外50条设置 `is_ood=true`，专门用于范围外泛化评价。

第 $i$ 个回合的随机种子为 $s_i=s_0+1009i$，对应代码表达式 `random_seed+1009*episode_index`。质量从 `mass_range` 采样，摩擦从 `friction_range` 采样，参考轨迹从 4 种类型中随机选择。

训练、验证以及一半测试回合使用：

- 风型：1～8；
- 幅值：$0.5$～$12\,\mathrm{N}$；
- 基频：$0.10$～$5.00\,\mathrm{Hz}$；
- 质量：$0.6$～$1.8\,\mathrm{kg}$；
- 摩擦系数：$0.05$～$3.5\,\mathrm{N/(m/s)}$；
- 参考位置范围：$2$～$8\,\mathrm{m}$。

另一半测试回合刻意同时使用未见风型和范围外参数：

- 风型：9；
- 幅值：$12$～$16\,\mathrm{N}$；
- 基频：$5.5$～$8.0\,\mathrm{Hz}$；
- 质量：$1.8$～$2.2\,\mathrm{kg}$；
- 摩擦系数：$3.5$～$5.0\,\mathrm{N/(m/s)}$；
- 参考位置范围：$8$～$10\,\mathrm{m}$。

最终采用 MAT v7 格式保存，供 Python 训练程序直接读取。

当前1000条数据训练后的离线结果如下：

| 数据划分 | RMSE | MAE | $R^2$ |
|---|---:|---:|---:|
| 训练集 | $0.05962\,\mathrm{N}$ | $0.01089\,\mathrm{N}$ | 0.99983 |
| 验证集 | $0.05799\,\mathrm{N}$ | $0.01024\,\mathrm{N}$ | 0.99982 |
| 测试集整体 | $1.00502\,\mathrm{N}$ | $0.62114\,\mathrm{N}$ | 0.97836 |
| 范围内测试 | $0.06919\,\mathrm{N}$ | $0.01592\,\mathrm{N}$ | 0.99981 |
| 严格OOD测试 | $1.41963\,\mathrm{N}$ | $1.22635\,\mathrm{N}$ | 0.96975 |

严格OOD闭环另外使用 $m=2.0\,\mathrm{kg}$、$b=4.2\,\mathrm{N/(m/s)}$、$x_{\mathrm{ref}}=9\,\mathrm{m}$、风型9、$14\,\mathrm{N}$、$7\,\mathrm{Hz}$。对应指标和完整结果保存为 `results/metrics/ood_closed_loop_metrics.csv` 和 `ood_closed_loop_results.mat`。

### 4.2 `simulate_box_episode.m`——生成一个训练回合

该文件模拟一个由普通 PD 控制器闭环运行的箱体轨迹，并按 $100\,\mathrm{Hz}$ 采样形成 TCN 数据。

输入包括单回合的实际质量、实际摩擦、风型、风幅值、风频率、参考类型及随机种子。主要步骤如下：

1. 以 $\Delta t_{\mathrm{sim}}=0.001\,\mathrm{s}$（代码字段 `dt_sim`）建立 $1\,\mathrm{kHz}$ 动力学时间轴；
2. 生成参考轨迹和完整风力；
3. 读取完美位置和速度测量（当前噪声标准差均为0）；
4. 可选地加入 0 或 1 个控制采样周期的通信延迟；
5. 每 $0.01\,\mathrm{s}$ 计算一次 PD 指令；
6. 每 $0.001\,\mathrm{s}$ 将控制力直接代入动力学并更新加速度、速度和位置；
7. 每 $0.01\,\mathrm{s}$ 保存特征 $[e_k,v_k,m a_{k-1},u_{k-1}]^T$ 和标签 $D_{\mathrm{label},k}$。

PD 指令为：

$$
u_{\mathrm{command}}
=m_{\mathrm{actual}}(K_p e-K_d v).
$$

控制力不经过额外执行器环节，动力学加速度为：

$$
\ddot{x}
=\frac{u_{\mathrm{command}}
-b_{\mathrm{actual}}v+F_{\mathrm{wind}}}
{m_{\mathrm{actual}}}.
$$

参考轨迹有四种：

| 类型 | 形式 | 关键参数 |
|---|---|---|
| 1 | 固定位置 | 在 `reference_range` 内随机取值 |
| 2 | 分段阶跃 | $3.0\,\mathrm{s}$、$6.5\,\mathrm{s}$ 切换目标值 |
| 3 | 正弦位置 | 中心约 $5\,\mathrm{m}$，幅值 $0.6$～$1.6\,\mathrm{m}$，频率 $0.06$～$0.14\,\mathrm{Hz}$，随机相位 |
| 4 | 慢速过渡 | 随机起点到随机终点，使用半余弦平滑变化 |

当前三类测量噪声均为0。TCN第三维不是当前加速度，而是上一控制周期的平均惯性力 $m a_{k-1}$；训练和在线使用完全相同的差分时序。

## 5. 四种控制器及共用仿真核心

### 5.1 `simulate_controller_core.m`——四种控制器的核心实现

这是控制实验最重要的文件。PD、RBF、TCN 和 TCN+RBF 的状态更新、控制律、动力学和数据记录都集中在这里，避免四份代码重复且产生不公平差异。

函数根据代码字段 `method_name` 是否含有 `TCN`、`RBF` 来开启相应模块。

每个 $10\,\mathrm{ms}$ 控制周期的逻辑为：

1. 使用上一个周期的数据更新在线 RBF 权重；
2. 追加当前帧；积累满40个真实采样点后才调用 ONNX 推理；
3. 计算当前 RBF 基函数和 RBF 输出；
4. 合成总扰动估计；
5. 直接计算 $u=m_{\mathrm{actual}}(K_p e-K_d v)-\hat D$，不做控制力限幅。

控制律为：

$$
u_{\mathrm{command}}
=m_{\mathrm{actual}}(K_p e-K_d v)-\hat D.
$$

四种方法中总扰动估计 $\hat D$（代码字段 `D_hat`）的组成：

| 方法 | 总扰动估计 $\hat D$ |
|---|---|
| PD | 0 |
| RBF+PD | $\hat D_{\mathrm{RBF}}$ |
| TCN+PD | $\hat D_{\mathrm{TCN}}$ |
| TCN+RBF+PD | $\hat D_{\mathrm{TCN}}+\hat D_{\mathrm{RBF}}$ |

TCN原始预测直接作为 $\hat D_{\mathrm{TCN}}$ 参与控制，不做输出低通、幅值限制或变化率限制。窗口未满时令 $\hat D_{\mathrm{TCN}}=0$，不会重复第一帧伪造历史。

TCN+RBF+PD 中，RBF 学习的是 TCN 没有解释掉的剩余扰动，而不是再从头学习完整扰动：

$$
\begin{aligned}
D_{\mathrm{res}}&=D_{\mathrm{filter}}-\hat D_{\mathrm{TCN}},\\
\widetilde D_{\mathrm{res}}&=D_{\mathrm{res}}-\hat D_{\mathrm{RBF}}.
\end{aligned}
$$

对应代码字段分别为 `residual_measure` 和 `residual_error`。

RBF 输入为归一化的误差和速度：

$$
\boldsymbol{z}=
\begin{bmatrix}
e/e_{\mathrm{scale}}\\[2pt]
v/v_{\mathrm{scale}}
\end{bmatrix}.
$$

中心点由代码字段 `rbf.center_axis` 给出的
$[-1,-0.5,0,0.5,1]$ 两两组合，共 25 个二维高斯基函数：

$$
\begin{aligned}
\phi_i(\boldsymbol z)
&=\exp\!\left(-\frac{\lVert\boldsymbol z-\boldsymbol c_i\rVert^2}
{2\sigma^2}\right),\\
\hat D_{\mathrm{RBF}}&=\boldsymbol W^T\boldsymbol\phi.
\end{aligned}
$$

其中 $\boldsymbol c_i$ 为第 $i$ 个中心，$\sigma$ 对应代码字段 `rbf.width`。

在线权重采用带归一化和泄漏项的更新律，并对每个RBF权重投影。RBF估计值和估计变化率不做限幅；权重投影只用于防止自适应参数数值发散。

每个 $1\,\mathrm{ms}$ 动力学步的逻辑为：

1. 将当前控制力直接代入箱体动力学；
2. 根据质量、摩擦和风力计算真实加速度；
3. 计算真值 $D_{\mathrm{true}}=m_{\mathrm{actual}}a-u_{\mathrm{command}}$；
4. 使用完美加速度测量；
5. 用 $D_{\mathrm{raw}}=m_{\mathrm{actual}}a_{\mathrm{measure}}-u_{\mathrm{command}}$ 重构扰动力并低通滤波；
6. 更新速度和位置；
7. 记录控制力、扰动力估计、RBF 权值范数和 TCN 推理时间。

输出结果结构体主要字段：

```text
method, t, x_ref, x, v, acceleration,
u_command, F_control,
D_true, D_hat, D_tcn, D_rbf,
weight_norm, inference_times
```

### 5.2 `simulate_pd.m`——PD 包装函数

它只调用：

```matlab
simulate_controller_core('PD', test_case, config, [])
```

该方法不调用 TCN，也不启用 RBF，故 $\hat D=0$。将它保留成独立文件，是为了使主实验脚本易读，并让四种控制器具有统一调用形式。

### 5.3 `simulate_rbf_pd.m`——RBF+PD 包装函数

调用共用核心并指定 `RBF+PD`。RBF 直接学习低通后的完整总扰动 $D_{\mathrm{filter}}$，不使用 TCN。

### 5.4 `simulate_tcn_pd.m`——TCN+PD 包装函数

调用共用核心并指定 `TCN+PD`。TCN通过最近40个真实采样点的 $[e_k,v_k,m a_{k-1},u_{k-1}]^T$ 一步预测当前总扰动，RBF不工作。

### 5.5 `simulate_tcn_rbf_pd.m`——TCN+RBF+PD 包装函数

调用共用核心并同时启用 TCN、RBF。TCN 给出主要扰动估计，RBF 在线修正 TCN 残差，最终使用
$\hat D=\hat D_{\mathrm{TCN}}+\hat D_{\mathrm{RBF}}$。

## 6. TCN 输入窗口与 ONNX 接口

### 6.1 `build_tcn_input_window.m`——维护可配置长度的真实时序窗口

输入：旧窗口 `input_window` 和当前特征 `new_feature`。

当前特征必须是四维：

$$
\boldsymbol{s}_k=
\begin{bmatrix}e_k&v_k&m a_{k-1}&u_{k-1}\end{bmatrix}^{T}.
$$

窗口未满时只追加真实帧；满窗后每次删除最旧一行并添加最新帧。当前输出尺寸为 `40×4`。TCN在窗口未满时不推理，避免重复首帧造成训练—在线不一致。

$40$ 个点、采样周期 $T_s=0.01\,\mathrm{s}$，对应约 $0.40\,\mathrm{s}$ 的近期历史。

### 6.2 `initialize_onnx_runner.m`——初始化 Python/ONNX 推理环境

这个文件负责让 MATLAB 调用 Python 中的 TCN ONNX 模型。

它会检查：

- `models/tcn_disturbance.onnx` 是否存在；
- `models/normalization.json` 是否存在；
- `python/onnx_runner.py` 是否存在；
- Windows 或 Linux 下的 TCN0 Python 解释器是否存在。

随后设置 MATLAB `pyenv` 为 InProcess 模式，添加 Conda 动态库目录，导入 `onnx_runner.py`，创建一个 `TCNOnnxRunner`，并预热 5 次。主比较程序只初始化一次，然后当前工况的四种方法复用同一推理器，避免反复加载模型。

### 6.3 `predict_tcn_onnx.m`——执行一次 TCN 推理

输入：

- `runner`：已初始化的 Python 推理器；
- `input_window`：当前为 `40×4` MATLAB 数组，长度从ONNX固定输入读取。

主要操作：

1. 检查尺寸和数值是否有限；
2. 转为 MATLAB R2022b 可兼容的嵌套 `py.list`；
3. 调用 Python `runner.predict`；
4. 将结果转回 MATLAB `double` 标量；
5. 检查结果是否为有限值。

输出 $\hat D_{\mathrm{TCN}}$（代码字段 `D_tcn`）的单位为 $\mathrm{N}$。实际特征归一化由 Python 推理器读取 `normalization.json` 完成。

## 7. 指标与绘图文件

### 7.1 `calculate_metrics.m`——计算性能指标

输入是一种控制方法的完整仿真结果和仿真配置，输出指标结构体。

位置指标：

| 字段 | 含义 | 单位 |
|---|---|---|
| `position_rmse` | 全时段位置均方根误差 | $\mathrm{m}$ |
| `position_rmse_after_5s` | $5\,\mathrm{s}$ 后的位置均方根误差 | $\mathrm{m}$ |
| `position_mae_last_2s` | 最后 $2\,\mathrm{s}$ 的平均绝对位置误差 | $\mathrm{m}$ |
| `maximum_position_error` | 最大绝对位置误差 | $\mathrm{m}$ |
| `maximum_overshoot` | 相对目标位置的最大超调 | $\mathrm{m}$ |

扰动估计指标：

- `disturbance_rmse`：$\hat D-D_{\mathrm{true}}$ 的均方根值，单位 $\mathrm{N}$；
- `disturbance_mae`：$\hat D-D_{\mathrm{true}}$ 的平均绝对值，单位 $\mathrm{N}$；
- `disturbance_rmse_after_warmup`、`disturbance_mae_after_warmup`：TCN真实窗口就绪后的误差；
- `disturbance_correlation_after_warmup`：启动后真实扰动和估计扰动相关系数；
- `disturbance_high_frequency_rms`：10 Hz以上扰动误差RMS；
- PD 没有扰动观测器，因此这两项记为 `NaN`。

控制和推理指标：

$$
J_u=\sum_{k=1}^{N}F_{\mathrm{control},k}^{2}\,\Delta t.
$$

该指标对应代码字段 `control_energy`。

- `maximum_control_force`：最大实际控制力，单位 $\mathrm{N}$；
- `control_high_frequency_rms`：5秒后控制力中10 Hz以上的纹波RMS；
- `all_signals_finite`：位置、速度、加速度、控制力和扰动信号是否全部有限；
- `inference_mean_ms`：TCN 平均单次推理时间，单位 $\mathrm{ms}$；
- `inference_p95_ms`：TCN 推理时间的 $95\%$ 分位数，单位 $\mathrm{ms}$；
- `inference_max_ms`：最大单次推理时间，单位 $\mathrm{ms}$。

高频RMS使用能量归一化Hann窗频谱计算，避免有限时段内非整周期低频信号的谱泄漏。`control_energy`严格来说是力平方积分，适合作为控制消耗的相对比较指标，不等同于机械能J。

### 7.2 `plot_comparison_results.m`——统一生成实验图片

输入为四种方法的结果、指标表、工况名称和输出目录。每幅图同时保存为高分辨率 PNG 和可继续编辑的 MATLAB FIG。

共生成 7 类图：

1. 位置响应 $x$ 与参考位置 $x_{\mathrm{ref}}$；
2. 位置误差 $e=x_{\mathrm{ref}}-x$；
3. 三种估计器各自的真实/估计总扰动对比；
4. 三种估计器的扰动估计误差；
5. 四种方法的实际控制力 $F_{\mathrm{control}}$；
6. 两种含 RBF 方法的权重范数；
7. 位置误差、扰动 RMSE 和控制消耗的柱状指标图。

扰动力图和控制力图的纵轴单位均为 $\mathrm{N}$。PD 没有扰动估计，所以扰动指标柱状图中显示为 N/A。

## 8. `project_config.json` 中与 MATLAB 直接相关的参数

虽然它不是 `.m` 文件，但大多数实验参数都从这里读取。修改实验前应优先改配置，不要把数值散落写进多个函数。

### 8.1 仿真与对象参数

| 参数 | 当前值 | 单位/含义 |
|---|---:|---|
| $s_0$（代码字段：`random_seed`） | 20260715 | 全局随机种子 |
| $N_{\mathrm{episode}}$（代码字段：`episode_count`） | 1000 | 数据集回合数 |
| $\Delta t_{\mathrm{sim}}$（代码字段：`dt_sim`） | $0.001\,\mathrm{s}$ | 动力学积分步长 |
| $T_s$（代码字段：`sample_time`） | $0.01\,\mathrm{s}$ | 控制及 TCN 采样周期 |
| $T_{\mathrm{end}}$（代码字段：`Tend`） | $10\,\mathrm{s}$ | 单次仿真时长 |
| $m_{\mathrm{actual}}$（代码字段：`mass_range`） | $[0.6,1.8]\,\mathrm{kg}$ | 训练时实际质量范围 |
| $b_{\mathrm{actual}}$（代码字段：`friction_range`） | $[0.05,3.5]\,\mathrm{N\!\cdot\!s/m}$ | 训练时黏性摩擦范围 |
| $x_{\mathrm{ref}}$（代码字段：`reference_range`） | $[2,8]\,\mathrm{m}$ | 训练时随机目标位置范围 |
| $K_p$（代码字段：`Kp`） | 30 | PD 比例增益 |
| $K_d$（代码字段：`Kd`） | 9 | PD 微分增益 |

### 8.2 噪声和非理想环节

| 参数 | 当前值 | 含义 |
|---|---:|---|
| $\sigma_x$（代码字段：`position_noise_std`） | $0\,\mathrm{m}$ | 位置测量噪声关闭，使用真实位置 |
| $\sigma_v$（代码字段：`velocity_noise_std`） | $0\,\mathrm{m/s}$ | 速度测量噪声关闭，使用真实速度 |
| $\sigma_a$（代码字段：`acceleration_noise_std`） | $0\,\mathrm{m/s^2}$ | 加速度测量噪声关闭，使用真实加速度 |
| $n_{\mathrm{delay}}$（代码字段：`communication_delay_samples`） | 0 | 控制采样延迟点数；当前为 0，即不延迟 |

控制力和TCN/RBF扰动估计输出均没有幅值、变化率或输出滤波参数。

### 8.3 TCN 参数

| 参数 | 当前值 | 含义 |
|---|---:|---|
| $L_{\mathrm{seq}}$（代码字段：`sequence_length`） | 40 | 输入历史长度 |
| $n_f$（代码字段：`feature_count`） | 4 | 每一帧特征数 |
| $\boldsymbol C$（代码字段：`channels`） | $[20,20,20,20]$ | 四层 TCN 通道数 |
| $k$（代码字段：`kernel_size`） | 3 | 一维卷积核长度 |
| $\boldsymbol d$（代码字段：`dilations`） | $[1,2,4,8]$ | 四层膨胀率 |
| $p_{\mathrm{drop}}$（代码字段：`dropout`） | 0.08 | Dropout 比例 |

训练设置为批量大小 $1024$、学习率 $10^{-3}$、权重衰减 $10^{-4}$、最多 $35$ 个 epoch、早停耐心值 $8$。

### 8.4 在线 RBF 参数

| 参数 | 当前值 | 作用 |
|---|---:|---|
| $\mathcal C$（代码字段：`rbf.center_axis`） | $[-1,-0.5,0,0.5,1]$ | 每一输入轴的中心位置 |
| $e_{\mathrm{scale}}$（代码字段：`rbf.error_scale`） | $2\,\mathrm{m}$ | 位置误差归一化尺度 |
| $v_{\mathrm{scale}}$（代码字段：`rbf.velocity_scale`） | $3\,\mathrm{m/s}$ | 速度归一化尺度 |
| $\sigma$（代码字段：`rbf.width`） | 0.65 | 高斯基函数宽度 |
| $\gamma$（代码字段：`rbf.learning_rate`） | 12 | 在线学习率 |
| $\lambda$（代码字段：`rbf.weight_leak`） | 0.03 | 权重泄漏系数，抑制漂移 |
| $W_{\mathrm{limit}}$（代码字段：`rbf.weight_limit`） | 20 | 单个权重绝对值上限 |
| $\tau_D$（代码字段：`rbf.filter_time_constant`） | $0.04\,\mathrm{s}$ | 在线扰动重构低通时间常数 |

`weight_limit`只限制RBF内部权重；RBF输出本身不做30 N幅值限制或200 N/s变化率限制。

## 9. 从运行到出图的完整调用关系

正常对比实验的调用顺序为：

```text
main_02_run_comparison.m
├─ comparison_case_config.m
├─ initialize_onnx_runner.m
├─ build_single_test_case.m
│  └─ generate_random_wind.m
├─ simulate_pd.m
│  └─ simulate_controller_core.m
├─ simulate_rbf_pd.m
│  └─ simulate_controller_core.m
├─ simulate_tcn_pd.m
│  └─ simulate_controller_core.m
│     ├─ build_tcn_input_window.m
│     └─ predict_tcn_onnx.m
├─ simulate_tcn_rbf_pd.m
│  └─ simulate_controller_core.m
│     ├─ build_tcn_input_window.m
│     └─ predict_tcn_onnx.m
├─ calculate_metrics.m
└─ plot_comparison_results.m
```

重新训练 TCN 前的数据生成顺序为：

```text
main_01_generate_dataset.m
└─ generate_box_dataset.m
   └─ simulate_box_episode.m
      └─ generate_random_wind.m
```

在 `comparison_case_config.m` 中，如果只想改变风的强弱，修改 `wind_amplitude`；如果只想改变周期风快慢，修改 `wind_base_frequency`；如果想改变波形类别，修改 `wind_type`；如果想保持完全可复现但更换随机相位或随机风形状，修改 `random_seed`；摩擦系数由 `b_actual` 调整。对风型 3～6 而言，基频不直接参与波形；对风型 1、2、7、8、9 才直接决定周期项频率。
