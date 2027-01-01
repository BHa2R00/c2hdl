# TODO：rv32i/rv32im 回归 + arch=arm / m68k / msp430 全支持与横向性能对比

本文件是**执行计划**；架构语义规范与原始复选项保留在 `ARCHTODO.md`（原 TODO.md 改名）。
本机基线（2026-12-31，main @ 5726a27，工作目录 `/home/ftp/tmp/c2hdl_vib`）。

## 0. 已核对的现状

工具链（均已安装）：
- riscv32-unknown-linux-musl 16.2.1 (20260926)；riscv32-unknown-elf 16.2.1 (20261212)
- arm-none-eabi 16.2.1；msp430-elf 16.2.1；m68k-unknown-elf 16.2.1（均 20261212，m68k 有 softfp libgcc）
- iverilog 13.0、host cc 16.2.1、sbcl 存在；git 远端已配，私钥 `./c2hdl_worker1.key`（未跟踪）

转换器现状：
| 目标 | parser | `--opt` | `--opt1` | `--axi` |
| --- | --- | --- | --- | --- |
| rv32e/em/i/im/rv64i | 有 | 稠密 `mealy_state` 超状态调度 | 有 | 有 |
| arm (armv4t-a32) | 有 | 稠密 `mealy_state` 超状态调度 | 有（无标志单寄存器指令） | 有 |
| msp430 | 有 | 稠密 `mealy_state` 超状态调度 | 有（当前例子的转发统计为 0） | 有 |
| m68k | 无 | - | - | - |

（本表已更新：arm/msp430 的 `--axi`、`--opt1` 都已实现并进入回归，
见 §5.2 / §7。）

已复现的缺口（下面几条是开工时的记录，逐条状态见 §4–§8）：
- rv32im `prime`：`rem` 未映射 → `warning: unmapped instruction at 00000528: rem`，被发成 NOP。
- GCC 拒绝 `-march=rv32mi`（first ISA subset must be e/i/g），c2hdl 也没有 rv32mi 目标名。
- arm：因 example 的 `main` 位于 `#ifdef SIM`，按 `-u main` 链接得到空 `.text`（“no objdump instructions found”）；fibonacci/tea/helloworld/jal_symbol 用正确入口可以转换。
- msp430：`cmp` 存储器目的（directed/binarysearch/levenshtein）、`xor` 存储器目的（insertsort/quicksort）、`call` 非数值目标（helloworld 0x528）均报 unsupported。
- 生成的 testbench 不模拟 tty/stdio，`helloworld`/`prime` 的 `while(1)` + fprintf/scanf 无法自然结束。
- 现有脚本只覆盖 rv32e；`test-ilp.sh` 依赖已弃用的 Lisp 与 SBCL，并就地改写 `example/*_tb.sv` 的 pc0/ra0 字面量。

example 清单（11 个 .c）：
- `directed.c`：可移植、无 SIM 守卫，宿主机 golden 在 `tests/golden_directed_out.c`（29 个值）。
- `fibonacci/binarysearch/insertsort/levenshtein/quicksort/tea.c`：`main` 在 `#ifdef SIM` 内，算法函数为全局符号；SIM 下 `random()` 读 `/dev/urandom`，不可复现。
- `helloworld/prime.c`：交互式（stdout/stdin 在 0x3000/0x3004）。
- `jal_symbol.c`：无 main，入口 `target_fn`。
- `pqivf.c`：4096 行，非 SIM 只导出 6 个 `pq_hw_*` 包装（26~141 条指令）；`main`/fopen 在 SIM 内。
- `example/*.o.s`、`example/*_tb.sv` 是 rv32e 遗留产物。

## 1. 待确认问题（先回答，再动手）
- [x] “rv32mi”是否就是 `rv32im`？（GCC/c2hdl 没有 rv32mi）按 `rv32im` 执行。
- [x] library-only 例子与交互式例子（helloworld/prime）的回归判定口径。
      **采用**：每个 example 一个 `tests/drivers/*_driver.c`，`#include` 未改动的
      example 源码，用固定输入调算法函数并把结果写进 `hw_out[]`；宿主机编译同一
      driver 产生 golden，设备侧只比较最终 RAM。`--gc-sections` + `-u hw_entry`
      使 `#ifdef SIM` 下的交互式 `main`（含 `/dev/urandom`、`fopen`）整体被丢弃，
      所以设备侧反汇编里没有任何 `fopen`/`urandom`（已核实：
      `.c2hdl-regress/rv32e/binarysearch/gc.o.s` 计数为 0）。`helloworld` 与
      `prime` 仍然是交互式程序，不进入本 harness。
- [ ] pqivf 是否纳入本轮回归（只测 6 个内核包装？）。
      **本轮未纳入**：非 SIM 路径只导出 6 个 `pq_hw_*` 包装。原先记录的
      `size_t`/`string.h` 冲突已不存在——`tests/drivers/stub/string.h` 现在是空
      头（memcpy/memset 移到 `support_hwstring.c`），example 自备 `size_t` 不再与之
      冲突。但 pqivf 仍无法在 c2hdl 上编译：非 SIM 分支 `#include "string.h"` 后
      直接调用 `strlen`/`memcpy`，而空 stub 不再提供原型，`-Werror=implicit-function-declaration`
      下报 2 处隐式声明错误。纳入回归需给 pqivf 补声明或单独的 include 路径。
      留到后续决定。
- [x] “所有并行化优化”在新目标上是否包含 `--opt1`。**理解为包含**：
      rv32 之外的目标都实现了 `--opt1`（msp430 见 §7、arm 见 §5.2），
      回归对 rv32e/rv32i/rv32im/msp430/arm 都跑 `opt1` 档，不再有
      `opt1=unsupported`。
- [x] “默认使用 axi”是指回归 harness 强制 `--axi`，而 c2hdl 默认接口仍为 native。
      **采用**：`tests/regress.sh` 的 `AXI` 默认是 1（跑 `--axi` 变体），
      `c2hdl` 本身的默认仍是 native 接口。
- [x] 性能口径：**全部报告**，见 `PERF.md`（每 example 的指令数、超状态数、
      最大超状态长度、opt1 转发/死写统计、base/opt/opt1/opt+axi 周期、HDL 行数）。

## 2. 通用纪律
- [x] 所有构建产物留在工作目录内（`.c2hdl-regress/`、`.c2hdl-arch-test/`、
      `.c2hdl-test/`，均已在 `.gitignore`），不 cd 到工作目录外；`/tmp/probe.pOIL`
      此前已不存在（本机 `ls` 确认）。
- [x] 不提交 `c2hdl_worker1.key`（`.gitignore` 已覆盖）；没有放宽比较、删指令或把未知指令变 NOP：
      `tests/regress.sh` 对任何 `unmapped instruction` 警告直接判 FAIL。
- [x] 每阶段小提交并 push `main`（`origin/main` 已同步；以 `git log` 为准）。
      README 支持矩阵已更新；`ARCHTODO.md` 的复选项已按实测回填（见 §3）。
- [x] 记录真实命令/工具链版本/周期数；未运行项不标完成。命令与版本见 `PERF.md` 头部。
- [x] 先做控制组：`test-arch.sh rv32` / `test-c2hdl-quicksort.sh` / `test-c2hdl-layout.sh`
      在改动前后都 PASS（quicksort 41317->33189）。

## 3. 步骤 2：TODO.md → ARCHTODO.md
- [x] `git mv TODO.md ARCHTODO.md`（保留规范全文与既有复选项），本文件成为新的 TODO.md。
- [x] 后续引用规范一律指向 `ARCHTODO.md`；完成项回填到 `ARCHTODO.md` 复选框。
      已回填：157 项里 85 项标 `[x]`、72 项仍 `[ ]`。只勾有实测依据的条目；
      仍开放的包括 m68k 全部、
      flags 读写元数据与活性判断、微步骤 substep 调试编号、
      MSP430 `pc/sp/sr/cg` 别名与 SP 字节自动递增规则、m68k 的
      `c2hdl.sh`/`test-arch.sh`/linker script、`ARCHTODO §8.2/§8.3` 定向 fixture。

## 4. 步骤 1：rv32i / rv32im 在 example 下的全部 c→hdl 仿真回归
4.1 转换器
- [x] 修复 rv32im `rem/remu`（以及复查 `div/divu/mul/mulh` 的符号性、除零、溢出语义）。
      已修：`rem/remu` 加入 binary 表；`div/divi/rem/remi` 走 `$signed` 操作数，
      `divu/remu` 保持无符号。HEAD 复现：`warning: unmapped instruction at 0000064: rem`。
- [x] 确认 rv32i、rv32im（-mabi=ilp32）在 `--no-opt/--opt/--opt1/--axi` 四模式下都能生成且无 NOP 警告，`--opt1 --axi` 组合可用。
      8 example x 3 目标（rv32e/rv32i/rv32im）x base/opt/opt1 x native/axi x 固定/随机 ready 全通过。
