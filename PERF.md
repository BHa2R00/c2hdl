# Cross-target performance and conformance report

Generated from a real `tests/regress.sh` run on this host (`main` after the
ARM and MSP430 backends landed `--opt` and the `--axi` adapter).  Every number
below comes from an `iverilog`/`vvp` simulation of the generated HDL; nothing is
estimated.  A dash means the target rejects that mode (see the support matrix
in `README.md`), never that it silently passed.

Toolchains: arm-none-eabi-gcc 16.2.1 (20261212), msp430-elf-gcc 16.2.1
(20261212), riscv32-unknown-elf-gcc 16.2.1 (20261212); iverilog 13.0.

## How to reproduce

<pre>
AXI=1 bash tests/regress.sh rv32e
AXI=1 bash tests/regress.sh rv32i
AXI=1 bash tests/regress.sh rv32im
AXI=1 bash tests/regress.sh arm
AXI=1 bash tests/regress.sh msp430
bash test-arch.sh all          # multi-target directed golden test
</pre>

`AXI=1` is the default; the switch exists so a run can skip the AXI4-Lite
variants.  `RANDOM_READY=0` skips the random-`ready` backpressure variants.

## Simulation cycles per example and variant

`base` is `--no-opt`, `opt` is `--opt`, `opt1` is `--opt1`, and `opt+axi` is
`--opt` with the AXI4-Lite adapter (`--axi`).  All are fixed-`ready`; the
random-`ready` run of each variant is verified to produce an identical final
RAM image by the harness.

| target | example | insns | base | opt | opt1 | opt+axi | base HDL lines | opt HDL lines |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| rv32e | binarysearch | 76 | 681 | 318 | 318 | 474 | 203 | 469 |
| rv32e | fibonacci | 51 | 694 | 600 | 600 | 988 | 149 | 522 |
| rv32e | insertsort | 163 | 12385 | 9582 | 9582 | 15764 | 377 | 1374 |
| rv32e | jal_symbol | 48 | 471 | 275 | 275 | 367 | 146 | 366 |
| rv32e | levenshtein | 115 | 27387 | 20801 | 20801 | 32337 | 283 | 833 |
| rv32e | prime | 142 | 4091 | 1817 | 1817 | 2029 | 339 | 911 |
| rv32e | quicksort | 244 | 6367 | 4956 | 4956 | 8142 | 539 | 2150 |
| rv32e | tea | 181 | 763 | 386 | 386 | 578 | 417 | 1219 |
| rv32i | binarysearch | 76 | 681 | 318 | 318 | 474 | 203 | 469 |
| rv32i | fibonacci | 51 | 694 | 600 | 600 | 988 | 149 | 522 |
| rv32i | insertsort | 164 | 12345 | 9588 | 9588 | 15774 | 380 | 1400 |
| rv32i | jal_symbol | 53 | 463 | 287 | 287 | 387 | 158 | 424 |
| rv32i | levenshtein | 121 | 27909 | 19235 | 19235 | 29727 | 300 | 825 |
| rv32i | prime | 139 | 2106 | 1253 | 1253 | 1365 | 334 | 929 |
| rv32i | quicksort | 245 | 6303 | 4943 | 4943 | 8117 | 542 | 2182 |
| rv32i | tea | 173 | 755 | 375 | 375 | 559 | 405 | 1133 |
| rv32im | binarysearch | 76 | 681 | 318 | 318 | 474 | 203 | 469 |
| rv32im | fibonacci | 51 | 694 | 600 | 600 | 988 | 149 | 522 |
| rv32im | insertsort | 162 | 12298 | 9588 | 9588 | 15774 | 376 | 1396 |
| rv32im | jal_symbol | 53 | 463 | 287 | 287 | 387 | 158 | 424 |
| rv32im | levenshtein | 121 | 27909 | 19235 | 19235 | 29727 | 300 | 825 |
| rv32im | prime | 90 | 1622 | 997 | 997 | 1137 | 234 | 642 |
| rv32im | quicksort | 243 | 6256 | 4943 | 4943 | 8117 | 538 | 2178 |
| rv32im | tea | 174 | 762 | 375 | 375 | 559 | 407 | 1135 |
| arm | binarysearch | 70 | 651 | 571 | - | 751 | 238 | 220 |
| arm | fibonacci | 50 | 599 | 597 | - | 935 | 195 | 193 |
| arm | insertsort | 135 | 10249 | 10149 | - | 15859 | 370 | 360 |
| arm | jal_symbol | 39 | 404 | 355 | - | 451 | 177 | 171 |
| arm | levenshtein | 112 | 34694 | 30243 | - | 44911 | 317 | 288 |
| arm | prime | 170 | 2707 | 2591 | - | 2827 | 438 | 430 |
| arm | quicksort | 205 | 5640 | 5539 | - | 8613 | 518 | 507 |
| arm | tea | 159 | 738 | 523 | - | 727 | 416 | 363 |
| msp430 | binarysearch | 116 | 1032 | 702 | 702 | 972 | 293 | 237 |
| msp430 | fibonacci | 57 | 701 | 689 | 689 | 1087 | 175 | 163 |
| msp430 | insertsort | 165 | 12078 | 11112 | 11112 | 17464 | 412 | 371 |
| msp430 | jal_symbol | 50 | 563 | 458 | 458 | 628 | 163 | 151 |
| msp430 | levenshtein | 151 | 63556 | 53074 | 53074 | 74890 | 367 | 318 |
| msp430 | prime | 193 | 6230 | 3491 | 3491 | 4131 | 450 | 388 |
| msp430 | quicksort | 252 | 6531 | 6006 | 6006 | 9498 | 629 | 583 |
| msp430 | tea | 242 | 2069 | 1564 | 1564 | 2062 | 555 | 485 |

