# TODO：为 c2hdl 增加 MSP430 与 ARM 架构支持

本文档是交给本地 AI 的实施与回归验证任务书。目标是扩展**当前 ISO C99 路线** `c2hdl.c` 以及用户使用的 `c2hdl.sh -arch` 接口，而不是给已弃用的 `asm2hdl.lisp` / `ilp.lisp` 增加另一套后端。

当前状态：**部分完成，未达标。** 已完成 TargetSpec 抽象与 MSP430 的 `--no-opt`
 lowering；ARM 后端、MSP430 `--opt`、`test-arch.sh` 与反压测试均未完成。

已真实验证：
- 工具链：`arm-unknown-linux-gnueabi-gcc`、`msp430-elf-gcc`（均 Gentoo 16.2.1），
  binutils 2.47，iverilog v13_0。
- MSP430 软件乘法需显式链接
  `/usr/lib/gcc/msp430-elf/16/430/libmul_none.a` + `libgcc.a`；
  `__mspabi_mpyi` 不在 libgcc 内。
- RV32 fibonacci 的 `--no-opt`/`--opt` HDL 与 testbench 逐字节不变。
- MSP430 fibonacci 的 `--no-opt` 可编译并在 iverilog 下运行。

明确未完成（不得视为已支持）：
- MSP430 `--opt` 路径对双访存配对步骤仍生成错误 HDL；`--no-opt` 的配对步骤
  也未跑通到正确结果值。
- MSP430 结果值尚未与本机参考比对通过。
- ARM 后端完全未实现。
- `test-arch.sh`、`--no-opt`/`--opt` 差分、随机 `ready` 反压、标志定向测试均未做。
- README 支持矩阵未更新。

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

可以额外接受别名 `armv4t-a32`，但 `arm` 必须始终表示上述受限目标，不能随本机 GCC 默认配置漂移。未支持的指令、寻址方式或目标组合必须**报错并指出原 asm 行/PC**；新后端不得沿用“warning 后生成空操作”的静默降级。

完成本 TODO 的最低标准：

- [ ] 现有 RV32/RV64 回归不退化。
- [ ] `msp430` 和 `arm` 都能从本地 C 源码经对应工具链生成 baseline 与 optimized HDL。
- [ ] 两种架构的 `--no-opt` 与 `--opt` 在相同输入下具有相同最终存储器、标准输出和架构可见结果。
- [ ] 直接分支、间接跳转、函数调用/返回和 PC 稠密化均有定向测试。
- [ ] 存储器 `ready` 随机反压下结果不变，请求在等待期间保持稳定。
- [ ] 所有本地实际运行过的命令、工具链版本和回归摘要写入最终提交说明或测试输出；未运行的项目不得标记完成。

## 1. 本地 AI 的工作纪律

- [ ] 开始前读取 `README.md`、`c2hdl.c`、`c2hdl.sh` 和本文件；先确认当前分支与基线提交。
- [ ] 先用现有工具链跑通 RV32 基线，保存结果，再开始重构。
- [ ] 每完成一个阶段就做小提交：公共参数化、MSP430、ARM、优化修复、回归分别提交，避免一次性不可审查的大改动。
- [ ] 新架构只进入 C 路线。若保留 `c2hdl.sh` 的旧 Lisp 兼容路径，必须显式隔离；不得让 `-arch arm` 或 `-arch msp430` 落入 Lisp 后端。
- [ ] 不为“让回归通过”删除合法指令、绕过测试、放宽结果比较或把未知指令改成 NOP。
- [ ] 对 GCC 实际产生的指令建立支持清单。每次遇到未映射指令，先确定是后端缺口、编译选项漂移还是未链接的 `libgcc`/newlib 辅助例程，再修复根因。
- [ ] 每阶段更新本文件的复选框和 README 的支持矩阵，但只记录真实验证结果。

## 2. 先抽离目标描述，不复制两套 RV32 特判

### 2.1 目标描述与寄存器规范化

- [ ] 在 `c2hdl.c` 引入内部 `TargetSpec`（名称可调整），至少描述：
  - 目标枚举和显示名称；
  - 数据宽度、地址宽度和小端规则；
  - 支持的存储器访问宽度；
  - 寄存器名称、别名和是否属于特殊寄存器；
  - 条件码状态；
  - 是否允许直接/间接控制流、调用和返回的具体 lowering；
  - 是否使用原架构 PC 计算操作数。
