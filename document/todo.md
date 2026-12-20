# TODO

> `todo.txt`를 정리한 문서입니다(원본은 그대로 둠). 상태는 2026-10-23 기준 저장소 내용과 대조했고, 2026-11-05, 11-29에 다시 갱신했습니다. 회로 버그 기록은 `document/errors.md`.
> - `[x]` 완료 · `[~]` 진행 중 / 부분 완료 · `[ ]` 미착수 · `(?)` 코드로 확인되지 않아 직접 확인 필요
> - 이 탭에는 해야 할 일만 둡니다. 끝난 일과 설계 기록은 아래 [완료](#완료) 탭에 있습니다.

## 요약

| 영역 | 상태 | 비고 |
|---|---|---|
| 어셈블러 | 거의 완료 | `#include`, `#ifdef`, `#ifndef` 구현됨 (`document/SYNTAX.md` §include/ifdef). 확장 레지스터 ex-0 – ex-5 전부 지원(2026-11-16 시트). `interst`/`interld`, 11-05 버그 수정 3건 반영, `bin/dasm.exe` 교체됨. ABI 별칭과 `jp`/`jpi`/`break`는 미정 (아래 "다음 목표 3") |
| 링커 | 동작 | 다중 오브젝트 링크, 8바이트 헤더 / `-raw` / `-start`. jmp 축소 최적화는 미구현 (선택 사항) |
| ISA 정리 | 완료 | `ISA.md`, `assembler.hpp`에 NMI / trap-flag 흔적 없음 |
| 인터럽트 | 진행 중 | IRQ 진입, `iret`, `syscall`(id 1), `interst`/`interld`, `ldexp`/`stexp`, page/privilege/alignment fault(id 3/4/5)가 CPU + IPU에서 동작 (`inttest` PASS 58, 11-28). level 0 칸 요청은 id 0으로 진입(21b). 남은 것은 mask = 1일 때의 동기 예외, 타이머 (아래 "다음 목표 5") |
| 메모리 (ld/st buffer) | 대부분 해결 | queue → age matrix 전환 완료 (6b8b02b). outstanding 요청 (e9e045d, buff-outstanding). store-buffer forward 폭·offset 수정 (`errors.md` 54~57, 11-27). 남은 일은 아래 "회로 에러" |
| 메모리 바이트 주소 / 리틀엔디안 | 동작 | ld/st 폭, `set` 모드 회로 확인 (2026-10-18). 부분 store 뒤 넓은 load의 forward 수정(17·55번, 11-27). 자연 정렬, 비정렬은 fault 5 (58번) |
| 외부 RAM / ROM, boot-sequence | 동작 | boot ROM → 외부 ROM의 프로그램을 RAM으로 복사 → 실행. add_terminal, io_harness, calc, picalc 회로에서 통과 (2026-10-18) |
| forwarding | 설계 중 | 아래 "다음 목표" 1. forward-arbiter 설계 메모(2026-11), `forward-test` 브랜치 WIP |
| PC-mux | 완료 | 우선순위 인코더 + 단일 mux |
| 클럭 | 완료 | CPU 전체를 한 클럭 에지로 (bf78b59, 11-01) |
| MMU | 진행 중 | `MMU-BL.dig`(base-limit), `MMU-D.dig`(MMU 2개, 임시) 연결. limit fault = page fault(id 3, 11-25), `getabs`(11-29). 페이징 / TLB 없음 |
| IPU / cache / 멀티채널 RAM | 미착수 | |
| Git / 저장소 | 거의 완료 | 병합, 문서·중복 정리, 레포 밖 정리 완료. GitHub archive와 빌드 산출물 결정 남음 (아래 "다음 목표" 4) |

---

## 다음 목표

### 1. Forwarding
FU 결과를 대기 중인 명령에 바로 넘겨서 ready가 되기까지 걸리는 사이클을 줄인다.
- [ ] 현재 결과 전달 경로 파악: FU → ROB/regFile → res-station까지 걸리는 사이클 측정
- [ ] FU 결과 버스(tag + data)를 res-station에 직접 broadcast하여 wakeup·operand capture
- [ ] dispatch 시점에 결과가 같은 사이클에 나오는 경우(regFile 읽기와 FU 결과 충돌) 우회 경로
- [ ] flush 시 forwarding 경로의 결과 무효화 (wrong-spec id보다 큰 결과 무시)
- [ ] 완료 기준: add_terminal / calc가 그대로 동작하고, 의존 명령 연속 실행 시 사이클 수 감소 확인
  - 기준값 (2026-10-18, headless sim): calc 4줄 147,564 명령 / 약 39만 사이클, picalc `0 20` 191,829 명령 / 약 57만 사이클 (IPC 약 0.35~0.38)
- [ ] forward-arbiter 설계 (`todo.txt` < forwarding >, 2026-11)
  - [ ] store arbiter(`store-controller*`) 앞에 forward-arbiter를 둘지 결정
    - 결과가 레지스터 전체와 겹치면(fully overlap) forward
    - 일부만 겹치면(partial overlap) forward하지 않음
  - [ ] 신호를 store arbiter에서 받지 않고 FU의 load 출력 신호(`ld`)에서 바로 받기
    - store arbiter를 거치면 forwarding이 2~3 latch(클럭?) 늦어져서 성능 이득이 작음
    - 가능한지 확인 필요
  - [ ] `ld` 신호에서 우선순위 높게 forward하고, 남은 건 나중에 store arbiter 경로로 처리
    - 이미 forward된 결과가 store arbiter로 ROB에 다시 쓰일 때 그걸 알아야 하는지
    - 모르더라도 문제가 없는지 확인 (두 번 전달돼도 틀린 동작이 없는지)
  - [ ] inst-wfile이 흐트러지면 inst-wfile은 store arbiter로만 갱신
    - load forward는 지금 기다리는(backup) 명령이 결과를 빨리 받는 경로로만 씀
- [ ] `forward-test` 브랜치(WIP)는 부트 ROM 실행 중 PC `0xFFFFFF3C`에서 commit 4개 뒤 멈춤 (dsim은 클럭 DipSwitch가 옮겨져 `-Ddip=-560,-1640` 필요). TRAP·exld/st·flush-mux 등은 dev로 가져왔으므로 남은 건 RS / inst-wfile / ROB / load-buffer `ep_O` / data-select-1(H)

### 2. Boot-sequence | 외부 ROM
동작은 완료(아래 완료 탭). 남은 일:
- [ ] reset 시퀀스: reset PC = boot ROM은 동작. 파이프라인·ROB·RAS·BTB 초기화는 따로 확인 안 함
  - [x] 부트 코드 `boot/src/boot.asm` → `boot/boot.bin`
   - [ ] stack / istack 설정, `interst`(vec/pri) 설정 (`panicvec`은 시트에서 없어짐, 2026-11-16)

### 3. ISA ↔ 툴 맞추기 (`ISA.md` 6절)
- [ ] floatingpoint 테스트(`fp_test.py`)는 에뮬레이터 전용 — 회로에서 돌릴 방법 검토 (calc로 간접 확인만 됨)

#### ISA 시트 동기화 (2026-11-18, 11-16 저장본 기준)
`ISA.md`의 1절(권한), 2절(ABI 이름, EXT), 4절(flag), 2.2절(`int-tmplv`), 6절은 고쳤습니다. 남은 일:
- [x] 시트 G67 오타 수정: `md-id = md<<3 | id` → md는 bit 7(`md<<7 | id`). 어셈블러와 회로는 이미 bit 7
- [ ] 어셈블러 ABI 별칭 추가 여부: `lret`/`hret`(gen[0]/[1]), `at`(gen[21]), `kt0`/`kt1`(gen[22]/[23]), `addr`(gen[24])
  - lexer 키워드라 cache version을 올려야 함. 예약어가 되므로 `program/`의 라벨·`#define` 이름과 겹치는지 먼저 확인
- [ ] 어셈블러 `jp`/`jpi`/`break`(시트 이름) 별칭 추가 여부. 지금은 `jmp`/`ijmp`/`brk`만. 라벨 충돌 위험으로 보류 중
- [ ] `ISA.md` 2.2절 나머지: 중첩 ISR에서 `int-tmplv` 저장/복원 순서와 ISR 예제, 진입 때 하드웨어가 `ker`/mask를 어떻게 정하는지, `iret`이 IPU 응답을 기다려야 하는지
- [ ] `panic-vec` 대신 mask = 1일 때 동기 예외(double fault) 처리 규칙
- [x] `syscall`이 user가 됨(76): 회로 디코드는 75–FF를 묶지 않고 명령별로 `ISS_kernel`을 냄. 76은 0 (11-18 확인)
- [ ] 7E(`flush`/`inval`)/7F(`atom`)는 회로에서 kernel이 아님(7D `getabs`는 2026-11-29 kernel). `ISA.md` 1절 "77–FF kernel"과 다름 — 회로에 넣을지, 문서를 고칠지 결정 (`cache`/`atom` user 여부 보류와 같이)

### 4. Git / 저장소 정리
병합과 문서 정리는 완료(아래 완료 탭). 남은 일:
- [~] `assembler-linker` 원격: README "moved to computer-32 repository's tools/ directory"는 push됨(main 57fedf2, dev 090b3c9). GitHub에서 archive만 남음 (Settings → Archive, 또는 `gh repo archive fried-dumpling/assembler-linker`. 이 PC에는 `gh`가 없음)
- [ ] 3b97a39에서 들어간 빌드 산출물: `boot/src/boot.out`(88바이트, boot 이미지의 raw 사본으로 보임), `program/calc/calc.bin`, `program/picalc/pi.bin` — 남길지, 지우고 `.gitignore`에 넣을지 결정
- [ ] (선택) `log/` 히스토리 제거: 작업 폴더에선 111MB지만 압축돼 사본에서 지워 봐도 pack 크기가 거의 그대로였음. 히스토리 재작성 + force push가 필요해 보류

### 5. 커널 개발 전에 필요한 computer 기능 (2026-11-26 점검)
`kernel` 브랜치 기준. syscall / `iret` / fault(id 3, 4, 5) 진입은 `inttest` 전부 통과(11-25, alignment는 11-27, 11-28 PASS 58). 순서 제안: ③·④ → ① → 도구(에뮬레이터) → 첫 커널은 base-limit MMU로.

필수:
- [ ] ① **타이머 인터럽트**: 시간마다 IRQ를 내는 장치가 없음. `computer-32-test`의 외부 IRQ는 테스트 입력 `I-in`(→ `RS-64`)뿐이라 선점형 스케줄링 불가
  - MMIO 타이머(카운터 + 비교값 + en)를 IPU IRQ 선 하나에 연결, id 정하기
- [ ] ② **MMU 방식 결정**: `MMU-D`/`MMU-I`는 `MMU-BL`(`p-base`/`p-limit`)뿐. 지금의 "page fault"(id 3)는 limit fault. 페이징 / TLB / 공유 페이지 없음
  - 첫 커널은 base-limit(재배치 + 경계 검사)으로 할지, 페이징을 만들지
  - (?) kernel mode에서 MMU가 자동으로 꺼지는지, `pctl`로 직접 꺼야 하는지 확인 (커널 진입 코드가 달라짐)
- [ ] ③ **mask = 1일 때의 동기 예외 규칙** (`ISA.md` 2.2 "미정"): 핸들러 안의 fault / syscall을 어떻게 할지 (id 0 강제 진입 안). 커널 버그 하나로 바로 생기는 상황
- [ ] ④ **illegal-instruction trap**: 80–FF가 `nop`으로 실행되어 잘못된 곳으로 점프해도 trap이 나지 않음. `brk`를 trap으로 만들지도 같이 결정

있으면 좋음:
- [ ] `cache`(7E) / `atom`(7F): `cpu-32`에 관련 net이 없음(미구현으로 보임). `getabs`(7D)는 구현됨(2026-11-29, `ISA.md` 5절). 단일 코어 커널은 `int-level` mask로 임계 구역을 만들 수 있어 처음엔 없어도 됨. 사용자 lock은 `atom` 또는 syscall 필요
- [ ] 키보드 IRQ: 지금은 polling만. 있으면 입력 대기 중 다른 프로세스 실행 가능
- [ ] 저장 장치: 없음. 사용자 프로그램은 커널과 함께 `rom.bin`에 넣어야 함 (첫 커널엔 충분)
- [ ] 남은 회로 문제: `errors.md` 35번 남은 부분(syscall 수락 때 IRQ line 0 clear), 안 쓰는 핀 `INT_ker` / Ground인 `INT_vstr`·`INT_pstr`·`INT_ret` 정리

도구:
- [ ] **에뮬레이터 커널 기능** (`tools` 브랜치): `isa32emu.py`는 `halt`만 받고 `syscall`, `iret`, `ldexp`/`stexp`, `interst`/`interld`, `pctl`, MMU, IRQ가 없음. 지금은 커널 코드를 느린 dsim으로만 확인 가능. IRQ 타이밍과 MMU 규칙을 먼저 정해야 함
- [ ] 어셈블러: ABI 별칭(`kt0`/`kt1`/`at` 등, "다음 목표 3"), `-align`(부속별 1). `zero.32B, label`로 닿는 주소가 0x8000 미만이라 커널이 커지면 걸림

---

## 부속별 정리

### 1. 어셈블러 / 링커

내부 구조와 작업 규칙: `document/toolchain.md`.

- [ ] 복잡한 수식 사용 시 warning 출력?
- [ ] `-align [byte]` 플래그로 word 정렬 (값 생략 시 4바이트, `-align=8` 형식만 허용, 2의 거듭제곱만)
  - linker: 섹션 조각과 text/data/bss 그룹의 시작 주소를 맞추고, 그 사이는 0으로 채움
  - assembler: 크기가 4의 배수가 아닌 allocate 뒤의 데이터/라벨을 맞춤
  - `iotools::Terminal`에 값 생략 옵션 파싱 추가 필요
- [ ] 데이터 배치 한계: 4바이트보다 큰 allocate에 재배치 값이 들어가면 첫 워드만 패치됨, 크기가 4의 배수가 아니면 뒤 데이터가 정렬되지 않음
- [ ] ISA 이름·별칭: `jp`/`jpi`/`break`, ABI 별칭 — "다음 목표 3"의 "ISA 시트 동기화"
- [ ] (보류) LALR 파서가 테이블 충돌을 조용히 묻음 — `branch`, `factorial_norec`, `prime_old`(`program/archive`) parse 실패, 잘못된 소스가 엉뚱한 위치에서 실패

선택 사항 (처음부터 구현하지 않기로 함):
- [ ] 링커 longjmp / autojmp 축소
- [ ] 더 이상 축소되지 않을 때까지 "수식 계산"부터 반복

### 2. CPU

#### 인터럽트

##### 해야 할 일
- [x] `iret` — `inttest` 7a~7c PASS (11-16, `errors.md` 19~22)
- [x] ~`syscall` — 진입·복귀는 8a, 8b PASS (11-18, id 1, `errors.md` 23~24). "IPU가 가져갈 때까지 다른 인터럽트 마스크"는 테스트 없음
- [x] 외부 IPU 연결 — `computer-32-test.dig`(CPU + `IPU-test.dig`)에서 IRQ, `syscall`, `interst`/`interld` 동작
- [x] 권한 검사 배선 (kernel 브랜치에서 다른 exception과 함께): `ISS_kernel` → `DP_ker`(dispatch로 전달), `privilege-fault`를 TRAP으로. privilege fault id 4 (11-25, `inttest` 20b, 23c/23e/23g, `ISA.md` 2.2 "권한 검사")
- [~] id 0(panic/비상용) 진입 규칙과 회로 — level 0 칸 요청은 IPU가 id 0(level 31, `int-level` 0x9f, 복귀 PC = 다음 word)으로 바꿔 진입 (11-19, 21b PASS, `ISA.md` 2.2 "고정 id"). mask = 1일 때 동기 예외의 id 0 진입은 남음 (kernel 브랜치)
- [x] 인터럽트 테스트에서 나온 버그 고치기 (`errors.md` 25~31): fetch hold(반환 PC +4), 공용 stack 가산기 mux, 진입 때 `int-level`/`int-tmplv`, `syscall` 직전 IRQ 유실, 연속 `syscall`의 `iret`, `ld ; ld ; iret` stall
- [x] level 0 칸으로 `syscall`했을 때의 동작 정하기 — id 0으로 진입, R = `syscall` 다음 word (11-19, `int_sys0`에 id 0 handler 추가, 21b PASS)
- [x] 인터럽트 테스트 추가 (tools 세션에 요청, 11-18) — `inttest.py` 10d~10f, 14a~22 (`int_sysprev`, `int_sysirq`, `int_nest`, `int_iret2`, `int_iretpre`, `int_wpsys`, `int_sysmem`, `int_flc`, `int_user`, `int_sys0`). 결과와 XFAIL 원인은 `program/document/test.md`. 11번은 Fl_INT가 쓰이지 않아 SKIP: `syscall` 대기 중 IRQ, 중첩(`int-tmplv` 저장/복원), `iret` 주변 IRQ, 오분기 경로의 `syscall`, ld/st 직후 `syscall`, 11번(Fl_INT/Fl_JPU 같은 half)이 실제로 나는 프로그램, user mode `syscall`과 권한 trap, `int_pri[1]` = 0인 `syscall`
- [x] CLR(flush) priority 정리 — 예전 안은 JPU / MEM-FL > ERR(TRAP) > INT, 새 안(`todo.txt` "## flush")은 **ECLR > INT > JPU/MEM**
  - 영역: dispatch(issue, disp) / process(JPU·MEM: disp~commit) / commit(INT: com2, ECLR: com1~com2)
  - id 나이: issue > disp > processing > com2 > com1 (위가 새 것)
  - 10-23 작업본에서 `id-manager`의 `eclr` 출력과 `components/inst-sfcomp.dig`(A/B id·ep 비교 → `A_new`, `B_eq`, 지금 cpu-32에서 씀)가 들어감. `flush-mux`의 `E_acp`는 지금 회로에 없음
##### TRAP 재구성 후속 (2026-10-23, forward-test에서 가져옴)
forward-test의 TRAP 처리, exld/st 디코드(BLOCK·UMM 추가), `Fl_INT` → com1, `flush-mux`(trap 입력 제거, `clr_sel` 4비트), `id-manager-debug`, `regFile4`를 dev로 가져옴. 이전 회로는 `components/legacy/flush-mux-old.dig`, `components/legacy/trap-ref-old.dig`(dev 508f47c의 TRAP 블록).
- [x] `syscall` 뒤 명령이 지워지는지 확인 — `int_sys` 출력 `L… AH… hBCE`: `syscall` 뒤 `B`가 핸들러보다 먼저 나오지 않고 복귀 뒤 한 번만 나옴 (11-18)
- [ ] `runtests.sh`의 `_nh` 우회(calc, picalc, fill)와 knownbug 주석("halt after a branch") 정리, `haltbr`를 T 배열에 넣을지 결정 — halt 문제는 재현 안 됨, CLAUDE.md에서 삭제함 (11-07). `selfflush`는 T 배열에 들어갔고, knownbug는 17번 수정으로 SAME (11-27)
- [ ] `id-manager-debug` ECLR 우선순위: 두 commit 슬롯 모두 에러면 com2를 고르고 com1 commit을 막음 (dev는 com1 우선). 의도 확인
- [x] `Fl_INT`가 com1 기준으로 바뀜 — 인터럽트 flush id/ep가 맞는지 확인 (`inttest` 3a/3b/5 정밀 진입 PASS)
- [x] syscall / iret / trap 회귀 테스트 프로그램 작성 — `program/test/interrupt/int_*.asm` + `tools/dsim/inttest.py`. 추가 케이스는 위 "인터럽트 테스트 추가"

##### 문제: 인터럽트 수락과 trap이 동시에 발생
- 둘은 동시에 실행될 수 없음 → 수락을 되돌리거나 trap을 취소해야 함
- 그런데 trap은 이미 commit됨 → 수락을 되돌려야 하는데, 수락 되돌리기는 불가능
- → 파이프라인에서 수락 시점을 늦춘다

**해결책**
> **IPU는 현재 보내고 있는 인터럽트를 수락될 때까지 바꾸지 않는다고 보장한다.** (중요!)

CPU 쪽:
- 내부적으로 수락 — 파이프라인에 약간의 지연이 필요할 수 있음
- trap이 commit되었으면 취소
- 다른 commit 여부를 실행 전에 확인하므로 미리 검사 가능
- "인터럽트 비마스크 + trap commit" 구간에 있는지 래치로 판별

##### `syscall` 동작
1. 인터럽트 마스크
2. trap 실행
3. commit 시 인터럽트 언마스크

##### `iret` 동작 (2026-10-25 결정, 2026-11-16 시트로 변경, `ISA.md` 2.2절)
- `PC = mem[istack]; istack += 4`
- `int-level = int-tmplv` (level, mask, `ker` 복원). 전의 "IPU pop → `{이전 level, 이전 mode}`" 방식은 없어짐
- 직렬화: commit에 도달한 뒤 실행하고, 새 PC에서 다시 시작(오분기 flush와 같음)

##### 결정 사항 (2026-10-25)
- `int-level` = `{mask, level[3:0]}`, 수락 조건은 `{0, 요청 level} > {mask, 현재 level}` 비교 하나. 2026-11-16 시트에서 `ker`(bit 7)가 추가됨
- 진입 시 mask = 1 (ISR이 `kt0`에 `stack`을 저장하고 `stexp stack, istack` 할 때까지 중첩 금지). 해제는 소프트웨어가 함
- 복귀 level/mode: (2026-10-25) IPU 내부 스택(16칸) → (2026-11-16 시트) `int-tmplv` 한 칸. 진입 때 `int-tmplv = int-level`, `iret`에서 되돌림. 하드웨어가 메모리에 push하는 것은 PC 1 word(istack)뿐
- flag는 하드웨어가 저장하지 않음. `mov`/`ldexp`/`stexp`/`push`/`pop`이 flag를 바꾸지 않으므로 ISR이 `push flag` 하면 충분
- ABI: `at` = `gen[21]`(1개), `kt0`/`kt1` = `gen[22]`/`gen[23]`
- [x] IPU: level/mask 레지스터, `ldexp`/`stexp int-level` 경로. (`{level, mode}` 16칸 스택과 `iret` pop req/ack은 `int-tmplv` 방식으로 바뀌어 필요 없는지 확인)
- [x] CPU: mode 사본(디코드 권한 검사), `iret` 직렬화, 진입 시 istack push
- [x] (2026-10-26) `interst`(79)/`interld`(78) (2026-11-14에 78/79에서 맞바꿈), byte 3 = md(b7: vec=0, pri=1)|id(b5:0), 값 = `R[base] + imm` (`ISA.md` 5절). 어셈블러 완료(`interst R, m, vec | id`, `interld R, pri | id`, pseudo-mnemonic 없음). 회로: IPU의 vec/pri 쓰기·읽기 경로 동작(`inttest` 9). `interst` 바로 뒤 `interld`(직렬화)만 보는 테스트는 없음
- [ ] 미정: ~~`syscall`의 level/벡터~~ (11-18: id 1, level은 `int_pri[1]`, id 0은 비상용), `cache`/`atom` user 여부(보류), mask = 1일 때 동기 예외 규칙(`panic-vec`은 없어짐). `int-prev` EXT는 `int-tmplv`로 대신할 수 있어 보임

##### 인터럽트 처리 흐름
1. **인터럽트 신호**
   - `C_dt` → `C_ct`에서 신호 버퍼링?
   - 레벨 확인
   - 레벨이 더 높고 마스크되지 않았으면 인터럽트 실행, 아니면 수락하지 않음
2. **인터럽트 실행**
   - 마스크 설정
   - 레벨, 주소 등 저장
   - flush
   - FDI(fetch/decode/issue) 정지
   - 마지막 commit 대기
3. **마지막 commit 완료 & store queue 비었을 때**
   - inst-id 획득
   - store queue에 적재
   - 벡터로 점프
   - FDI 정지 해제
   - (2026-10-25) 마스크는 여기서 풀지 않음. mask = 1인 채로 벡터에 들어가고, ISR이 `stexp stack, istack` 뒤에 품
4. **메모리 처리**
   - ISC에 push
   - 명령을 valid로 설정 (store-buffer가 처리)

#### memory buffer 잡일
- [ ] **주소 계산 유닛(ACU) 통합** — ld/st는 다른 명령보다 드무므로 ACU 공유
- [ ] **메모리 offset 계산 추가** — 5:3 compressor로 lookahead하여 offset 포함
- [ ] **버퍼 크기 증가** — ACU 통합 시 st-buffer busy가 lda를 막거나 그 반대가 생김 → load/store buffer를 6~8로

#### RAW table
- [x] invalid flush (내용 비어 있음)

#### 회로 에러 (`document/errors.md`, 2026-11-29)
- [ ] 11번 후속(선택): self flush된 옛 load id가 commit됨(값은 regFile에 안 써서 안 보임). 옛 id commit과 다시 fetch된 load 사이 인터럽트, IO 주소 load(두 번 읽힘)는 확인 안 함
- [ ] 18번 후속: issue가 밀린 `ld.stack` base, stack 외 SC 레지스터 확인
- [ ] halt 후속: flush 뒤에도 `hlt`가 옛 값으로 남음 — 인터럽트/`INT_HALT`에서 쓰면 확인 (`HALT_PC`는 12-13에 없어짐)
- [ ] 16번: `res-station.dig`(non-debug, cpu-32.dig가 씀) `inst-wfile` 핀 연결이 밀림 — `res-station-debug.dig`에 손으로 맞춤(`sync-nondebug.sh`는 11-19 삭제)
- [ ] 14번 후속: store 응답을 끈 상태. 다시 켜려면 load-buffer 응답 조건에 `D_LD` AND 또는 mid 레지스터 앞 mux, 그 뒤 `ldstmix` 재확인
- [x] load-buffer forward가 폭을 보지 않음(`knownbug` k1~k3, `errors.md` 17번): store mask ⊇ load mask일 때만 forward, 아니면 replay (11-27, 55번)
- [ ] 59번 후속: ALU commit마다 범용 flag bit(08–1F)가 지워지는 것으로 보임 (ROB-FL `fl_i` bit 9–31이 Ground, 확인 안 함)
- [ ] fault 후속 (`program/document/test.md` int_fault): 같은 사이클에 겹친 fault의 우선순위, `syscall`/`iret` 중 data fault(회로 미처리)

### 3. IPU
- [x] 인터럽트 사전 요청
- [x] 인터럽트 순서 결정 — 현재 요청은 조정하지 않음?

### 4. MMU
- [~] 처음 구현 — `MMU-BL.dig`(addr/base/limit/md → addr_o, error), `MMU-D.dig`(MMU 2개, 임시), store-buffer/MMU outstanding (e9e045d)
   - [x] base-limit 구현 (확장 레지스터 `p-base` / `p-limit`). `error`는 page fault(id 3)로 진입 (11-25, `inttest` 23a~23h)
   - [x] alignment fault(id 5): store는 MMU 버퍼, load는 load-buffer에서 (11-27 ~ 28, `errors.md` 58번, `inttest` 24a~24f)
   - [x] getabs구현 (2026-11-29, dsim 확인. flag: zero = fault, neg = page, pos = addr; pos면 neg 무시 — `ISA.md` 5절 "`getabs`")
- [ ] 페이지 구현: 페이지 계산은 ld/st buffer 뒤에서 수행 → 버퍼 안에서 물리/가상 주소 분리

### 5. CACHE
- [x] MMU 장착, 0~8은 index, 9~40은 MMU 검사 (256byte page)
- [ ] D-CACHE
- [ ] I-CACHE
- [ ] L2-CACHE

### 미구현 / 미래 계획
- [ ] DMA
- [ ] VPU
   - [ ] CACHE 연동
- [ ] FPU

### 기타 미착수
- [ ] multi channel RAM
- [ ] fetch queue 추가 검토

---

# 완료

끝난 일과 설계 기록입니다. 원문 `fin?(fixed?)` 아래 항목(해결됨 / 설계 기록)도 여기로 옮겼습니다.

## 2026-11-22 ~ 11-29 (kernel 브랜치 → computer)
- [x] page fault(id 3), privilege fault(id 4): R = fault 낸 명령, 오경로는 trap 안 함 (`errors.md` 39~53, `inttest` 23a~23h, 11-25)
- [x] store-buffer forward: ROB-SC self flush 복구, 폭(17번), 다음 word 비교, byte offset (`errors.md` 54~57, `ststld`, `straddle`, 11-27)
- [x] 자연 정렬 + alignment fault(id 5) (`errors.md` 58, `inttest` 24a~24f, 11-27). load 쪽은 load-buffer 경로로 (2d1eb60, 11-28)
- [x] `pop flag` 바로 뒤 ALU의 flag (`errors.md` 59, `flagpop`), stack 쓰기도 같은 처리 (`stackmov`, 11-28)
- [x] hex 출력 루프 deadlock: flush 사이클에 JPU로 들어간 오경로 `ret` 제거 (`errors.md` 60, `carry-loopshow`, 11-28)
- [x] carry 규칙 확정(`ISA.md` 4절)과 에뮬레이터 carry 명령, `program/test/carry.asm` (11-27 ~ 28)
- [x] `getabs`(7D) 구현, kernel 명령으로 (`ISA.md` 5절, 11-29)
- 11-28 기준 `runtests.sh` SAME 18, `inttest` PASS 58

## 2026-10-24 ~ 11-07
- [x] 회로 에러 11번 확인(값이 안 보임), 18번(`st.stack` base가 더 젊은 stack 값) 수정 — `st.stack`이 PCA 사용 (11-07, `program/test/memory/selfflush.asm`)
- [x] `halt`가 분기보다 먼저 실행되는 문제 재현 안 됨 — `program/test/haltbr.asm` H1~H10, CLAUDE.md에서 삭제 (11-07)
- [x] 회로 에러 15번 최종 수정 — `flushstall` 모두 PASS (11-05)
- [x] CPU 전체를 한 클럭 에지로 (bf78b59). 실행 유닛을 `C_ct` → `C_dt`, 키보드 클럭 glitch 수정
- [x] store-buffer / MMU outstanding 요청 (e9e045d), MMU-BL / MMU-D (f7f0758, 87711cc)
- [x] 회로 에러 1~10, 12~14번 수정 (`document/errors.md`). runtests 9개(selftest z1~3, memtest, memtest2, fill, calc-halt, calc, picalc)가 에뮬레이터와 같음
- [x] trap/halt 뒤 명령 flush, selftest Y 재시작(`00000035`) — selftest가 에뮬레이터와 같음 (11-05)
  - 당시 기록(10-23): 예전엔 trap이 디코드되면 flush-mux의 trap 입력(`clr_sel`=8)이 뒤 명령을 flush했는데, 이 경로를 없애고 대체 로직이 없음
    - dsim: `A 출력; halt; B 출력`이 dev는 `A`, 지금은 `AB`. `test/selftest`의 Y(halt) 뒤 "출력되면 안 되는" `!`가 출력됨
    - 미커밋 작업본(`E_acp`/`eclr`/`inst-sfcomp`, 2026-10-23 dsim): `A; halt; B`가 아무것도 출력하지 않음, selftest는 V에서 멈춤, calc는 `1+2` 결과가 깨지고 배너를 다시 출력. 3b97a39(커밋본)는 calc·pi 정상
- [x] `rol`/`roli`/`ror`/`rori` 회로 확인: 보통의 32비트 회전, 회전량 mod 32. 에뮬레이터에 추가, `program/test/rotate.asm` + runtests `rotate` (11-05)
- [x] 어셈블러 버그 3건 (11-05, `tools` 3b5217f). 바깥 `computer 32 (new)/bin`에 배포됨. 기존 프로그램 44개 출력이 수정 전과 같음
  - 중첩 `#include`가 그 `#include`가 적힌 파일의 디렉터리 기준 (`#include` 토큰의 fileId로 찾음)
  - `gen[n]`/`reg[n]`의 상수 n > 24면 `register index out of range (0..24): gen[25]`
  - global/extern 오류 메시지에 키워드 대신 이름 (`global symbol is not defined in this file: foo`)
- [x] 레포 밖 정리: 상위 `computer 32 (new)/src` → `archive/src`
- [x] `fix/parser-comparator`: push됨, dev에 포함
- [x] dsim: Patch.java 제거, 경로를 스크립트 기준으로 (3a592e1). `runtests.sh` 회귀 스크립트
- [x] `components/legacy/`로 안 쓰는 회로 이동, `regFile4` → `regFile` (2026-10-31)

## Boot-sequence | 외부 ROM (2026-10-17 ~ 18)
- [x] 외부 RAM (테스트용) — `components/ram-test.dig`
- [x] 외부 ROM — `components/rom-test.dig`. `ld1`이 `D_ST`에 연결돼 있던 버그 수정
- [x] 메모리 맵 확정 (`boot/src/boot.asm` 머리 주석)
  - RAM `0x00000000`, key/term `0x04000000`, display `0x08000000`, ROM `0xFC000000` (bit 31:22 == 0x3F0 디코딩)
  - boot ROM `0xFFFFFF00` (64 word, 명령 전용) — reset PC
  - 2026-12-19 시트에서 memory map이 바뀜(IO는 `0xFF000000`부터, ROM `0xFFF00000`, timer/disk 추가): `ISA.md` 7절
- [x] 부트 코드: ROM의 dlnk 헤더(시작 주소, 길이)를 읽고 프로그램을 RAM으로 word 단위 복사, `block` 후 시작 주소로 점프
- [x] 툴 지원: `dlnk` 출력에 8바이트 헤더(시작 주소, 길이), `-raw`(헤더 없음), `-start <label>`. 진입 프로그램은 `global _start` + `.text` 첫 줄에 `_start:`
- [x] BTB 버그 수정: 예측 taken 분기가 target+4를 fetch하던 문제
- [x] 완료 기준 (add_terminal): 리셋 → boot ROM → ROM의 add_terminal을 RAM으로 복사 → 실행. 12+34=46, 999+1=1000, 65535+65535=131070 확인 (2026-10-17, headless sim)
- [x] 완료 기준 (calc): 같은 경로로 회로에서 실행, 출력이 에뮬레이터와 같음 (2026-10-18)

## PC-mux 최적화 (2026-10)
- [x] next-PC 소스 정리: PC+4, BTB 예측 target, RAS(ret), JPU 오예측 수정 target, flush/rollback PC, 인터럽트 벡터, (boot reset vector)
- [x] 우선순위 정리 (예: reset > 인터럽트 > flush/rollback > RAS > BTB > PC+4)
- [x] 우선순위 인코더 + 단일 mux 구조로 재구성 (직렬 mux의 critical path 제거)
- [x] 자주 쓰는 경로(PC+4, BTB)를 mux 마지막 단에 두어 지연 단축
- [x] 완료 기준: 분기/call/ret/flush 테스트 통과, mux 단 수(gate 수) 감소

## Git / 저장소 정리 (2026-10-22 ~ 23)
- [x] `assembler-linker` 리포(`computer 32 (new)/src`)를 히스토리째 `tools/`로 합침 (f288c44). exe는 `bin/`, `log/`·`tools/build/`는 git에서 제외
- [x] `tools/test/program` 중복 정리 → `program/archive/`
- [x] `tools/CLAUDE.md`(src 작업 기록): 유효한 내용은 `document/toolchain.md`와 루트 `CLAUDE.md`로 옮기고 삭제
- [x] `tools/todo.md`, `tools/BUGS.md`: 남은 항목은 "부속별 정리 1. 어셈블러 / 링커"로 옮기고 삭제 (BUGS 3건은 전부 수정된 상태였음)
- [x] `tools/README.md`, `tools/CLI.md`: 구현 규칙은 `document/toolchain.md` 5절로, `SYNTAX.md`는 `document/SYNTAX.md`로 이동, README 삭제

## 메모리 폭 (바이트 주소 / 리틀엔디안)
회로 측정. 자세한 내용은 `ISA.md` 3절.
- [x] 메모리는 바이트 주소 + 리틀엔디안, 비정렬 접근 가능 (2026-10-17)
- [x] `ld`는 레지스터 모드(`D_MD`)로 폭 결정: `32B`/`16L`/`8L`/`8H`. 부분 load는 나머지 비트 유지 (2026-10-17)
- [x] store가 `D_MD`를 항상 0으로 내보내던 버그 수정 — `st .8L`/`.8H`는 1바이트, `.16L`은 2바이트만 씀 (2026-10-18 재확인)
- [x] `set`의 모드 동작 확인: 모드의 비트만 쓰고 나머지 유지. `S16L`/`S8L`/`S8H`는 `16L`/`8L`/`8H`와 같음 (2026-10-18). 에뮬레이터도 같게 수정

## 소프트웨어 (2026-10-17 ~ 18)
- [x] 문자열을 전부 바이트 문자열로 전환 (1 바이트 = 1 글자, 0으로 끝남): `io`, `floatingpoint`, `calc`, `picalc`, `test/selftest`
  - `io_printb`/`io_printlnb` 삭제, 바이트 읽기 매크로 `IO_LDB` / `FP_LDB`
  - 에뮬레이터 테스트: io_test, fp_test, pi_test 모두 ALL PASS
- [x] 에뮬레이터를 `tools/emu/isa32emu.py`로 이동, 리틀엔디안 / 바이트 주소 / dlnk 헤더 지원
- [x] 어셈블러에 확장 레지스터 `int-level`(ex-4) / `p-base`(ex-5) / `p-limit`(ex-6) — `intlevel` / `pagebase`(`pbase`) / `plimit`(`pagelimit`), id 3 / 4 / 5 (2026-10-18)
- [x] `boot.asm` 머리 주석 `org 0x3FFFFF` → `org 0xFFFFFF00`
- [x] Digital 회로에서 실행 (boot ROM → 외부 ROM → RAM, headless sim, 2026-10-18) — 출력이 에뮬레이터와 모두 같음
  - io_harness: 백스페이스, 넘치는 입력, `'\r'` 포함 전체 출력 일치
  - calc: `1.5*(2+-0.5)/4` = 0.5625, `2/3` = 0.6666667, `1+*2` 오류 위치, `q`
  - picalc: `0 20` → `3.` / `0: 1415926535 8979323846`

## 어셈블러 / 링커
### 어셈블러
- [x] `#include`
- [x] `#ifdef`
- [x] `#ifndef`

### 링커
원문 당시 "stack machine not ready" → 현재 `tools/linker/stackmachine.hpp` 존재, `dlnk` 동작.

- [x] 오브젝트 읽기
- [x] 식별자(label / const) 로드
- [x] 섹션 합치기
- [x] bss 확장 (`-padbss`)
- [x] 섹션 타입별 정렬
- [x] 수식 계산
- [x] 변수 위치 지정 / 매핑
- [x] 바이너리 합치기
- [x] 결과 출력

## CPU
### ISA 정리
- [x] NMI 제거 (?)
- [x] trap-flag 제거 (?)
- [x] ISA 재배치
- [x] reg ext 및 flag 정리

### 메모리 이슈
- [x] `FL_MEM`이 1사이클 길이라 생기는 오류 — 또 다른 랜덤 버그
  - 원인: LD-buff SR-latch 문제
  - 키보드는 클럭 ROM으로 입력, enable/disable도 클럭 동기 → start/input이 자동·동기화됨
  - 관련 커밋: d318db0 "fix ramdom loading bug"
- [x] ld/st 동작 불량 → queue 재구성 → **age matrix로 해결** (69c485a, 24df657, 6b8b02b)

> 메모리 쪽에 매우 큰 문제가 있었음 (원문 메모)

**age matrix 설계**
- store buffer: 4x1? / load buffer: 4x2? 또는 없음?
- load buffer는 엄격한 순서가 필요 없음 (어차피 CPU가 소비) → 가능한 것부터 처리
- store buffer는 엄격한 명령 순서 필요 → 명령 순서 비교? 예약 시 age matrix?
- 비트 의미: 현재 항목이 더 오래됐으면 1, 아니면 0 (편의상 자기 자신은 1)
- id가 retire되면: 모든 모듈에서 그 id 라인을 1로 (동시에 들어오는 새 id는 제외)
- 새 id가 예약되면: 해당 모듈의 자기 자신 외 모든 id를 0으로

### LD / ST buffer
- [x] 메모리 접근 가능 여부 검사와 commit 지연용 ld/st buffer
- [x] st buffer에서 저장된 데이터 forwarding용 읽기 기능

**LD buffer**
- 필드: `addr`(32b), `data`(32b), `Avalid`(주소 준비), `Dvalid`(데이터 준비), `inst-id` & `epoch`(비교용)
- issue 시: dispatch된 명령에 버퍼 할당
- 주소 로드 (일반 FU ld와 동일 구조): 해당 버퍼에 lda addr, `Avalid` = 1
- 데이터 로드: 해당 버퍼에 lda data, `Dvalid` = 1
- `Avalid`면 유효한 lda를 id 순서로 포트에 송출 (원래 store-buffer queue 사용 → 현재 age matrix)
- `Dvalid`면 유효한 lda를 id 순서로 ROB에 송출

**ST buffer**
- 필드: `addr`, `data`, `inst-id`, `valid` (점유 중이고 올바른 inst-id가 적재됨, dispatch 사이클에 설정)
- issue 시: dispatch된 명령에 공간 할당, `valid` = 1
- dispatch는 (현재로선) 한 번에 하나만
- data/addr 수신 시: 선택된 레지스터 세트에 기록, data/addr 동시 적재 가능
- commit 시: 해당 데이터 세트를 출력하고 버퍼에서 제거
- 엣지 케이스: load / store가 동시에 버퍼에 push됨

### call & ret
- [x] **call synchronizer** — jmp와 stack을 dispatch, commit 동기화
- [x] **SCS rollback** — 이중 인코더 rollback 메커니즘 추가
- [x] **return sequencer** — stack을 ret 모드로 dispatch, stack 명령 완료 후 jmp dispatch
  - jmp dispatch는 2사이클 뒤에 일어나야 함
  - JPU에 busy 신호 전송 필요 → 타이밍 예측 가능
  - JPU 담당: `call` / `ret` / `jmp` / `ijmp`
  - 대안: JPU 유휴 시간 사용 (효율 저하)

**아이디어**: 현재 dispatcher를 uop-dispatcher로 업그레이드
- **채택**: dispatcher에 valid buffer를 하나 더 두어 2-uop 명령을 받도록 함
- 일반 1-uop 설계는 single mux / double gate 구조로 mux 수 절감

### ALU & 기타 FU
- [x] 명령 검증(instruction validator) 회로 — ALU 근처에 테스트용 배치, 동작하는 것으로 보임

### Return Address Stack
- [x] 4 모듈 speculative RAS
- [x] 8 모듈 architectural RAS

### jmp function unit (JPU)
- 점프 주소와 조건 계산 유닛
- 향후 여기에 분기 예측 추가 가능

### BTB & 분기 예측
- 크기 16
- 데이터: 2비트 예측기 (weak ← 0, 1, 2, 3 → strong), 12비트 PC tag, 4비트 index
- 오예측 시: index = `PC[5:2]`에 현재 PC, target, predictor 기록, tag = `PC[17:6]`

**JPU 로직**
```c
if (BTB_V && BTB_TAR == R_TAR) {
    if (R_J) BTB_PRED++;
    else     BTB_PRED--;

    if (BTB_J != R_J)
        FLUSH();

    BTB_ST();
} else {
    if (R_J) {
        BTB_OVERRIDE();
        FLUSH();
    } else {
        if (BTB_J)
            FLUSH();
        BTB_PRED--;
    }

    BTB_ST();
}
```

### flush & rollback
CPU의 추측이 틀렸을 때 발생. store-buffer는 commit 이후에만 쓰므로 flush 로직 불필요.

- [x] **wrong-speculation 상태** — id-dispatcher에 추가
  - com1 명령에 wrong-spec 플래그가 있으면: com2 비활성화, 현재 inst-id로 flush & rollback 호출 (파라미터 id보다 **큰** 것을 비교)
  - ROB는 별도 비교/삭제 회로 불필요 — id-generator가 되돌아가면 commit 전에 올바른 데이터로 덮어씀
- [x] **flush 메커니즘**
  - fetch/decode/issue valid-buffer 리셋
  - 호출된 명령 이후의 모든 명령 취소 (비교기 다수 필요)
- [x] **rollback**
  - architectural 상태 복원
  - speculative 상태 버퍼를 architectural 상태로 채움
- 타이밍
  - rollback과 flush는 동시에 발생
  - fetch valid-buffer는 PC 준비 시점(rollback & flush 1사이클 후)에 켜짐
  - valid-buffer 자체 on 신호 버퍼가 1사이클 지연을 더할 수 있음 → 그 경우 rollback/flush로 직접 활성화

## 커밋 히스토리 요약 (dev 브랜치, 오래된 순)

| 구간 | 커밋 | 내용 |
|---|---|---|
| 초기 단계 | 1809f1c ~ dcf7cad | 초기 커밋, flush 시스템 최초 구현, 파일 구조 정리, FU/store-arbiter/id-manager에 flush 로직 |
| 파이프라인 기본 구축 | fc528fd ~ b387b50 | LDB clear 유틸, branch 로직 |
| CPU 2차 반복 | 238bc55 ~ 5323b13 | cpu no2 부분 동작, 메모리/스택/id-generator/jmp 버그 수정 |
| 문서 | 3668f89 | 초기 readme |
| call/ret 전면 개편 | 689a6ef ~ 3368760 | JPU 오분기 수정, push 추가, stack flush 메커니즘, ret 오류 수정 |
| CPU 동작 확인 | 34e0e76 ~ f2d33a2 | cpu 동작 시작, branch commit / phantom store 수정, forwarding 이슈 발견 |
| block / 레지스터 | ccd0a41 ~ 4f2865a | block 테스트, add_terminal.txt 검증, 레지스터 슬라이싱 수정 |
| 대형 안정화 | 48bdd24 ~ 59e713a | ALU / 메모리 flush 수정 ("아직 문제 많음") |
| queue → age matrix | 69c485a ~ 24df657 | load/store buffer ordering을 age matrix로 전환 |
| 문서화 | 8afa9ee | CLAUDE.md / CLAUDE.ko.md |
| 빌드 / 파서 | 6b8b02b ~ 734c6a4 | 메모리 동작 확인, gcc/msvc 차이, 파서 closure 비교자·hash-order 버그 |
| 반복 버그 수정 | 5c33449 ~ da2d07e | 랜덤 로딩 버그, stall 문제 일부 수정 |
| 정리 | 32db929, f628a96 | 테스트 / 누락 커밋 |
| CPU 수정 완료 | 80dae21 ~ 5b7e6ba | "cpu finally fixed!", cpu-32 업데이트 |
| block/halt, call-with-base, 인터럽트 | a2fee40 ~ 858bfda | block/halt 추가, call base 겸용, 인터럽트 구현 시작 |
| 부동소수점 / 툴 재구성 | f5c62b6 | floating point 라이브러리 추가, tools 구조 정리 |
| headless sim 버그 수정 | ed2b121 | headless sim으로 찾은 cpu-32 flush/rename 버그 수정, calc / dsim 추가 |
| test RAM/ROM, boot 이미지, picalc | 4a48323 | 외부 RAM/ROM 테스트 회로, boot 이미지, picalc, todo.md |
| boot / 바이트 주소 | 9af475e | bootloader, ROM·BTB 수정, 바이트 문자열 전환, 에뮬레이터 이동 |
| todo / ISA 정리 | 1088d9e | todo 완료 탭, ISA 문서 갱신 |
| 툴 리포 병합 | f288c44 ~ 508f47c | assembler-linker를 `tools/`로, exe는 `bin/` |
| TRAP 재구성 | 3b97a39 | forward-test의 TRAP·exld/st·flush-mux·id-manager·regFile4 가져옴, halt 문제 발견 |
| decode / flush 우선순위 | d7ed1ea, 603bda3 | issue/disp enable로 decode 게이트, flush 우선순위, 인터럽트 sequencer 배선 |
| 회로 이름 / dsim | b094f10 ~ 39bdc63 | `cpu-test.dig`로 이름 변경, dsim 옵션·스크립트, ISA ABI 문서 |
| INT-MMU | f7f0758 ~ 87711cc | `interst`/`interld`, MMU-BL, MMU-D, store-buffer8-debug |
| outstanding / 한 클럭 | e9e045d ~ ee41224 | store-buffer·MMU outstanding, tools merge, CPU 전체 한 클럭 에지 (computer) |
| cpu-merge | db2ea18 | outstanding stb/bus/MMU를 한 클럭 CPU에 합침 (buff-outstanding, WIP) |
