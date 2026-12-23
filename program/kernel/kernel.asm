

; device offset
#define RAM_OFFSET 0x00000000 ; - 0xFEFFFFFF
#define KBD_OFFSET 0xFF000000 ; - 0xFF00000B
#define TRM_OFFSET 0xFF00000C ; - 0xFF00000F
#define GRR_OFFSET 0xFF010000 ; - 0xFF01FFFF
#define DSK_OFFSET 0xFF020000 ; - 0xFF02FFFF
#define ROM_OFFSET 0xFFF00000 ; - 0xFFFF7FFF
#define TMR_OFFSET 0xFFF80000 ; - 0xFFFF8FFF
#define BOT_OFFSET 0xFFFFFC00 ; - 0xFFFFFFFF

#define RAM_SIZE 0x00100000 ; 1MB

#define PAGE_SIZE 4096      ; 4kB
#define PAGE_BIT 12

#define KMSTACK_SIZE 1      ; 4kB
#define KSTACK_SIZE 1       ; 4kB
#define FREE_SIZE 16        ; 64kB

; disk registers (ISA.md 7, word access only)
#define DSK_INDEX 0x200     ; block number
#define DSK_COMMAND 0x204   ; 0 none, 1 read, 2 write
#define DSK_STAT 0x208      ; b0 reading, b1 read done, b2 writing, b3 write done
#define DSK_CMD_READ 1
#define DSK_STAT_READ 2
#define DSK_BLOCK 512

; tmp testing: where the program from the disk goes (physical, below 0x8000
; so kernel mode code can reach it as zero.32B, label)
#define TMP_LOAD 0x4000
#define TMP_SIZE 0x4000

#macro LSET 2
    set #1.S16H, ((#2) >> 16) & 0xFFFF
    set #1.16L, (#2) & 0xFFFF
#end

#macro PPUTC 1
    set gen[14].32B, #1
    st.gen[13] gen[14].32B, 0
#end

#macro HPUSHSTACK
#macro HPOPSTACK

#macro HPUSH

global __start
.text
__start:

; >> entry
    ; main kernel stack setup
    LSET(stack, kMainStack)
    LSET(sbp, kMainStack)

    ; interrupt initialize
    LSET(gen[5].32B, handlePanic)
    interst gen[5].32B, 0, 0x80
    interst zero.32B, 0xF, 0x80
    LSET(gen[5].32B, handleSycall)
    interst gen[5].32B, 0, 0x81
    interst zero.32B, 0x8, 0x81

    LSET(gen[5].32B, handlePageF)
    interst gen[5].32B, 0, 0x83
    interst zero.32B, 0xA, 0x83
    LSET(gen[5].32B, handlePrivF)
    interst gen[5].32B, 0, 0x84
    interst zero.32B, 0xA, 0x84
    LSET(gen[5].32B, handleAligF)
    interst gen[5].32B, 0, 0x85
    interst zero.32B, 0xA, 0x85

    LSET(gen[5].32B, handleTimer)
    interst gen[5].32B, 0, 0x87
    interst zero.32B, 0x9, 0x87

    LSET(gen[5].32B, handleDisk)
    interst gen[5].32B, 0, 0x88
    interst zero.32B, 0x1, 0x88
    LSET(gen[5].32B, handleKeyboard)
    interst gen[5].32B, 0, 0x89
    interst zero.32B, 0x2, 0x89

    ; free link initialize
    totalPageNum equ (RAM_SIZE - kernelEnd) / PAGE_SIZE
    LSET(gen[5], totalPageNum)
    LSET(gen[6], kernelEnd)
    st.gen[6] gen[5].32B, 0
    st.gen[6] zero.32B, 4

; >> tmp testing
; load a program from the disk and run it (temporary, until kCreateProc).
;   disk image: dlnk prog.o -o prog.bin
;               dldr prog.bin -disk -o <img.bin of external/file/file.py>
;   blocks 0.. = [start:4][length:4][program]. they are read to TMP_LOAD - 8,
;   so program byte 0 lands at TMP_LOAD and the header in the 8 bytes before.
;   default:  kernel mode, link the program with dlnk -org 0x4000 (TMP_LOAD)
;   TMP_USER: user mode, pbase = TMP_LOAD, plimit = TMP_SIZE, link at 0.
;             user code cannot reach IO (MMU), it can print only by syscall
    set gen[5].32B, TMP_LOAD-8      ; where the next block goes
    set gen[6].32B, 0               ; block number
    mov gen[1].32B, gen[5].32B
    mov gen[2].32B, gen[6].32B
    call zero.32B, kFileRead

    ld.zero gen[7].32B, TMP_LOAD-8  ; start address
    ld.zero gen[8].32B, TMP_LOAD-4  ; length
    subi gen[8].32B, DSK_BLOCK-8    ; bytes not read yet: 8 + length - 512

