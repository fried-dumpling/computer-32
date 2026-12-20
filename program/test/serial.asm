; =====================================================================
;  serial.asm : block serialize mode, `block.srl` (byte 3 bit 0 = md bit 0)
;
;  block with md bit 0 set: the instructions before it finish, then the
;  CPU restarts fetching at the instruction after the block. So a store
;  that rewrites the code right after the block must be seen.
;
;  `block.srl` = 0x1D000001, plain `block` = md 0 (case b).
;  build (in program/): dasm test/serial.asm -o serial.o
;                       dlnk serial.o -o ../boot/rom.bin
;
;  In tools/dsim/runtests.sh (compared with the emulator). 2026-12-13: first
;  versions hung (self restart) or restarted the program (HALT_PC not
;  loaded). After the ECLR restart PC was changed to pca_i + 4 (HALT_PC
;  removed): all cases as below, zseed 1..3.
;
;  output: <case> <value hex>
;    a 00000002   SMC after serialize block runs the new instruction
;    b ok         md=0: the circuit runs the old fetch (1), the emulator
;                 the new word (2); either prints ok, anything else hex
;    c 00000003   the 3 PUTCs after the block print once each ("xyz")
;    d 00000005   5 loop rounds, the patched addi runs each round
;    e 00000002   SMC inside a callee, ret works after it
;    f 00000002   SMC after a taken jmp + block
; =====================================================================
#define IO_BASE 0xFF000000
#define TERM_OUT 12

#macro LSET 2
    set #1.S16H, ((#2) >> 16) & 0xFFFF
    set #1.16L, (#2) & 0xFFFF
#end

#macro PUTC 1
    set gen[20].32B, #1
    st.gen[24] gen[20].32B, TERM_OUT
#end

#macro BEGIN 1
    PUTC('\n')
    PUTC(#1)
    PUTC(' ')
#end

#macro HEXD 1
    mov gen[20].32B, gen[1].32B
    shiftri gen[20].32B, #1
    bnd gen[20].32B, gen[18].32B
    cmpi gen[20].32B, 10
    jmp.neg zero.32B, ##num
    addi gen[20].32B, 'A'-10-'0'
##num:
    addi gen[20].32B, '0'
    st.gen[24] gen[20].32B, TERM_OUT
#end

; copy the instruction word at label #1 to label #2
#macro PATCH 2
    ld.zero gen[2].32B, #1
    st.zero gen[2].32B, #2
#end

.bss
stk:    4*64
stk_end:

global _start
.text
_start:
    set stack.32B, stk_end
    LSET(gen[24], IO_BASE)
    PUTC('s')

; ---- a : md=1, rewrite the next instruction ------------------------
    BEGIN('a')
    PATCH(new2, pa)
    block.srl
pa: set gen[1].32B, 1
    call zero.32B, puthex

; ---- b : md=0, same thing ------------------------------------------
    BEGIN('b')
    PATCH(new2, pb)
    block
pb: set gen[1].32B, 1
    cmpi gen[1].32B, 1
    jmp.zero zero.32B, bok
    cmpi gen[1].32B, 2
    jmp.zero zero.32B, bok
    call zero.32B, puthex
    jmp.one zero.32B, bend
bok:
    PUTC('o')
    PUTC('k')
bend:

; ---- c : output after the block appears once -----------------------
    BEGIN('c')
    set gen[1].32B, 0
    block.srl
    PUTC('x')
    addi gen[1].32B, 1
    PUTC('y')
    addi gen[1].32B, 1
    PUTC('z')
    addi gen[1].32B, 1
    PUTC(' ')
    call zero.32B, puthex

; ---- d : loop, patch to "addi gen[1], 1" each round ----------------
    BEGIN('d')
    set gen[1].32B, 0
    set gen[3].32B, 5
dl: PATCH(nop0, pd)            ; reset to nop
    PATCH(newadd, pd)          ; then to addi
    block.srl
pd: nop
    subi gen[3].32B, 1
    cmpi gen[3].32B, 0
    jmp.pos zero.32B, dl
    call zero.32B, puthex

; ---- e : inside a call -----------------------------------------------
    BEGIN('e')
    call zero.32B, fe
    call zero.32B, puthex

; ---- f : after a taken branch ----------------------------------------
    BEGIN('f')
    PATCH(new2, pf)
    jmp.one zero.32B, ff
    PUTC('!')
ff: block.srl
pf: set gen[1].32B, 1
    call zero.32B, puthex

    PUTC('\n')
    PUTC('e')
    PUTC('n')
    PUTC('d')
    PUTC('\n')
    halt

fe:
    PATCH(new2, pe)
    block.srl
pe: set gen[1].32B, 1
    ret

; instruction words to copy (never executed)
new2:   set gen[1].32B, 2
newadd: addi gen[1].32B, 1
nop0:   nop

puthex:
    set gen[18].32B, 0xF
    HEXD(28)
    HEXD(24)
    HEXD(20)
    HEXD(16)
    HEXD(12)
    HEXD(8)
    HEXD(4)
    HEXD(0)
    ret