- [ ] 把全局固定的 RV32 `reg_names`、`reg_used`、寄存器数量和特殊寄存器判断改为目标相关状态；默认初始化必须与当前 RV32 完全一致。
- [ ] ARM 至少规范化 `r0`～`r12`、`sp/r13`、`lr/r14`、`pc/r15` 以及 GCC objdump 可能出现的 `sl/fp/ip` 别名；NZCV/CPSR 不作为普通通用寄存器处理。
- [ ] MSP430 至少规范化 `pc/r0`、`sp/r1`、`sr/r2`、`cg/r3`、`r4`～`r15`；R2/R3 的常数发生器语义要在操作数解析层明确处理。
- [ ] 只声明实际使用的寄存器这一现有优化应保留，但新增目标的特殊 PC、状态寄存器和返回协议不能被误删。

### 2.2 分目标 tokenizer/parser

- [ ] 不把当前 `normalize_args()` 原样套到 ARM/MSP430。当前实现把 `#` 后内容当成 objdump 注释，会丢失 ARM `#imm` 和 MSP430 `#imm`。
- [ ] ARM parser 必须保留并正确拆分 `#imm`、移位操作数、`[Rn, ...]`、写回 `!`、寄存器列表 `{...}` 和条件/标志后缀。
- [ ] MSP430 parser 必须保留并区分 `#imm`、`@Rn`、`@Rn+`、`offset(Rn)`、`&absolute`、符号地址、`.w/.b` 后缀和 R2/R3 常数发生器形式。
- [ ] 优先让驱动使用本机 objdump 支持的 `--no-show-raw-insn`，减少原始机器码字段干扰；若兼容旧 objdump，则按目标跳过全部 raw encoding 字段，不能假设只有 RISC-V 风格的一个字段。
- [ ] 标签、命名分支目标、`<symbol>` 注释和 `objdump -S` 混杂的 C 源行必须分别有 fixture 测试。
- [ ] 保留每条指令的原架构 PC。`AUIPC`、A32 的 PC 读取语义和 MSP430 的 PC 相对寻址不能使用稠密状态编号代替。

### 2.3 用公共微步骤表示复杂指令

- [ ] 在现有 `Instruction` 与最终 HDL body 之间增加最小微步骤/IR 层，至少能表达：寄存器读、寄存器写、NZCV/SR 读写、ALU、地址计算、单存储器事务、条件谓词、直接/间接控制流。
- [ ] 普通指令仍应 lowering 为一个微步骤；复杂指令可 lowering 为同一原 asm 行下的多个顺序微步骤。
- [ ] 多次存储器访问必须展开。不得为了保留“一条 asm 一个状态”而给一次状态塞入多个互相等待的存储器事务。
- [ ] 展开后，只有首个微步骤作为原架构 PC 的外部入口；内部微步骤使用稠密内部状态，不能重复占用 `mealy_arch_state` 的同一 PC。
- [ ] 所有微步骤的 ASM-line assertion/debug 仍指向原始汇编行，并最好带有 substep 编号。
- [ ] `--no-opt` 在新目标上定义为“不合并超状态，每个微步骤一个状态”；`--opt` 再按相同依赖规则合并。文档和测试输出不能仍声称所有目标都严格一条 asm 一个物理状态。

## 3. MSP430 后端

### 3.1 编译目标和驱动映射

- [ ] `c2hdl.sh -arch msp430` 默认选择 `msp430-elf-gcc/objdump/objcopy`，同时允许环境变量或命令行覆盖完整工具路径。
- [ ] 第一阶段向编译器显式传递等价于 `-mcpu=msp430` 的目标选项，并禁用硬件乘法器依赖（本地工具链支持时使用 `-mhwmult=none`）；不得依赖某个具体 MCU 的默认外设。
- [ ] 提供 MSP430 专用 linker script/内存布局，不复用 RISC-V `mem.ld`。
- [ ] 修正固定 `hexdump -s 4096`、32 位 MIF 和 `MEM_WORDS*4` 等假设。MSP430 数据存储器按 16 位字组织但地址仍按字节递增，`.b/.w`、奇地址规则和字对齐行为必须明确。

### 3.2 指令和寻址 lowering

