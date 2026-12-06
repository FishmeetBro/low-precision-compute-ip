"""Cross-check the directed DUT output with an independent Python model."""
from pathlib import Path
import re


def multiply_and_pool(a, b):
    columns = list(zip(*b))
    product = [
        [sum(x * y for x, y in zip(row, col)) for col in columns]
        for row in a
    ]
    return [
        [
            sum(sum(row[c:c+2]) for row in product[r:r+2]) // 4
            for c in range(0, 8, 2)
        ]
        for r in range(0, 8, 2)
    ]


def main():
    a = [[(5*(8*r+c) + 3*r + 1) % 16 for c in range(8)] for r in range(8)]
    b = [[(7*(8*r+c) + 4*r + 2) % 16 for c in range(8)] for r in range(8)]
    a[0][:4] = [1, 2, 3, 4]
    expected = multiply_and_pool(a, b)
    reported = Path(__file__).with_name("mma_test.log").read_text(encoding="utf-8-sig")
    actual = [(int(i), int(p)) for i, p in re.findall(r"ASYM P\[(\d+)\]=(\d+)", reported)]
    assert actual == list(enumerate(p for row in expected for p in row)), actual
    assert multiply_and_pool([[15]*8 for _ in range(8)], [[15]*8 for _ in range(8)]) == [[1800]*4]*4
    single_a = [[0]*8 for _ in range(8)]
    single_b = [[0]*8 for _ in range(8)]
    single_a[0][0], single_b[0][0] = 1, 7
    assert multiply_and_pool(single_a, single_b) == [[1, 0, 0, 0]] + [[0]*4]*3
    print("PASS Python cross-check of all 16 directed RTL writes; hand checks 1800 and 7//4=1.")


if __name__ == "__main__":
    main()