4.2 测试基建
- [x] 扩展/新增 harness（如 `test-rv32.sh`）：任意 `-t` rv32i/rv32im、per-example 入口、内存种子 golden、可选 `--opt1`/`--axi`、默认跑全部 example。
      新增 `tests/regress.sh` + `tests/drivers/*_driver.c`（含 `support_hwstring.c`、
      `support_softdiv.c`）。rv32e 无 multilib：libgcc 是 rv32i 构建，链接期 ISA 冲突，
      用链接探针判定后改用源码内建软除法（`__udivsi3/__umodsi3/__divsi3/__modsi3`）。
- [x] 为每个 example 固化“入口 + 输入初始化 + 期望值 + 结束条件”。
      每个 example 一个 `tests/drivers/<x>_driver.c`：`#include` 未改动源码 + 固定输入
      + 写 `hw_out[]`，`HW_HOST_MAIN` 下编出宿主机 golden。逐条：
  - directed（现有 golden 29 值，全档位 + axi + 随机 ready）——**已覆盖**，
    `test-arch.sh` 对 rv32/msp430/arm 三目标都跑，本机实测三目标 29 个值全部匹配。
  - fibonacci：**已覆盖**。driver 直接给 `counter_t` 赋 k=16/a=0/b=1，不依赖内存初值，
    所以“全零空跑”的问题不再存在。
  - binarysearch / insertsort / quicksort / levenshtein / tea / jal_symbol：**已覆盖**，
    每个都有 driver（固定输入 + `hw_out[]`）。`jal_symbol` 的真实入口是 `target_fn`，
    由 driver 的 `hw_entry` 转调。
  - helloworld / prime：`prime` **已覆盖**（driver 只调 `primep`，不碰交互循环）；
    `helloworld` 仍是纯交互程序，不进入 harness（§1 的结论）。
  - pqivf：**仍未纳入**，原因见 §1（`pqivf.c` 自己 typedef 了 `size_t` 再
    `#include "string.h"`，与 `tests/drivers/stub/string.h` 冲突）。
- [x] 去掉 `/dev/urandom` 依赖：不需要改 example。`--gc-sections` + `-u hw_entry`
      把 `#ifdef SIM` 下的 `main`/`random()` 整个丢弃；已在
      `.c2hdl-regress/rv32e/binarysearch/gc.o.s` 核实 `fopen`/`urandom` 计数为 0。
- [x] 生成的 tb 断言全开并通过：`asm_known(pc)`、地址越界、ready 反压期间请求稳定、
      valid 在握手后清除；`tests/regress.sh` 把任何 `$fatal` 判 FAIL。
4.3 执行
- [x] rv32i 与 rv32im 各跑：base/opt/opt1 × 固定/随机 ready × native/`--axi` 全通过，
      最终 RAM 与 golden 一致，0 条 NOP 警告（`bash tests/regress.sh all`，本次 40 PASS）。
- [x] 记录每个 example：指令数、超状态数、最大超状态长度、base/opt/opt1 周期 → `PERF.md`。
- [x] 重跑并记录现有 rv32e 控制组结果（不退化）：`test-arch.sh rv32`、
      `test-c2hdl-quicksort.sh`、`test-c2hdl-layout.sh` 全 PASS（quicksort 41317->33189）。

## 4.4 本轮顺带修复的既有缺陷（非计划项）
- `jr 20(t1)` 形式（`levenshtein` 唯一出现）：旧代码只发 `pc <= 20`，丢了基址寄存器。
  现在 `jr` 带两个操作数时发 `pc <= $signed(off) + $signed(base)`；`emit_control_instruction`
  从 body 的 `pc <= <expr>;` 读回目标表达式，不再假定目标是一个裸寄存器。
  `--opt1` 的寄存器读写分析改为统一扫 body（`ret/jr` 一并覆盖）。
- `--opt1` 转发正确性：定义是一段“扁平文本”，在拼接点求值。若该定义会被写入、
  或其文本提到的寄存器在拼接前被改写，就不能再拼接（`forbid` 集合 + 定点迭代）。
  旧代码会把 `slli a4 a4 2` 之后的 `a4` 再拼进下一条 `$unsigned(a4)`，移位两次；
  `insertsort` 因此越界读 `0x202c`，`quicksort` 18 处结果不符。

