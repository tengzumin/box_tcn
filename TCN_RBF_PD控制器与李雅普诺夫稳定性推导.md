# TCN+RBF+PD 推箱子控制器与李雅普诺夫稳定性推导

## 1. 问题描述

考虑水平方向上的一维推箱子系统。实际使用时，箱体质量 $m$ 是已知的确定值，控制输入 $u$ 直接作为施加在箱体上的实际控制力。

训练数据中改变质量 $m$、摩擦系数 $b$ 和风扰形式，只是为了让TCN覆盖更多工况、提高泛化能力。这不表示实际控制时质量未知。对于一次确定的实际实验，$m$ 是已知实际质量；$b$ 在仿真对象中固定，但不提供给控制器。

控制目标是：在黏性摩擦和风扰作用下，使箱体位置 $x$ 跟踪期望位置 $x_d$。

控制流程为：

```text
测量位置 x 和速度 v
        ↓
计算位置误差 e = xd - x
        ↓
TCN根据历史窗口估计主要总扰动力
        ↓
RBF在线估计TCN剩余残差
        ↓
PD反馈力 + 扰动力补偿
        ↓
直接输出实际控制力 u
```

---

## 2. 箱体动力学

箱体动力学为

$$
\boxed{
m\ddot x=u-b\dot x+F_w
},
$$

其中：

- $x$：箱体位置，单位为 $\mathrm{m}$；
- $v=\dot x$：箱体速度，单位为 $\mathrm{m/s}$；
- $m$：当前箱体的已知质量，单位为 $\mathrm{kg}$；
- $b$：当前箱体的黏性摩擦系数，单位为 $\mathrm{N/(m/s)}$；
- $u$：直接施加在箱体上的实际控制力，单位为 $\mathrm{N}$；
- $F_w$：外部风力，单位为 $\mathrm{N}$。

将摩擦力和风力合并为总扰动力

$$
\boxed{
D=-b\dot x+F_w
}.
$$

系统可以写成

$$
\boxed{
m\ddot x=u+D
}.
$$

这里的 $D$ 是力，单位为 $\mathrm{N}$，只由黏性摩擦力和外部风力组成。

---

## 3. 位置误差

定义位置跟踪误差

$$
\boxed{
e=x_d-x
}.
$$

本项目的比较工况使用固定位置参考，因此 $\dot x_d=\ddot x_d=0$，误差导数为

$$
\boxed{\dot e=-v},
\qquad
\boxed{\ddot e=-\ddot x}.
$$

由箱体动力学

$$
m\ddot x=u+D
$$

可得

$$
\boxed{
m\ddot e=-u-D
}.
$$

---

## 4. TCN总扰动力估计

TCN使用过去 $L=40$ 个100 Hz真实采样点组成因果历史窗口

$$
Z_k=
\begin{bmatrix}
z_{k-L+1}&\cdots&z_k
\end{bmatrix}^{\mathrm T},
$$

其中每个采样点的输入为

$$
z_k=
\begin{bmatrix}
e_k,&v_k,&m a_{k-1},&u_{k-1}
\end{bmatrix}^{\mathrm T}.
$$

TCN输出总扰动力的先验估计

$$
\boxed{
\hat D_{T,k}=f_\theta(Z_k)
},
$$

其中 $\theta$ 为离线训练后固定的网络参数，$\hat D_T$ 的单位为 $\mathrm{N}$。

这里的 $a_{k-1}$ 是上一控制周期首尾速度差除以采样周期得到的平均加速度，第一个采样点取0；$u_{k-1}$ 是上一周期直接施加到箱体上的实际控制力。完美传感器下有 $m a_{k-1}-u_{k-1}=D_{k-1}$，因此TCN利用上一拍扰动信息一步预测当前扰动。它不读取真实当前扰动、未来数据、真实风力或摩擦系数，不能描述成纯状态盲估计。训练和在线阶段采用完全相同的特征顺序与时序。

窗口启动时只积累真实采样点，不重复第一帧；未满40点时令 $\hat D_{T,k}=0$。网络原始输出直接参与控制，不做幅值限制、变化率限制或输出低通。

训练时可以使用不同的 $m$、$b$ 和风扰生成轨迹；实际部署时，控制器使用当前箱体确定的质量 $m$。

---

## 5. RBF估计TCN剩余残差

TCN不可能在所有工况下完全准确，因此定义TCN剩余扰动力

$$
\boxed{
D_r=D-\hat D_T
}.
$$

在线RBF只估计 $D_r$，不重新估计整个 $D$。

### 5.1 RBF输入

RBF输入为

$$
\zeta=
\begin{bmatrix}
e/s_e\\
v/s_v
\end{bmatrix},
$$

其中

$$
s_e=2,\qquad s_v=3.
$$

### 5.2 高斯基函数

第 $j$ 个高斯基函数为

$$
\phi_j(\zeta)
=\exp\left(
-\frac{\|\zeta-c_j\|^2}{2h^2}
\right),
$$

其中 $c_j$ 为RBF中心，$h=0.65$ 为RBF宽度。

当前设计采用 $5\times5$ 个中心，共25个节点。定义基函数向量

$$
\Phi(\zeta)=
\begin{bmatrix}
\phi_1(\zeta),\ldots,\phi_{25}(\zeta)
\end{bmatrix}^{\mathrm T}.
$$

RBF输出为

$$
\boxed{
\hat D_R=\hat W^{\mathrm T}\Phi
},
$$

单位为 $\mathrm{N}$。

### 5.3 总扰动力估计

TCN和RBF给出的总估计为

$$
\boxed{
\hat D=\hat D_T+\hat D_R
}.
$$

定义总扰动力估计误差

$$
\boxed{
\widetilde D=D-\hat D
}.
$$

如果在闭环工作区域内存在理想RBF权值 $W^*$，使

$$
D-\hat D_T=W^{*\mathrm T}\Phi+\varepsilon,
$$

其中 $\varepsilon$ 是有界逼近误差，则

$$
\widetilde D
=(W^*-\hat W)^{\mathrm T}\Phi+\varepsilon.
$$

---

## 6. TCN+RBF+PD控制律

本项目只使用最简单的固定位置PD推箱子控制。由于 $x_d$ 为常数，$e=x_d-x$ 且 $\dot e=-v$。不考虑扰动补偿时，PD直接控制力为

$$
u_{PD}=m(K_p e-K_dv).
$$

加入TCN和RBF扰动力补偿后，控制律为

$$
\boxed{
u=m(K_p e-K_dv)-\hat D_T-\hat D_R
}.
$$

其中：

- $mK_p e$ 为位置反馈力；
- $-mK_dv$ 为速度阻尼反馈力；
- $-\hat D_T$ 补偿TCN估计出的主要扰动力；
- $-\hat D_R$ 补偿RBF估计出的TCN剩余残差。

该控制器的计算结果就是实际控制力 $u$。不存在名义PD力、加速度指令、质量换算执行器或控制力限幅；MATLAB中的 `u_command` 和 `F_control` 都对应这里的 $u$，单位统一为 $\mathrm{N}$。

---

## 7. 闭环误差方程

对于固定位置参考，有 $\ddot e=-\ddot x$。由 $m\ddot x=u+D$ 和控制律 $u=m(K_pe+K_d\dot e)-\hat D$（其中 $\dot e=-v$）

可得

$$
\begin{aligned}
m\ddot e
&=-mK_p e-mK_d\dot e+\hat D-D\\
&=-mK_p e-mK_d\dot e-\widetilde D.
\end{aligned}
$$

因此闭环误差方程为

$$
\boxed{
m\ddot e+mK_d\dot e+mK_p e=-\widetilde D
}.
$$

两边除以已知质量 $m$：

$$
\boxed{
\ddot e+K_d\dot e+K_p e
=-\frac{\widetilde D}{m}
}.
$$

如果总扰动力估计完全准确，即

$$
\widetilde D=0,
$$

则

$$
\ddot e+K_d\dot e+K_p e=0.
$$

当

$$
K_p>0,\qquad K_d>0
$$

时，该二阶误差系统渐近稳定。

---

## 8. 李雅普诺夫稳定性证明

### 8.1 状态空间形式

定义误差状态

$$
\xi=
\begin{bmatrix}
e\\
\dot e
\end{bmatrix}.
$$

闭环误差系统可以写为

$$
\boxed{
\dot\xi=A\xi+B\widetilde D
},
$$

其中

$$
A=
\begin{bmatrix}
0&1\\
-K_p&-K_d
\end{bmatrix},
\qquad
B=
\begin{bmatrix}
0\\
-1/m
\end{bmatrix}.
$$

当 $K_p>0$、$K_d>0$ 时，$A$ 为Hurwitz矩阵。

因此，对于任意对称正定矩阵 $Q=Q^{\mathrm T}>0$，存在唯一对称正定矩阵 $P=P^{\mathrm T}>0$ 满足

$$
\boxed{
A^{\mathrm T}P+PA=-Q
}.
$$

### 8.2 李雅普诺夫函数

选择

$$
\boxed{
V=\frac{1}{2}\xi^{\mathrm T}P\xi
}.
$$

由于 $P>0$，所以 $V$ 正定。

沿闭环轨迹求导：

$$
\begin{aligned}
\dot V
&=\frac{1}{2}\xi^{\mathrm T}
(A^{\mathrm T}P+PA)\xi
+\xi^{\mathrm T}PB\widetilde D\\
&=-\frac{1}{2}\xi^{\mathrm T}Q\xi
+\xi^{\mathrm T}PB\widetilde D.
\end{aligned}
$$

### 8.3 扰动力估计准确时

若

$$
\widetilde D=0,
$$

则

$$
\dot V
=-\frac{1}{2}\xi^{\mathrm T}Q\xi<0,
\qquad \xi\ne0.
$$

因此闭环误差系统渐近稳定：

$$
\boxed{
e\rightarrow0,\qquad \dot e\rightarrow0
}.
$$

### 8.4 存在有界估计误差时

实际系统中TCN和RBF会存在估计误差。假设

$$
|\widetilde D|\le\bar D,
$$

其中 $\bar D$ 为有限常数，单位为 $\mathrm{N}$。

则

$$
\begin{aligned}
\dot V
&\le
-\frac{\lambda_{\min}(Q)}{2}\|\xi\|^2
+\|PB\|\,\|\xi\|\,\bar D.
\end{aligned}
$$

当

$$
\boxed{
\|\xi\|>
\frac{2\|PB\|}{\lambda_{\min}(Q)}\bar D
}
$$

时，有

$$
\dot V<0.
$$

因此位置误差和速度误差最终进入一个有界区域：

$$
\boxed{
e,\dot e\in\mathrm{UUB}
}.
$$

由于 $B$ 中包含 $1/m$，质量 $m$ 已知并直接进入稳定性分析。这里没有质量估计误差项。

TCN和RBF估计越准确，$\bar D$ 越小，最终位置误差范围越小。

### 8.5 直接使用 $e$ 和 $\dot e$ 的李雅普诺夫证明

上一种证明将误差写成状态空间形式。本节不使用矩阵 $P$ 的Lyapunov方程，而是直接用位置误差 $e$ 和误差导数 $\dot e$ 构造李雅普诺夫函数。

闭环误差方程为

$$
\boxed{
m\ddot e+mK_d\dot e+mK_p e=-\widetilde D
}.
$$

#### 8.5.1 扰动力估计准确时

首先选择最直观的能量型李雅普诺夫函数

