.text
.global _start
_start:
    li.w $t0, 64          /* write syscall */
    li.w $a0, 1
    la.local $a1, msg
    li.w $a2, 20
    syscall 0
loop:
    b loop
msg:
    .ascii "MINI_STATIC_INIT_OK\n"
