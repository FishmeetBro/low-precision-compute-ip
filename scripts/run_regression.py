"""Run the existing self-checking regressions without external Python packages."""
from pathlib import Path
import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
from datetime import datetime, timezone

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'scripts'))
from analyze_mma import analyze


def run(command, cwd, log=None):
    result = subprocess.run([str(x) for x in command], cwd=cwd, text=True,
                            encoding='utf-8', errors='replace',
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                            timeout=600)
    print(result.stdout, end='', flush=True)
    if log:
        log.write_text(result.stdout, encoding='utf-8')
    if result.returncode:
        raise RuntimeError(f'{Path(str(command[0])).name} failed: exit {result.returncode}')
    if re.search(r'(?im)^(?:ERROR|FATAL):', result.stdout):
        raise RuntimeError('Simulator reported an error despite a zero exit status')
    return result.stdout


def version(tool):
    result = subprocess.run([tool, '-V'], text=True, encoding='utf-8',
                            errors='replace', stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, timeout=30)
    return result.stdout.splitlines()[0] if result.stdout else 'unreported'


def main():
    if hasattr(sys.stdout, 'reconfigure'):
        sys.stdout.reconfigure(encoding='utf-8', errors='replace')
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--suite', choices=['all', 'fpu', 'mma'], default='all')
    parser.add_argument('--quick', action='store_true', help='Skip exhaustive and dual FPU vectors')
    parser.add_argument('--iverilog', default=os.environ.get('IVERILOG', 'iverilog'))
    parser.add_argument('--vvp', default=os.environ.get('VVP', 'vvp'))
    parser.add_argument('--vcd', action='store_true', help='Also dump the MMA waveform')
    parser.add_argument('--record', action='store_true', help='Record full successful evidence under docs/evidence')
    args = parser.parse_args()
    if args.record and (args.quick or args.suite != 'all'):
        parser.error('--record requires the full all-suite regression')
    compiler, simulator = shutil.which(args.iverilog), shutil.which(args.vvp)
    if not compiler or not simulator:
        parser.error('Install Icarus Verilog or provide --iverilog and --vvp executable paths')
    build = ROOT / 'build'
    build.mkdir(exist_ok=True)
    summary_path = build / 'summary.json'
    if summary_path.exists():
        summary_path.unlink()
    summary = {'status': 'PASS', 'run_utc': datetime.now(timezone.utc).isoformat(),
               'scope': 'quick' if args.quick else args.suite,
               'tools': {'iverilog': version(compiler), 'vvp': version(simulator),
                         'python': sys.version.split()[0]}, 'checks': {}}
    logs = []

    def simulate(name, top, sources, cwd, expected, plusargs=()):
        # Use relative source/artifact names: older Windows Icarus builds
        # cannot open absolute filenames containing non-ASCII characters.
        staged_sources = []
        for source in sources:
            shutil.copyfile(source, cwd / source.name)
            staged_sources.append(source.name)
        artifact = name + '.vvp'
        print(f'\n[{name}]', flush=True)
        run([compiler, '-g2012', '-Wall', '-s', top, '-o', artifact, *staged_sources], cwd)
        logfile = cwd / (name + '.log')
        output = run([simulator, artifact, *plusargs], cwd, logfile)
        if expected not in output:
            raise RuntimeError(f'Missing expected completion marker: {expected}')
        summary['checks'][name] = expected
        logs.append(logfile)
        return output

    if args.suite in ('all', 'fpu'):
        work = build / 'fpu'
        work.mkdir(exist_ok=True)
        rtl = ROOT / 'rtl/fpu/fpu.v'
        simulate('fpu-directed', 'testbench', [rtl, ROOT / 'tb/fpu/directed_tb.v'], work,
                 'PASS: 25 directed transactions and reset flush')
        if not args.quick:
            for name in ('verify_fp8.py', 'verify_dual.py'):
                shutil.copyfile(ROOT / 'verification/fpu' / name, work / name)
            run([sys.executable, 'verify_fp8.py'], work)
            simulate('fpu-exhaustive', 'exhaustive_tb', [rtl, ROOT / 'tb/fpu/exhaustive_tb.v'], work,
                     'PASS: 131072 transactions, 262144 lane comparisons')
            run([sys.executable, 'verify_dual.py'], work)
            simulate('fpu-dual', 'dual_tb', [rtl, ROOT / 'tb/fpu/dual_tb.v'], work,
                     'PASS: 636088 dual-format reference transactions')

    if args.suite in ('all', 'mma'):
        work = build / 'mma'
        work.mkdir(exist_ok=True)
        output = simulate('mma', 'testbench', [ROOT / 'rtl/mma/mma.v', ROOT / 'tb/mma/mma_tb.v'], work,
                          'PASS all: 36 completed jobs, 576 matched outputs, 2 reset-aborted jobs',
                          ['+vcd'] if args.vcd else [])
        shutil.copyfile(work / 'mma.log', work / 'mma_test.log')
        shutil.copyfile(ROOT / 'verification/mma/verify_reference.py', work / 'verify_reference.py')
        run([sys.executable, 'verify_reference.py'], work)
        summary['checks']['mma-python'] = '16 asymmetric RTL outputs and maximum/fractional hand fixtures matched'
        summary['mma_analysis'] = analyze(output)

    summary['source_sha256'] = {
        str(path.relative_to(ROOT)).replace('\\', '/'): hashlib.sha256(path.read_bytes()).hexdigest()
        for folder in ['rtl', 'tb', 'verification', 'scripts']
        for path in sorted((ROOT / folder).rglob('*'))
        if path.is_file() and path.suffix in ('.v', '.py')
    }
    encoded = json.dumps(summary, indent=2) + '\n'
    summary_path.write_text(encoded, encoding='utf-8')
    if args.record:
        evidence = ROOT / 'docs/evidence'
        evidence.mkdir(exist_ok=True)
        for logfile in logs:
            shutil.copyfile(logfile, evidence / logfile.name)
        (evidence / 'latest-run.json').write_text(encoded, encoding='utf-8')
    print('\nPASS regression. Summary: build/summary.json', flush=True)


if __name__ == '__main__':
    try:
        main()
    except (RuntimeError, subprocess.TimeoutExpired) as exc:
        print(f'FAIL: {exc}', file=sys.stderr)
        sys.exit(1)