- [ ] 先覆盖本地 GCC 对定向测试实际产生的核心指令：`mov[.b/.w]`、算术/逻辑、`cmp/bit/test` 类、移位/循环移位、无条件/条件跳转、基础目标的 `call`、`ret`、`push/pop` 和必要伪指令。
- [ ] 首阶段可以拒绝 `dadd`、MSP430X 专属指令、中断/低功耗和未建模系统指令，但拒绝必须清晰。
- [ ] 实现寄存器、立即数、索引、符号、绝对、间接和 `@Rn+` 寻址；自动递增必须按 `.b/.w` 以及 PC/SP 等特殊寄存器规则使用正确步长，并保持源读、目的写和指针更新的架构顺序。
- [ ] 单访存融合指令（例如 `add.w @r5+,r6`）应生成一个存储器微步骤及同周期可完成的寄存器副作用，不要人为拆成 RV32 风格多条指令。
- [ ] 双访存指令（例如存储器源加存储器目的）必须展开为读/写等多个微步骤，并保留临时值，不能因 blocking assignment 改写源操作数。
- [ ] `call` 的压栈返回地址和 `ret` 的栈读取加间接跳转必须使用原架构 PC；稠密状态只作为内部实现。
- [ ] MSP430 的 16 位回绕、无符号/符号扩展和 byte 写回语义必须通过定向测试，不能用 32 位 Verilog 表达式隐式猜结果。

### 3.3 SR/NZCV 与 Mealy 优化

- [ ] 把 N/Z/C/V 及其他实际使用的 SR 位建模为独立架构状态或等效位域。
- [ ] 精确实现 accepted 指令的标志更新规则；特别注意减法/比较的 carry 是“无借位”语义，有符号跳转依赖 N/V，不能直接用 RV32 分支替换。
- [ ] `mov` 等不修改算术标志的指令不得被错误标记为写 NZCV。
- [ ] 在调度元数据中记录 flags read/write，并做简单 flags 活性判断：没有读者的死标志写入不应无条件阻断优化；仍有读者的条件码必须保持程序顺序。
- [ ] 验证 `@Rn+` 的指针更新、ALU 写回和标志更新在同一微步骤内不会因非阻塞/阻塞赋值顺序而出错。

## 4. ARMv4T/A32 后端

### 4.1 编译目标和驱动映射

- [ ] `c2hdl.sh -arch arm` 默认选择 `arm-none-eabi-gcc/objdump/objcopy`，允许覆盖为本地其他 bare-metal triplet。
- [ ] 显式使用 `-march=armv4t -marm -mfloat-abi=soft` 和一致的 AAPCS 设置；禁止编译器自行切换到 Thumb。
- [ ] 禁用 PIC/PIE 和未支持的浮点/原子扩展，保持 freestanding；检查最终 objdump，不能只信任编译参数。
- [ ] 提供 ARM 专用 linker script/内存布局，保持 32 位小端数据存储器接口。

### 4.2 指令 lowering

- [ ] 先覆盖本地 GCC 在测试程序上产生的 A32 整数指令：数据处理、立即数/寄存器移位、`mov/mvn`、乘法和必要 `libgcc` 辅助路径、单寄存器 load/store、直接/间接分支、调用/返回。
- [ ] 支持 ARM 操作数顺序和 `#imm`；实现编译测试实际用到的 `lsl/lsr/asr/ror` 移位操作数，不得把移位后的第二操作数误当成独立指令。
- [ ] 单寄存器 load/store 至少覆盖 byte/halfword/word 的符号与无符号形式、基址偏移和 GCC 使用的 pre/post-index/writeback 形式。
- [ ] 解析指令谓词 `eq/ne/cs-hs/cc-lo/mi/pl/vs/vc/hi/ls/ge/lt/gt/le/al`；每个条件写入都必须根据旧 NZCV 判定，不能仅支持条件分支。
- [ ] `cmp/cmn/tst/teq` 必须按只更新标志、不写普通目的寄存器处理；带 `s` 的数据处理指令才按 ARM 规则更新标志。
- [ ] A32 指令读取 PC 时遵守 ARMv4T/A32 的架构 PC 规则，使用原指令地址计算，不能使用 dense state。
- [ ] `bx`、`mov pc,lr`、合法 `ldr/pop {...,pc}` 等间接控制流统一进入原架构 PC→dense state 映射；返回 sentinel 协议继续有效。

### 4.3 多寄存器访存和栈

- [ ] 不要假设能用编译选项完全避开 `stm/ldm`。先收集 GCC 函数序言/尾声实际输出，再支持对应别名和模式，例如 `stmfd/ldmfd`、`push/pop` 及必要的 `ia/ib/da/db` 子集。
- [ ] 按寄存器编号顺序和寻址模式生成确定地址序列；写回 `!`、基址出现在寄存器列表中的情况若不在首阶段支持，必须报错。
- [ ] 每个寄存器传输是独立存储器微步骤；只有纯地址计算和可证明安全的寄存器副作用可以合并。
- [ ] 覆盖 `stm` 保存 LR、`ldm` 恢复 PC、嵌套调用、递归和存储器反压测试。