## 5. 步骤 2.1：arch=arm 完整支持 + 并行化优化 + 回归
5.1 覆盖与正确性（见 ARCHTODO §4）
- [x] 用正确入口重新编译全部 example，产出 ARM 指令覆盖清单，逐个补齐或明确报错。
      清单由 `test-arch.sh` 的 `arm_coverage` 自动产出并校验：8 个 driver 的
      ARM 镜像共 **74 个不同助记符 / 843 条指令 / 17 个 `.word` 字面量**，
      全部能被 `arm_is_base()` 显式解码（剥掉条件后缀和 `s` 后缀后），
      无 Thumb、无 VFP/NEON/ARMv5+，每条指令严格 4 字节
      （唯一的跨步空隙是 `.text` 内的字面量池，逐槽核对为 `.word`）。
      未建模的助记符**显式报错并退出 1**：已实测 `umull`/`smull`/`vadd.f32`/`blx`
      都报 `mnemonic not modelled by the ARMv4T backend`，不是 NOP。
- [x] 复核语义：NZCV 边界、`s` 后缀、谓词、移位操作数、`pc+8`、
      pre/post-index+writeback、`stm/ldm/push/pop`、`bl/bx`。8 个 example 的
      宿主机 golden 在 rv32/msp430/arm 三目标全部匹配（`bash test-arch.sh all`），
      这是覆盖这些语义的实测依据。`umull/smull` 在这 8 个镜像里**不出现**；
      出现时由 `arm_decode_opcode` 显式拒绝（见上一项实测）。
5.2 优化（任务要求的“相应所有并行化优化”）
- [x] 让 ARM 走与 RV32 相同的稠密 `mealy_state` 超状态调度。
      `--opt` 下 ARM 改用稠密 `mealy_state` 调度（与 RV32/MSP430 共用
      `emit_state_body`/`emit_baseline_group` 的 dense 路径）：纯寄存器直线段
      合并成一条阻塞链，访存/控制指令保持非阻塞 ready 握手，`pc` 变成
      `mealy_state_arch(mealy_state)` 驱动的 wire。`--no-opt` 仍用 flat `pc`。
      `tests/fixtures.sh arm` 三档全 PASS，`tests/regress.sh arm` 全 PASS。
- [ ] NZCV 读写元数据 + 活性判断，条件执行不破坏顺序。**未做**。
- [x] 实现 ARM 的 `--opt1`。ARM 的指令把“纯单寄存器写”的平坦形式另存到
      `Instruction.opt1_rhs`（无 `S`、无条件后缀的 `mov/mvn/and/eor/orr/bic/
      add/sub/rsb`、无 `S` 的 `mul/mla`、无标志的 `lsl/lsr/asr`），
      `opt1_simple_assignment` 优先用它，于是与 MSP430/RV32 共用同一份
      `opt1_build_atoms` 分析。写 NZCV、访存、分支、`adc/sbc/rsc`（读进位）
      一律不给平坦形式，仍走完整 body 文本，标志副作用不会被转发破坏。
      实测：`tests/fixtures.sh arm` 四档（base/base_rnd/opt/opt1）全 PASS；
      `tests/regress.sh arm` 8 个 driver 的 base/opt/opt1 + 随机 ready + axi
      全 PASS 且最终 RAM 与 golden 一致；`tea` 转发 13 读/13 死写（7 个区域），
      `insertsort`/`quicksort` 各 2，其余为 0。
- [x] 实现 `--axi`（32 位小端、WSTRB/byte lane、反压）：commit `11adace`；
      回归对 8 个 example 都跑了 base/opt 的 `--axi` 变体并比对最终 RAM。
- [x] `--no-opt` 与 `--opt` 共用同一 lowering，结果一致（回归逐 example 比对最终 RAM）。
5.3 驱动与回归
- [x] `c2hdl.sh`：`-arch arm` 走 C 路线、`-objcopy` 覆盖、`-mabi` 拒绝、`arm.ld`；
      README 矩阵已更新，`--opt1` 一栏改为“有（无标志单寄存器指令）”
      （与实际一致）。
- [x] `test-arch.sh arm`：已跑 `example/directed.c` + 宿主机 golden（29 值），
      并把 8 个 driver 口径接进 `test-arch.sh`（委派 `tests/regress.sh arm`），
      再加 ARM 覆盖清单校验。✅ commit `c337f22`