tmpLoad_loop:
    cmpi gen[8].32B, 0
    jmp.neg zero.32B, tmpLoad_run
    jmp.zero zero.32B, tmpLoad_run
    addi gen[5].32B, DSK_BLOCK
    addi gen[6].32B, 1
    mov gen[1].32B, gen[5].32B
    mov gen[2].32B, gen[6].32B
    call zero.32B, kFileRead
    subi gen[8].32B, DSK_BLOCK
    jmp.one zero.32B, tmpLoad_loop

tmpLoad_run:
#ifndef TMP_USER
    call gen[7].32B, 0
    halt
#else
    ; ker 1, mask 1: nothing may enter between stexp inttmplv and iret
    set gen[9].32B, 0x90
    stexp gen[9].32B, intlevel
    set gen[9].32B, TMP_LOAD
    stexp gen[9].32B, pbase
    set gen[9].32B, TMP_SIZE
    stexp gen[9].32B, plimit

    ; iret: PC = mem[istack], istack += 4, int-level = int-tmplv
    st.zero gen[7].32B, kIntStack-4
    set gen[9].32B, kIntStack-4
    stexp gen[9].32B, istack
    stexp zero.32B, inttmplv        ; user, mask 0, level 0
    set stack.32B, TMP_SIZE         ; user stack at the top of its space
    iret
#end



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
    set gen[14].32B, 8
    shiftli gen[1].32B, 4

kTermPrintHex_loop:
    shiftli gen[1].32B, 4

    mov gen[15].32B, gen[1].32B
    bndi gen[15].32B, 0xF

    cmpi gen[15].32B, 10
    jmp.neg pc.32B kTermPrintHex_dec-$
    addi gen[15].32B, 'A'-'0'
kTermPrintHex_dec:
    addi gen[15].32B, '0'

    st.gen[13] gen[15], 0
    
    subi gen[14].32B, 1
    cmpi gen[14].32B, 0
    ijmp.zero pc.32B, kTermPrintHex_loop-$
    
    ret

; <kPageMalloc>
; allocate continuous page in kernel heap
; arg1: number
; ret0: pointer
kPageMalloc:
    LSET(gen[13], pFreeRam)

kPageMalloc_searchLoop:
    ; load size
    ld.gen[13] gen[15].32B, 0
    cmp gen[15].32B, gen[1].32B
    jmp.pos pc.32B, kPageMalloc_searchFin-$
    jmp.zero pc.32B, kPageMalloc_searchFinZ-$

    ; goto next list
    ld.gen[13] gen[13].32B, 4
    cmpi gen[13].32B, 0
    ijmp.zero pc.32B, kPageMalloc_searchLoop-$

    set gen[0].32B, 0
    ret

kPageMalloc_searchFin:
    sub gen[15].32B, gen[1].32B

    mov gen[16].32B, gen[15].32B
    shiftli gen[16].32B, PAGE_BIT
    add gen[16].32B, gen[13].32B

    ld.gen[13] gen[17].32B, 0
    st.gen[16] gen[17].32B, 0
    st.gen[16] gen[15].32B, 4

kPageMalloc_searchFinZ:
    ; get pointer
    mov gen[0].32B, gen[13].32B
    ret

; <kPageFree>
; arg1: pointer
; arg2: number
kPageFree:
    LSET(gen[13], pFreeRam)
    mov gen[16].32B, gen[1].32B
    add gen[16].32B, gen[2].32B

kPageFree_searchLoop:
    ; load node
    ld.gen[13] gen[14].32B, 0   ; size
    ld.gen[13] gen[15].32B, 4   ; next

    cmp gen[15].32B, gen[1].32B
    jmp.pos pc.32B, kPageFree_searchFin-$

    ; goto next list
    mov gen[13].32B, gen[15].32B
    cmpi gen[13].32B, 0
    ijmp.zero pc.32B, kPageFree_searchLoop-$

    set gen[0].32B, 0
    ret

kPageFree_searchFin:
    cmp gen[16].32B, gen[15].32B
    ijmp.zero pc.32B, kPageFree_skipAftMerge-$
    ld.gen[15] gen[17].32B, 0

    ; merge after pages
    add gen[2].32B, gen[17].32B
    ld.gen[15] gen[15].32B, 4