$$
\boxed{
V_0
=\frac{1}{2}m\dot e^2
+\frac{1}{2}mK_p e^2
}.
$$

当 $m>0$、$K_p>0$ 时，$V_0$ 正定。

对 $V_0$ 求导：

$$
\begin{aligned}
\dot V_0
&=m\dot e\ddot e+mK_p e\dot e.
\end{aligned}
$$

由闭环误差方程

$$
m\ddot e
=-mK_d\dot e-mK_p e-\widetilde D
$$

可得

$$
\begin{aligned}
\dot V_0
&=\dot e
\left(-mK_d\dot e-mK_p e-\widetilde D\right)
+mK_p e\dot e\\
&=-mK_d\dot e^2-\dot e\widetilde D.
\end{aligned}
$$

当扰动力估计完全准确，即 $\widetilde D=0$ 时，

$$
\boxed{
\dot V_0=-mK_d\dot e^2\le0
}.
$$

此时 $V_0$ 不增加。集合 $\dot V_0=0$ 对应 $\dot e=0$。若系统始终停留在该集合中，则还必须满足

$$
\ddot e=0.
$$

将 $\dot e=0$、$\ddot e=0$ 和 $\widetilde D=0$ 代入闭环误差方程，得到

$$
mK_p e=0.
$$

由于 $m>0$、$K_p>0$，所以

$$
e=0.
$$

因此，$\dot V_0=0$ 中的最大不变集只有原点。根据LaSalle不变性原理，

$$
\boxed{
e\rightarrow0,
\qquad
\dot e\rightarrow0
}.
$$

#### 8.5.2 存在有界估计误差时

当 $\widetilde D\ne0$ 时，仅使用 $V_0$ 得到的 $\dot V_0$ 中没有直接的 $-e^2$ 项。为了同时约束 $e$ 和 $\dot e$，在能量函数中加入交叉项：

$$
\boxed{
V_\alpha
=\frac{1}{2}m\dot e^2
+\frac{1}{2}mK_p e^2
+\alpha m e\dot e
},
$$

其中 $\alpha>0$ 是待选择的常数。

令

$$
\rho=
\begin{bmatrix}
e\\
\dot e
\end{bmatrix},
\qquad
H_\alpha=
\begin{bmatrix}
K_p&\alpha\\
\alpha&1
\end{bmatrix}.
$$

则

$$
V_\alpha
=\frac{m}{2}\rho^{\mathrm T}H_\alpha\rho.
$$

当

$$
\boxed{
0<\alpha<\sqrt{K_p}
}
$$

时，

$$
K_p-\alpha^2>0,
$$

所以 $H_\alpha>0$，从而 $V_\alpha$ 正定，并满足

$$
\frac{m}{2}\lambda_{\min}(H_\alpha)\|\rho\|^2
\le V_\alpha
\le
\frac{m}{2}\lambda_{\max}(H_\alpha)\|\rho\|^2.
$$

对 $V_\alpha$ 求导：

$$
\begin{aligned}
\dot V_\alpha
={}&m\dot e\ddot e
+mK_p e\dot e
+\alpha m\left(\dot e^2+e\ddot e\right).
\end{aligned}
$$

代入

$$
\ddot e
=-K_d\dot e-K_p e-\frac{\widetilde D}{m},
$$

得到

$$
\begin{aligned}
\dot V_\alpha
={}&-\alpha mK_p e^2
-m(K_d-\alpha)\dot e^2\\
&-\alpha mK_d e\dot e
-(\dot e+\alpha e)\widetilde D.
\end{aligned}
$$

定义

$$
R_\alpha=
\begin{bmatrix}
\alpha K_p&\alpha K_d/2\\
\alpha K_d/2&K_d-\alpha
\end{bmatrix}.
$$

则

$$
\boxed{
\dot V_\alpha
=-m\rho^{\mathrm T}R_\alpha\rho
-(\dot e+\alpha e)\widetilde D
}.
$$

