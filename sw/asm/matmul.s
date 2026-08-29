# matmul - 4x4 integer matrix multiply. Arithmetic + load/store heavy,
# exercises MUL in the inner loop.
    li   sp, 0xFF0
    li   s0, 0x800          # A
    li   s1, 0x840          # B
    li   s2, 0x880          # C
    li   s3, 4              # N

    li   t0, 0
initA:
    slli t1, t0, 2
    add  t2, s0, t1
    addi t3, t0, 1
    sw   t3, 0(t2)
    add  t2, s1, t1
    addi t3, t0, 2
    sw   t3, 0(t2)
    addi t0, t0, 1
    li   t4, 16
    blt  t0, t4, initA

    li   a0, 0              # i
row:
    li   a1, 0              # j
col:
    li   a2, 0              # k
    li   a3, 0              # acc
dot:
    slli t0, a0, 2
    add  t0, t0, a2
    slli t0, t0, 2
    add  t0, s0, t0
    lw   t1, 0(t0)          # A[i][k]
    slli t2, a2, 2
    add  t2, t2, a1
    slli t2, t2, 2
    add  t2, s1, t2
    lw   t3, 0(t2)          # B[k][j]
    mul  t4, t1, t3
    add  a3, a3, t4
    addi a2, a2, 1
    blt  a2, s3, dot
    slli t0, a0, 2
    add  t0, t0, a1
    slli t0, t0, 2
    add  t0, s2, t0
    sw   a3, 0(t0)
    addi a1, a1, 1
    blt  a1, s3, col
    addi a0, a0, 1
    blt  a0, s3, row
    lw   a4, 0(s2)
    halt
