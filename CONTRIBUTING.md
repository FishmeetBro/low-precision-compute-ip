# Contributing

Contributions to arithmetic correctness, verification, reproducibility and measured architecture experiments are welcome.

## Run the baseline

Install Python 3.9+ and Icarus Verilog. The Python code uses the standard library only.

```sh
python3 scripts/run_regression.py --quick
python3 scripts/run_regression.py
```

The quick command includes the directed FPU test and the complete MMA regression. For changes to RTL, reference models or testbenches, run the full regression and state the simulator/Python versions in your pull request. Documentation-only changes can be checked by reviewing the rendered Markdown and local links.

Keep generated vectors, compiled simulations and VCDs under ignored `build/`. Do not include local access configurations or coursework handouts. Refresh committed evidence with `--record` when intentionally recording a new full baseline; identify the source and tool changes that explain the update.

## Report a bug

Include the command, tool versions, input format, expected behavior and a minimal reproducer. For a protocol failure, describe the reset and req/ack sequence. For a numerical failure, include the hexadecimal operands, operation, format and expected rounding result. Share only the logs needed to reproduce the problem.

## Propose an architecture change

Preserve the baseline or provide an equivalent way to compare it. State the arithmetic contract, operand widths, memory ports, buffering, scheduling assumptions and comparison workload. Demonstrate correctness before reporting performance. Label simulated cycles, analytical estimates, generic synthesis counts and technology-mapped results separately.

The experiments in [the roadmap](docs/roadmap.md) are starting points. No optimization is considered implemented merely because its mathematical operation count is lower.

By submitting a contribution, you agree that your contribution is provided under this project's [MIT license](LICENSE). Preserve attribution for any reused code and confirm its license is compatible before including it.