为了使 $R_\alpha$ 正定，需要满足

$$
\alpha K_p>0
$$

以及

$$
\alpha K_p(K_d-\alpha)
-\frac{\alpha^2K_d^2}{4}>0.
$$

一个便于使用的充分条件为

$$
\boxed{
0<\alpha<
\min\left\{
\sqrt{K_p},
\frac{4K_pK_d}{4K_p+K_d^2}
\right\}
}.
$$

对于当前参数

$$
K_p=30,
\qquad
K_d=9,
$$

可以直接选择

$$
\alpha=1,
$$

此时 $H_\alpha>0$ 且 $R_\alpha>0$。

记

$$
\lambda_R=\lambda_{\min}(R_\alpha)>0.
$$

若扰动力估计误差满足

$$
|\widetilde D|\le\bar D,
$$

则

$$
\begin{aligned}
\dot V_\alpha
&\le
-m\lambda_R\|\rho\|^2
+|\dot e+\alpha e|\bar D\\
&\le
-m\lambda_R\|\rho\|^2
+\sqrt{1+\alpha^2}\,\|\rho\|\bar D.
\end{aligned}
$$

因此，当

$$
\boxed{
\|\rho\|>
\frac{\sqrt{1+\alpha^2}}
{m\lambda_R}\bar D
}
$$

时，有

$$
\dot V_\alpha<0.
$$

所以

$$
\boxed{
e,\dot e\in\mathrm{UUB}
}.
$$

该结论与8.4节的状态空间证明一致，但本节完全使用 $e$、$\dot e$ 和 $\ddot e$ 展开，更直观地显示了质量、PD增益和剩余扰动力误差对最终有界区域的影响。

---

## 9. RBF在线更新

### 9.1 总扰动力重构

由真实动力学

$$
m\ddot x=u+D
$$

可以使用加速度测量重构总扰动力：

$$
\boxed{
D_m=ma_m-u
}.
$$

其中 $a_m$ 为加速度测量值。

程序对重构结果进行一阶低通滤波：

$$
D_{f,k+1}
=D_{f,k}
+\alpha_f(D_{m,k}-D_{f,k}),
$$

其中

$$
\alpha_f
=\frac{\Delta t}{\tau_f+\Delta t}.
$$

### 9.2 TCN剩余残差

在第 $k$ 个控制周期开始时，使用上一周期已经得到的信息计算

$$
\boxed{
D_{r,m,k-1}
=D_{f,k-1}-\hat D_{T,k-1}
}.
$$

RBF估计误差为

$$
\boxed{
e_{R,k-1}
=D_{r,m,k-1}-\hat D_{R,k-1}
}.
$$

使用上一周期数据可以避免当前控制力与当前扰动重构形成代数环。

### 9.3 权值更新

RBF采用归一化在线更新：

$$
\boxed{
\hat W_k^-
=\hat W_{k-1}
+T_s\left[
\eta
\frac{\Phi_{k-1}e_{R,k-1}}
{1+\Phi_{k-1}^{\mathrm T}\Phi_{k-1}}
-\sigma\hat W_{k-1}
\right]
}.
$$

随后执行权值投影：

$$
\boxed{
\hat W_k
=\operatorname{Proj}_{[-W_{\max},W_{\max}]}
(\hat W_k^-)
}.
$$

因此每个权值都满足

$$
|\hat W_j|\le W_{\max}.
$$

权值泄漏、归一化分母和投影共同限制在线学习过程，避免权值持续增大。当前完美传感器仿真保留这些RBF内部保护，但不限制TCN输出、RBF输出或总扰动力估计的幅值和变化率。

稳定性推导把“估计误差有界”作为理论条件；它不是由代码中的输出饱和器强制保证。固定验证库另外检查所有信号是否有限。当真实摩擦、风力和估计输出在所考察工况内有界时，

$$
\widetilde D=D-\hat D
$$

