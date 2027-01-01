# TODO：为 c2hdl 增加 MSP430、ARM 与 m68k 架构支持

本文档是交给本地 AI 的实施与回归验证任务书。目标是扩展**当前 ISO C99 路线** `c2hdl.c` 以及用户使用的 `c2hdl.sh -arch` 接口，而不是给已弃用的 `asm2hdl.lisp` / `ilp.lisp` 增加另一套后端。

当前状态：**ARMv4T/A32 与 MSP430 后端已实现并在本地 iverilog 下端到端验证；m68k 尚未实现。**

已真实验证（`next/c2hdl` 的 `local-msp430-work` 分支）：
- 工具链：`riscv32-unknown-linux-musl` 16.2.1 20260926、
  `msp430-elf` 与 `arm-none-eabi` 16.2.1 20261212，binutils 2.47，
  iverilog v13_0，host cc 16.2.1。
- `bash test-arch.sh all` 全通过（`--no-opt`/`--opt` × 固定/随机 `ready`
  共四种组合，最终 RAM 逐字一致，未知指令 0）：
  - rv32 `fibonacci.c`：base 10 / opt 8 / rnd 24 cycles，37 指令 -> 23 超状态。
  - msp430 `directed.c`：base 5878 / opt 4736 / rnd 9561 cycles，
    174 指令 -> 139 超状态；29 个结果值与同一份 C 的宿主机编译逐个相符
    （`.b/.w`、16 位回绕、符号扩展、寄存器/立即/索引/绝对/符号/间接/@Rn+
    寻址、标志边界与有符号比较、32 位多字加减与 libgcc 乘除、call/ret 递归、
    fibonacci 循环）。
  - arm `directed.c`：base 6120 / opt 5088 / rnd 10094 cycles，
    152 指令 -> 111 超状态；同样的 29 个结果值与宿主机一致
    （数据处理与移位操作数、谓词与 NZCV 边界、byte/half/word 与符号扩展
    load/store、pre/post-index 与写回、stm/ldm/push/pop、bl/bx/递归、
    pc 相对字面量池、间接调用）。
  - rv32 `directed.c`：base 5940 / opt 3648 / rnd 9368 cycles，
    188 指令 -> 76 超状态；同样的 29 个结果值与宿主机一致：同一份 C 在三种
    架构上得到完全相同的数值。
- 输入 C 代码不按架构分叉：`example/directed.c` 是唯一一份、只用
  `include/stdint.h` 显式宽度类型的可移植 C99，rv32/msp430/arm 编译同一文件；
  `include/stdint.h` 改为由编译器预定义宏推导，`uint32_t` 在三种目标上都是
  32 位（ARM/MSP430 的 `int` 是 16 位）。
- RV32 控制组未退化：quicksort C 探针与 ILP 回归 base/opt/opt1 全通过
  （cycles 41317 -> 33189），layout 回归 base/opt/opt1/axi 全通过
  （small=0x1000 large=0x3000）。
- MSP430 软件乘法/除法的辅助例程来自
  `/usr/lib/gcc/msp430-elf/16/430/libmul_none.a` + `libgcc.a`，
  `test-arch.sh` 显式链接，最终 objdump 无未解析符号。
- `-mabi` 对 msp430/arm 报错退出；`--axi` 对新目标可用，`--opt1` 在 msp430
  与 arm 都已可用（arm 仅对“无标志、无条件后缀、单一寄存器写”的指令转发，
  其余仍走完整 body 文本）；未映射指令/寻址方式/谓词一律报错（含原 asm 行与 PC），不生成 NOP。

仍未完成（不得视为已支持）：
- m68k 后端完全未实现（只有 `arm.ld` 之外的 TODO 规划）。
- ARM 的 `--opt1` 已接入与 RV32 相同的转发分析（只在无标志单寄存器写的
  指令上取证）；MSP430 同此，但当前 msp430 example 上没有可转发的直线段
  （统计为 0）。ARM 仍未做 NZCV 读写元数据与活性判断。
- MSP430/ARM 支持 `--axi`（commit 11adace），但仍未做 DWARF C 变量探针与
  独立行为参考模型的回归（目前只用最终 RAM 与宿主机 golden 对比）。
- ARM 未覆盖 64 位乘加 `umull/umlal/smull/smlal`、`swp`、cp15 协处理器与
  异常模型；`bx`/`ldr pc` 之外的异常返回语义不在首阶段范围。
- ARM 多寄存器传送要求基址不在寄存器列表中，且 `stm` 保存 `pc` 会报错。
- MSP430 的 32 位类型需要 `libmul_none.a`/`libgcc.a`，`-mhwmult` 不作为
  硬件外设建模；MSP430X、20 位地址、中断与低功耗语义均拒绝。

## 0. 背景、边界与完成标准

c2hdl 当前执行的是：

```text
C → 对应 GCC/binutils → objdump 汇编行 → 行为级 Verilog Mealy FSM
```

它不是指令编码译码器。新增后端不处理指令 encode，不因为变长编码扣分，也不生成运行时取指的通用 CPU。优化仍包括：

