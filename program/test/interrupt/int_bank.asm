; =====================================================================
;  int_bank.asm : stack banks (ISA.md 2.2, 2026-12-25)
;
;  stack is banked by int-level ker; istack (ex-1) is the other bank. an
;  entry pushes the return PC on the stack of the level it enters (here
;  always kernel), iret pops it from the current stack and then restores
;  int-level (so the bank) at commit.
;  main: kernel stack = 0x3000 (INIT), user bank = USTACK (stexp istack).
;    1. syscall in kernel: pushes on the kernel stack, the user bank is not
;       touched. sysh prints S<gen8> <stack> <mem[stack]> <istack> <tmplv>
;       and irets back to r1.
;    2. r1 prints A<stack> <istack> (kernel stack back at 0x3000), pushes
;       the user address on the kernel stack and irets to user (tmplv 0).
;    3. user: gen[8] = its stack (USTACK), push (user stack USTACK-4),
;       syscall -> sysh (R = r2), iret back to user.
;    4. user: gen[8] = its stack (USTACK-4: kept while in kernel), syscall
;       'w' -> sysh goes to fin, which prints E<stack> <istack>.
;  user code makes no memory access but its own push (pbase 0, plimit
;  0x5000, the terminal is off limits for user mode).
;
;  expected (r1 r2 r3 = the printed labels):
;  "L<r1> <r2> <r3> S00001111 00002FFC <r1> 00001800 00000080
;   A00003000 00001800 KS00001800 00002FFC <r2> 000017FC 00000000
;   S000017FC 00002FFC <r3> 000017FC 00000000 E00002FFC 000017FC "
; =====================================================================
#include<int.hsm>

global _start
.text
_start:
    jmp.one zero.32B, main
    nop
sysh:                                   ; syscall, id 1 (kernel)
    PUTC('S')
    mov gen[1].32B, gen[8].32B
    PHEX()
    mov gen[1].32B, stack.32B
    PHEX()
    ld.stack gen[1].32B, 0
    PHEX()
    ldexp gen[1].32B, istack
    PHEX()
    ldexp gen[1].32B, inttmplv
    PHEX()
    cmpi gen[7].32B, 'w'
    jmp.zero zero.32B, fin
    iret
main:
    INIT()
    SETVEC(sysh, 1, PKER + 1)
    stexp zero.32B, pbase
    set gen[1].32B, 0x5000
    stexp gen[1].32B, plimit
    set gen[1].32B, USTACK
    stexp gen[1].32B, istack
    PUTC('L')
    PADDR(r1)
    PADDR(r2)
    PADDR(r3)
    set gen[7].32B, 'k'                 ; 1. kernel -> kernel syscall
    set gen[8].32B, 0x1111
    syscall
r1:
    PUTC('A')                           ; 2.
    mov gen[1].32B, stack.32B
    PHEX()
    ldexp gen[1].32B, istack
    PHEX()
    set gen[1].32B, user
    push gen[1].32B                     ; return PC on the kernel stack
    stexp zero.32B, inttmplv
    PUTC('K')
    iret
user:                                   ; 3. user mode
    mov gen[8].32B, stack.32B
    push gen[8].32B
    set gen[7].32B, 'U'
    syscall
r2:
    mov gen[8].32B, stack.32B           ; 4.
    set gen[7].32B, 'w'
    syscall
r3:
fin:                                    ; kernel (from sysh, no iret)
    PUTC('E')
    mov gen[1].32B, stack.32B
    PHEX()
    ldexp gen[1].32B, istack
    PHEX()
    jmp.one pc.32B, 0
