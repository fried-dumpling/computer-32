; =====================================================================
;  int_getabs.asm : getabs (7D), ISA.md 5 "getabs"
;
;  kernel: pbase = PB (0x8000, variant b0: 0), plimit = 0x5000. for each
;  dest mode (32B / 16L / 8L / 8H, lines W S B H) and src address a..i:
;  gen[2] = 0xDEADBEEF, flags preset by a cmpi, getabs gen[2].<mode>, gen[8]
;  (src gen[8]: byte 2 = 0x40, so a src byte read as an offset would show),
;  then print "<tag><dest> <flag> ".
;    dest = src + pbase (32 bits, written also on a fault)
;    flag = one | zero (any fault) | neg (page: beyond the limit or crossing
;    4KB) | pos (addr: not aligned to the mode's width); neg is meaningless
;    when pos is set (inttest does not compare it then)
;  user: pbase = 0, getabs in user mode -> privilege fault id 4; the handler
;  prints "V<R> <gen[2]>" (gen[2] must keep SENT) and goes to fin.
;  the code must stay below ISTACK (0x2000).
;
;  output : "L<ug> K" "\nW<cases>" "\nL.." "\nB.." "\nH.." "\nV<R> <gen2> E"
; =====================================================================
#include<int.hsm>

#ifndef PB
#define PB 0x8000
#end

; GA(tag, src, mode, preset reg) : one case
#macro GA 4
    PUTC(#1)
    LSET(gen[8], #2)
    LSET(gen[2], 0xDEADBEEF)
    cmpi #4, 0
    getabs gen[2].#3, gen[8].32B
    push flag.32B
    pop gen[9].32B
    call zero.32B, rep
#end

#macro MODE 2
    PUTC(10)
    PUTC(#1)
    GA('a', 0x1234, #2, gen[5].32B)
    GA('b', 0x4FFC, #2, gen[6].32B)
    GA('c', 0x4FFD, #2, gen[5].32B)
    GA('d', 0x4FFE, #2, gen[6].32B)
    GA('e', 0x4FFF, #2, gen[5].32B)
    GA('f', 0x5000, #2, gen[6].32B)
    GA('g', 0x0FFD, #2, gen[5].32B)
    GA('h', 0xFFFFF000, #2, gen[6].32B)
    GA('i', 0x6001, #2, gen[5].32B)
#end

global _start
.text
_start:
    INIT()
    SETVEC(prh, 4, PKER + 1)
    PUTC('L')
    PADDR(ug)
    PUTC('K')
    set gen[1].32B, PB
    stexp gen[1].32B, pbase
    set gen[1].32B, 0x5000
    stexp gen[1].32B, plimit
    set gen[5].32B, 0
    set gen[6].32B, 1
    MODE('W', 32B)
    MODE('S', 16L)
    MODE('B', 8L)
    MODE('H', 8H)
    PUTC(10)
    stexp zero.32B, pbase               ; user code runs at virtual = physical
    INITIST()                           ; here: MODE pushes on the stack (0x3000 until now)
    set gen[1].32B, user
    st.zero gen[1].32B, ISTACK-4
    set stack.32B, ISTACK-4             ; iret pops the return PC from the kernel stack
    stexp zero.32B, inttmplv
    iret
user:
    LSET(gen[2], SENT)
    set gen[8].32B, 0x1234
ug: getabs gen[2].32B, gen[8].32B
    syscall                             ; not reached (no vector 1)
prh:                                    ; privilege fault (kernel)
    HPUTC('V')
    ld.stack gen[1].32B, 0
    PHEX()
    mov gen[1].32B, gen[2].32B
    PHEX()
fin:
    PUTC('E')
    jmp.one pc.32B, 0

; rep : print " <gen[2]> <gen[9]>" as "<dest> <flag> "
rep:
    mov gen[1].32B, gen[2].32B
    PHEX()
    mov gen[1].32B, gen[9].32B
    PHEX()
    ret
end:
