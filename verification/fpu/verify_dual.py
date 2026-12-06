"""Independent binary16 oracle using Python binary64 and IEEE half conversion.
Half addition and multiplication are exact in binary64 before final half rounding.
All finite half inputs are integer multiples of 2^-24 below 2^16 (40 bits);
half products require at most 22 significant bits, within binary64 precision.
"""
from pathlib import Path
import struct, math, random, json
from verify_fp8 import reference as fp8
ROOT=Path(__file__).resolve().parent
def half_value(x):return struct.unpack('>e',struct.pack('>H',x))[0]
def half_reference(a,b,op):
    x,y=half_value(a),half_value(b)
    value=x+y if op else x*y
    if math.isnan(value):return 0x7e00
    try:return struct.unpack('>H',struct.pack('>e',value))[0]
    except OverflowError:return 0xfc00 if value<0 else 0x7c00

def main():
    count=0; rng=random.Random(5726)
    def write(f,a,b,op,fmt):
        nonlocal count
        answer=half_reference(a,b,op) if fmt else fp8(a&255,b&255,op)|(fp8(a>>8,b>>8,op)<<8)
        f.write(f'{fmt*2+op:x}{a:04x}{b:04x}{answer:04x}\n');count+=1
    edges=[0,0x8000,1,2,3,0x3fe,0x3ff,0x400,0x401,0x1000,0x37ff,0x3800,
           0x3bff,0x3c00,0x3c01,0x3c02,0x3fff,0x4000,0x7bfe,0x7bff,0xfbff,
           0xbc00,0x8001,0x83ff,0x8400,0x7c00,0xfc00,0x7c01,0x7e00,0xfe00]
    with (ROOT/'dual_vectors.hex').open('w') as f:
        for a in range(65536):
            for b in [0,0x3c00,0x3800,0x7c00]:
                for op in [0,1]:write(f,a,b,op,1)
        for a in edges:
            for b in edges:
                for op in [0,1]:write(f,a,b,op,1)
        for i in range(100000):write(f,rng.randrange(65536),rng.randrange(65536),rng.randrange(2),1)
        # Consecutive transactions alternate format and operation independently.
        for i in range(10000):write(f,rng.randrange(65536),rng.randrange(65536),(i//2)%2,i%2)
    (ROOT/'dual_count.vh').write_text(f'`define DUAL_COUNT {count}\n')
    report={'transactions':count,'half_sweep':524288,'half_edge_cartesian':1800,
            'half_random':100000,'mixed_format_random':10000,'seed':5726}
    (ROOT/'dual_reference_results.json').write_text(json.dumps(report,indent=2)+'\n')
    print(report)
if __name__=='__main__':main()