kPageFree_skipAftMerge:
    mov gen[18].32B, gen[13].32B
    add gen[18].32B, gen[14].32B
    cmp gen[18].32B, gen[1].32B
    ijmp.zero pc.32B, kPageFree_skipPrvMerge-$

    ; merge previous pages
    add gen[14].32B, gen[2].32B
    st.gen[13] gen[14].32B, 0
    st.gen[13] gen[15].32B, 4
    jmp.one pc.32B, kPageFree_skipPrvMergeEnd-$

kPageFree_skipPrvMerge:
    st.gen[1] gen[2].32B, 0
    st.gen[1] gen[15].32B, 4

kPageFree_skipPrvMergeEnd:
    ret

; <kEnterProc>
; arg1: startAddr
kEnterProc:
    set gen[22].32B, 0x90
    stexp gen[22].32B, intlevel 

    ; create fake stack
    set gen[22].32B 0x0
    stexp gen[22].32B, inttmplv
    push gen[1].32B
    iret

; <kCreateProc>
; arg1: pImg
; arg2: imgSize(page)
; arg3: heapSize(page)
kCreateProc:
    ret

; <kDeleteProc>
kDeleteProc:



; <kFileWrite>
; arg1: ptr
; arg2: index
kFileWrite:

    ret

; <kFileRead>
; read one 512 byte disk block, polling (no disk interrupt)
; arg1: ptr (physical, word aligned)
; arg2: index (block number)
kFileRead:
    LSET(gen[13], DSK_OFFSET)
    st.gen[13] gen[2].32B, DSK_INDEX
    set gen[14].32B, DSK_CMD_READ
    st.gen[13] gen[14].32B, DSK_COMMAND

kFileRead_wait:
    ld.gen[13] gen[14].32B, DSK_STAT
    testi gen[14].32B, DSK_STAT_READ
    jmp.zero zero.32B, kFileRead_wait

    ; copy the disk RAM (128 words) to ptr
    mov gen[16].32B, gen[13].32B
    mov gen[18].32B, gen[1].32B
    set gen[15].32B, DSK_BLOCK/4
kFileRead_copy:
    ld.gen[16] gen[17].32B, 0
    st.gen[18] gen[17].32B, 0
    addi gen[16].32B, 4
    addi gen[18].32B, 4
    subi gen[15].32B, 1
    cmpi gen[15].32B, 0
    jmp.pos zero.32B, kFileRead_copy

    ; end the command. STAT b1 stays 1 after this; the next read command
    ; clears it before the poll above sees it (dsim, 2026-12-23)
    st.gen[13] zero.32B, DSK_COMMAND
    ret
    

; <kTimerSet>
kTimerSet:

    ret

; >> handler
handlePanic:
    set gen[22].32B, 0x90
    stexp gen[22].32B, intlevel
    LSET(gen[13], TRM_OFFSET)
    PPUTC('K')
    PPUTC('e')
    PPUTC('r')
    PPUTC('n')
    PPUTC('e')
    PPUTC('l')
    PPUTC(' ')
    PPUTC('P')
    PPUTC('a')
    PPUTC('n')
    PPUTC('i')
    PPUTC('k')
    PPUTC('!')
    PPUTC('\n')
    halt

; <handleSycall>
; arg0(ret):    syscall id
; arg1-4:       syscall argument
handleSycall:
    mov gen[22].32B, stack.32B
    ldexp stack.32B, istack
    push gen[22].32B
    ldexp gen[22].32B inttmplv
    push gen[22].32B
    push flag.32Bz
    push gen[5].32B

    ldexp gen[22].32B intlevel
    bndi gen[22].32B, 0xEF
    stexp gen[22].32B intlevel
    
    LSET(gen[5], syscallSwitch)

    ; for now, tmp filter
    bndi gen[0].32B, 0xFF

    shiftli gen[0].32B, 2
    add gen[0].32B, gen[5].32B

    call gen[0].32B, 0

    stexp gen[22].32B 0x90

    pop gen[5].32B
    pop flag.32B
    pop gen[22].32B
    stexp gen[22].32B, inttmplv
    pop gen[22].32B
    mov 
    mov stack.
    iret

handlePageF:

    iret

handlePrivF:
    iret

handleAligF:
    iret

handleTimer:
    iret
handleDisk:
    iret
handleKeyboard:
    iret

.data
syscallSwitch: 4*256, {
    0,          #0
    kFileWrite, #1
    kFileRead,  #2
    kTermPrint  #3
}

pFreeRam: 4, kernelEnd

.bss
; interrupt stack (tmp testing: holds the return PC for iret)
    64
kIntStack:
; stack
    4*PAGE_SIZE*KMSTACK_SIZE, 0
kMainStack:
kernelEnd: