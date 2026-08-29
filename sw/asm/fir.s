# fir - 8-tap FIR filter over 32 samples. Multiply-accumulate dominated.
    li   sp, 0xFF0
    li   s0, 0x800          # samples
    li   s1, 0x900          # coefficients
    li   s2, 0x940          # output
    li   s3, 32             # nsamples
    li   s4, 8              # ntaps

    li   t0, 0
init_s:
    slli t1, t0, 2
    add  t2, s0, t1
    addi t3, t0, 3
    sw   t3, 0(t2)
    addi t0, t0, 1
    blt  t0, s3, init_s

    li   t0, 0
init_c:
    slli t1, t0, 2
    add  t2, s1, t1
    addi t3, t0, 1
    sw   t3, 0(t2)
    addi t0, t0, 1
    blt  t0, s4, init_c

    li   a0, 7              # n starts at ntaps-1
filt:
    li   a1, 0              # k
    li   a2, 0              # acc
tap:
    sub  t0, a0, a1
    slli t0, t0, 2
    add  t0, s0, t0
    lw   t1, 0(t0)
    slli t2, a1, 2
    add  t2, s1, t2
    lw   t3, 0(t2)
    mul  t4, t1, t3
    add  a2, a2, t4
    addi a1, a1, 1
    blt  a1, s4, tap
    slli t0, a0, 2
    add  t0, s2, t0
    sw   a2, 0(t0)
    addi a0, a0, 1
    blt  a0, s3, filt
    halt
