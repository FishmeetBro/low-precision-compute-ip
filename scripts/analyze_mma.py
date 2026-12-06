"""Derive architecture metrics from the actual MMA regression cycle counts."""
from pathlib import Path
import json
import re
import sys


def analyze(log):
    jobs = [(int(case), int(cycles)) for case, cycles in re.findall(
        r'PASS case=(\d+) reads=32 writes=16 start_to_last_ack=(\d+) cycles', log)]
    if len(jobs) != 36:
        raise ValueError(f'Expected 36 completed jobs, found {len(jobs)}')
    macs, compute_cycles = 8 * 8 * 8, 2 * 8 * 8 * 8
    input_bytes, output_bytes = 32 * 2, 16 * 2
    groups = []
    for cycles in sorted({cycles for _, cycles in jobs}):
        groups.append({'start_to_last_ack_cycles': cycles,
                       'jobs': sum(c == cycles for _, c in jobs),
                       'useful_macs_per_cycle': macs / cycles,
                       'compute_phase_fraction': compute_cycles / cycles})
    return {'metric_kind': 'RTL simulation cycles plus analytically derived counts; no measured PPA',
            'macs_per_job': macs, 'compute_cycles_per_job': compute_cycles,
            'compute_phase_macs_per_cycle': macs / compute_cycles,
            'external_input_payload_bytes': input_bytes,
            'external_output_payload_bytes': output_bytes,
            'external_payload_intensity_macs_per_byte': macs / (input_bytes + output_bytes),
            'zero_added_wait_adapter_cycle_model': {'read': 64, 'compute': compute_cycles, 'write': 16,
                                                   'total': 64 + compute_cycles + 16},
            'observed_cycle_groups': groups,
            'scope': 'Cycles end at final accepted write; complete is asserted for the following cycle. '
                     'The zero-added-wait adapter still uses two cycles per registered external RAM read.'}


if __name__ == '__main__':
    path = Path(sys.argv[1]) if len(sys.argv) > 1 else Path('build/mma/mma.log')
    print(json.dumps(analyze(path.read_text(encoding='utf-8-sig')), indent=2))
