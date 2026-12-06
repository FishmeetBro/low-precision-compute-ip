"""Independent exact reference and exhaustive vector generator. Python stdlib only.

The reference selects the nearest representable number by binary search;
it does not duplicate the RTL's normalization / rounding algorithm.
"""
from bisect import bisect_left
from fractions import Fraction
from pathlib import Path
import json

ROOT = Path(__file__).resolve().parent


def decode(code):
    exponent, mantissa = (code >> 3) & 15, code & 7
    if exponent == 15 and mantissa == 7:
        return None
    value = (Fraction(mantissa, 512) if exponent == 0 else
             Fraction(8 + mantissa) * Fraction(2) ** (exponent - 10))
    return -value if code & 128 else value


VALUES = [decode(i) for i in range(127)]


def reference(a, b, add):
    x, y = decode(a), decode(b)
    if x is None or y is None:
        return 0x7f
    value = x + y if add else x * y
    if value == 0:
        negative = bool(a & b & 128) if add else bool((a ^ b) & 128)
    else:
        negative = value < 0
    value = abs(value)
    pos = bisect_left(VALUES, value)
    if pos >= len(VALUES):
        code = 126
    elif pos == 0:
        code = 0
    else:
        low, high = value - VALUES[pos - 1], VALUES[pos] - value
        code = pos - 1 if low < high or (low == high and (pos - 1) % 2 == 0) else pos
    return code | (128 if negative else 0)


def rtl_algorithm_model(a, b, add):
    """Software model of the implemented integer datapath, for cross-checking only."""
    if a & 127 == 127 or b & 127 == 127:
        return 127
    x, y = int(abs(decode(a)) * 512), int(abs(decode(b)) * 512)
    sa, sb = a >> 7, b >> 7
    if not add:
        mag, sign = x * y, sa ^ sb
    elif sa == sb:
        mag, sign = (x + y) << 9, sa
    elif x >= y:
        mag, sign = (x - y) << 9, 0 if x == y else sa
    else:
        mag, sign = (y - x) << 9, sb
    shift = max(9, mag.bit_length() - 4)
    rounded, remainder = divmod(mag, 1 << shift)
    halfway = 1 << (shift - 1)
    rounded += remainder > halfway or (remainder == halfway and rounded % 2 == 1)
    if rounded == 16:
        rounded >>= 1
        shift += 1
    exponent = shift - 8
    if rounded < 8:
        code = rounded
    elif exponent > 15 or exponent == 15 and rounded >= 15:
        code = 126
    else:
        code = exponent * 8 + rounded % 8
    return (sign << 7) | code


def main():
    count = 0
    with (ROOT / 'fp8_vectors.hex').open('w', encoding='ascii') as stream:
        for add in (0, 1):
            for a in range(256):
                for b in range(256):
                    expected = reference(a, b, add)
                    actual = rtl_algorithm_model(a, b, add)
                    assert actual == expected, (a, b, add, actual, expected)
                    # High lane uses different inputs to expose accidental coupling.
                    ah, bh = a ^ 0x80, b ^ 0x55
                    eh = reference(ah, bh, add)
                    assert rtl_algorithm_model(ah, bh, add) == eh
                    stream.write(f'{add:x}{ah:02x}{a:02x}{bh:02x}{b:02x}{eh:02x}{expected:02x}\n')
                    count += 1
    report = {'transactions': count, 'lane_comparisons': count * 2,
              'algorithm_model': 'PASS', 'rtl_simulation': 'not run by this script'}
    (ROOT / 'reference_results.json').write_text(json.dumps(report, indent=2) + '\n')
    print(json.dumps(report))


if __name__ == '__main__':
    main()
