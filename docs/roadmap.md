# Architecture experiments to earn the next claims

The following items are proposals. They are not implemented RTL features or measured improvements. Preserve the current baseline as the reference for each experiment, and compare the same input/output semantics and memory adapter.

## 1. Exploit the pooling algebra

For each output pool location, the existing four dot products can be regrouped:

```text
S[u,v] = sum(k=0..7) (A[2u,k] + A[2u+1,k])
                       * (B[k,2v] + B[k,2v+1])
P[u,v] = floor(S[u,v] / 4)
```

S is the **unrounded pool sum**. The equality follows by expanding the two factors into the same four products used by the baseline. It holds for this exact integer pipeline because no intermediate saturation, activation or rounding intervenes.

There are 16 pools and eight reduction terms per pool: **128 multiplications instead of 512**. Each pre-added operand lies in [0, 30], requiring 5 bits. Products need 10 bits and the final eight-term pool sum still needs 13 bits. Pre-additions and extra operand access must also be scheduled.

This is a 75% reduction in the mathematical number of multiplies for the stated kernel. It is not a 75% area, energy or latency improvement. A 5 × 5 multiplier, pre-addition cost and bank bandwidth can change the outcome. Reading four original matrix elements per reduction step may require buffering or extra cycles. A variant that materializes pre-added matrices incurs its own preprocessing/storage cost.

Acceptance evidence:

- Match all baseline outputs, including 7/4 truncation, maximum values, stalls and reset aborts; extend random reference comparisons.
- Record multiplier widths, operation counts, buffer bits, memory access schedule and cycles per phase.
- Compare at least two implementations under the same mapped synthesis flow: the current 4 × 4 serial engine and the pre-add/5 × 5 engine.
- Publish measured cycles and mapped results separately from the algebraic operation count.

This experiment offers a focused architecture story: transform the operator, then quantify the arithmetic/storage/scheduling tradeoff. It does not require claiming a general-purpose NPU.

## 2. Pipeline operand delivery

Keep the original arithmetic semantics and overlap registered operand delivery with MAC consumption. The current compute phase completes one term every two cycles. A candidate pipeline should aim to accept one operand pair per cycle after fill, with correct k/row/column metadata and pool boundaries.

The ideal term schedule would need 512 issue cycles rather than 1,024, plus actual fill/drain and boundary overhead. Determine the real cycle count in RTL. Check RAW hazards, bank timing, final-term handling and resets with in-flight metadata; a state deletion alone does not demonstrate a correct pipeline.

## 3. Scale compute only with a bandwidth model

Evaluate two and four MAC lanes or a small array. For each choice, specify which A/B elements broadcast, where partial sums stay, how many words each bank must supply, and the bank-conflict behavior. Compare area/cycle/traffic results rather than counting MAC instances alone.

For larger matrices, introduce a parameterized Python schedule model with M/N/K, tile sizes, bank ports, SRAM capacity and external transfer rates. Correlate the baseline model to actual RTL cycle counters before using it to project unimplemented configurations. Double buffering and overlapping load/compute become meaningful when the workload has multiple tiles; the current single 8 × 8 job alone cannot establish that benefit.

## 4. Establish implementation evidence

Use lint plus a documented synthesis flow, record tool versions and distinguish generic cell counts from technology-mapped area. Bind a supported SRAM macro or verified memory primitive, constrain the clock, and report critical paths, timing slack and mapped resources. Any power estimate must state switching activity and its limitations.

For the FPU, compare the current common-grid structure with a compact significand/exponent datapath. Keep the same rounding and exceptional-value tests. The measured question is whether any sharing benefit offsets the much wider arithmetic.

## 5. Relate the kernel to an AI workload

Introduce signed INT4/INT8 arithmetic, explicit scale/zero-point and requantization behavior only with a documented numerical contract. Map a small real layer, verify software/RTL outputs, and quantify accuracy impact separately from kernel speed. The current unsigned fixed-size matrix test does not establish model inference accuracy or throughput.

## References for design study

[NVDLA's architecture specification](https://nvdla.org/hw/v1/hwarch.html) describes configurable inference blocks and fused pipelines that avoid intermediate memory round trips. It provides a useful comparison for the meaning of operator fusion.

[Berkeley Gemmini](https://github.com/ucb-bar/gemmini) is a broader full-system DNN architecture exploration platform. Use its documentation to study array, memory and system interactions; no Gemmini or NVDLA RTL is included in this repository.