- [x] ARM 定向测试（ARCHTODO §8.3）：`tests/fixtures/arm/{data_proc,load_store,multi,
      branch_indirect}.s` 加上原有 `conditions.s`，与 `tests/fixtures.sh arm` 一起跑
      base/base_rnd/opt 三档全 PASS。顺带修了 `mov lr, pc` 被并进前一条指令超状态
      导致 `pc + 8` 读错地址的缺陷（commit 920e6b5）。

## 6. 步骤 2.2：arch=m68k（68020 整数、大端）完整支持 + 并行化优化 + 回归
- [ ] `TARGET_M68K`/`spec_m68k`：`%d0-%d7`、`%a0-%a7`、`sp/a7`、`fp/a6`、`pc`、CCR(X/N/Z/V/C)；`-t/-arch m68k`（别名 `m68020`）。
- [ ] 工具链：本机 `m68k-unknown-elf` + softfp libgcc；显式 `-march=68020 -mcpu=68020 -msoft-float -fno-pic -fno-pie`；支持 `M68K_PREFIX` 覆盖。
- [ ] 新大端 linker script（`__c2hdl_mem_base/__c2hdl_mem_end/stdout/stdin`）。
- [ ] parser：`%An@`、`@+`、`@-`、`@(disp)`、`@(disp,%Dn:l)`、`:scale`、`%pc@(disp)`、绝对/符号地址、`#imm`、寄存器列表、`bcc` 长度后缀与变长下一 PC；PC 相对按原指令地址 + 扩展字规则。
- [ ] 指令：move/movea/moveq/movem/lea/pea/clr/tst/cmp/cmpa/cmpi/add/sub/adda/suba/addq/addi/and/or/eor/not/neg/ext/lsl/lsr/ror/swap/mulsw/mulsl/bftst/bra/bsr/bcc/rts/jmp/jsr；未支持（FPU、68040+、ColdFire）明确报错。
- [ ] 部分寄存器写（`move.b/.w` 保留未写位、`movea.w` 与 `moveq` 符号扩展到 32 位）、`mulsw/mulsl`、`bftst`。
- [ ] 存储器到存储器 move、`@+/@-` 双指针、`pea` 压栈 → 每个原 asm 一个外部 PC 入口 + 稠密子状态，每次至多一次访存。
- [ ] `movem` 预递减/后增量传输顺序、逐寄存器微步骤、基址写回；对齐/未对齐限制写入契约并测试。
- [ ] CCR 与分支：EQ/NE/MI/PL/CS/CC/HI/LS/GE/LT/GT/LE；X/N/Z/V/C 更新表、零计数移位、死标志消除。
- [ ] 大端数据 RAM 映射 + AXI（wdata/rdata 字节序、WSTRB、反压）。
- [ ] 与 RV32 同等优化：稠密超状态调度 + 独立并行 + 组合链 + `--opt1` + `--axi`。
- [ ] `c2hdl.sh -arch m68k`、`test-arch.sh m68k`、README 矩阵。
- [ ] 回归：全部 example 口径 + m68k 定向测试（ARCHTODO §8.4）+ PQIVF 双函数三方差分（若纳入）。

## 7. 步骤 2.3：arch=msp430 完整支持 + 并行化优化 + 回归
- [x] 补齐 `cmp` 存储器目的（directed/binarysearch/levenshtein）与 `xor` 存储器目的
      （insertsort/quicksort）：commit `11f436f`。这 8 个 driver 在本机
      `bash tests/regress.sh msp430` 全 PASS、0 条 NOP 警告。
- [x] `call` 的存储器目标：`call @Rn`、`call X(Rn)`、`call @Rn+`、`call &addr`
      现在都按「先压返回地址、再从操作数地址读出新 PC」实现（第二个访存在
      substep 里做，`substep.pc_load` 让 `pc <= msp_ret` 成为架构 PC 的
      转移，而不是复制微步骤的 fallthrough）。顺带补上 PC 相对（objdump 裸字面
      操作数 + `;PC rel. 0x....` 注释）的地址解析：之前这类操作数被当成打印的
      位移当地址用，`mov 0x0012, r12` 会去读指令流里的字。新增
      `tests/fixtures/msp430/call_memory.s`，`tests/fixtures.sh msp430` 四档全 PASS，
      `tests/regress.sh msp430` 8 个 driver 全 PASS。
      `helloworld` 的 0x528 是 `call r4`（寄存器形式，本来就支持）；该 example
      在本机仍链接不上（`include/stdio.h:126` undefined reference to `lfsr`），
      且按 §1 它是交互式 example，不进入回归。