- 直线代码合并为超状态；
- 独立操作并行执行；
- 有依赖的纯 ALU 操作形成组合数据流链；
- 每个超状态至多一个存储器事务；
- 内部 `mealy_state` 稠密化；
- 外部可见地址、间接跳转、链接寄存器和返回地址仍保持原架构 PC 语义。

第一阶段只接受以下明确目标：

| 用户 `-arch` / 转换器 `-t` | 第一阶段含义 | 明确不在首阶段范围内 |
| --- | --- | --- |
| `rv32e`、`rv32em`、`rv32i`、`rv32im`、`rv64i` | 保持现有行为 | 不改变默认目标和已有结果 |
| `msp430` | 基础 MSP430 CPU，16 位数据/地址，小端，软件乘除 | MSP430X、20 位地址、硬件乘法器外设、低功耗和中断语义 |
| `arm` | **ARMv4T 的 A32 状态**：固定 32 位指令、小端、AAPCS、软浮点 | Thumb、Thumb-2、IT 块、ARMv5+ 专属指令、VFP/NEON、原子指令和异常模型 |
| `m68k` | **68020 整数目标**：32 位地址、大端、GCC m68k 调用约定、软浮点 | 68000/CPU32/ColdFire 独立变体、FPU/MMU、68040+ 专属指令、Linux syscall 和异常模型 |

可以额外接受别名 `armv4t-a32` 和 `m68020`，但 `arm`、`m68k` 必须始终表示上述受限目标，不能随本机 GCC 默认配置漂移。未支持的指令、寻址方式或目标组合必须**报错并指出原 asm 行/PC**；新后端不得沿用“warning 后生成空操作”的静默降级。

完成本 TODO 的最低标准：

- [ ] 现有 RV32/RV64 回归不退化。
- [ ] `msp430`、`arm` 和 `m68k` 都能从本地 C 源码经对应工具链生成 baseline 与 optimized HDL。
- [ ] 三种架构的 `--no-opt` 与 `--opt` 在相同输入下具有相同最终存储器、标准输出和架构可见结果。
- [ ] 直接分支、间接跳转、函数调用/返回和 PC 稠密化均有定向测试。
- [x] 存储器 `ready` 随机反压下结果不变，请求在等待期间保持稳定。
- [x] 所有本地实际运行过的命令、工具链版本和回归摘要写入最终提交说明或测试输出；未运行的项目不得标记完成。

## 1. 本地 AI 的工作纪律

- [x] 开始前读取 `README.md`、`c2hdl.c`、`c2hdl.sh` 和本文件；先确认当前分支与基线提交。
- [x] 先用现有工具链跑通 RV32 基线，保存结果，再开始重构。
- [x] 每完成一个阶段就做小提交：公共参数化、MSP430、ARM、m68k、优化修复、回归分别提交，避免一次性不可审查的大改动。
- [ ] 新架构只进入 C 路线。若保留 `c2hdl.sh` 的旧 Lisp 兼容路径，必须显式隔离；不得让 `-arch arm`、`-arch msp430` 或 `-arch m68k` 落入 Lisp 后端。
- [x] 不为“让回归通过”删除合法指令、绕过测试、放宽结果比较或把未知指令改成 NOP。
- [x] 对 GCC 实际产生的指令建立支持清单。每次遇到未映射指令，先确定是后端缺口、编译选项漂移还是未链接的 `libgcc`/newlib 辅助例程，再修复根因。
- [x] 每阶段更新本文件的复选框和 README 的支持矩阵，但只记录真实验证结果。

## 2. 先抽离目标描述，不复制多套 RV32 特判

### 2.1 目标描述与寄存器规范化

- [ ] 在 `c2hdl.c` 引入内部 `TargetSpec`（名称可调整），至少描述：
  - 目标枚举和显示名称；
  - 数据宽度、地址宽度和端序规则；
  - 支持的存储器访问宽度；
  - 寄存器名称、别名和是否属于特殊寄存器；
  - 条件码状态；
  - 是否允许直接/间接控制流、调用和返回的具体 lowering；
  - 是否使用原架构 PC 计算操作数。
- [x] 把全局固定的 RV32 `reg_names`、`reg_used`、寄存器数量和特殊寄存器判断改为目标相关状态；默认初始化必须与当前 RV32 完全一致。
- [x] ARM 至少规范化 `r0`～`r12`、`sp/r13`、`lr/r14`、`pc/r15` 以及 GCC objdump 可能出现的 `sl/fp/ip` 别名；NZCV/CPSR 不作为普通通用寄存器处理。
- [ ] MSP430 至少规范化 `pc/r0`、`sp/r1`、`sr/r2`、`cg/r3`、`r4`～`r15`；R2/R3 的常数发生器语义要在操作数解析层明确处理。
- [ ] m68k 至少规范化 `%d0`～`%d7`、`%a0`～`%a7`、`sp/a7`、`fp/a6`、原架构 PC 和 X/N/Z/V/C；CCR 不作为普通通用寄存器处理。
- [x] 只声明实际使用的寄存器这一现有优化应保留，但新增目标的特殊 PC、状态寄存器和返回协议不能被误删。

### 2.2 分目标 tokenizer/parser

- [x] 不把当前 `normalize_args()` 原样套到 ARM/MSP430/m68k。当前实现把 `#` 后内容当成 objdump 注释，会丢失这些目标的 `#imm`；也不能把 m68k 的 `%`/逗号当成普通注释或 RISC-V 操作数。
- [x] ARM parser 必须保留并正确拆分 `#imm`、移位操作数、`[Rn, ...]`、写回 `!`、寄存器列表 `{...}` 和条件/标志后缀。
- [x] MSP430 parser 必须保留并区分 `#imm`、`@Rn`、`@Rn+`、`offset(Rn)`、`&absolute`、符号地址、`.w/.b` 后缀和 R2/R3 常数发生器形式。
- [ ] m68k parser 必须保留并区分 `%An@/@+/@-`、位移和缩放索引、`%pc@(...)`、`#imm`、寄存器列表、绝对/符号地址和分支长度后缀。
- [x] 优先让驱动使用本机 objdump 支持的 `--no-show-raw-insn`，减少原始机器码字段干扰；若兼容旧 objdump，则按目标跳过全部 raw encoding 字段，不能假设只有 RISC-V 风格的一个字段。
- [ ] 标签、命名分支目标、`<symbol>` 注释和 `objdump -S` 混杂的 C 源行必须分别有 fixture 测试。
- [x] 保留每条指令的原架构 PC。`AUIPC`、A32 的 PC 读取语义、MSP430 的 PC 相对寻址和 m68k 的 PC-relative/extension-word 语义不能使用稠密状态编号代替。

### 2.3 用公共微步骤表示复杂指令

- [ ] 在现有 `Instruction` 与最终 HDL body 之间增加最小微步骤/IR 层，至少能表达：寄存器读、寄存器写、NZCV/SR/CCR 读写、ALU、地址计算、单存储器事务、条件谓词、直接/间接控制流。
- [x] 普通指令仍应 lowering 为一个微步骤；复杂指令可 lowering 为同一原 asm 行下的多个顺序微步骤。
- [x] 多次存储器访问必须展开。不得为了保留“一条 asm 一个状态”而给一次状态塞入多个互相等待的存储器事务。
- [ ] 展开后，只有首个微步骤作为原架构 PC 的外部入口；内部微步骤使用稠密内部状态，不能重复占用 `mealy_arch_state` 的同一 PC。
- [ ] 所有微步骤的 ASM-line assertion/debug 仍指向原始汇编行，并最好带有 substep 编号。
- [ ] `--no-opt` 在新目标上定义为“不合并超状态，每个微步骤一个状态”；`--opt` 再按相同依赖规则合并。文档和测试输出不能仍声称所有目标都严格一条 asm 一个物理状态。

## 3. MSP430 后端

### 3.1 编译目标和驱动映射

- [x] `c2hdl.sh -arch msp430` 默认选择 `msp430-elf-gcc/objdump/objcopy`，同时允许环境变量或命令行覆盖完整工具路径。
- [x] 第一阶段向编译器显式传递等价于 `-mcpu=msp430` 的目标选项，并禁用硬件乘法器依赖（本地工具链支持时使用 `-mhwmult=none`）；不得依赖某个具体 MCU 的默认外设。
- [x] 提供 MSP430 专用 linker script/内存布局，不复用 RISC-V `mem.ld`。
- [x] 修正固定 `hexdump -s 4096`、32 位 MIF 和 `MEM_WORDS*4` 等假设。MSP430 数据存储器按 16 位字组织但地址仍按字节递增，`.b/.w`、奇地址规则和字对齐行为必须明确。

### 3.2 指令和寻址 lowering

- [x] 先覆盖本地 GCC 对定向测试实际产生的核心指令：`mov[.b/.w]`、算术/逻辑、`cmp/bit/test` 类、移位/循环移位、无条件/条件跳转、基础目标的 `call`、`ret`、`push/pop` 和必要伪指令。
- [x] 首阶段可以拒绝 `dadd`、MSP430X 专属指令、中断/低功耗和未建模系统指令，但拒绝必须清晰。
- [x] 实现寄存器、立即数、索引、符号、绝对、间接和 `@Rn+` 寻址；自动递增必须按 `.b/.w` 以及 PC/SP 等特殊寄存器规则使用正确步长，并保持源读、目的写和指针更新的架构顺序。
- [x] 单访存融合指令（例如 `add.w @r5+,r6`）应生成一个存储器微步骤及同周期可完成的寄存器副作用，不要人为拆成 RV32 风格多条指令。
- [x] 双访存指令（例如存储器源加存储器目的）必须展开为读/写等多个微步骤，并保留临时值，不能因 blocking assignment 改写源操作数。
- [x] `call` 的压栈返回地址和 `ret` 的栈读取加间接跳转必须使用原架构 PC；稠密状态只作为内部实现。
- [x] MSP430 的 16 位回绕、无符号/符号扩展和 byte 写回语义必须通过定向测试，不能用 32 位 Verilog 表达式隐式猜结果。

