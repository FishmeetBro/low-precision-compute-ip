# Verification and reproduction

## Local evidence

[latest-run.json](evidence/latest-run.json) records the full successful run, tool versions, tested source hashes and derived MMA metrics. The adjacent simulator logs preserve the actual completion markers. The run timestamp is UTC. Results apply to the recorded source versions and simulator, and should be regenerated after source changes.

```sh
python scripts/run_regression.py --record --vcd
```

`--record` requires the full all-suite regression and updates the small evidence files only after all checks pass. Large vectors, simulation executables and VCDs remain ignored under `build/`. A failed run exits nonzero and does not produce a new successful summary. An older committed evidence file remains historical evidence, so compare its hashes when reviewing changes.

## FPU oracle and coverage

The FP8 reference uses Python `Fraction` to compute the exact value, then searches the ordered representable values and resolves rounding ties by even encoding. This approach is separate from the RTL normalization algorithm. A software model of the integer arithmetic is also checked against that reference before vector generation; it does not replace RTL simulation.

The FP8 suite exhausts both operations for all 256 × 256 byte pairs. The upper lane uses a bijective transformation of the lower-lane inputs, so every upper-lane pair is also visited while the lanes usually differ. Packed-lane combinations are not exhaustively enumerated across all four operand bytes.

Binary16 references decode Python's IEEE half format, compute in binary64 and round once back to binary16. Finite binary16 sums require at most 41 significant bits on the common grid and products at most 22; these operations fit within binary64 precision. Invalid results and overflow follow the documented canonicalization rules.

| Suite | Main transactions | Scope |
| --- | ---: | --- |
| Directed | 25 | Both formats, boundary behavior, exact valid timing, reset flush |
| FP8 exhaustive | 131,072 | Both operations and all input byte pairs in both lanes; 262,144 lane comparisons |
| Binary16 encoding sweep | 524,288 | Every encoding versus four fixed partners, both operations |
| Binary16 edge cross-product | 1,800 | 30 boundary encodings paired with each other, both operations |
| Binary16 random | 100,000 | Fixed Python seed 5726 |
| Mixed-format | 10,000 | Alternating formats with independent operation changes |

The last four groups total 636,088 main reference transactions. The dual-format bench also performs reset cancellation and one FP8 recovery transaction. Bubbles are inserted and the scoreboards compare exact `valid_out` alignment. This is broad simulation coverage; it is not formal verification or an exhaustive binary16 pair proof. Simulator-specific seeded random behavior in the HDL bench may differ between tools.

## MMA checks

The HDL scoreboard builds a full 8 × 8 software-style product before applying pooling, independently of the DUT's pool-region traversal. It checks all 16 outputs for each of 36 completed jobs: four directed jobs and 32 seeded random jobs, for 576 matched output words.

Directed inputs include all zeros, all maximum values, asymmetric matrices that expose transpose/layout errors, and a fractional pool sum of seven that must produce one. The Python model independently checks the 16 asymmetric RTL writes plus maximum and fractional model fixtures. It does not independently check the 32 random HDL jobs.

Protocol monitors check read/write ordering and counts, stable pending requests, one-cycle completion, no simultaneous read/write request, launch-time base capture, ignored busy starts, wraparound/overlapping address regions, and readback from the actual external SPM. Two additional jobs are interrupted by reset: one during a pending read, one during a pending write after accepted writes. The latter verifies that acknowledged writes remain stored. A standalone non-default-width RAM fixture checks parameterization, disabled accesses, bus release and memory retention across reset.

## Tool and implementation limits

The locally supplied simulator is an older Windows Icarus build. It emits port-declaration warnings for the original FPU and MMA modules under `-Wall`; the original declarations are preserved. Warnings are not equivalent to a clean lint result.

GitHub Actions installs Icarus on Ubuntu and runs the same Python entry point. The [first hosted full regression](https://github.com/FishmeetBro/low-precision-compute-ip/actions/runs/47601650000) passed on Ubuntu 24.04 with Icarus Verilog 12.0; [the CI evidence record](evidence/github-actions.json) identifies its tested commit and job. School EDA compatibility, lint, CDC/RDC review, formal verification, synthesis, SRAM macro mapping and STA remain future work. The testbench's 10 ns clock stimulus does not demonstrate a 100 MHz implementation.
