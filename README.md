# Low-Precision Compute IP

[![RTL regression](https://github.com/FishmeetBro/low-precision-compute-ip/actions/workflows/regression.yml/badge.svg?branch=main)](https://github.com/FishmeetBro/low-precision-compute-ip/actions/workflows/regression.yml)

**Verilog compute IP for INT4 matrix multiplication with fused pooling and FP8/FP16 floating-point arithmetic.**

[中文介绍](README.zh-CN.md) · [Architecture](docs/architecture.md) · [Verification](docs/verification.md) · [Evidence](docs/evidence/latest-run.json) · [Contributing](CONTRIBUTING.md) · [MIT license](LICENSE)

This repository provides two independently verified RTL compute blocks for low-precision arithmetic: an unsigned INT4 matrix multiplication engine with fused average pooling, and a pipelined FP8/FP16 arithmetic unit. Each block has its own interface, self-checking testbenches and numerical reference checks. The FPU is not connected to the matrix engine.

The current RTL baseline is verified at the functional and cycle level. Technology-mapped area, timing, power and application-level inference performance have not been measured.

## Repository framework and purpose

The matrix engine implements a complete fixed-size operator transaction: load packed operands, buffer A/B, perform matrix multiplication and average pooling, then write back the pooled result. It addresses operand layout, local buffering, bounded-width accumulation and memory handshakes while avoiding storage of the full intermediate product matrix.

The floating-point unit implements a separate arithmetic pipeline for selectable precision. It addresses packing, exact arithmetic, normalization, rounding, special values and control alignment across format changes. It performs addition or multiplication; it does not execute matrix operations.

```mermaid
flowchart TB
    R[Low-Precision Compute IP]
    R --> M[INT4 matrix and pooling engine]
    R --> F[FP8 / FP16 arithmetic unit]
    M --> MV[Arithmetic and memory-protocol checks]
    F --> FV[Exact references and pipeline checks]
    MV --> CI[Shared regression runner and GitHub Actions]
    FV --> CI
```

This diagram describes repository organization. The two compute blocks have independent top-level interfaces and are not connected to each other. Integration into a programmable NPU would additionally require a common execution/control interface, tensor scheduling, shared memory/interconnect, and workload-level validation.

## INT4 matrix multiplication and pooling engine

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

## FP8/FP16 arithmetic unit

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
git clone https://github.com/FishmeetBro/low-precision-compute-ip.git
cd low-precision-compute-ip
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

The full hosted regression passed on Ubuntu 24.04 with Icarus Verilog 12.0. [Recorded successful run](https://github.com/FishmeetBro/low-precision-compute-ip/actions/runs/47601650000) and [CI evidence](docs/evidence/github-actions.json) are separate from the local Windows run. The badge links to the workflow's current status.

## Origin and license

The INT4 matrix/pooling engine originated from **ICMS5726 Project 2**, and the FP8/FP16 arithmetic unit from **ICMS5726 Project 1**. [Source provenance](docs/evidence/source-manifest.json) records the submission hashes and packaging changes. The RTL logic is preserved; presentation, file layout and regression orchestration were added during repository preparation with AI assistance.

Released under the [MIT license](LICENSE). Course handouts, identity-bearing reports, VPN/RDP material and tool binaries are excluded. See [release scope](docs/release.md) and [proposed architecture experiments](docs/roadmap.md).