### 4.4 NZCV 与 Mealy 优化

- [ ] 将 NZCV 加入依赖元数据；不能把所有 ARM 指令简单视为无条件、无隐式状态的 RV32 指令。
- [ ] 条件执行若消除短分支，应允许谓词数据操作留在同一直线超状态，但必须保持源程序顺序及条件码活性。
- [ ] 带移位的 `s` 指令若修改 shifter carry，必须按 ARM 规则处理；未实现的变体应拒绝，不得退化为只更新 N/Z。
- [ ] 为“独立操作并行”和“依赖 ALU 形成组合链”分别保留测试；优化后比较结果，同时报告最大超状态微步骤数，避免只追求周期数而隐藏组合路径增长。

## 5. Mealy/PC 公共正确性任务

- [ ] 删除新目标路径上的末条指令固定 `pc+4` 假设。顺序下一条地址来自解析到的下一条指令；最后一条正常 fallthrough 应使用明确的长度信息或进入定义好的 sentinel，而不是猜 `+4`。
- [ ] `next_group()` 仍以 leader、控制流和存储器事务为基本边界，并新增谓词/flags 的正确性约束；不得把含第二个存储器事务的微步骤合并进去。
- [ ] 直接分支目标保持原架构地址查表，内部状态保持稠密；间接跳转和从存储器恢复的返回地址必须通过 `mealy_arch_state` 等映射。
- [ ] 检查 blocking assignment 形成的依赖链严格等于原指令/微步骤顺序，尤其覆盖源目的同寄存器、写回寻址、自动递增、条件写入和标志覆盖。
- [ ] 默认 optimized 与 `--no-opt` 使用完全相同的指令 lowering，禁止两套语义实现各自漂移。
- [ ] 新增 `--no-opt`/`--opt` 差分用例必须覆盖每次 bug 修复对应的原始 asm。

## 6. `c2hdl.sh` 和本地 bare-metal/newlib 工具链

### 6.1 工具链发现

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
```

若本机安装使用 `arm-unknown-eabi`、`msp430-unknown-elf` 或其他 triplet，通过 prefix/路径覆盖，不修改架构语义：

```bash
ARM_PREFIX=${ARM_PREFIX:-arm-none-eabi}
MSP430_PREFIX=${MSP430_PREFIX:-msp430-elf}

