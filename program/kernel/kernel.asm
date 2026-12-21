#include <kernel.hsm>

; divice offset
#define RAM_OFFSET 0x00000000 ; - 0xFEFFFFFF
#define KBD_OFFSET 0xFF000000 ; - 0xFF00000B
#define TRM_OFFSET 0xFF00000C ; - 0xFF00000F
#define GRR_OFFSET 0xFF010000 ; - 0xFF01FFFF
#define DSK_OFFSET 0xFF020000 ; - 0xFF02FFFF
#define ROM_OFFSET 0xFFF00000 ; - 0xFFFF7FFF
#define TMR_OFFSET 0xFFF80000 ; - 0xFFFF8FFF
#define BOT_OFFSET 0xFFFFFC00 ; - 0xFFFFFFFF

#define KMSTACK_SIZE 4096   ; 4kB
#define KSTACK_SIZE 4096    ; 4kB
#define FREE_SIZE 65536     ; 64kB

#macro LSET 2
    set #1.16H (#2) >> 16
    set #1.16L (#1) & 0xFFFF
#end

global __start
.text
__start:

; >> entry
    LSET(stack, kMainStack)
    set sbp.32B, 0



; >> functions

; terminals
; <kTermPutC>
; arg1: char to put
kTermPutC:
    LSET(gen[13], TRM_OFFSET)
    st.gen[13] gen[1].32B, 0
    ret

; <kTermNewLine>
; prints \n
kTermNewLine:
    LSET(gen[13], TRM_OFFSET)
    set gen[14].32B '\n'
    st.gen[13] gen[14].32B, 0
    ret

; <kTermPrint>
; print null terminated string to terminal
; arg1: string
kTermPrint:
    LSET(gen[13], TRM_OFFSET)

kTermPrint_loop:
    ld.gen[1] gen[14].32B, 0
    cmpi gen[14], 0
    jmp.zero pc.32B, kTermPrint_exit-$

    st.gen[13] gen[14].32B, 0
    addi gen[14], 1
    jmp.one pc.32B, kTermPrint_loop-$

kTermPrint_exit:
    ret

; <kTermPrintLn>
; arg1: string
kTermPrintLn:
    LSET(gen[13], TRM_OFFSET)

kTermPrintLn_loop:
    ld.gen[1] gen[14].32B, 0
    cmpi gen[14], 0
    jmp.zero pc.32B, kTermPrintLn_exit-$

    st.gen[13] gen[14].32B, 0
    addi gen[14], 1
    jmp.one pc.32B, kTermPrintLn_loop-$

kTermPrintLn_exit:
    set gen[14].32B, '\n'
    st.gen[13] gen[14].32B, 0
    ret

; <kTermPrintInt>
; arg1: num
kTermPrintInt:
    LSET(gen[13], TRM_OFFSET)
    set gen[2].32B, 0
    set gen[3].32B, 0
    set gen[14].32B, 32
    LSET(gen[15], 0x33333333)
    LSET(gen[16], 0x88888888)

    cmpi gen[1].32B, 0
    ijmp.neg pc.32B, kTermPrintInt_loop-$
    bxr gen[1].32B, full.32B
    addi gen[1].32B, 1

    ; double dabble
kTermPrintInt_loop:
    shiftl gen[1].32B, one.32B
    shiftlc gen[2].32B, one.32B
    shiftlc gen[3].32B, one.32B

    mov gen[17].32B, gen[15].32B
    mov gen[18].32B, gen[15].32B
    add gen[17].32B, gen[2].32B
    add gen[18].32B, gen[3].32B
    and gen[17].32B, gen[16].32B
    and gen[18].32B, gen[16].32B
    shiftri gen[17].32B, 3
    shiftri gen[18].32B, 3

    add gen[2].32B, gen[17]
    addc gen[3].32B, gen[18]
    shiftli gen[17].32B, 1
    shiftli gen[18].32B, 1
    add gen[2].32B, gen[17]
    addc gen[3].32B, gen[18]

    subi gen[14].32B, 1
    cmpi gen[14].32B, 0
    ijmp.zero pc.32B, kTermPrint_loop-$

    ; print top
    set gen[14].32B, 2
    rori gen[3].32B, 4

kTermPrintInt_loopTop:
    mov gen[15].32B, gen[3].32B
    andi gen[15].32B, 0xF
    addi gen[15].32B, '0'
    st.gen[13] gen[15].32B, 0
    roli gen[3].32B, 4

    subi gen[14].32B, 1
    cmpi gen[14].32B, 0
    ijmp.zero pc.32B, kTermPrintInt_loopTop-$

    ; print bottom
    set gen[14].32B, 8
    roli gen[2].32B, 4

kTermPrintInt_loopBottom:
    mov gen[15].32B, gen[2].32B,
    andi gen[15].32B, 0xF
    addi gen[15].32B, '0'
    st.gen[13] gen[15].32B, 0
    roli gen[2].32B, 4

    subi gen[14].32B, 1
    cmpi gen[14].32B, 0
    ijmp.zero pc.32B, kTermPrintInt_loopBottom-$

    ret

; <kTermPrintHex>
; arg1: num
kTermPrintHex:
    LSET(gen[13], TRM_OFFSET)

    ret

/*
original io header

extern io_putc
extern io_newline
extern io_print
extern io_println
extern io_printint
extern io_printhex
extern io_getc
extern io_trygetc
extern io_getline
*/

; <kMalloc>
; allocate memory in kernel heap
; arg1: 
kMalloc:


; <kFileWrite>
kFileWrite:

    ret

; <kFileRead>
kFileRead:

    ret

; <kTimerStart>
kTimerSet:

    ret

; >> handler
handlePanic:
    LSET(gen[1], kPanicErrMsg)
    call kTermPrintLn
    ret

handleSycall:

    ret

handlePageF:

    ret

handlePrivF:
    ret

handleAligF:
    ret

handleTimer:
handleDisk:
handleKeyboard:

.data

kPanicErrMsg: 20, "kernel panic error!\0"

pRamFree: 4, kernelEnd

.bss
; stack
    4*KMSTACK_SIZE, 0
kMainStack:
kernelEnd: