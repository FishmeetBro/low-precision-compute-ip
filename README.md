# AI Accelerator RTL Lab

[![RTL regression](https://github.com/FishmeetBro/ai-accelerator-rtl-lab/actions/workflows/regression.yml/badge.svg?branch=main)](https://github.com/FishmeetBro/ai-accelerator-rtl-lab/actions/workflows/regression.yml)

**An unsigned INT4 matrix multiplication and average-pooling engine, with a separate FP8/FP16 arithmetic study.**

[中文介绍](README.zh-CN.md) · [Architecture](docs/architecture.md) · [Verification](docs/verification.md) · [Evidence](docs/evidence/latest-run.json) · [Contributing](CONTRIBUTING.md) · [MIT license](LICENSE)

This course-derived portfolio studies two building blocks relevant to AI accelerators: buffered integer compute with fused pooling, and pipelined arithmetic with selectable floating-point precision. The two blocks are tested independently; the FPU is not connected to the matrix engine.

The current implementation is an educational RTL baseline. Its results establish functional behavior and simulation cycle counts. Technology-mapped area, timing, power and application-level inference performance have not been measured.

## Main project: INT4 matrix multiplication with fused pooling

![INT4 matrix engine architecture](docs/assets/mma-architecture.png)

The engine loads two row-major 8 × 8 unsigned INT4 matrices, computes their product, and writes a 4 × 4 result obtained by truncating the average of each nonoverlapping 2 × 2 region. A single shared MAC processes the dot products. Two 16-word × 16-bit input banks buffer A and B; a 16-word × 11-bit result buffer holds the pooled outputs.

Pooling is performed as each group of four dot products completes. The full 8 × 8 intermediate C matrix is not stored or transferred to system memory.

| Property | Current baseline |
| --- | --- |
| Numeric contract | Unsigned INT4 operands; 11-bit dot products; 13-bit pool sum; floor division by 4 |
| Work per job | 512 scalar MAC terms, analytically counted |
| Compute schedule | 1,024 cycles: registered RAM read then MAC for each term |
| System payload | 32 input words + 16 output words on a 16-bit bus = 96 bytes/job |
| Observed start-to-final-write interval | 1,104 cycles with the baseline RAM adapter; 1,202 with programmed waits |
| Regression | 36 completed jobs, 576 matched output words, two reset-aborted jobs |

The 1,104-cycle baseline includes two cycles per external RAM read even with no added wait states. These are simulated cycles, not a measured clock frequency. [Read the metric definitions](docs/architecture.md#cycle-and-traffic-accounting).

Design decisions worth examining include explicit A/B bank addressing, four-nibble word packing, req/ack stability during stalls, launch-time base capture, reset cancellation, and pooling without intermediate C storage.

## Companion study: FP8/FP16 FPU

![Floating-point pipeline architecture](docs/assets/fpu-architecture.png)

The FPU accepts either two packed E4M3 FP8 operations or one binary16 operation per cycle. Addition and multiplication share a format-dependent lane-0 datapath and rounding encoder. Four registered stages carry data and control together: a transaction sampled at edge N appears after edge N+3. Format and operation can change on consecutive transactions.

Both formats support round-to-nearest, ties-to-even and subnormals. FP8 uses finite saturation at ±448 and canonical NaN; binary16 supports infinities and canonical NaN. The design has no exception status flags, fused multiply-add or backpressure interface.

The common exact integer representation uses 40-bit decoded magnitudes and an 80-bit intermediate. It makes numerical behavior straightforward to verify, while creating an explicit area/timing question for future synthesis. Structural sharing has not been shown to reduce mapped area.

## Reproduce

Requirements: Python 3.9+ and Icarus Verilog (`iverilog` and `vvp` on PATH). Python verification uses only the standard library.

On Ubuntu, install the tools and clone the source:

```sh
sudo apt-get update
sudo apt-get install -y iverilog python3
git clone https://github.com/FishmeetBro/ai-accelerator-rtl-lab.git
cd ai-accelerator-rtl-lab
```

```sh
python scripts/run_regression.py --quick
python scripts/run_regression.py
python scripts/analyze_mma.py
```

On Linux, `python3` may be used. On Windows, use `--iverilog PATH --vvp PATH` if the tools are not on PATH. Older Windows Icarus distributions need their **tool directory** in an ASCII path without parentheses; the runner stages source files under relative names to accommodate Unicode workspace paths.

The quick run includes the directed FPU test and the full MMA regression. The full run also generates all FP8 vectors and the 636,088-transaction dual-format suite. Generated vectors, executables and waveforms stay under ignored `build/` directories. `--vcd` records the MMA waveform; the FPU directed bench records its waveform automatically.

| Check | Scope |
| --- | --- |
| FPU directed | 25 checked transactions, timing and reset flush |
| FP8 exhaustive | All 256 × 256 input byte pairs for add and multiply in each lane: 131,072 packed transactions, 262,144 lane comparisons |
| Dual format | 524,288 binary16 encoding/partner sweeps; 1,800 edge cases; 100,000 seeded binary16 random cases; 10,000 alternating-format cases |
| MMA RTL | Four directed and 32 seeded random jobs, stalled transfers, RAM behavior, reset aborts, busy starts and output readback |
| MMA Python | Independent comparison of the 16 asymmetric RTL writes and maximum/fractional fixtures |

The binary16 suite does not exhaust all 2^32 operand pairs. The Python MMA model cross-checks the asymmetric fixture; the HDL scoreboard checks all 576 completed-job outputs. [Verification detail](docs/verification.md).

## Repository map

```text
rtl/             DUT-only Verilog, separated from the course submission benches
tb/              Self-checking directed and vector-driven testbenches
verification/    Original independent Python references and vector generators
scripts/         Portable regression runner and cycle/traffic analysis
docs/            Architecture, verification scope, evidence and next experiments
.github/         Full-regression workflow configuration
```

The full hosted regression passed on Ubuntu 24.04 with Icarus Verilog 12.0. [Recorded successful run](https://github.com/FishmeetBro/ai-accelerator-rtl-lab/actions/runs/47601650000) and [CI evidence](docs/evidence/github-actions.json) are separate from the local Windows run. The badge links to the workflow's current status.

## Origin and license

Derived from ICMS5726 coursework. [Source provenance](docs/evidence/source-manifest.json) records the submission hashes and packaging changes. The RTL logic is preserved; presentation, file layout and regression orchestration were added during portfolio preparation with AI assistance.

Released under the [MIT license](LICENSE). Course handouts, identity-bearing reports, VPN/RDP material and tool binaries are excluded. This is an educational source project; it is not affiliated with or endorsed by a hardware vendor. See [release scope](docs/release.md) and [proposed architecture experiments](docs/roadmap.md).
