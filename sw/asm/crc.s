# crc - CRC-8 (poly 0x07) over 64 bytes. Bitwise + shift dominated,
# byte-granular memory access, inner loop of exactly 8 iterations.
    li   sp, 0xFF0
    li   s0, 0x800          # buffer
    li   s1, 64             # length

    li   t0, 0
init_b:
    add  t2, s0, t0
    andi t3, t0, 0xFF
    xori t3, t3, 0x5A
    sb   t3, 0(t2)
    addi t0, t0, 1
    blt  t0, s1, init_b

    li   a0, 0              # crc
    li   a1, 0              # i
byte_loop:
    add  t0, s0, a1
    lbu  t1, 0(t0)
    xor  a0, a0, t1
    li   a2, 0              # bit counter
bit_loop:
    andi t2, a0, 0x80
    slli a0, a0, 1
    andi a0, a0, 0xFF
    beqz t2, no_xor
    xori a0, a0, 0x07
no_xor:
    addi a2, a2, 1
    li   t3, 8
    blt  a2, t3, bit_loop
    addi a1, a1, 1
    blt  a1, s1, byte_loop
    mv   s2, a0
    halt
