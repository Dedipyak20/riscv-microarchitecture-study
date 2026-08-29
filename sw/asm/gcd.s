# gcd - Euclidean GCD by repeated subtraction over 8 pairs.
# Very tight loop, extremely branch-dense, almost no memory traffic.
    li   sp, 0xFF0
    li   s0, 0x800
    li   s1, 8
    li   s2, 0              # accumulator of results

    li   t0, 0
init_p:
    slli t1, t0, 3
    add  t2, s0, t1
    li   t3, 1071
    add  t3, t3, t0
    sw   t3, 0(t2)
    li   t4, 462
    add  t4, t4, t0
    sw   t4, 4(t2)
    addi t0, t0, 1
    blt  t0, s1, init_p

    li   a3, 0              # pair index
pair:
    slli t0, a3, 3
    add  t0, s0, t0
    lw   a0, 0(t0)
    lw   a1, 4(t0)
gcd_loop:
    beq  a0, a1, gcd_done
    blt  a0, a1, a_smaller
    sub  a0, a0, a1
    j    gcd_loop
a_smaller:
    sub  a1, a1, a0
    j    gcd_loop
gcd_done:
    add  s2, s2, a0
    addi a3, a3, 1
    blt  a3, s1, pair
    halt