### 3.3 SR/NZCV 与 Mealy 优化

- [x] 把 N/Z/C/V 及其他实际使用的 SR 位建模为独立架构状态或等效位域。
- [x] 精确实现 accepted 指令的标志更新规则；特别注意减法/比较的 carry 是“无借位”语义，有符号跳转依赖 N/V，不能直接用 RV32 分支替换。
- [x] `mov` 等不修改算术标志的指令不得被错误标记为写 NZCV。
- [ ] 在调度元数据中记录 flags read/write，并做简单 flags 活性判断：没有读者的死标志写入不应无条件阻断优化；仍有读者的条件码必须保持程序顺序。
- [x] 验证 `@Rn+` 的指针更新、ALU 写回和标志更新在同一微步骤内不会因非阻塞/阻塞赋值顺序而出错。

## 4. ARMv4T/A32 后端

### 4.1 编译目标和驱动映射

- [x] `c2hdl.sh -arch arm` 默认选择 `arm-none-eabi-gcc/objdump/objcopy`，允许覆盖为本地其他 bare-metal triplet。
- [x] 显式使用 `-march=armv4t -marm -mfloat-abi=soft` 和一致的 AAPCS 设置；禁止编译器自行切换到 Thumb。
- [x] 禁用 PIC/PIE 和未支持的浮点/原子扩展，保持 freestanding；检查最终 objdump，不能只信任编译参数。
- [x] 提供 ARM 专用 linker script/内存布局，保持 32 位小端数据存储器接口。

### 4.2 指令 lowering

- [x] 先覆盖本地 GCC 在测试程序上产生的 A32 整数指令：数据处理、立即数/寄存器移位、`mov/mvn`、乘法和必要 `libgcc` 辅助路径、单寄存器 load/store、直接/间接分支、调用/返回。
- [x] 支持 ARM 操作数顺序和 `#imm`；实现编译测试实际用到的 `lsl/lsr/asr/ror` 移位操作数，不得把移位后的第二操作数误当成独立指令。
- [x] 单寄存器 load/store 至少覆盖 byte/halfword/word 的符号与无符号形式、基址偏移和 GCC 使用的 pre/post-index/writeback 形式。
- [x] 解析指令谓词 `eq/ne/cs-hs/cc-lo/mi/pl/vs/vc/hi/ls/ge/lt/gt/le/al`；每个条件写入都必须根据旧 NZCV 判定，不能仅支持条件分支。
- [x] `cmp/cmn/tst/teq` 必须按只更新标志、不写普通目的寄存器处理；带 `s` 的数据处理指令才按 ARM 规则更新标志。
- [x] A32 指令读取 PC 时遵守 ARMv4T/A32 的架构 PC 规则，使用原指令地址计算，不能使用 dense state。
- [x] `bx`、`mov pc,lr`、合法 `ldr/pop {...,pc}` 等间接控制流统一进入原架构 PC→dense state 映射；返回 sentinel 协议继续有效。

### 4.3 多寄存器访存和栈

- [x] 不要假设能用编译选项完全避开 `stm/ldm`。先收集 GCC 函数序言/尾声实际输出，再支持对应别名和模式，例如 `stmfd/ldmfd`、`push/pop` 及必要的 `ia/ib/da/db` 子集。
- [x] 按寄存器编号顺序和寻址模式生成确定地址序列；写回 `!`、基址出现在寄存器列表中的情况若不在首阶段支持，必须报错。
- [x] 每个寄存器传输是独立存储器微步骤；只有纯地址计算和可证明安全的寄存器副作用可以合并。
- [x] 覆盖 `stm` 保存 LR、`ldm` 恢复 PC、嵌套调用、递归和存储器反压测试。

### 4.4 NZCV 与 Mealy 优化

- [ ] 将 NZCV 加入依赖元数据；不能把所有 ARM 指令简单视为无条件、无隐式状态的 RV32 指令。
- [ ] 条件执行若消除短分支，应允许谓词数据操作留在同一直线超状态，但必须保持源程序顺序及条件码活性。
- [x] 带移位的 `s` 指令若修改 shifter carry，必须按 ARM 规则处理；未实现的变体应拒绝，不得退化为只更新 N/Z。
- [ ] 为“独立操作并行”和“依赖 ALU 形成组合链”分别保留测试；优化后比较结果，同时报告最大超状态微步骤数，避免只追求周期数而隐藏组合路径增长。

## 5. m68k（首阶段 68020）后端

### 5.1 实测依据、目标边界和工具链

当前 `pqivf_search_one` 与 `pqivf_infer_dma` 的 m68k 静态结果为 **569 + 220 = 789 条指令**，出现 61 种 objdump 助记符/后缀形式。实际输出已经包含存储器到存储器 `move`、带缩放索引的有效地址、`movem`、`bsr/rts`、`bftst`、`mulsw/mulsl`、PC 相对 `lea` 和 `@+ → @+` 双指针更新。这些是指令覆盖清单的依据，不是动态周期或电路性能结论。

