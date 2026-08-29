# Smoke test: exercises every major RV32I class + MUL.
    li   t0, 100
    li   t1, 7
    mul  t2, t0, t1
    sub  t3, t0, t1
    slt  a0, t1, t0
    li   a1, 42
    sw   a1, 0(x0)
    lw   a2, 0(x0)
    li   a3, -5
    li   t4, 0xFB
    sb   t4, 16(x0)
    lbu  a4, 16(x0)
    li   s1, 0
    li   s2, 5
loop:
    addi s1, s1, 1
    blt  s1, s2, loop
    jal  ra, subr
    j    done
subr:
    addi s3, x0, 99
    ret
done:
    nop
    halt
