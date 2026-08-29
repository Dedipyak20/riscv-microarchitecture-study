#!/usr/bin/env python3
"""
Minimal RV32I + MUL assembler.

Produces $readmemh-compatible hex images so the benchmarks can be
built with nothing but Python -- no riscv32-unknown-elf-gcc needed.

Usage:  python3 assemble.py input.s output.hex [--listing]
"""
import sys, re

REGS = {f'x{i}': i for i in range(32)}
REGS.update({
    'zero': 0, 'ra': 1, 'sp': 2, 'gp': 3, 'tp': 4,
    't0': 5, 't1': 6, 't2': 7, 's0': 8, 'fp': 8, 's1': 9,
    'a0': 10, 'a1': 11, 'a2': 12, 'a3': 13, 'a4': 14,
    'a5': 15, 'a6': 16, 'a7': 17,
    's2': 18, 's3': 19, 's4': 20, 's5': 21, 's6': 22,
    's7': 23, 's8': 24, 's9': 25, 's10': 26, 's11': 27,
    't3': 28, 't4': 29, 't5': 30, 't6': 31,
})

R_TYPE = {  # name: (funct7, funct3)
    'add': (0x00, 0x0), 'sub': (0x20, 0x0), 'sll': (0x00, 0x1),
    'slt': (0x00, 0x2), 'sltu': (0x00, 0x3), 'xor': (0x00, 0x4),
    'srl': (0x00, 0x5), 'sra': (0x20, 0x5), 'or': (0x00, 0x6),
    'and': (0x00, 0x7), 'mul': (0x01, 0x0),
}
I_TYPE = {'addi': 0x0, 'slti': 0x2, 'sltiu': 0x3,
          'xori': 0x4, 'ori': 0x6, 'andi': 0x7}
SHIFT_I = {'slli': (0x00, 0x1), 'srli': (0x00, 0x5), 'srai': (0x20, 0x5)}
LOADS = {'lb': 0x0, 'lh': 0x1, 'lw': 0x2, 'lbu': 0x4, 'lhu': 0x5}
STORES = {'sb': 0x0, 'sh': 0x1, 'sw': 0x2}
BRANCHES = {'beq': 0x0, 'bne': 0x1, 'blt': 0x4,
            'bge': 0x5, 'bltu': 0x6, 'bgeu': 0x7}


def reg(tok):
    t = tok.strip().lower()
    if t not in REGS:
        raise ValueError(f'bad register: {tok}')
    return REGS[t]


def imm(tok, labels=None, pc=None, rel=False):
    t = tok.strip()
    if labels is not None and t in labels:
        return labels[t] - pc if rel else labels[t]
    try:
        return int(t, 0)
    except ValueError:
        raise ValueError(f'bad immediate: {tok}')


def sign_fit(v, bits):
    lo, hi = -(1 << (bits - 1)), (1 << (bits - 1)) - 1
    if not (lo <= v <= hi):
        raise ValueError(f'immediate {v} does not fit in {bits} signed bits')
    return v & ((1 << bits) - 1)


def enc_r(f7, rs2, rs1, f3, rd, op):
    return (f7 << 25) | (rs2 << 20) | (rs1 << 15) | (f3 << 12) | (rd << 7) | op


def enc_i(im, rs1, f3, rd, op):
    return ((im & 0xFFF) << 20) | (rs1 << 15) | (f3 << 12) | (rd << 7) | op


def enc_s(im, rs2, rs1, f3, op):
    im &= 0xFFF
    return ((im >> 5) << 25) | (rs2 << 20) | (rs1 << 15) | \
           (f3 << 12) | ((im & 0x1F) << 7) | op


def enc_b(im, rs2, rs1, f3, op):
    im &= 0x1FFF
    b12, b11 = (im >> 12) & 1, (im >> 11) & 1
    b10_5, b4_1 = (im >> 5) & 0x3F, (im >> 1) & 0xF
    return (b12 << 31) | (b10_5 << 25) | (rs2 << 20) | (rs1 << 15) | \
           (f3 << 12) | (b4_1 << 8) | (b11 << 7) | op


def enc_u(im, rd, op):
    return ((im & 0xFFFFF) << 12) | (rd << 7) | op


def enc_j(im, rd, op):
    im &= 0x1FFFFF
    b20, b19_12 = (im >> 20) & 1, (im >> 12) & 0xFF
    b11, b10_1 = (im >> 11) & 1, (im >> 1) & 0x3FF
    return (b20 << 31) | (b10_1 << 21) | (b11 << 20) | \
           (b19_12 << 12) | (rd << 7) | op


MEM_RE = re.compile(r'^\s*(-?\w+|\w+)?\s*\(\s*(\w+)\s*\)\s*$')


def split_ops(rest):
    return [o.strip() for o in rest.split(',')] if rest.strip() else []


def expand(mn, ops):
    """Expand pseudo-instructions into real ones."""
    if mn == 'nop':
        return [('addi', ['x0', 'x0', '0'])]
    if mn == 'halt':
        return [('jal', ['x0', '0'])]
    if mn == 'mv':
        return [('addi', [ops[0], ops[1], '0'])]
    if mn == 'not':
        return [('xori', [ops[0], ops[1], '-1'])]
    if mn == 'neg':
        return [('sub', [ops[0], 'x0', ops[1]])]
    if mn == 'j':
        return [('jal', ['x0', ops[0]])]
    if mn == 'jr':
        return [('jalr', ['x0', ops[0], '0'])]
    if mn == 'ret':
        return [('jalr', ['x0', 'ra', '0'])]
    if mn == 'call':
        return [('jal', ['ra', ops[0]])]
    if mn == 'beqz':
        return [('beq', [ops[0], 'x0', ops[1]])]
    if mn == 'bnez':
        return [('bne', [ops[0], 'x0', ops[1]])]
    if mn == 'blez':
        return [('bge', ['x0', ops[0], ops[1]])]
    if mn == 'bgez':
        return [('bge', [ops[0], 'x0', ops[1]])]
    if mn == 'bltz':
        return [('blt', [ops[0], 'x0', ops[1]])]
    if mn == 'bgtz':
        return [('blt', ['x0', ops[0], ops[1]])]
    if mn == 'bgt':
        return [('blt', [ops[1], ops[0], ops[2]])]
    if mn == 'ble':
        return [('bge', [ops[1], ops[0], ops[2]])]
    if mn == 'bgtu':
        return [('bltu', [ops[1], ops[0], ops[2]])]
    if mn == 'bleu':
        return [('bgeu', [ops[1], ops[0], ops[2]])]
    if mn == 'li':
        v = int(ops[1], 0) & 0xFFFFFFFF
        if -2048 <= (v - (1 << 32) if v >> 31 else v) <= 2047:
            return [('addi', [ops[0], 'x0', ops[1]])]
        hi = (v + 0x800) >> 12 & 0xFFFFF
        lo = v - ((hi << 12) if not (hi >> 19) else (hi << 12) - (1 << 32))
        lo = ((v & 0xFFF) ^ 0x800) - 0x800
        return [('lui', [ops[0], str(hi)]),
                ('addi', [ops[0], ops[0], str(lo)])]
    if mn == 'la':
        return [('__la_hi', [ops[0], ops[1]]), ('__la_lo', [ops[0], ops[1]])]
    return [(mn, ops)]


def parse(src):
    """Pass 1: strip comments, expand pseudos, resolve labels."""
    items, labels, pc = [], {}, 0
    for lineno, raw in enumerate(src.splitlines(), 1):
        line = raw.split('#')[0].split('//')[0].strip()
        while ':' in line:
            lbl, _, line = line.partition(':')
            lbl = lbl.strip()
            if not re.fullmatch(r'[A-Za-z_.][\w.]*', lbl):
                raise ValueError(f'line {lineno}: bad label "{lbl}"')
            labels[lbl] = pc
            line = line.strip()
        if not line:
            continue
        parts = line.split(None, 1)
        mn = parts[0].lower()
        rest = parts[1] if len(parts) > 1 else ''

        if mn in ('.word', '.dword'):
            for tok in split_ops(rest):
                items.append((pc, '.word', [tok], lineno))
                pc += 4
            continue
        if mn == '.org':
            pc = int(rest.strip(), 0)
            continue
        if mn in ('.text', '.data', '.globl', '.global', '.align'):
            continue

        for emn, eops in expand(mn, split_ops(rest)):
            items.append((pc, emn, eops, lineno))
            pc += 4
    return items, labels, pc