- [ ] 以 Motorola M68000 Family Programmer's Reference Manual 和 MC68020 User's Manual 为语义基线；GCC 实际输出只决定覆盖顺序，不能代替架构手册或成为猜测 flags/PC 规则的依据。
- [ ] 将 `-arch m68k` / `-t m68k` 第一阶段固定为 **68020 整数指令集、32 位地址、大端、GCC m68k 寄存器/栈调用约定、软浮点**；可接受别名 `m68020`。不要把 68000、CPU32、ColdFire、68040/68060 混为同一目标。
- [ ] 首阶段明确排除 FPU/68881、MMU、异常/中断精确模型、Linux 系统调用和未验证的 68040+ 指令；`m68000` 或 ColdFire 若以后加入，必须建立独立 TargetSpec 和指令覆盖矩阵。
- [ ] 编译选项显式使用等价于 `-march=68020 -mcpu=68020 -msoft-float` 的受控配置，并禁止 PIC/PIE 和意外 FPU multilib。最终 objdump 若出现目标外指令必须报错。
- [ ] 默认发现 `m68k-unknown-elf-gcc/objdump/objcopy`，允许 `M68K_PREFIX` 或完整工具路径覆盖。本地已有 `m68k-unknown-linux-gnu` 时可用于 freestanding 编译和 binutils，但不得引入 Linux libc、syscall 或宿主运行环境。
- [ ] 提供 m68k 大端 linker script 和内存布局；不复用 RISC-V 的小端字打包、固定 PC 步长或 MIF 假设。

### 5.2 GNU m68k parser 与有效地址

- [ ] 规范化 `%d0`～`%d7`、`%a0`～`%a7`、`%sp/%a7`、`%fp/%a6`、`%pc` 和 CCR；按 GNU 的 **source, destination** 顺序解析，不得套用 RISC-V/ARM 的目的操作数位置。
- [ ] parser 保留 `#immediate`、寄存器 `%` 前缀、`/register-list`、`:w/:l` 索引宽度和 `:1/:2/:4/:8` 缩放，以及 `b...s/b...w/b...l` 分支长度后缀。分支后缀决定位移和下一 PC，不应被当成不同条件语义。
- [ ] 至少支持实际输出中的有效地址形式：`%An@`、`%An@+`、`%An@-`、`%An@(disp)`、`%An@(disp,%Dn:l)`、`%An@(disp,%Dn:l:scale)`、`%pc@(disp)`、绝对地址和符号地址。
- [ ] 对索引 `:w` 做符号扩展、`:l` 使用完整 32 位，缩放支持 1/2/4/8；位移按有符号值参与 32 位地址回绕。为 `%a0@(0,%d0:l:4)` 和负位移形式建立原 asm fixture。
- [ ] `lea` 只计算有效地址，不发起存储器事务且不修改 CCR；`pea` 计算有效地址后执行一次 32 位压栈写，不能把二者当成普通 `move`。
- [ ] PC 相对有效地址遵守 68020 extension-word 的 PC base 规则，使用原指令地址和扩展字位置计算；不能统一解释为“当前 PC”“下一指令 PC”或 dense state。
- [ ] 顺序下一 PC 来自 objdump 的下一条原架构地址；变长指令不得沿用固定 `pc+4`。

### 5.3 指令、部分寄存器写与多访存 lowering

- [ ] 先覆盖 PQIVF 实际产生的指令族：`move[b/w/l]`、`movea`、`moveq`、`movem`、`lea/pea`、`clr/tst/cmp/cmpa/cmpi`、`add/sub/adda/suba/addq/addi`、`and/or/eor/not/neg`、`ext`、`lsl/lsr/ror`、`swap`、`mulsw/mulsl`、`bftst`、`bra/bsr/bcc/rts`，以及公共控制流需要的 `jmp/jsr`。
- [ ] 精确处理目的寄存器部分写：`move.b` 只改 Dn 低 8 位、`move.w` 只改低 16 位，未写位保持；`movea.w` 则按地址寄存器规则符号扩展到 32 位。`moveq` 的 8 位立即数符号扩展到 32 位。
- [ ] `ext`、`swap`、乘法、立即数/寄存器移位和旋转分别实现，不得用宿主 C 的未定义移位或隐式位宽猜结果。`mulsw` 为 16×16→32 有符号乘法，`mulsl` 按 68020 形式生成 32 位结果。
- [ ] 单访存融合指令保留为“地址计算 + 一次存储器事务 + 可并行寄存器副作用”；例如存储器源 `add/mul` 不必人为拆成 RV32 风格的独立 load。
- [ ] 存储器到存储器 `move` 必须展开为读、写微步骤并保存临时值。实测还存在 `%a1@+,%a0@+` 的 byte/long 形式，必须同时保留源读、目的写、源指针和目的指针更新顺序。
- [ ] `bftst` 不是以 `b` 开头的分支。实现 68020 位域 offset/width 编号、寄存器和存储器位域读取、N/Z 等标志更新；存储器形式产生读事务但不写目的寄存器。为首阶段不接受的其它位域指令提供明确错误。
- [ ] 每个复杂原 asm 行只暴露一个外部原 PC 入口，内部读/写微步骤使用独立稠密子状态并携带原 asm 行和 substep 调试信息。

