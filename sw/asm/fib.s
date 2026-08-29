# fib - recursive Fibonacci(12). Function calls, stack pressure,
# high branch density. This is the kernel that punishes flushing.
    li   sp, 0xFF0
    li   a0, 12
    jal  ra, fib
    mv   s0, a0             # result -> s0 (fib(12) = 144)
    halt

fib:
    addi sp, sp, -12
    sw   ra, 0(sp)
    sw   s1, 4(sp)
    sw   s2, 8(sp)
    li   t0, 2
    blt  a0, t0, base
    addi s1, a0, -1
    mv   a0, s1
    jal  ra, fib
    mv   s2, a0
    addi a0, s1, -1
    jal  ra, fib
    add  a0, a0, s2
    j    fib_ret
base:
    # a0 already 0 or 1
    nop
fib_ret:
    lw   ra, 0(sp)
    lw   s1, 4(sp)
    lw   s2, 8(sp)
    addi sp, sp, 12
    ret