有界，从而满足第8节的稳定性条件。

---

## 10. 训练阶段与实际使用阶段

### 10.1 训练阶段

为了提高模型泛化能力，可以在不同episode中随机设置

$$
m_i,\qquad b_i,\qquad F_{w,i}.
$$

对于第 $i$ 个episode，动力学为

$$
m_i\ddot x_i=u_i-b_i\dot x_i+F_{w,i}.
$$

如果TCN直接学习总扰动力，则训练标签应为

$$
\boxed{
D_{\mathrm{label},i}
=m_i\ddot x_i-u_i
=-b_i\dot x_i+F_{w,i}
}.
$$

每个训练样本的输入为

$$
z_{i,k}=[e_{i,k},\ v_{i,k},\ m_i a_{i,k-1},\ u_{i,k-1}]^T,
$$

与在线输入一致。训练控制力是实际质量下的直接PD力 $u_i=m_i(K_pe_i-K_dv_i)$，不使用名义质量或名义控制力。

训练时改变 $m_i$，目的是让不同质量下的状态响应都进入数据集，并不表示实际使用时不知道质量。

### 10.2 实际使用阶段

实际控制时，当前箱体的质量为确定值 $m$。固定位置推箱子控制器直接使用该质量计算控制力：

$$
u=m[K_p(x_d-x)-K_dv]-\hat D_T-\hat D_R.
$$

此时不存在标称质量与实际质量之间的失配项。

---

## 11. 输入输出单位

本项目只实现扰动力形式，不实现扰动加速度形式：TCN标签、TCN输出、RBF输出、$D$、$\hat D$ 和控制输入 $u$ 的单位全部为 $\mathrm N$。第三维输入 $m a_{k-1}$ 是惯性力，单位也是 $\mathrm N$。因此代码中不存在将网络输出再乘质量的步骤。

---

## 12. 四种控制方法

四种方法对固定位置参考统一写为

$$
\boxed{
u=m(K_p e-K_dv)-\hat D
}.
$$

### 12.1 PD

$$
\hat D=0,
$$

所以

$$
u=m(K_p e-K_dv).
$$

### 12.2 RBF+PD

$$
\hat D=\hat D_R.
$$

RBF在线估计完整总扰动力。

### 12.3 TCN+PD

$$
\hat D=\hat D_T.
$$

只使用TCN先验估计。

### 12.4 TCN+RBF+PD

$$
\hat D=\hat D_T+\hat D_R,
$$

其中

$$
\hat D_R\approx D-\hat D_T.
$$

RBF只修正TCN剩余残差，不重复补偿TCN已经估计出的部分。

---

## 13. 稳定性结论

在以下条件下：

1. 当前箱体质量 $m>0$ 已知；
2. $K_p>0$、$K_d>0$；
3. 风力和摩擦力有界；
4. 在所考察工况内，总扰动力估计误差 $\widetilde D$ 有界；

闭环误差方程

$$
m\ddot e+mK_d\dot e+mK_p e=-\widetilde D
$$

满足：

1. 当 $\widetilde D=0$ 时，$e$ 和 $\dot e$ 渐近收敛到零；
2. 当 $|\widetilde D|\le\bar D$ 时，$e$ 和 $\dot e$ 一致最终有界；
3. TCN和RBF估计越准确，最终误差区域越小。

本项目固定位置参考下的最终控制律为

$$
\boxed{
u=mK_p(x_d-x)-mK_dv
-\hat D_{TCN}-\hat D_{RBF}.
}
$$

其中

$$
\boxed{
\hat D_{RBF}
\approx
(-bv+F_w)-\hat D_{TCN}
}.
$$

本文中的质量 $m$ 是实际控制时已经确定的物理参数；训练阶段改变质量只是为了增加数据覆盖范围，不再将质量偏差当作需要TCN或RBF估计的扰动。代码中没有控制力或扰动估计输出限幅，只有RBF内部权重投影。