### 5.4 `movem`、栈、调用和返回

- [ ] 按寄存器列表和寻址模式实现架构规定的寄存器传输顺序；预递减与普通/后增量模式的顺序不能都假设为 D0→D7→A0→A7。
- [ ] `movem` 每个寄存器传输占一个存储器微步骤，逐次计算地址并维护 SP/基址写回；基址也出现在寄存器列表中的特殊形式若未实现，必须拒绝。
- [ ] 覆盖实际序言 `moveml %d2-%d7/%a2-%fp,%sp@-` 和尾声 `moveml %sp@+,%d2-%d7/%a2-%fp`，检查每次反压时地址、写数据、寄存器列表进度和 SP 中间状态一致。
- [ ] `bsr/jsr` 压入的是变长指令之后的原架构返回 PC，`rts` 从栈弹出 32 位返回地址并进入原 PC→dense state 映射；不能用当前状态编号或直接 `pc+4` 代替。
- [ ] 保留实测 `bsr` 到下一地址的合法形式，不得把它当成“无用调用”删除；`pea` 参数压栈、嵌套调用、递归和存储器反压都要差分验证。

### 5.5 CCR、分支与 Mealy 优化

- [ ] 将 X/N/Z/V/C 建模为独立架构状态或等效位域，并给每个 accepted 指令建立 flags read/write 表。不能仅实现 Z 后用 RV32 的 `beq/bne` 思路覆盖全部 `bcc`。
- [ ] 区分常见规则：`move` 到 Dn/存储器更新 N/Z 并清 V/C 而保持 X；`movea/lea` 不改 CCR；`adda/suba` 不改 CCR；`cmp/cmpa/tst` 不写普通目的寄存器；算术指令按各自规则更新 X。完整语义以 68020 手册和定向测试为准。
- [ ] 至少覆盖分支条件：EQ/NE 看 Z，MI/PL 看 N，CS/CC 看 C，HI=¬C∧¬Z，LS=C∨Z，GE=N==V，LT=N!=V，GT=¬Z∧(N==V)，LE=Z∨(N!=V)。
- [ ] 对移位/旋转的零计数、X 与 C 更新、`bftst` 的位域结果、乘法和部分宽度写建立边界测试；未实现的特殊形式不得静默退化成只更新 N/Z。
- [ ] 将 CCR read/write 和 EA 副作用加入调度元数据。无读者的死标志可按公共活性规则消除，仍有读者的标志、源目的同寄存器和 `@+/@-` 更新必须保持原微步骤顺序。
- [ ] 分别报告“独立操作并行”和“依赖 ALU 组合链”的收益及最大组合链，不能把 m68k 的较少静态指令数直接等同于更少存储器事务或更高 Fmax。

### 5.6 大端存储器与地址副作用

- [ ] 定义 32 位大端数据 RAM 的 byte/word/long 地址和 byte-lane 映射；测试 `move.b/w/l` 的读写位置、符号扩展和跨寄存器部分写，禁止直接复用 RV32 小端打包。
- [ ] `@+/@-` 按访问宽度更新地址；特别覆盖 A7/SP 的 byte 访问步长规则，以及 long/word 访问的对齐要求。`movem` 按每个 32 位传输更新。
- [ ] 68020 未对齐 word/long 若纳入支持，必须展开为正确总线事务并验证反压；若首阶段限定对齐数据，则把限制写入目标契约并用测试明确拒绝越界形式，不能混用 68000 与 68020 行为。
- [ ] AXI 若后续开放给 m68k，需单独验证大端 wdata/rdata、WSTRB byte lane 和非 32 位访问；未完成前 `-arch m68k --axi` 应明确报错。

## 6. Mealy/PC 公共正确性任务

- [x] 删除新目标路径上的末条指令固定 `pc+4` 假设。顺序下一条地址来自解析到的下一条指令；最后一条正常 fallthrough 应使用明确的长度信息或进入定义好的 sentinel，而不是猜 `+4`。
- [ ] `next_group()` 仍以 leader、控制流和存储器事务为基本边界，并新增谓词/flags 的正确性约束；不得把含第二个存储器事务的微步骤合并进去。
- [ ] 直接分支目标保持原架构地址查表，内部状态保持稠密；间接跳转和从存储器恢复的返回地址必须通过 `mealy_arch_state` 等映射。
- [x] 检查 blocking assignment 形成的依赖链严格等于原指令/微步骤顺序，尤其覆盖源目的同寄存器、写回寻址、自动递增、条件写入和标志覆盖。
- [x] 默认 optimized 与 `--no-opt` 使用完全相同的指令 lowering，禁止两套语义实现各自漂移。
- [ ] 新增 `--no-opt`/`--opt` 差分用例必须覆盖每次 bug 修复对应的原始 asm。

