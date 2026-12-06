# Release scope

This source repository provides an INT4 matrix/pooling engine and a separate FP8/FP16 arithmetic unit. The two blocks are independently verified. They are not integrated into a programmable NPU.

## License and provenance

Project source and documentation are provided under the [MIT license](../LICENSE). The owner's public GitHub identity is FishmeetBro. The INT4 matrix/pooling engine originated from ICMS5726 Project 2; the FP8/FP16 arithmetic unit originated from Project 1. Original submission hashes and subsequent packaging changes are recorded in [the source manifest](evidence/source-manifest.json).

Portfolio organization, documentation and regression orchestration were prepared with AI assistance. The source record does not establish that every part was independently authored without assistance. Original course handouts and third-party tool distributions are not included or relicensed by this repository.

## Reproducible claims

- Functional simulation for the source versions and tool versions in `evidence/latest-run.json`.
- FP8 pair coverage, binary16 simulation coverage and MMA arithmetic/protocol checks defined in [verification.md](verification.md).
- Simulated cycle counts for the supplied memory adapter, alongside separately labeled analytical operation and traffic counts.

Technology-mapped area/timing/power, FPGA deployment, actual model inference accuracy, TOPS and power efficiency have not been measured. A systolic array, programmable tiling, AXI interface and processor integration are not implemented. The pooling algebra transformation in the roadmap remains a proposed experiment.

The workflow configuration runs the regression in GitHub Actions. Committed local logs are independent of hosted CI status; use the actual Actions run to establish whether a particular published commit passed there.

## Source-only distribution

Generated vectors, simulation binaries and waveforms belong under ignored `build/`. Local career notes are also ignored. Identity-bearing reports, assignment PDFs, VPN configurations, RDP files, school-server notes and downloaded installers are excluded from the public source tree.