def encode(pc, mn, ops, labels, lineno):
    try:
        if mn == '.word':
            return imm(ops[0], labels) & 0xFFFFFFFF
        if mn in R_TYPE:
            f7, f3 = R_TYPE[mn]
            return enc_r(f7, reg(ops[2]), reg(ops[1]), f3, reg(ops[0]), 0x33)
        if mn in I_TYPE:
            v = sign_fit(imm(ops[2], labels), 12)
            return enc_i(v, reg(ops[1]), I_TYPE[mn], reg(ops[0]), 0x13)
        if mn in SHIFT_I:
            f7, f3 = SHIFT_I[mn]
            sh = imm(ops[2], labels) & 0x1F
            return enc_i((f7 << 5) | sh, reg(ops[1]), f3, reg(ops[0]), 0x13)
        if mn in LOADS or mn in STORES:
            m = MEM_RE.match(ops[1])
            if not m:
                raise ValueError(f'bad memory operand: {ops[1]}')
            off = sign_fit(imm(m.group(1) or '0', labels), 12)
            base = reg(m.group(2))
            if mn in LOADS:
                return enc_i(off, base, LOADS[mn], reg(ops[0]), 0x03)
            return enc_s(off, reg(ops[0]), base, STORES[mn], 0x23)
        if mn in BRANCHES:
            off = sign_fit(imm(ops[2], labels, pc, rel=True), 13)
            return enc_b(off, reg(ops[1]), reg(ops[0]), BRANCHES[mn], 0x63)
        if mn == 'jal':
            off = sign_fit(imm(ops[1], labels, pc, rel=True), 21)
            return enc_j(off, reg(ops[0]), 0x6F)
        if mn == 'jalr':
            off = sign_fit(imm(ops[2] if len(ops) > 2 else '0', labels), 12)
            return enc_i(off, reg(ops[1]), 0x0, reg(ops[0]), 0x67)
        if mn == 'lui':
            return enc_u(imm(ops[1], labels) & 0xFFFFF, reg(ops[0]), 0x37)
        if mn == 'auipc':
            return enc_u(imm(ops[1], labels) & 0xFFFFF, reg(ops[0]), 0x17)
        if mn == '__la_hi':
            a = labels[ops[1]]
            return enc_u(((a + 0x800) >> 12) & 0xFFFFF, reg(ops[0]), 0x37)
        if mn == '__la_lo':
            a = labels[ops[1]]
            lo = ((a & 0xFFF) ^ 0x800) - 0x800
            return enc_i(sign_fit(lo, 12), reg(ops[0]), 0x0, reg(ops[0]), 0x13)
        raise ValueError(f'unknown mnemonic: {mn}')
    except ValueError as e:
        raise ValueError(f'line {lineno} ({mn}): {e}')


def assemble(src):
    items, labels, size = parse(src)
    words = []
    for pc, mn, ops, lineno in items:
        words.append((pc, encode(pc, mn, ops, labels, lineno), mn, ops))
    return words, labels, size


def main():
    if len(sys.argv) < 3:
        print(__doc__)
        sys.exit(1)
    src = open(sys.argv[1]).read()
    words, labels, size = assemble(src)

    depth = max((pc >> 2) + 1 for pc, *_ in words) if words else 1
    image = ['00000013'] * depth
    for pc, w, _, _ in words:
        image[pc >> 2] = f'{w:08x}'

    with open(sys.argv[2], 'w') as f:
        f.write('\n'.join(image) + '\n')

    if '--listing' in sys.argv:
        print(f'{"addr":>6}  {"hex":>8}  instruction')
        for pc, w, mn, ops in words:
            print(f'{pc:6d}  {w:08x}  {mn} {", ".join(ops)}')
    print(f'{sys.argv[1]} -> {sys.argv[2]}: '
          f'{len(words)} words, {depth*4} bytes', file=sys.stderr)


if __name__ == '__main__':
    main()