## 7. `c2hdl.sh` 和本地 bare-metal/newlib 工具链

### 7.1 工具链发现

本地优先使用以下工具链：

```bash
# ARM：bare-metal，通常配 newlib
arm-none-eabi-gcc
arm-none-eabi-objdump
arm-none-eabi-objcopy

# MSP430：GCC/binutils newlib 工具链
msp430-elf-gcc
msp430-elf-objdump
msp430-elf-objcopy

# m68k：68020 bare-metal/newlib 工具链
m68k-unknown-elf-gcc
m68k-unknown-elf-objdump
m68k-unknown-elf-objcopy
```

若本机安装使用 `arm-unknown-eabi`、`msp430-unknown-elf` 或其他 triplet，通过 prefix/路径覆盖，不修改架构语义：

```bash
ARM_PREFIX=${ARM_PREFIX:-arm-none-eabi}
MSP430_PREFIX=${MSP430_PREFIX:-msp430-elf}
M68K_PREFIX=${M68K_PREFIX:-m68k-unknown-elf}

# 示例：本地实际使用 unknown triplet 时
ARM_PREFIX=arm-unknown-eabi bash test-arch.sh arm
MSP430_PREFIX=msp430-unknown-elf bash test-arch.sh msp430
M68K_PREFIX=m68k-unknown-elf bash test-arch.sh m68k
# 本地仅有 Linux triplet 时也只使用其 freestanding 编译/binutils：
M68K_PREFIX=m68k-unknown-linux-gnu bash test-arch.sh m68k
```

- [x] 给 `.sh` 增加明确的 `-objcopy` 覆盖选项，避免回归脚本再建立伪 `riscv32-linux-gnu-objcopy` 符号链接。
- [x] 解析完 `-arch` 后再选择目标默认工具链；用户显式给出的 `-cc/-objdump/-objcopy` 优先级最高。
- [x] `-mabi` 继续作为 RISC-V 选项；ARM/MSP430/m68k 收到不适用选项时给出清楚错误或目标专用处理，不能静默拼接成 RISC-V 命令。
- [ ] 记录以下版本和 newlib/libgcc 路径，确认使用的确实是本地交叉工具链：

```bash
$CC --version
$CC -dumpfullversion
$CC -print-file-name=libc.a
$CC -print-file-name=libgcc.a
$OBJDUMP --version
iverilog -V
```

### 7.2 newlib 边界

- [x] 第一阶段使用 newlib 工具链的编译器和 binutils，但不依赖 semihosting、宿主机文件系统或未实现的 `printf/malloc` 系统调用。
- [x] 保留 freestanding 输出通道，使用现有内存映射 stdio 或目标专用最小 putchar/final-memory 检查。
- [x] 编译器产生 `memcpy/memset`、乘除法或 64 位辅助调用时，要么链接并转换相应例程，要么调整测试源码和编译选项避免该功能；不得留下未解析符号后仍宣称通过。
- [x] newlib 的不同 multilib 可能改变 ARM/MSP430/m68k 指令集。最终链接和 objdump 必须使用完全一致的目标专用 `-march/-mcpu/-marm/-mfloat-abi/-msoft-float` 等选项。

## 8. 回归验证实施

新增当前 C 路线的 `test-arch.sh`（名称可调整），不要继续扩展已弃用的 Lisp `test-ilp.sh`。脚本至少支持：

```bash
bash test-arch.sh rv32
MSP430_PREFIX=msp430-elf bash test-arch.sh msp430
ARM_PREFIX=arm-none-eabi bash test-arch.sh arm
M68K_PREFIX=m68k-unknown-elf bash test-arch.sh m68k
bash test-arch.sh all
```

### 8.1 公共测试流程

每个目标、每个测试程序都执行：

1. [x] 用目标专用编译选项和 linker script 从 C 重新构建 ELF。
2. [x] 用匹配的 objdump 生成 `.s`，扫描未支持指令和未解析符号。
3. [x] 用 `gcc -std=c99 -O2 -Wall -Wextra -Werror` 构建当前转换器。
4. [x] 从同一 `.s` 分别生成 `--no-opt` 和默认 `--opt` HDL。
5. [x] 用相同入口、初始存储器、输入、随机种子和超时编译/运行两套 SystemVerilog testbench。
6. [x] 比较最终存储器、输出事务、架构可见返回结果和结束状态；允许周期数不同。
7. [x] 用固定及随机 `ready` 反压各运行一次，检查等待期间 `pc/valid/addr/write/size/wdata` 稳定。
8. [x] 打印指令/微步骤数、超状态数、最大超状态长度、baseline/optimized 周期数；这些指标用于发现异常，不设虚假的固定压缩率门槛。
9. [x] 任一 warning-as-empty、未知 PC、存储器越界、请求变化、超时或输出差异均使脚本失败。