## Superstate statistics

`--opt` merges straight-line runs into superstates.  `max` is the largest
number of original instructions folded into one state; `mem` counts superstates
that own a memory transaction (one per state, never two).

The `opt HDL lines` column is *larger* than `base` on RV32: `--opt` switches the
FSM from `case(pc)` to dense `mealy_state` numbering and therefore emits the two
`mealy_state_arch` / `mealy_arch_state` mapping functions that translate between
state numbers and architectural PCs.  That table is pure boilerplate; the
executed logic is smaller (fewer states and fewer cycles), which is what the
cycle columns show.

| target | example | insns | superstates | max insns/state | mem superstates |
| --- | --- | --- | --- | --- | --- |
| rv32e | binarysearch | 76 | 27 | 7 | 16 |
| rv32e | fibonacci | 51 | 32 | 3 | 29 |
| rv32e | insertsort | 163 | 89 | 12 | 78 |
| rv32e | jal_symbol | 48 | 23 | 7 | 11 |
| rv32e | levenshtein | 115 | 56 | 10 | 36 |
| rv32e | prime | 142 | 71 | 6 | 24 |
| rv32e | quicksort | 244 | 146 | 12 | 128 |
| rv32e | tea | 181 | 74 | 14 | 61 |
| rv32i | binarysearch | 76 | 27 | 7 | 16 |
| rv32i | fibonacci | 51 | 32 | 3 | 29 |
| rv32i | insertsort | 164 | 91 | 12 | 80 |
| rv32i | jal_symbol | 53 | 27 | 6 | 15 |
| rv32i | levenshtein | 121 | 54 | 10 | 34 |
| rv32i | prime | 139 | 78 | 6 | 21 |
| rv32i | quicksort | 245 | 149 | 12 | 130 |
| rv32i | tea | 173 | 68 | 14 | 54 |
| rv32im | binarysearch | 76 | 27 | 7 | 16 |
| rv32im | fibonacci | 51 | 32 | 3 | 29 |
| rv32im | insertsort | 162 | 91 | 9 | 80 |
| rv32im | jal_symbol | 53 | 27 | 5 | 15 |
| rv32im | levenshtein | 121 | 54 | 10 | 34 |
| rv32im | prime | 90 | 46 | 5 | 21 |
| rv32im | quicksort | 243 | 149 | 9 | 130 |
| rv32im | tea | 174 | 68 | 14 | 54 |
| arm | binarysearch | 70 | 50 | 4 | 16 |
| arm | fibonacci | 50 | 41 | 6 | 27 |
| arm | insertsort | 135 | 117 | 6 | 72 |
| arm | jal_symbol | 39 | 25 | 4 | 5 |
| arm | levenshtein | 112 | 63 | 10 | 19 |
| arm | prime | 170 | 146 | 4 | 11 |
| arm | quicksort | 205 | 176 | 6 | 108 |
| arm | tea | 159 | 88 | 11 | 46 |
| msp430 | binarysearch | 116 | 59 | 7 | 31 |
| msp430 | fibonacci | 57 | 43 | 4 | 30 |
| msp430 | insertsort | 165 | 113 | 11 | 72 |
| msp430 | jal_symbol | 50 | 38 | 7 | 20 |
| msp430 | levenshtein | 151 | 100 | 7 | 59 |
| msp430 | prime | 193 | 131 | 8 | 46 |
| msp430 | quicksort | 252 | 176 | 11 | 115 |
| msp430 | tea | 242 | 168 | 9 | 107 |