- [x] 复核 16 位语义：`.b/.w`、奇偶地址、回绕、符号扩展、SR 标志（carry=无借位）：
      commit `11f436f` 修了 subc/flag/内存形式，回归的 golden 比对通过。
- [x] 从 flat pc + `msp_step` 升级到稠密 `mealy_state` 超状态调度。
      `--opt` 下 MSP430/ARM 改用与 RV32 相同的稠密 `mealy_state` 调度：每个
      group 一个 state 索引，`pc` 变成 `mealy_state_arch(mealy_state)` 驱动的
      wire，指令 body 里的 `pc <= <expr>` 在 `emit_state_body` 里改写成
      `mealy_state <= <state>`（字面地址查稠密表、`pc <= pc` 保持当前 state、
      计算地址走 `mealy_arch_state`）。多微步骤（`msp_step`）保持 state 不变、
      靠 `msp_step` 推进；纯直线段合并成一条阻塞链。`--no-opt` 仍用 flat `pc`
      状态寄存器。`tests/fixtures.sh msp430`/`arm` 三档全 PASS，
      `tests/regress.sh rv32e/rv32im/arm/msp430` 全 PASS、无回归。
- [x] 实现 `--axi`（16 位数据路径 + byte lane/WSTRB + 反压）：commit `11adace`，已进回归。
- [x] MSP430 的 `--opt1`：已实现并进入回归（`opt1` 档不再报 `unsupported`）。
      与 RV32 共用同一份 `opt1_build_atoms` 分析（抽成函数），MSP430 的稠密阻塞
      链直接用它输出 `reg = expr` 并丢弃死写；`opt1_instruction_access` 从
      MSP430 多语句 body 读取写集（`msp_tmp = ...; sr_n <= ...; r4 <= msp_tmp;`），
      `opt1_external_return_live` 按 MSP430 C ABI（r1、r4–r10 callee-saved）
      建模；`call rN` 无字面目标，间接转移令活性保守（`UINT32_MAX`）。
      当前 8 个 msp430 example 的转发计数为 0（GCC 直线段要么带标志副作用、
      要么只动 callee-saved 寄存器），如实记录在 `PERF.md`；
      `tests/fixtures.sh msp430` 四档（base/base_rnd/opt/opt1）全 PASS。
- [x] `test-arch.sh msp430`：`directed.c` + 宿主机 golden 已跑，8 个 driver 口径
      已接进 `test-arch.sh`（委派 `tests/regress.sh msp430`）。✅ commit `c337f22`
- [x] MSP430 定向测试（ARCHTODO §8.2）：`tests/fixtures/msp430/{addressing,alu_memory,
      call_memory,call_ret,chains,conditions,sp_autoinc}.s`，`tests/fixtures.sh msp430` 三档全 PASS。
      `chains.s` 走 r11–r15 的直线链，`--opt1` 下 `forwarded 7 / eliminated 7`，
      最终 RAM 与 base/opt 一致。
      由此暴露并修掉两个微步骤缺陷（commit 1a0a1c7）：外层 fallthrough 的
      `pc <= pc + 2` 让非首微步骤在第一次 ready 时提前离开状态；多微步骤 body 在
      转换期固化 `next_pc`，而末条指令的长度当时还是 0。

## 8. 步骤 2.4：rv32 / arm / m68k / msp430 横向性能对比
- [x] 统一 harness：`tests/regress.sh` 的 `AXI` 默认 1，档位 base/opt/opt1
      （“打开所有 opt”取 `--opt1`）。
- [x] 同一 example × 同一输入，输出表：指令数、超状态数、最大超状态长度、opt1
      转发/死写统计、base/opt/opt1/opt+axi 周期、HDL 行数 → `PERF.md`。
- [x] 全部真实 iverilog 仿真；不支持项如实列原因（m68k 整体未实现），不造数。
- [x] 结论写入 `PERF.md`，并在 README 的 `tests/regress.sh` 一节引用。

## 9. 交付检查
- [x] 工作树干净（仅 .gitignore 的 key/构建目录）；各阶段提交已 push `main`
      （本地与 `origin/main` 同步，以 `git log` 为准）。
- [x] `ARCHTODO.md` 复选项与 README 矩阵与实际一致。README 矩阵已一致；
      ARCHTODO 已按本机实测逐条回填（85/157，其余保持未勾并在 §3 列出）。
- [x] 汇总报告：`PERF.md` 记工具链版本与命令，8 example × 5 目标共 40 组 PASS、
      0 条 NOP 警告、base/opt/opt1 周期、仍被拒绝的项。