### 8.2 MSP430 定向测试

- [x] `.b/.w` 读写、16 位回绕、符号扩展和奇/偶地址边界。
- [x] 寄存器、立即数、索引、绝对、符号、`@Rn`、`@Rn+` 寻址。
- [x] 单访存 `ALU @Rn+,dst` 与双访存 ALU 的微步骤差分。
- [x] 所有已接受条件跳转的有符号/无符号边界，包括 N≠V、无借位 carry 和零标志。
- [x] 16 位 `int` 语义下的算术；另用显式 `uint32_t` 测试 GCC 展开的多字操作和辅助例程。
- [x] `call/ret`、嵌套调用、递归、栈上的返回地址和间接返回 PC 映射。
- [x] 不直接把现有假定 32 位 `int` 的 C 示例输出当作 MSP430 golden；MSP430 的 `int` 通常为 16 位，应使用显式宽度类型和目标自己的期望结果。

### 8.3 ARM 定向测试

- [x] 数据处理、立即数、寄存器移位和移位操作数。
- [x] 全部已接受谓词及 NZCV 边界，包括有符号溢出、无符号 carry 和条件不成立时不写目的寄存器。
- [x] byte/halfword/word load/store、符号扩展、pre/post-index 和 writeback。
- [x] `stm/ldm`、push/pop、LR 保存、PC 恢复、嵌套调用和递归。
- [x] 直接分支、`bx`、间接函数调用、PC 读取和稠密状态映射。
- [x] 确认 objdump 中没有 Thumb、VFP/NEON、ARMv5+ 或意外 multilib 指令。

### 8.4 m68k 定向测试

- [ ] 用原 asm fixture 覆盖 `%An@/@+/@-`、位移、`:w/:l` 索引、`:4/:8` 缩放、负位移、PC-relative `lea`、符号/绝对地址和变长下一 PC。
- [ ] 覆盖存储器到存储器 `move`、`%a1@+,%a0@+` 双指针更新、`pea` 压栈，以及读/写微步骤在随机 ready 下的请求稳定性。
- [ ] 覆盖 `movem` 预递减保存、后增量恢复、嵌套调用、递归、`bsr/jsr/rts` 和“跳到下一条”的合法 `bsr`，逐字检查大端栈内容和原 PC 返回映射。
- [ ] 覆盖 CCR 的 X/N/Z/V/C、全部已接受 `bcc` 条件、零计数移位、部分寄存器写、`movea.w` 符号扩展、`mulsw/mulsl` 和寄存器/存储器 `bftst`。
- [ ] 覆盖大端 byte/word/long 读写、A7/SP byte 自动增减步长、对齐限制及未对齐访问的明确行为。
- [ ] 对 `pqivf_search_one + pqivf_infer_dma` 运行同一输入的 C golden、`--no-opt` 和 `--opt` 三方差分，比较 top-k id/dist、错误字段、最终存储器和输出；不把 IO/libc 纳入推理电路边界。
- [ ] 扫描最终 objdump，确认没有 FPU、68040+、ColdFire 或未支持位域指令；未知指令和未解析辅助符号必须使回归失败。

### 8.5 回归控制组

- [ ] 在相同主机重跑现有 RV32/RV64 C 路线测试，确认公共重构前后语义一致。
- [x] 至少保留一个 RV32 `--axi` 回归；若新目标首阶段尚不支持 AXI，应在 CLI 明确拒绝并列入后续 TODO，不能生成未经验证的 AXI HDL。
- [ ] 若为新目标实现 AXI，则 MSP430 的 16 位数据与 byte lane/wstrb、ARM 的全部访问宽度、m68k 的大端数据和 byte lane 都要加入反压测试。

## 9. 建议提交顺序与最终交付

1. [x] `TargetSpec`、目标 parser、微步骤和内存参数化；RV32 控制组通过。
2. [x] MSP430 基础指令、寻址、flags、调用/返回；baseline/optimized 差分通过。
3. [ ] MSP430 Mealy 并行化、PC 稠密化和反压回归通过。
4. [x] ARMv4T/A32 数据处理、load/store、谓词和 flags；定向测试通过。
5. [ ] ARM 多寄存器访存、调用/返回、间接 PC 和 Mealy 优化通过。
6. [ ] m68k 有效地址、存储器微步骤、`movem`、CCR 和变长控制流；定向测试通过。
7. [ ] m68k 大端存储器、调用/返回、Mealy 优化及 PQIVF 双推理函数差分通过。
8. [ ] `.sh` 工具链选择、目标 linker script、`test-arch.sh` 和 README 支持矩阵完成。
9. [ ] `all` 回归通过，工作区干净，复查 diff 后推送 `main`。

最终报告必须列出：每个目标实际工具链 triplet/version、运行的测试数、未知指令数（应为零）、baseline/optimized 结果、周期统计和仍存在且会明确报错的限制。任何“本机未安装工具链”“仅编译未仿真”或“只覆盖手工 fixture”的情况都要如实标记，不得视为架构支持完成。