# 示例：本地实际使用 unknown triplet 时
ARM_PREFIX=arm-unknown-eabi bash test-arch.sh arm
MSP430_PREFIX=msp430-unknown-elf bash test-arch.sh msp430
```

- [ ] 给 `.sh` 增加明确的 `-objcopy` 覆盖选项，避免回归脚本再建立伪 `riscv32-linux-gnu-objcopy` 符号链接。
- [ ] 解析完 `-arch` 后再选择目标默认工具链；用户显式给出的 `-cc/-objdump/-objcopy` 优先级最高。
- [ ] `-mabi` 继续作为 RISC-V 选项；ARM/MSP430 收到不适用选项时给出清楚错误或目标专用处理，不能静默拼接成 RISC-V 命令。
- [ ] 记录以下版本和 newlib/libgcc 路径，确认使用的确实是本地交叉工具链：

```bash
$CC --version
$CC -dumpfullversion
$CC -print-file-name=libc.a
$CC -print-file-name=libgcc.a
$OBJDUMP --version
iverilog -V
```

### 6.2 newlib 边界

- [ ] 第一阶段使用 newlib 工具链的编译器和 binutils，但不依赖 semihosting、宿主机文件系统或未实现的 `printf/malloc` 系统调用。
- [ ] 保留 freestanding 输出通道，使用现有内存映射 stdio 或目标专用最小 putchar/final-memory 检查。
- [ ] 编译器产生 `memcpy/memset`、乘除法或 64 位辅助调用时，要么链接并转换相应例程，要么调整测试源码和编译选项避免该功能；不得留下未解析符号后仍宣称通过。
- [ ] newlib 的不同 multilib 可能改变 ARM/MSP430 指令集。最终链接和 objdump 必须使用完全一致的 `-march/-mcpu/-marm/-mfloat-abi` 等选项。

## 7. 回归验证实施

新增当前 C 路线的 `test-arch.sh`（名称可调整），不要继续扩展已弃用的 Lisp `test-ilp.sh`。脚本至少支持：

```bash
bash test-arch.sh rv32
MSP430_PREFIX=msp430-elf bash test-arch.sh msp430
ARM_PREFIX=arm-none-eabi bash test-arch.sh arm
bash test-arch.sh all
```

### 7.1 公共测试流程

每个目标、每个测试程序都执行：

1. [ ] 用目标专用编译选项和 linker script 从 C 重新构建 ELF。
2. [ ] 用匹配的 objdump 生成 `.s`，扫描未支持指令和未解析符号。
3. [ ] 用 `gcc -std=c99 -O2 -Wall -Wextra -Werror` 构建当前转换器。
4. [ ] 从同一 `.s` 分别生成 `--no-opt` 和默认 `--opt` HDL。
5. [ ] 用相同入口、初始存储器、输入、随机种子和超时编译/运行两套 SystemVerilog testbench。
6. [ ] 比较最终存储器、输出事务、架构可见返回结果和结束状态；允许周期数不同。
7. [ ] 用固定及随机 `ready` 反压各运行一次，检查等待期间 `pc/valid/addr/write/size/wdata` 稳定。
8. [ ] 打印指令/微步骤数、超状态数、最大超状态长度、baseline/optimized 周期数；这些指标用于发现异常，不设虚假的固定压缩率门槛。
9. [ ] 任一 warning-as-empty、未知 PC、存储器越界、请求变化、超时或输出差异均使脚本失败。

### 7.2 MSP430 定向测试

- [ ] `.b/.w` 读写、16 位回绕、符号扩展和奇/偶地址边界。
- [ ] 寄存器、立即数、索引、绝对、符号、`@Rn`、`@Rn+` 寻址。
- [ ] 单访存 `ALU @Rn+,dst` 与双访存 ALU 的微步骤差分。
- [ ] 所有已接受条件跳转的有符号/无符号边界，包括 N≠V、无借位 carry 和零标志。
- [ ] 16 位 `int` 语义下的算术；另用显式 `uint32_t` 测试 GCC 展开的多字操作和辅助例程。
- [ ] `call/ret`、嵌套调用、递归、栈上的返回地址和间接返回 PC 映射。
- [ ] 不直接把现有假定 32 位 `int` 的 C 示例输出当作 MSP430 golden；MSP430 的 `int` 通常为 16 位，应使用显式宽度类型和目标自己的期望结果。

### 7.3 ARM 定向测试

- [ ] 数据处理、立即数、寄存器移位和移位操作数。
- [ ] 全部已接受谓词及 NZCV 边界，包括有符号溢出、无符号 carry 和条件不成立时不写目的寄存器。
- [ ] byte/halfword/word load/store、符号扩展、pre/post-index 和 writeback。
- [ ] `stm/ldm`、push/pop、LR 保存、PC 恢复、嵌套调用和递归。
- [ ] 直接分支、`bx`、间接函数调用、PC 读取和稠密状态映射。
- [ ] 确认 objdump 中没有 Thumb、VFP/NEON、ARMv5+ 或意外 multilib 指令。

### 7.4 回归控制组

- [ ] 在相同主机重跑现有 RV32/RV64 C 路线测试，确认公共重构前后语义一致。
- [ ] 至少保留一个 RV32 `--axi` 回归；若新目标首阶段尚不支持 AXI，应在 CLI 明确拒绝并列入后续 TODO，不能生成未经验证的 AXI HDL。
- [ ] 若为新目标实现 AXI，则 MSP430 的 16 位数据与 byte lane/wstrb、ARM 的全部访问宽度都要加入反压测试。

## 8. 建议提交顺序与最终交付

1. [ ] `TargetSpec`、目标 parser、微步骤和内存参数化；RV32 控制组通过。
2. [ ] MSP430 基础指令、寻址、flags、调用/返回；baseline/optimized 差分通过。
3. [ ] MSP430 Mealy 并行化、PC 稠密化和反压回归通过。
4. [ ] ARMv4T/A32 数据处理、load/store、谓词和 flags；定向测试通过。
5. [ ] ARM 多寄存器访存、调用/返回、间接 PC 和 Mealy 优化通过。
6. [ ] `.sh` 工具链选择、目标 linker script、`test-arch.sh` 和 README 支持矩阵完成。
7. [ ] `all` 回归通过，工作区干净，复查 diff 后推送 `main`。

最终报告必须列出：每个目标实际工具链 triplet/version、运行的测试数、未知指令数（应为零）、baseline/optimized 结果、周期统计和仍存在且会明确报错的限制。任何“本机未安装工具链”“仅编译未仿真”或“只覆盖手工 fixture”的情况都要如实标记，不得视为架构支持完成。
