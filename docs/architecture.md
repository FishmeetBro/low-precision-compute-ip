# Architecture and tradeoffs

## Repository-level framework

The repository contains two independent RTL top levels: `mma` is the INT4 matrix multiplication and pooling engine; `fpu` is the FP8/FP16 arithmetic unit. The common Python runner orchestrates their separate compilations, scoreboards and numerical reference checks. There is no shared hardware controller, interconnect or tensor execution interface between the two blocks.

The matrix engine supplies a fixed-size load/compute/pool/write transaction. The FPU supplies format-selectable, pipelined scalar or packed-lane arithmetic. Each block is a separately inspectable compute IP baseline rather than an integrated mixed-precision matrix processor.

## INT4 engine contract

For unsigned operands in [0, 15], the engine computes

```text
C[r,c] = sum(k=0..7) A[r,k] * B[k,c]
P[u,v] = floor((C[2u,2v] + C[2u,2v+1]
              + C[2u+1,2v] + C[2u+1,2v+1]) / 4)
```

This is fixed-size unsigned integer arithmetic. It has no signed quantization, scale/zero-point processing, requantization, activation function or programmable tensor shape.

## Storage and addressing

| Region | Size | Mapping |
| --- | --- | --- |
| A input bank | 16 × 16 bits | Word address `2*r + floor(k/4)`, nibble `k mod 4` |
| B input bank | 16 × 16 bits | Word address `2*k + floor(c/4)`, nibble `c mod 4` |
| P result buffer | 16 × 11 bits | Row-major 4 × 4 pooled outputs |
| External testbench SPM | 256 × 16 bits | Shared test fixture, outside the DUT |

Four successive input elements occupy one word, with the first in bits [3:0]. The sequence 1, 2, 3, 4 packs as `0x4321`. A occupies 16 words beginning at `rd_addr_base`, B occupies the next 16, and P occupies 16 words beginning at `wr_addr_base`. Addresses wrap modulo 256. Both bases are latched at launch.

All inputs are loaded before any output is written, permitting overlap of the input and output address ranges for a job. Reset clears RAM read registers and aborts the job; it does not erase RAM arrays or undo external writes that were already acknowledged.

The maximum 4-bit product is 225, requiring 8 bits. An eight-term dot product is at most 1,800, requiring 11 bits. Four such values sum to at most 7,200, requiring 13 bits. Right shifting the final pool sum by two implements the documented floor operation without premature truncation.

## Schedule and protocol

```mermaid
stateDiagram-v2
    [*] --> IDLE
    IDLE --> LOAD: rising kick_start sampled
    LOAD --> READ_AB: 32 reads accepted
    READ_AB --> MAC: registered operands available
    MAC --> READ_AB: more terms or pool regions
    MAC --> WRITE_P: final pooled result buffered
    WRITE_P --> DONE: 16 writes accepted
    DONE --> IDLE: one complete cycle
```

`rd_req && rd_ack` and `wr_req && wr_ack` identify transfers at rising clock edges. An unacknowledged request retains its address and, for writes, its data. Busy starts are ignored. A held-high start does not create a queued job; a new rising start must be accepted while idle. Reset immediately deasserts requests and completion.

The `spm` interface uses a bidirectional bus and registered reads. This preserves the course interface. Mapping internal tri-state behavior and read registers to an ASIC SRAM macro or FPGA memory primitive requires a separate implementation check; portable inference is not established by simulation.

## Cycle and traffic accounting

There are `8*8*8 = 512` useful MAC terms. Each term uses a READ_AB edge and a MAC edge, so computation takes `2*512 = 1,024` cycles. This is a MAC schedule, not a parallel array.

| Component | Baseline adapter cycles |
| --- | ---: |
| 32 external registered-RAM reads at two cycles/read | 64 |
| 512 terms at two cycles/term | 1,024 |
| 16 accepted output writes | 16 |
| Start sampling edge to final write-ack edge | 1,104 |

The baseline adapter has no *added* stalls but still needs two cycles for each external read. A programmed-delay fixture takes 1,202 cycles over the same measurement interval. Completion is asserted for the following cycle. The testbench checks its timing explicitly.

Derived useful rates are `512/1104 = 0.4638 MAC/cycle` for the baseline fixture and `512/1202 = 0.4260 MAC/cycle` for the programmed-delay fixture. The compute phase alone runs at 0.5 MAC/cycle. These are simulation-derived rates, with no frequency assumption.

External payload is `32*2 + 16*2 = 96 bytes/job`. The corresponding payload intensity is `512/96 = 5.333 MAC/byte`. This denominator includes input and output payload words; it excludes bus control, local memory activity and physical transfer overhead. It is not a DRAM bandwidth measurement.

The full C matrix would contain 64 × 11 = 704 bits of values. The current schedule avoids materializing those values as a full matrix, retaining a running dot product and pool sum instead. The P buffer holds 176 bits. No measured SRAM area reduction is inferred from these logical bit counts.

The main bottleneck is the alternating local read/MAC schedule: computation occupies 1,024/1,104 = 92.75% of the baseline interval. Accelerating the current external loading alone therefore has limited benefit for this fixture. Pipelining operand delivery, exploiting pooling algebra, and parallel MAC lanes are distinct experiments with different storage costs.

![Actual MAC transitions from the course regression](assets/mma-mac-waveform.png)

## FP8 / FP16 arithmetic

The FPU has two lanes in FP8 mode and one active lane in binary16 mode. Lane 0 reuses arithmetic across the formats; lane 1 receives zero operands in binary16 mode. The four registers stages are decode, exact arithmetic, normalize/round/pack, and output. Edge N to edge N+3 is the precise latency convention. There is no output-ready handshake; the downstream consumer must accept every valid result.

Both input formats map to a 40-bit magnitude in units of 2^-24. Products and scaled sums occupy an 80-bit magnitude in units of 2^-48. Rounding happens once during encoding. A parameterized encoder implements format-specific precision, gradual underflow and nearest-even rounding.

| Behavior | FP8 E4M3 mode | Binary16 mode |
| --- | --- | --- |
| Packed operations/cycle | 2 | 1 |
| Maximum finite magnitude | 448 | 65,504 |
| Finite overflow | Signed finite saturation | Signed infinity after rounding |
| Canonical NaN | `7F` | `7E00` |
| Infinity inputs | No infinity encoding | Supported |
| Exception status | None | None |

Shared logic is visible structurally, but synthesis is required to determine resource sharing, area and critical paths. The common-grid implementation carries far more bits than the original significands. A compact significand/exponent architecture and mapped synthesis are appropriate next comparisons. Separate addition and multiplication are supported; this design is not a fused MAC.
