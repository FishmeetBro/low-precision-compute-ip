# AI 加速器 RTL 实验项目

[![RTL regression](https://github.com/FishmeetBro/ai-accelerator-rtl-lab/actions/workflows/regression.yml/badge.svg?branch=main)](https://github.com/FishmeetBro/ai-accelerator-rtl-lab/actions/workflows/regression.yml)

[English](README.md) · [架构分析](docs/architecture.md) · [验证说明](docs/verification.md) · [后续架构实验](docs/roadmap.md) · [MIT 许可证](LICENSE)

本项目由课程设计整理而来，包含两个分别验证的计算模块：**INT4 矩阵乘法与平均池化引擎**，以及 **FP8/FP16 双格式浮点运算单元**。当前重点是运算正确性、数据组织和周期分析，尚无技术映射后的面积、时序、功耗或真实模型推理结果。

完整回归已在 GitHub Actions 的 Ubuntu 24.04 / Icarus Verilog 12.0 环境通过，见[实际运行记录](https://github.com/FishmeetBro/ai-accelerator-rtl-lab/actions/runs/47601650000)。首页徽章展示工作流的当前状态。

## 主项目：INT4 矩阵乘法与池化融合

![矩阵计算引擎](docs/assets/mma-architecture.png)

输入为两个 8 × 8 的无符号 INT4 矩阵，输出为矩阵乘积经过 2 × 2 平均池化后的 4 × 4 矩阵。采用一个复用 MAC、两个输入 RAM bank 和独立池化结果缓存，在片内完成池化，不保存完整中间矩阵 C。

| 能力 | 已有实现或证据 |
| --- | --- |
| 数据布局 | 16-bit 输入总线，每字打包四个 INT4；A/B 分 bank 缓存 |
| 精度设计 | 8-bit 乘积、11-bit 点积、13-bit 池化累加；除以 4 向下取整 |
| 协议控制 | req/ack 握手、等待期间信号稳定、启动时锁存基地址、复位中止 |
| 计算周期 | 512 个 MAC 项采用读数/MAC 交替调度，共 1,024 个计算周期 |
| 端到端周期 | 基准 RAM 适配器下 1,104 周期；指定等待模式下 1,202 周期，均止于最后一次写入确认 |
| 验证 | 36 个完成任务、576 个匹配输出；另有两个复位中止任务 |

输入共 64 字节，输出共 32 字节，每任务的外部总线有效载荷为 96 字节。当前是串行单 MAC 基线，计算阶段平均每周期完成 0.5 个 MAC 项。这个瓶颈可以作为后续架构实验的起点。

## 补充项目：FP8 / FP16 浮点运算

支持两路 E4M3 FP8 或一路 binary16 的加法、乘法，采用四级寄存流水，允许逐周期切换格式和操作。两种格式共用 lane 0 的解码、算术和舍入编码逻辑，使用 nearest-even 舍入，覆盖非规格化数、带符号零和特殊值。

- FP8 穷举：131,072 笔双 lane 交易、262,144 次 lane 结果比较。
- 双格式回归：636,088 笔参考交易，覆盖 FP16 编码扫描、边界、固定种子随机和格式交替。
- 另验证 valid 时序、空拍、流水线复位清空与复位后恢复。

公共整数刻度结构使用 40-bit 解码幅值和 80-bit 中间值。它利于精确计算和验证，但位宽较大；共享结构尚无面积改善实测证据。该模块也没有接入 INT4 矩阵引擎。

## 运行

需要 Python 3.9+、Icarus Verilog。Python 部分无第三方依赖。

```sh
git clone https://github.com/FishmeetBro/ai-accelerator-rtl-lab.git
cd ai-accelerator-rtl-lab
```

```sh
python scripts/run_regression.py --quick
python scripts/run_regression.py
python scripts/analyze_mma.py
```

`--quick` 跳过 FPU 穷举和双格式大向量测试，仍运行完整 MMA 回归。生成文件保存在 `build/`。工具不在 PATH 时可传 `--iverilog` 和 `--vvp`。旧版 Windows Icarus 的工具安装目录应使用不含中文、空格和括号的简单路径。

## 当前定位

适合作为 AI 加速器 RTL 与数值验证作品集的基础。面向 NPU 架构岗位，下一步应补充可解释的调度/带宽模型、明确的优化对照和综合数据。[升级计划](docs/roadmap.md)列出了验收条件，也给出了利用池化数学结构减少乘法次数的实验方向。

项目采用 [MIT 许可证](LICENSE)，保留课程设计来源说明。发布内容包含源码、自检验证、架构文档和小型证据日志；课程原题、带个人信息的提交报告、VPN/RDP 配置和工具二进制不在仓库内。使用与贡献说明见 [CONTRIBUTING.md](CONTRIBUTING.md)，成果边界见 [release.md](docs/release.md)。
