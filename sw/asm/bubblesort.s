# bubblesort - branch-heavy kernel, 16 elements
# Data is built at runtime so the same .hex works on the split-memory
# cores and on the multicycle core's unified memory.
    li   sp, 0xFF0
    li   s0, 0x800          # array base
    li   s1, 16             # N
    li   t0, 0
init:
    sub  t2, s1, t0
    slli t3, t0, 2
    add  t3, s0, t3
    sw   t2, 0(t3)
    addi t0, t0, 1
    blt  t0, s1, init

    li   t0, 0              # i
outer:
    addi t4, s1, -1
    bge  t0, t4, sorted
    li   t1, 0              # j
inner:
    sub  t5, t4, t0
    bge  t1, t5, next_i
    slli t2, t1, 2
    add  t2, s0, t2
    lw   a0, 0(t2)
    lw   a1, 4(t2)
    ble  a0, a1, no_swap
    sw   a1, 0(t2)
    sw   a0, 4(t2)
no_swap:
    addi t1, t1, 1
    j    inner
next_i:
    addi t0, t0, 1
    j    outer
sorted:
    lw   a2, 0(s0)          # a2 should be 1
    lw   a3, 60(s0)         # a3 should be 16
    halt
