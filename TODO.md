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
| arm (armv4t-a32) | 有 | 仅“纯寄存器直线段”合并（pc 仍为状态寄存器） | 拒绝 | 拒绝 |
| msp430 | 有 | 同上（flat pc + `msp_step`） | 拒绝 | 拒绝 |
| m68k | 无 | - | - | - |

已复现的缺口：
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
- [ ] “rv32mi”是否就是 `rv32im`？（GCC/c2hdl 没有 rv32mi）计划按 `rv32im` 执行。
- [ ] library-only 例子与交互式例子（helloworld/prime）的回归判定口径：固定入口 + 内存种子 + 与宿主机 golden 比对，还是保留 stdin 交互比对输出字节流 + 最终 RAM？
- [ ] pqivf 是否纳入本轮回归（只测 6 个内核包装？）。
      **本轮未纳入**：非 SIM 路径只导出 6 个 `pq_hw_*` 包装，但 `example/pqivf.c`
      在 `#else` 分支里自己 `typedef unsigned int size_t;` 之后 `#include "string.h"`，
      与 `tests/drivers/stub/string.h`（本来要声明 memcpy/strlen）的 `size_t` 冲突；
      要在 c2hdl 上编译需先改 example 或给 pqivf 单独的 include 路径。留到后续决定。
- [ ] “所有并行化优化”在新目标上是否包含 `--opt1`（需为 arm/msp430/m68k 实现转发 + 死写消除）？按“包含”理解。
- [ ] “默认使用 axi”是指回归 harness 强制 `--axi`（从而要求三个新目标都实现 AXI），而 c2hdl 默认接口仍为 native？按此理解。
- [ ] 性能口径：只报 active cycles，还是同时报超状态数/最大超状态长度/opt1 统计/HDL 行数？

## 2. 通用纪律
- [ ] 所有构建产物留在工作目录内（如 `.c2hdl-arch-test/`），不 cd 到工作目录外；清理早先的 `/tmp/probe.pOIL`。
- [ ] 不提交 `c2hdl_worker1.key`；不得为通过而放宽比较、删指令、把未知指令变 NOP。
- [ ] 每阶段小提交并 push `main`；每阶段更新 README 支持矩阵与 `ARCHTODO.md` 复选项。
- [ ] 记录真实命令/工具链版本/周期数；未运行项不得标完成。
- [ ] 先做控制组：改动前后 rv32e 的 `test-arch.sh` / `test-c2hdl-quicksort.sh` / `test-c2hdl-layout.sh` 不退化。

## 3. 步骤 2：TODO.md → ARCHTODO.md
- [x] `git mv TODO.md ARCHTODO.md`（保留规范全文与既有复选项），本文件成为新的 TODO.md。
- [ ] 后续引用规范一律指向 `ARCHTODO.md`；完成项回填到 `ARCHTODO.md` 复选框。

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
- [ ] 为每个 example 固化“入口 + 输入初始化 + 期望值 + 结束条件”：
  - directed（现有 golden 29 值，全档位 + axi + 随机 ready）
  - fibonacci（注意：现在 a0=MEM_BASE 且内存全零，`t->k=0` 是空跑；需用 memh 初始化 counter_t 的 k=16/a=0/b=1 才有意义）
  - binarysearch / insertsort / quicksort / levenshtein / tea / jal_symbol（library-only：确定输入与输出区约定）
  - helloworld / prime（交互式，按第 1 节结论）
  - pqivf（按第 1 节结论）
- [ ] 去掉 `/dev/urandom` 依赖：固定种子或替换 `random()`。
- [ ] 生成的 tb 断言全开并通过（未知 pc、越界、ready 反压期间请求稳定、valid 清除）。
4.3 执行
- [ ] rv32i 与 rv32im 各跑：`--no-opt/--opt/--opt1` × 固定/随机 ready × native/`--axi`，比较最终 RAM + golden + 输出，0 条 NOP 警告。
- [ ] 记录每个 example：指令数、超状态数、最大超状态长度、base/opt/opt1 周期。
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
- [ ] 用正确入口重新编译全部 example，产出 ARM 指令覆盖清单，逐个补齐或明确报错。
- [ ] 复核语义：NZCV 边界、`s` 后缀、谓词、移位操作数、`pc+8`、pre/post-index+writeback、`stm/ldm/push/pop`、`bl/bx`；`umull/smull` 等若出现则实现，否则显式拒绝。
5.2 优化（任务要求的“相应所有并行化优化”）
- [ ] 让 ARM 走与 RV32 相同的稠密 `mealy_state` 超状态调度（直线合并、独立操作并行、依赖 ALU 组合链、每超状态至多一次访存、间接跳转/返回地址经 `mealy_arch_state`）。
- [ ] NZCV 读写元数据 + 活性判断，条件执行不破坏顺序。
- [ ] 实现 `--opt1`（转发 + 死写消除 + 全局 liveness），不得静默无操作。
- [ ] 实现 `--axi`（32 位小端、WSTRB/byte lane、反压）。
- [ ] `--no-opt` 与 `--opt` 共用同一 lowering，结果一致。
5.3 驱动与回归
- [ ] `c2hdl.sh`：`-arch arm` 走 C 路线、新增 `-objcopy` 覆盖、`-mabi` 报错保留；README 矩阵更新。
- [ ] `test-arch.sh arm`：覆盖第 4.2 的全部 example 口径 + 四档 opt/axi + 随机 ready + golden。
- [ ] ARM 定向测试（ARCHTODO §8.3）。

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
- [ ] 补齐现有报错：`cmp` 存储器目的（directed/binarysearch/levenshtein）、`xor` 存储器目的（insertsort/quicksort）、`call` 非数值目标（helloworld 0x528）。
- [ ] 复核 16 位语义：`.b/.w`、奇偶地址、回绕、符号扩展、SR 标志（carry=无借位）。
- [ ] 从 flat pc + `msp_step` 升级到稠密 `mealy_state` 超状态调度（独立并行 + 组合链 + 每超状态一次访存）。
- [ ] 实现 `--opt1` 与 `--axi`（16 位数据路径 + byte lane/WSTRB + 反压）。
- [ ] `test-arch.sh msp430`：全部 example 口径 + 四档 opt/axi + golden。
- [ ] MSP430 定向测试（ARCHTODO §8.2）。

## 8. 步骤 2.4：rv32 / arm / m68k / msp430 横向性能对比
- [ ] 统一 harness：默认 `--axi`，opt 档位 `--no-opt/--opt/--opt1`（“打开所有 opt”取 `--opt1`）。
- [ ] 同一 example × 同一输入/种子，输出表：指令数、超状态数、最大超状态长度、opt1 转发/死写统计、base/opt/opt1 周期、HDL 行数。
- [ ] 全部真实 iverilog 仿真；不支持/失败项如实列原因，不造数。
- [ ] 结论写入 README（或独立报告）并提交到 main。

## 9. 交付检查
- [ ] 工作树干净（仅 .gitignore 的 key/构建目录），各阶段提交已 push main。
- [ ] `ARCHTODO.md` 复选项与 README 矩阵与实际一致。
- [ ] 汇总报告：每目标 triplet/version、测试数、NOP=0、base/opt/opt1 结果、周期统计、仍明确报错的限制。