## `--opt1` forwarding and dead-write elimination

`--opt1` implies `--opt` and adds greedy dataflow forwarding plus dead
register-write elimination.  RV32E/I/M and MSP430 implement it; ARM reports
`--opt1 is not implemented for target arm` (rc 2) and the harness records the
variant as unsupported.  For MSP430 every example reports 0 forwarded reads and
0 eliminated writes: the straight-line runs GCC emits there either carry flag
side effects (which `--opt1` does not touch) or define only the callee-saved
r4-r10, which the C ABI keeps live.  The analysis runs and is verified by
`tests/fixtures/msp430/chains.s`, which chains values through the caller-saved
r11-r15 (7 forwarded reads, 7 eliminated writes) and stores them unchanged.

| target | example | forwarded reads | eliminated dead writes | changed regions |
| --- | --- | --- | --- | --- |
| rv32e | binarysearch | 3 | 3 | 1 |
| rv32e | fibonacci | 1 | 1 | 1 |
| rv32e | insertsort | 18 | 18 | 13 |
| rv32e | jal_symbol | 2 | 2 | 2 |
| rv32e | levenshtein | 5 | 5 | 3 |
| rv32e | prime | 7 | 7 | 5 |
| rv32e | quicksort | 19 | 19 | 14 |
| rv32e | tea | 42 | 40 | 12 |
| rv32i | binarysearch | 3 | 3 | 1 |
| rv32i | fibonacci | 1 | 1 | 1 |
| rv32i | insertsort | 17 | 17 | 13 |
| rv32i | jal_symbol | 1 | 1 | 1 |
| rv32i | levenshtein | 5 | 5 | 3 |
| rv32i | prime | 2 | 2 | 2 |
| rv32i | quicksort | 18 | 18 | 14 |
| rv32i | tea | 43 | 41 | 12 |
| rv32im | binarysearch | 3 | 3 | 1 |
| rv32im | fibonacci | 1 | 1 | 1 |
| rv32im | insertsort | 14 | 14 | 13 |
| rv32im | jal_symbol | 2 | 2 | 2 |
| rv32im | levenshtein | 5 | 5 | 3 |
| rv32im | prime | 3 | 3 | 3 |
| rv32im | quicksort | 15 | 15 | 14 |
| rv32im | tea | 41 | 39 | 12 |
| msp430 | binarysearch | 0 | 0 | 0 |
| msp430 | fibonacci | 0 | 0 | 0 |
| msp430 | insertsort | 0 | 0 | 0 |
| msp430 | jal_symbol | 0 | 0 | 0 |
| msp430 | levenshtein | 0 | 0 | 0 |
| msp430 | prime | 0 | 0 | 0 |
| msp430 | quicksort | 0 | 0 | 0 |
| msp430 | tea | 0 | 0 | 0 |

## Cycle totals

Sum over the eight examples.  These are active simulation cycles, so the ratio
between targets is an approximate code-size proxy, not a claim about a
synchronous-clock frequency.  `--opt1` has the same cycle count as `--opt` by
design: the superstate schedule is unchanged, and the win is fewer intermediate
register writes and less redundant dataflow.

| target | base cycles | opt cycles | opt/base |
| --- | --- | --- | --- |
| rv32e | 52839 | 38735 | 0.733 |
| rv32i | 51256 | 36599 | 0.714 |
| rv32im | 50685 | 36343 | 0.717 |
| arm | 55682 | 50568 | 0.908 |
| msp430 | 92760 | 77096 | 0.831 |

## Conformance

For every target and every example the harness checks:

* the final RAM image matches the host-compiled `hw_out[]` golden;
* `--opt` and `--opt1` produce the same final RAM as `--no-opt`;
* the random-`ready` backpressure run produces the same final RAM as fixed
  `ready` (an AXI or native handshake that lost a beat would break this);
* the generated testbench assertions pass: `asm_known(pc)`, in-range memory
  addresses, request stability while waiting for `ready`, and `valid` clearing
  after the handshake;
* no `unmapped instruction` warning, i.e. nothing was turned into a NOP.

Remaining explicitly rejected modes:

* `--opt1` on `arm`;
* `--opt1` on `rv32e/rv32i/rv32im` is implemented but does not change superstate
  scheduling, so its cycle count equals `--opt`;
* on the current MSP430 examples `--opt1` forwards nothing (see above), so its
  counts equal `--opt`;
* `m68k` is not implemented at all (no parser/target spec yet).

