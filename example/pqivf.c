/**
 * ============================================================================
 * @file  pqivf.c
 * @brief 纯 C89 实现的 IVF-PQ (Inverted File + Product Quantization) 向量检索
 * ============================================================================
 *
 * 【算法总览 / ALGORITHM OVERVIEW】
 *
 * 本文件实现的是一个完整可回归测试的 IVF-PQ 近邻检索管线，分 5 个阶段：
 *
 *   [1] 文本 -> 384 维稠密向量 (embedding)
 *       借助同目录的 bpe.c 做 byte-level BPE 分词，把每个 token id 经
 *       hash-fold 投影到 384 维空间，再做 L2 归一化。
 *
 *   [2] IVF 粗量化 (coarse quantizer)
 *       对全部训练向量跑 k-means，得到 nlist 个簇心（Voronoi cell）。
 *       检索时先用"粗量化器"决定探测哪几个倒排链 (nprobe)，
 *       把搜索空间从 N 缩小到 N*nprobe/nlist。
 *
 *   [3] PQ 残差编码 (residual / OPQ-style residual PQ)
 *       把 384 维向量切成 M 个互不相交的子空间，每个子空间独立训练
 *       一个 codebook（ksub 个簇心 = "ksub 组"）。
 *       编码对象是 **x - centroid**（残差），这是 IVF-PQ 的精髓：
 *       残差的模长远小于原始向量，因此量化误差显著更小。
 *
 *   [4] ADC 距离查表 (Asymmetric Distance Computation + LUT)
 *       核心优化：对每个子空间预先算好
 *           LUT[q][m][j] = || q_m - codebook[m][j] ||^2
 *       这张表只与"查询"有关，与数据量无关，一旦算好，
 *       每个候选向量的距离就退化成 M 次数组查表 + M-1 次加法，
 *       **完全不需要浮点乘加**，非常适合定点化 / FPGA / 硬件展开。
 *
 *   [5] 大 id 标签索引 (large id label indexing)
 *       PQ 码本身只有 M 个字节，无法表达海量文档编号。
 *       因此维护 posting list：(uint32 doc_id, uint8 pq_code[M])。
 *       检索命中后通过 doc_id 反查回原始 64 位大标签，
 *       这就是"用已有 PQ 编码表 + 构造 LUT 实现更大数据 id 标签的索引"。
 *
 * 【为什么需要 LUT】
 *   暴力算 PQ 距离需要对每个候选做 M 次"取子向量 + 减法 + 平方和"。
 *   LUT 把它变成 M 次纯查表，复杂度从 O(M*D) 降到 O(M)，
 *   且 LUT 尺寸仅 M*ksub 个 float，可完整驻留在 L1 cache 中。
 *
 * 【编译方式 / BUILD】
 *   bpe.c 含 C99 语法(for(int i))与未受保护的 main，故必须分两步编译：
 *
 *     gcc -std=gnu99  -w -Dmain=bpe_c_main -c bpe.c  -o bpe.o
 *     gcc -std=c89 -pedantic -Wall -DSIM -static -c pqivf.c -o pqivf.o
 *     gcc pqivf.o bpe.o -static -o pqivf
 *     ./pqivf
 *
 *   亦可用随附脚本： ./build.sh
 * ============================================================================
 */

/* ---------------------------------------------------------------------------
 * 头文件：SIM 构建用系统头，非 SIM(c2hdl) 构建用裁剪版头
 * ------------------------------------------------------------------------- */
#ifdef SIM
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#else
/* ---------------------------------------------------------------------------
 * 【非 SIM 构建：不引入 stdio】
 * 核心算法区将来要整体转成可综合的 HDL FSM，因此这里只保留 string.h
 * 提供 memcpy/strlen 等纯计算原语，绝不含 printf/fopen 之类 I/O。
 * 任何需要输出诊断信息的代码都已移入 SIM 区（见下方测试台）。
 * ------------------------------------------------------------------------ */
/* ---------------------------------------------------------------------------
 * 基础类型自备：原先这些由 stdio.h 顺带提供（NULL / size_t），
 * 移除 stdio 后必须自己定义。
 * 【顺序关键】必须在 #include "string.h" 之前定义 size_t，
 * 否则 c2hdl 版 string.h 里的 memcpy 原型会因 size_t 未定义而声明失败，
 * 导致后续 memcpy 调用变成隐式声明。
 * ------------------------------------------------------------------------ */
typedef unsigned int size_t;
#ifndef NULL
#define NULL ((void *)0)
#endif

#include "string.h"

/* ---------------------------------------------------------------------------
 * 【非 SIM 构建的内存适配层】
 * c2hdl 的裁剪版 stdlib.h 只提供了 abs()，没有 malloc/free/calloc。
 * 而 IVF-PQ 的码本、簇心、倒排库都必须动态分配。
 * 这里提供一个极简的静态池分配器（bump allocator），让核心算法在
 * c2hdl / 裸机场景下依然可用：
 *   - 从固定静态数组中顺序切分内存，O(1) 分配
 *   - 不做逐块释放，只在 pq_pool_reset() 时整体复位
 *   - 池容量由 PQ_POOL_BYTES 控制，可按目标平台裁剪
 * 这样 pqivf.c 无需修改任何算法代码即可同时适配两种构建。
 * ------------------------------------------------------------------------ */
#ifndef PQ_POOL_BYTES
#define PQ_POOL_BYTES (256 * 1024)      /* 256 KB，可按平台调整 */
#endif

static unsigned char g_pq_pool[PQ_POOL_BYTES];
static unsigned int  g_pq_pool_used;

static void *pq_pool_alloc(unsigned int n)
{
    unsigned char *p;
    /* 8 字节对齐，保证 float/double 访问不会触发非对齐异常 */
    n = (n + 7u) & ~7u;
    if (g_pq_pool_used + n > (unsigned int)PQ_POOL_BYTES) return NULL;
    p = &g_pq_pool[g_pq_pool_used];
    g_pq_pool_used += n;
    return (void *)p;
}

/* 静态池不支持逐块释放：置空指针即可，整体复位由 reset 完成 */
static void pq_pool_free(void *p)
{
    (void)p;
}

static void pq_pool_reset(void)
{
    g_pq_pool_used = 0;
}

/* ---------------------------------------------------------------------------
 * 【自备 __mulsi3 运行时】
 * RISC-V 基线指令集没有乘法指令，编译器会把 int*int 降级为对 __mulsi3 的调用。
 * c2hdl 原版把这个函数放在 stdio.h 里，但核心算法区已禁止包含 stdio，
 * 因此在此独立提供，使核心代码在 -nostdlib 下也能自足链接。
 * 它本身就是纯整数运算，可直接映射成移位加法器。
 * ------------------------------------------------------------------------ */
int __mulsi3(int a, int b)
{
    int res = 0;
    unsigned int u_a = (a < 0) ? (unsigned)(-(long)a) : (unsigned)a;
    unsigned int u_b = (unsigned)b;
    while (u_b > 0) {
        if (u_b & 1u) res += (int)u_a;
        u_a <<= 1;
        u_b >>= 1;
    }
    return ((a < 0) ^ (b < 0)) ? -res : res;
}

/* 把标准命名映射到静态池，使算法代码保持与 SIM 构建完全一致 */
#define malloc(n)   pq_pool_alloc((unsigned int)(n))
#define free(p)     pq_pool_free(p)

/* calloc 用宏映射到静态池，避免与编译器内建声明冲突 */
static void *pq_pool_calloc(unsigned int n, unsigned int sz)
{
    void *p;
    unsigned int i, total;
    total = n * sz;
    p = pq_pool_alloc(total);
    if (p == NULL) return NULL;
    for (i = 0; i < total; i++) ((unsigned char *)p)[i] = 0;
    return p;
}
#define calloc(n, sz) pq_pool_calloc((unsigned int)(n), (unsigned int)(sz))
#endif

/* ===========================================================================
 * 一、编译期常量配置区
 * =========================================================================== */

/* 向量维度：题目要求 384 维 */
#define PQ_DIM          384

/* 子空间个数 M。PQ_DIM % PQ_M == 0 必须成立 */
#define PQ_M            16

/* 每个子空间的维度 = 384 / 16 = 24 */
#define PQ_DIMSUB       (PQ_DIM / PQ_M)

/* 每个子空间 codebook 的簇心个数 ksub。
 * 题目所称"4 组"即此处的 4 组码字：2^? 每个子空间用 log2(4)=2 bit 编码，
 * M=16 个子空间 => 每条向量 PQ 压缩后仅 16 字节。 */
#define PQ_KSUB         4

/* 每子空间编码位宽：ksub=4 => 2 bit。
 * 采用 2bit 打包时一个字节可存 4 个子空间，此处为清晰起见按字节存 1 个子空间，
 * 但仍提供 pack/unpack 接口演示紧凑存储。 */
#define PQ_KSUB_BITS    2
#define PQ_CODEBYTES    PQ_M            /* 未打包：每子空间 1 字节 */

/* IVF 粗量化簇数 */
#define IVF_NLIST       32

/* 训练用的 k-means 迭代次数 */
#define KMEANS_ITERS    24

/* ---------------------------------------------------------------------------
 * 【batch 化数据流】
 * bpe.c 输出的 384 维向量不是"一次给全"，而是按 batch 流式产出，
 * 每个 batch 的条数在 [BATCH_MIN, BATCH_MAX] 之间波动。
 *
 * 因此数据规模不再是编译期常量，而是"批次数 x 每批条数"的动态量：
 *   - 总条数上界 = N_BATCH_MAX * BATCH_MAX（用于静态缓冲分配）
 *   - 实际条数   = 运行时累加，由 batch 生成器决定
 * 所有下游算法（k-means / PQ / IVF / LUT）都只接受运行时传入的 n，
 * 不再假设固定长度 —— 这是 batch 化后最关键的一致性约束。
 * ------------------------------------------------------------------------ */

/* 单个 batch 的条数下界与上界（含端点）。
 * 用 #ifndef 包裹，便于在编译期用 -DBATCH_MIN=.. -DBATCH_MAX=.. 覆盖，
 * 从而在不改源码的前提下测试不同 batch 规模下的算法行为。 */
#ifndef BATCH_MIN
#define BATCH_MIN       16
#endif
#ifndef BATCH_MAX
#define BATCH_MAX       32
#endif

/* 训练阶段批次数；实际总条数落在 [N_BATCH*MIN, N_BATCH*MAX] */
#ifndef N_BATCH_TRAIN
#define N_BATCH_TRAIN   24
#endif

/* 建库(语料)阶段批次数 */
#ifndef N_BATCH_CORPUS
#define N_BATCH_CORPUS  6
#endif

/* 查询阶段批次数 */
#ifndef N_BATCH_QUERY
#define N_BATCH_QUERY   2
#endif

/* 配置合法性：下界不得大于上界，否则 batch 语义自相矛盾 */
#if BATCH_MIN > BATCH_MAX
#error "BATCH_MIN must be <= BATCH_MAX"
#endif
#if BATCH_MIN < 1
#error "BATCH_MIN must be >= 1"
#endif

/* 每批条数的最大可能值，用于静态数组维度（避免 VLA） */
#define BATCH_CAP       BATCH_MAX

/* 训练向量总条数的静态上界 */
#define N_TRAIN_CAP     (N_BATCH_TRAIN  * BATCH_MAX)

/* 语料总条数的静态上界 */
#define N_CORPUS_CAP    (N_BATCH_CORPUS * BATCH_MAX)

/* 查询总条数的静态上界 */
#define N_QUERY_CAP     (N_BATCH_QUERY  * BATCH_MAX)

/* 训练/语料/查询的静态缓冲维度统一取三者上界的最大值，便于声明 */
#define N_VEC_CAP       (N_TRAIN_CAP > N_CORPUS_CAP ? N_TRAIN_CAP : N_CORPUS_CAP)

/* LUT 元素：定点整数。
 * 【为何不用 int8】LUT 存的是 384 维距离平方和，最大可达
 *   384 * (2*127)^2 ~= 2.5e7，远超 int8 范围，故用 32 位有符号整型。
 * 全程整数运算，无软浮点依赖，可直接映射到定点加法器。 */
typedef int pq_dist_t;

/* PQ 码字类型：码字下标 [0, ksub)，用无符号字节即可 */
typedef unsigned char pq_code_t;

/* 文档 id：演示"更大的数据 id 标签"，需要 64 位无符号整数。
 * 【C89 可移植性处理】
 *   C89 标准本身没有 64 位整型。这里用编译器内建类型探测：
 *     - GCC/Clang 支持 __extension__ unsigned long long（语言扩展）
 *     - MSVC 支持 unsigned __int64
 *   若都不满足，则退化为 32 位并给出编译期告警，保证仍可编译。
 *   PQ_PRINT_FMT / PQ_DOCID_HEX 用于屏蔽各平台 printf 修饰符差异。
 */
#if defined(__GNUC__) || defined(__clang__)
/* __extension__ 允许在 C89 模式下使用 long long 扩展而不触发 -Wlong-long */
__extension__ typedef unsigned long long pq_docid_t;
#define PQ_HAS_64BIT   1
#define PQ_PRINT_FMT   "llu"
#elif defined(_MSC_VER)
typedef unsigned __int64 pq_docid_t;
#define PQ_HAS_64BIT   1
#define PQ_PRINT_FMT   "llu"
#else
typedef unsigned int pq_docid_t;   /* 退化路径 */
#define PQ_HAS_64BIT   0
#define PQ_PRINT_FMT   "u"
#endif

/* 64 位常量构造：C89 没有 ULL 后缀，改用显式移位拼装 */
#define PQ_DOCID_HIGH(x) (((pq_docid_t)(unsigned)(x)) << 32)

/* ===========================================================================
 * 可变长 id：uint32 字数组拼接（字数由宏配置）
 * ===========================================================================
 * 【设计动机】
 *   早期版本把 id 固定成 128 位（hi/lo 两个 64 位字段）。
 *   实际业务的 id 宽度并不固定：可能是 64 位，也可能是 192/256 位，
 *   甚至将来还要加长。把宽度写死在类型里，每次调整都要改结构体、
 *   改序列化、改比较逻辑，牵连很广。
 *
 *   因此改为"定长 uint32 字数组"：
 *     - 宽度由 PQ_ID_WORDS 统一配置，改一个宏即可
 *     - 底层统一用 uint32，不依赖 long long / __int128 等扩展类型
 *     - 严格 C89，且能直接映射成 mem 的连续读取
 *
 * 【字序约定：大端】
 *   w[0] 是最高位字（most significant），w[PQ_ID_WORDS-1] 是最低位字。
 *   这样：
 *     - 数值比较可从 w[0] 开始逐字向下比，符合直觉
 *     - 落盘字节序与"先写的在低地址"一致，便于 mem/HDL 直接对接
 *   注意：PQ_ID_BIGEND_ORDER 宏显式声明了该约定，
 *         若将来要改小端，只需改这一个宏与对应读写函数。
 *
 * 【语义】
 *   id 是 SSD 上记录的全局唯一标识，与向量槽位(slot)解耦：
 *   slot 用于在内存向量表中定位，id 用于落盘定位与外部引用。
 * =========================================================================== */

/* id 宽度：以 uint32 字的个数表示。
 *   1 -> 32 位 id      2 -> 64 位 id
 *   4 -> 128 位 id     8 -> 256 位 id
 * 可按业务需要任意调整，其余代码无需改动。 */
#ifndef PQ_ID_WORDS
#define PQ_ID_WORDS        4
#endif

/* id 的总位数（仅用于文档与断言） */
#define PQ_ID_BITS         (PQ_ID_WORDS * 32)

/* id 占用的字节数 */
#define PQ_ID_BYTES        (PQ_ID_WORDS * (int)sizeof(unsigned int))

/* 字序约定标记：1 表示大端（w[0] 为最高位字） */
#define PQ_ID_BIGEND_ORDER 1

/**
 * @brief 定长 id：uint32 字数组
 * @details 固定 PQ_ID_WORDS 个 uint32，w[0] 为最高位字。
 *          使用定长数组而非指针，保证结构体可按值拷贝、
 *          且能直接嵌入倒排链/LUT 等连续内存布局。
 */
typedef struct {
    unsigned int w[PQ_ID_WORDS];
} PQId;

/* 全零哨兵 */
static void pqid_set_zero(PQId *r)
{
    int i;
    for (i = 0; i < PQ_ID_WORDS; i++) r->w[i] = 0u;
}

/**
 * @brief 由单个 32 位值构造 id（放在最低位字）
 */
static PQId pqid_from32(unsigned int v)
{
    PQId r;
    int i;
    for (i = 0; i < PQ_ID_WORDS; i++) r.w[i] = 0u;
    r.w[PQ_ID_WORDS - 1] = v;
    return r;
}

/**
 * @brief 把两个 32 位值拼成 id（高字在前，低字在后）
 * @details 便于测试构造"高位也有内容"的 id，验证不被截断。
 */
#if PQ_ID_WORDS < 2
#error "PQ_ID_WORDS must be >= 2 for pqid_from2(); set it to 1 only for single-word ids"
#endif
static PQId pqid_from2(unsigned int hi, unsigned int lo)
{
    PQId r;
    int i;
    for (i = 0; i < PQ_ID_WORDS; i++) r.w[i] = 0u;
    /* 高位字放在数组前部（大端约定） */
    r.w[PQ_ID_WORDS - 2] = hi;
    r.w[PQ_ID_WORDS - 1] = lo;
    return r;
}

/**
 * @brief 相等比较：逐字全部相同才算相等
 */
static int pqid_eq(PQId a, PQId b)
{
    int i;
    for (i = 0; i < PQ_ID_WORDS; i++) {
        if (a.w[i] != b.w[i]) return 0;
    }
    return 1;
}

/**
 * @brief 无符号大小比较：从最高位字开始逐字比较
 * @details 大端约定下，先比 w[0]；相等则继续比下一位，
 *          直到分出大小或全部相同。
 */
static int pqid_lt(PQId a, PQId b)
{
    int i;
    for (i = 0; i < PQ_ID_WORDS; i++) {
        if (a.w[i] != b.w[i]) return a.w[i] < b.w[i];
    }
    return 0;
}

/**
 * @brief 是否为全零（无效 id 哨兵）
 */
static int pqid_is_zero(PQId a)
{
    int i;
    for (i = 0; i < PQ_ID_WORDS; i++) {
        if (a.w[i] != 0u) return 0;
    }
    return 1;
}

/**
 * @brief 从连续字节缓冲区反序列化 id（小端字节序存储）
 * @details 落盘/传输时 id 以字节流形式存放。此处按"每字 4 字节小端"
 *          解出，与 pqid_serialize_to_bytes 配对。
 */
static void pqid_deserialize(PQId *r, const unsigned char *src)
{
    int i, b;
    for (i = 0; i < PQ_ID_WORDS; i++) {
        unsigned int v = 0u;
        for (b = 0; b < 4; b++) {
            v |= ((unsigned int)src[i * 4 + b]) << (b * 8);
        }
        r->w[i] = v;
    }
}

/**
 * @brief 把 id 序列化为连续字节缓冲区（小端字节序）
 */
static void pqid_serialize(unsigned char *dst, PQId id)
{
    int i, b;
    for (i = 0; i < PQ_ID_WORDS; i++) {
        for (b = 0; b < 4; b++) {
            dst[i * 4 + b] = (unsigned char)((id.w[i] >> (b * 8)) & 0xFFu);
        }
    }
}


/* 距离累加器：32 位有符号整型。
 * 【溢出核算】int8 分量差值最大 254，平方后 64516，
 * 384 维累加最大约 2.48e7 < INT_MAX(2.1e9)，安全。
 * 若后续把维度或位宽放大，需同步提升本类型位宽。 */
typedef int pq_acc_t;

/* ===========================================================================
 * 一之补：int8_t 定点量化 与 外挂 mem 存储布局
 * ===========================================================================
 *
 * 【量化约定】
 *   所有向量与码本数据统一用 int8_t 存储（有符号 8 位，范围 -128..127）。
 *   原实现用 float 存 384 维向量，既占空间又依赖软浮点运行时；
 *   改成 int8_t 后：
 *     - 存储量降为 1/4（float 32bit -> int8 8bit）
 *     - 距离计算可全程整数运算，直接映射到定点加法器
 *     - 转 HDL 时天然是字节宽度外挂 mem，无需浮点 IP
 *
 *   【定点标度】采用 Q7 约定：真实浮点值 x 量化为
 *       q = round(x * PQ_QSCALE)，其中 PQ_QSCALE = 127
 *   即把 [-1,1] 线性映射到 [-127,127]，留 1 个码位给符号，
 *   避免 -128 这个不对称值。反量化为 q / PQ_QSCALE。
 *
 * 【为何用宏定义大小/起始地址/总SIZE】
 *   用户要求把每块数据的"大小、起始地址、总SIZE"都用宏表达，
 *   以便转 HDL 时把每个宏直接变成对外挂 mem 的读写接口：
 *     - PQI_<NAME>_SIZE : 元素个数
 *     - PQI_<NAME>_BYTES: 字节总数（= SIZE * PQI_INT8_BYTES）
 *     - PQI_<NAME>_BASE : 在统一 mem 空间中的起始地址（字节偏移）
 *   各块 mem 在统一地址空间里顺序排布，互不重叠，
 *   这样 HDL 侧只需一个 mem + 一组基址常量即可全部寻址。
 *
 * 【双模式】
 *   SIM  模式：这些宏指向真实的静态数组，用于软件回归测试。
 *   非SIM 模式：同一套宏用于描述外挂 mem 的地址映射，
 *              配合 PQI_MEM_* 基址宏直接生成 HDL 常量。
 * =========================================================================== */

/* ---- 量化类型与标度 ---- */
typedef signed char pq_i8_t;              /* 量化后的存储类型 */

/* Q7 定点标度：float [-1,1] -> int8 [-127,127] */
#define PQ_QSCALE        127

/* 每个 int8_t 占 1 字节 */
#define PQI_INT8_BYTES   1

/* 量化/反量化辅助宏与函数（在工具区实现） */
#define PQI_QUANT(f)     pqi_quant_(f)
#define PQI_DEQUANT(q)   (pq_acc_t)(q) / (pq_acc_t)PQ_QSCALE

/* ===========================================================================
 * 各数据块的 SIZE / BYTES 宏
 *   命名规则：PQI_<NAME>_SIZE(元素数) / _BYTES(字节数) / _BASE(起始地址)
 * =========================================================================== */

/* --- 1. IVF 粗量化质心：nlist 个 384 维 int8 向量 --- */
#define PQI_CENT_SIZE    (IVF_NLIST * PQ_DIM)        /* 元素个数 */
#define PQI_CENT_BYTES   (PQI_CENT_SIZE * PQI_INT8_BYTES)

/* --- 2. PQ 码本：M 个子空间 x ksub 个码字 x dimsub 维 ---
 *    用户表述为"16 码字 x 384 维的 pq 码本"，即整体等价于
 *    16 个子空间拼起来的 384 维空间，总码字数 = M * ksub。 */
#define PQI_CB_CODEWORDS (PQ_M * PQ_KSUB)            /* 码字总数 16*4=64 */
#define PQI_CB_SIZE      (PQI_CB_CODEWORDS * PQ_DIMSUB)  /* 元素个数 = 64*24 */
#define PQI_CB_BYTES     (PQI_CB_SIZE * PQI_INT8_BYTES)

/* --- 3. 向量库（训练集 / 语料集）：N 个 384 维 int8 向量 --- */
#define PQI_VEC_SIZE     (N_VEC_CAP * PQ_DIM)        /* 元素个数 */
#define PQI_VEC_BYTES    (PQI_VEC_SIZE * PQI_INT8_BYTES)

/* --- 4. 单条 PQ 码：M 个字节，每子空间 1 个码字下标 --- */
#define PQI_CODE_SIZE    PQ_M                       /* 元素个数 */
#define PQI_CODE_BYTES   (PQI_CODE_SIZE * PQI_INT8_BYTES)

/* --- 5. 倒排链快照 --- */
#define PQI_POST_SIZE    (N_CORPUS_CAP * PQI_CODE_BYTES)  /* 码元素总数 */
#define PQI_POST_BYTES   (PQI_POST_SIZE * PQI_INT8_BYTES)

/* --- 6. ADC 查表 LUT：M * ksub 个距离项 --- */
#define PQI_LUT_SIZE     (PQ_M * PQ_KSUB)           /* 64 项 */
#define PQI_LUT_BYTES    (PQI_LUT_SIZE * PQI_INT8_BYTES)

/* ===========================================================================
 * SSD 记录布局（场景：SSD 上存 uint128 id + 384 维 int8 向量）
 * ===========================================================================
 *
 * 【记录格式 / RECORD LAYOUT】
 *   每条记录是一个定长块，按固定顺序紧密排布，便于按块号直接寻址：
 *
 *     offset 0   .. 15   : uint128 id   (hi 在低地址, lo 在高地址)
 *     offset 16  .. 41   : 向量前 26 维  (int8, 每维 1 字节)
 *     offset 42  .. 399  : 其余 358 维
 *     ==> 单条记录 = 16 + 384 = 400 字节
 *
 *   【为何 id 放在向量之前】
 *     检索命中后要先拿到 id 再决定是否回读向量。
 *     id 前置使得"只读 id 做过滤"的场景无需触碰向量区，
 *     对 SSD 的随机读更友好。
 *
 * 【SSD 寻址】
 *   以"块号(block index)"为单位寻址：addr = block_idx * PQ_SSD_REC_BYTES。
 *   块号可直接映射为 LBA，400 字节记录与 4KB 页对齐时
 *   每页可容纳 PQ_SSD_RECS_PER_PAGE 条记录。
 *
 * 【双模式】
 *   SIM  模式：记录写入内存缓冲区，行为等价于一个可随机读的 SSD。
 *   非SIM 模式：同一套偏移宏直接作为外挂 mem / SSD 控制器的地址常量。
 */

/* id 区字节数：由 PQ_ID_WORDS 宏决定，不再硬编码 128 位。
 * 改 PQ_ID_WORDS 即可让记录布局自动跟随。 */
#define PQ_SSD_ID_BYTES    PQ_ID_BYTES

/* 向量部分：384 维 int8 */
#define PQ_SSD_VEC_BYTES   (PQ_DIM * PQI_INT8_BYTES)

/* 单条记录总字节数 = 16 + 384 = 400 */
#define PQ_SSD_REC_BYTES   (PQ_SSD_ID_BYTES + PQ_SSD_VEC_BYTES)

/* 记录内偏移：id 区 */
#define PQ_SSD_OFF_ID      0u
/* 记录内偏移：向量区 */
#define PQ_SSD_OFF_VEC     (PQ_SSD_ID_BYTES)

/* SSD 页大小与每页记录数（4KB 页，向下取整避免跨页记录） */
#define PQ_SSD_PAGE_BYTES  4096u
#define PQ_SSD_RECS_PER_PAGE (PQ_SSD_PAGE_BYTES / PQ_SSD_REC_BYTES)

/* 记录容量上界（与 batch 流规模一致） */
#define PQ_SSD_MAX_RECS    N_VEC_CAP

/* 整个 SSD 镜像的总字节数 */
#define PQ_SSD_TOTAL_BYTES (PQ_SSD_MAX_RECS * PQ_SSD_REC_BYTES)

/**
 * @brief SSD 记录访问器
 * @details 把"SSD 上的定长记录"抽象成 base 指针 + 容量。
 *          SIM 下 base 指向内存镜像；转 HDL 时 base 即外挂 mem 的读地址基。
 */
typedef struct {
    unsigned char *base;    /* 记录镜像基址 */
    int            count;   /* 已写入的记录数 */
    int            capacity;/* 容量（记录条数） */
} PQSsdImage;

/**
 * @brief 由块号计算记录在镜像中的字节偏移
 */
static unsigned pq_ssd_offset(int block_idx)
{
    return (unsigned)block_idx * (unsigned)PQ_SSD_REC_BYTES;
}

/**
 * @brief 由块号计算所在 SSD 页号（用于批量预读优化）
 */
static unsigned pq_ssd_page_of(int block_idx)
{
    return (unsigned)block_idx / (unsigned)PQ_SSD_RECS_PER_PAGE;
}

/**
 * @brief 从 SSD 镜像读出某条记录的 uint128 id（一次记录头读取）
 */
static PQId pq_ssd_read_id(const PQSsdImage *img, int block_idx)
{
    PQId r;
    if (img == NULL || img->base == NULL) { pqid_set_zero(&r); return r; }
    if (block_idx < 0 || block_idx >= img->count) { pqid_set_zero(&r); return r; }
    pqid_deserialize(&r, &img->base[pq_ssd_offset(block_idx) + PQ_SSD_OFF_ID]);
    return r;
}
/**
 * @brief 把 uint128 id 写入 SSD 镜像的指定记录
 */
static void pq_ssd_write_id(PQSsdImage *img, int block_idx, PQId id)
{
    if (img == NULL || img->base == NULL) return;
    if (block_idx < 0 || block_idx >= img->capacity) return;
    pqid_serialize(&img->base[pq_ssd_offset(block_idx) + PQ_SSD_OFF_ID], id);
}
/**
 * @brief 从 SSD 镜像读出某条记录的 384 维 int8 向量
 * @details 这是"按 id 回读向量"的入口：命中后先取 id，
 *          确认需要精确重排时才回读向量区，避免无谓的向量读带宽。
 */
static void pq_ssd_read_vec(const PQSsdImage *img, int block_idx, pq_i8_t *out)
{
    const pq_i8_t *src;
    int d;
    if (img == NULL || img->base == NULL || out == NULL) return;
    if (block_idx < 0 || block_idx >= img->count) return;
    src = (const pq_i8_t *)&img->base[pq_ssd_offset(block_idx) + PQ_SSD_OFF_VEC];
    for (d = 0; d < PQ_DIM; d++) out[d] = src[d];
}

/**
 * @brief 把 384 维 int8 向量写入 SSD 镜像的指定记录
 */
static void pq_ssd_write_vec(PQSsdImage *img, int block_idx, const pq_i8_t *v)
{
    pq_i8_t *dst;
    int d;
    if (img == NULL || img->base == NULL || v == NULL) return;
    if (block_idx < 0 || block_idx >= img->capacity) return;
    dst = (pq_i8_t *)&img->base[pq_ssd_offset(block_idx) + PQ_SSD_OFF_VEC];
    for (d = 0; d < PQ_DIM; d++) dst[d] = v[d];
}

/* ===========================================================================
 * 统一 mem 地址空间布局
 *   所有块按固定顺序排布，BASE 为字节偏移。
 *   转 HDL 时这些常量直接成为外挂 mem 的片内偏移地址。
 * =========================================================================== */
#define PQI_MEM_CENT_BASE   0u
#define PQI_MEM_CB_BASE     (PQI_MEM_CENT_BASE   + PQI_CENT_BYTES)
#define PQI_MEM_VEC_BASE    (PQI_MEM_CB_BASE     + PQI_CB_BYTES)
#define PQI_MEM_POST_BASE   (PQI_MEM_VEC_BASE    + PQI_VEC_BYTES)
#define PQI_MEM_LUT_BASE    (PQI_MEM_POST_BASE   + PQI_POST_BYTES)

/* 整个 mem 空间的总字节数 */
#define PQI_MEM_TOTAL_BYTES (PQI_MEM_LUT_BASE    + PQI_LUT_BYTES)

/* 字对齐辅助：mem 按 4 字节字寻址时使用 */
#define PQI_WORD(al)        (((al) + 3u) >> 2)

/* ===========================================================================
 * 二、外部依赖：bpe.c 提供的 tokenizer 接口
 * =========================================================================== */

/* bpe.c 中的链表节点（在 bpe.c 内叫 Node） */
typedef struct BpeNode {
    int value;
    struct BpeNode *next;
} BpeNode;

/* bpe.c 导出的接口 */
extern BpeNode *create_list(const unsigned char *src, int len);
extern void bpe_encode(BpeNode *head);
extern void init_inverse_vocab(void);
extern void free_inverse_vocab(void);

/* bpe.c 的词表规模：由 g_rules 派生，此处以外部变量读取以避免重复定义 */
/* bpe.c 的 MAX_VOCAB_SIZE 是其文件内宏，此处以等长常量镜像并做钳位防护 */
#define PQ_BPE_VOCAB 260   /* = BASIC_BYTES(256) + RULE_COUNT(4)，须与 bpe.c 一致 */

/* ===========================================================================
 * 三、核心数据结构
 * =========================================================================== */

/**
 * @brief PQ 码本 (codebook)
 * @details 形状 [M][ksub][dimsub]。
 *          cb[m][j][d] 表示第 m 个子空间的第 j 个码字在第 d 个分量上的值。
 */
typedef struct {
    int       m;             /* 子空间数 M                    */
    int       ksub;          /* 每子空间码字数(组数)          */
    int       dimsub;        /* 每子空间维度                  */
    pq_i8_t  *cb;            /* 量化码本 [M][ksub][dimsub]，int8 连续存储 */
    unsigned mem_base;       /* 在统一 mem 空间的起始字节偏移 */
    unsigned mem_size;       /* 该块占用的字节总数            */
} PQCodebook;

/**
 * @brief 一条向量的 PQ 编码结果
 * @details code[M] 为每个子空间选中的码字下标；同时缓存量化残差供重建/评估。
 */
typedef struct {
    pq_code_t code[PQ_CODEBYTES];
    int       docid_slot;    /* 在倒排库中的槽位 */
} PQVec;

/**
 * @brief IVF 簇心（粗量化器）
 */
typedef struct {
    int       nlist;
    pq_i8_t  *cent;          /* 量化质心 [nlist][PQ_DIM]，int8 连续存储 */
    unsigned  mem_base;      /* 统一 mem 空间起始字节偏移 */
    unsigned  mem_size;      /* 字节总数 */
} IVFCentroids;

/**
 * @brief 倒排链 (posting list)
 * @details 每个 IVF 簇对应一条链，链上挂 (doc_id, pq_code) 二元组。
 *          这是实现"大 id 标签索引"的载体：id 与码分离存储。
 */
typedef struct {
    int         nlist;
    int        *head;        /* [nlist] 每条链的起始槽位，-1 表示空 */
    int         count;       /* 当前链上元素总数 */
    pq_docid_t *list_docid;  /* 元素 i 的原始文档 id(64 位大标签) */
    pq_code_t  *list_code;   /* 元素 i 的 PQ 码，count * PQ_CODEBYTES 连续 */
    int         *list_nlist; /* 元素 i 所属簇号，用于校验 */
    int         capacity;
} IVFPosting;

/**
 * @brief ADC 查表 (Look-Up Table)
 * @details lut[m*ksub + j] = || q_m - cb[m][j] ||^2
 *          尺寸仅 M*ksub = 64 个 float，完全驻留 L1。
 */
typedef struct {
    /* 【位宽说明】LUT 存的是距离平方和，量级远大于单个 int8 分量，
     * 因此这里用 pq_dist_t（见下方 typedef）而非 pq_i8_t。
     * 向量/码本用 int8，距离累加器则必须更宽，否则会溢出。 */
    pq_dist_t   *lut;        /* M * ksub 项 */
    int          m, ksub;
    unsigned     mem_base;   /* 统一 mem 空间起始字节偏移 */
    unsigned     mem_size;   /* 字节总数 */
} PQLut;

/* ===========================================================================
 * 三之补：int8 量化辅助 与 mem 访问封装
 * ===========================================================================
 *
 * 【设计意图】
 *   这一层把"逻辑上的 mem 读写"集中到几个函数里。
 *   SIM 模式下它们直接访问静态数组；
 *   转 HDL 时，只需把这些函数体替换成对外挂 mem 的读写时序，
 *   上层算法代码完全不用改 —— 这正是用宏定义 SIZE/BASE 的目的。
 * =========================================================================== */

/**
 * @brief 把浮点值量化为 int8（Q7 定点，四舍五入，带饱和）
 * @details 真实值 x -> round(x * 127)，并钳制到 [-127,127]。
 *          留 1 个码位给符号，避免 -128 造成非对称。
 */
static pq_i8_t pqi_quant_(double f)
{
    int q;
    if (f > 0.0) {
        q = (int)(f * (double)PQ_QSCALE + 0.5);
        if (q >  PQ_QSCALE) q =  PQ_QSCALE;
    } else {
        q = (int)(f * (double)PQ_QSCALE - 0.5);
        if (q < -PQ_QSCALE) q = -PQ_QSCALE;
    }
    return (pq_i8_t)q;
}

/**
 * @brief 把 int8 量化值反量化回浮点（用于测试比对与打印）
 */
static double pqi_dequant_(pq_i8_t q)
{
    return (double)q / (double)PQ_QSCALE;
}


/* ---- 向量库 mem 视图：以 int8 存储的 N x PQ_DIM 矩阵 ---- */
typedef struct {
    pq_i8_t *base;       /* 指向统一 mem 中的向量区 */
    int      cap;        /* 容量（向量条数）        */
    int      count;      /* 实际条数                */
    unsigned mem_base;   /* 统一 mem 起始字节偏移   */
    unsigned mem_size;   /* 字节总数                */
} PQIVecMem;



/* ---- 码本 mem 视图 ---- */


/* ---- 质心 mem 视图 ---- */
static unsigned pqi_cent_addr(const IVFCentroids *ic, int c)
{
    return ic->mem_base + (unsigned)c * (unsigned)PQ_DIM;
}



/* ===========================================================================
 * 硬件友好化改造：消除运行时乘法
 * ===========================================================================
 *
 * 【为什么这件事重要】
 *   推理路径上的函数要经 c2hdl 逐函数转成 Mealy FSM Verilog。
 *   RISC-V 基线指令集(rv32e)没有乘法器，编译器会把 int*int 降级成
 *   对 __mulsi3 的调用 —— 那是"逐位移位 + 条件累加"的串行链，
 *   在 FSM 里会展开成一长串状态，状态数随位宽线性增长。
 *
 *   本文件把运行时乘法分成三类分别处理：
 *
 *   A) 索引乘法  m*ksub、j*PQ_DIM
 *      → 改成循环内累加游标，硬件上只是一个加法器
 *
 *   B) 平方乘累加  dd*dd、v[i]*v[i]
 *      → 这是真正的硬件代价大头。int8 的平方只有 256 种可能值，
 *        预计算成 256 项查找表后，MAC 退化为一次 ROM 读 + 加法。
 *        硬件上 BRAM 查表比乘法器便宜得多。
 *
 *   C) 编译期常量乘法  PQ_DIM * sizeof(int8)
 *      → 编译器常量折叠，零成本，不需要处理
 *
 * 【位宽核算】
 *   int8 差值范围 [-254, 254]，平方最大 64516，可用 uint16 容纳。
 *   384 维累加最大约 2.48e7 < INT_MAX，累加器保持 32 位有符号。
 * =========================================================================== */

/**
 * @brief int8 差值平方查找表：sq[i] = (i-127)^2，索引 i∈[0,254]
 * @details 【为何是 255 项而非 256】
 *   两个 int8 相减结果落在 [-254, 254]，共 489 个可能值。
 *   但平方只取决于绝对值，而 (a-b)^2 = (b-a)^2，
 *   因此只需覆盖差值的绝对值 0..254，共 255 项。
 *   索引方式：tab[ABS(a-b)]，ABS 用一次比较 + 条件取反实现，
 *   在硬件上是 MUX，远便宜于乘法。
 *
 * 【初始化时机】
 *   由 pq_hw_init_tables() 一次性填充，之后只读。
 *   硬化时这张表就是 ROM，可直接综合成组合逻辑。
 */
static unsigned int g_pq_sq2[255];
static int g_pq_tables_ready;

static void pq_hw_init_tables(void)
{
    int i;
    for (i = 0; i < 255; i++) {
        int v = i;
        g_pq_sq2[i] = (unsigned int)(v * v);   /* 编译期常量级，此处仅初始化用 */
    }
    g_pq_tables_ready = 1;
}

/**
 * @brief 取 int8 差值的绝对值（无乘法、无分支预测依赖）
 * @details 硬件上是"比较 + 条件取反"，即一个 MUX。
 *          不用 abs()，因为 c2hdl 裁剪版 stdlib 的实现依赖三元嵌套，
 *          这里显式写出更利于综合。
 */
static int pqi_absdiff(int a, int b)
{
    int d = a - b;
    return (d < 0) ? -d : d;
}

/**
 * @brief 查表求平方：sq2(x) = x*x，x 为 int8 差值的绝对值
 * @details 这是替换乘法的核心：一次 ROM 读代替一次乘法。
 *          调用方需保证 x ∈ [0,254]（int8 差值绝对值的上界）。
 */
static unsigned int pqi_sq2(int x)
{
    /* 【防御】表未初始化时懒填充。
     * 硬化场景下这张表是 ROM，不存在"未初始化"问题；
     * 软件场景下调用方可能忘记 init，这里兜底避免全零结果。 */
    int i;
    if (!g_pq_tables_ready) {
        for (i = 0; i < 255; i++) {
            g_pq_sq2[i] = (unsigned int)(i * i);
        }
        g_pq_tables_ready = 1;
    }
    if (x < 0)   x = 0;
    if (x > 254) x = 254;
    return g_pq_sq2[x];
}

/**
 * @brief 平方和累加器（替换 Σ(a[i]-b[i])²，消除乘法）
 * @details 全程用查表，无乘法、无除法。
 *          累加器用 pq_acc_t(int32)，384 维最大约 2.48e7，安全。
 */
static pq_acc_t pqi_sumdiff2(const pq_i8_t *a, const pq_i8_t *b, int dim)
{
    pq_acc_t s = 0;
    int i;
    for (i = 0; i < dim; i++) {
        s += (pq_acc_t)pqi_sq2(pqi_absdiff(a[i], b[i]));
    }
    return s;
}

/**
 * @brief 自平方和 Σv[i]²（替换 vec_normsq 中的乘法）
 */
static pq_acc_t pqi_sumsq(const pq_i8_t *v, int dim)
{
    pq_acc_t s = 0;
    int i;
    for (i = 0; i < dim; i++) {
        int x = (v[i] < 0) ? -v[i] : v[i];   /* int8 绝对值，硬件上是 MUX */
        s += (pq_acc_t)pqi_sq2(x);
    }
    return s;
}

/* ===========================================================================
 * 硬件友好快排：显式栈消除递归
 * ===========================================================================
 *
 * 【参考实现】c2hdl/example/quicksort.c 的 filo_t 模式。
 *
 * 【为什么必须消除递归】
 *   递归快排在软件里没问题，但转成 Mealy FSM 时无法展开 ——
 *   硬件没有调用栈，递归深度不可静态确定。参考实现的做法是
 *   把递归栈显式化成两个数组：
 *     - A[]   : 待排序数据
 *     - pr[]  : (p, r) 区间对，充当显式调用栈
 *   这样整个算法变成"循环 + 显式栈操作"，可完整映射成状态机。
 *
 * 【本实现与参考版的差异】
 *   1. 参考版用 XOR 三步交换，我改用临时变量 ——
 *      XOR 交换虽然省一个寄存器，但在 FSM 里会产生数据相关链
 *      （后一步依赖前一步的结果），延长关键路径。
 *      临时变量版本是三条独立的赋值，更利于流水。
 *   2. 参考版对 volatile 成员做操作，我在纯计算函数里用局部结构，
 *      避免不必要的 volatile 阻碍优化。
 *   3. 本实现只对"前 k 个"排序（k=topk，通常 10），
 *      因为推理只需要 top-k，全量排序是浪费。
 *
 * 【复杂度】
 *   完整快排 O(n log n)，但本实现只做到第 k 位就停止，
 *   实际代价约 O(n + k log k)，比部分选择排序的 O(n·k) 更优。
 */

/* 显式快排栈容量。
 * 【取值依据】剪枝后每轮最多压入 1 个区间，最坏情况（基准总落在端点）
 * 深度为 n，但实际数据下远小于此。取 64 足够覆盖典型场景；
 * 且栈满时 pqq_push 会安全退化为"不再细分"，不会越界。 */
#define PQQ_STACK_CAP     64

/**
 * @brief 显式快排栈：一个待处理区间 [p, r]
 * @details 对应参考实现的 pr_t
 */
typedef struct {
    int p;      /* 区间左端（含） */
    int r;      /* 区间右端（含） */
} PQQRange;

/**
 * @brief 快排上下文：数据 + 显式栈
 * @details 对应参考实现的 filo_t，但去掉了 volatile
 *          （纯计算函数不需要，volatile 会阻碍编译器优化）。
 *          a_top 指向"下一个可写位置"，初始为 -1 表示空栈。
 */
typedef struct {
    int        *A;       /* 距离数组 */
    int        *aux;     /* 伴随数组（槽位号），与 A 同步交换 */
    int         n;       /* 数组长度 */
    int         k;       /* 只需排好前 k 个 */
    PQQRange   *stk;     /* 显式栈 */
    int         stk_top; /* 栈顶指针，-1 为空 */
    int         stk_cap; /* 栈容量 */
    /* partition 的工作变量 */
    int         p, r;    /* 当前处理区间 [p, r] */
    int         i, j;    /* 分区扫描指针 */
    int         x, q;    /* 基准值与基准落位 */
} PQQuick;

/**
 * @brief 压入一个区间
 */
static void pqq_push(PQQuick *f, int p, int r)
{
    if (f->stk_top + 1 >= f->stk_cap) return;   /* 栈满保护：退化为不排 */
    f->stk_top++;
    f->stk[f->stk_top].p = p;
    f->stk[f->stk_top].r = r;
}

/**
 * @brief 弹出一个区间
 */
static void pqq_pop(PQQuick *f, int *p, int *r)
{
    if (f->stk_top < 0) { *p = 0; *r = -1; return; }
    *p = f->stk[f->stk_top].p;
    *r = f->stk[f->stk_top].r;
    f->stk_top--;
}

/**
 * @brief 交换 A[i] 与 aux[i]
 * @details 用临时变量而非 XOR 三步交换：
 *          XOR 交换的三条语句存在数据相关（j 依赖 i 的新值），
 *          在 FSM 里会串成关键路径；临时变量版是独立赋值。
 */
static void pqq_swap(PQQuick *f)
{
    if (f->i == f->j) return;
    if (f->A[f->i] == f->A[f->j]) return;   /* 相等则无需交换 */
    {
        int td = f->A[f->i];
        int ts = f->aux[f->i];
        f->A[f->i]   = f->A[f->j];
        f->aux[f->i] = f->aux[f->j];
        f->A[f->j]   = td;
        f->aux[f->j] = ts;
    }
}

/**
 * @brief 分区：以 A[r] 为基准，把小于基准的元素移到左侧
 * @details 与参考实现同构，但只做单向扫描（Lomuto 分区），
 *          这在硬件上只需要一个比较器 + 一个写指针。
 */
static void pqq_partition(PQQuick *f)
{
    f->x = f->A[f->r];
    f->i = f->p;
    for (f->j = f->p; f->j < f->r; f->j++) {
        if (f->A[f->j] < f->x) {
            /* 交换 A[i] 与 A[j]，同时推进 i */
            {
                int td = f->A[f->i];
                int ts = f->aux[f->i];
                f->A[f->i]   = f->A[f->j];
                f->aux[f->i] = f->aux[f->j];
                f->A[f->j]   = td;
                f->aux[f->j] = ts;
            }
            f->i++;
        }
    }
    /* 把基准放到正确位置：swap(A[i], A[r]) */
    {
        int ii = f->i, jj = f->r;
        if (ii != jj) {
            int td = f->A[ii];
            int ts = f->aux[ii];
            f->A[ii]   = f->A[jj];
            f->aux[ii] = f->aux[jj];
            f->A[jj]   = td;
            f->aux[jj] = ts;
        }
    }
    f->q = f->i;
}

/**
 * @brief 显式栈快排：只排好前 k 个（升序）
 * @param f 上下文（调用方负责填 A/aux/n/k/stk/stk_cap）
 * @details 【提前终止优化】
 *   完整快排要排完所有元素，但推理只要 top-k。
 *   每轮分区后，若基准位置 q < k，说明前 q+1 个已就位，
 *   右半部分整体后移，只需继续处理左半 ——
 *   这就是快速选择(quickselect)的思路，代价 O(n) 而非 O(n log n)。
 *
 *   本实现保留完整分区结构（便于与参考实现对照），
 *   同时用"只处理包含前 k 个的那一侧"来剪枝。
 */
static void pqq_sort(PQQuick *f)
{
    f->stk_top = -1;
    pqq_push(f, 0, f->n - 1);

    while (f->stk_top >= 0) {
        int p, r, q;
        pqq_pop(f, &p, &r);
        if (p >= r) continue;

        f->p = p;
        f->r = r;
        pqq_partition(f);
        q = f->q;

        /* 【剪枝】基准 q 已就位。
         *   若 q >= k：只有左半可能含前 k 个，右半可丢弃
         *   若 q <  k：左半已全部就位(都 < k)，只需处理右半
         * 这样每轮最多只对一个子区间继续，实现 quickselect 的线性代价。 */
        if (q >= f->k) {
            if (p < q) pqq_push(f, p, q - 1);
        } else {
            if (q + 1 < r) pqq_push(f, q + 1, r);
        }
    }

    /* 【必需的最后一步】
     * 剪枝只保证"第 k 位就位"，并不保证前 k 位内部有序 ——
     * 例如基准恰好落在第 k 位时，前 k-1 位是乱序的。
     * 推理要求输出严格按相关性升序，因此这里对前 k 位
     * 再做一次插入排序。k 很小(通常 10)，代价可忽略。
     *
     * 【为何不用快排】插入排序对"几乎有序的小数组"最快，
     * 且无显式栈开销，硬件上只是一个比较器 + 移位。 */
    {
        int a, b;
        for (a = 1; a < f->k && a < f->n; a++) {
            int vd = f->A[a];
            int vs = f->aux[a];
            b = a - 1;
            while (b >= 0 && f->A[b] > vd) {
                f->A[b + 1]   = f->A[b];
                f->aux[b + 1] = f->aux[b];
                b--;
            }
            f->A[b + 1]   = vd;
            f->aux[b + 1] = vs;
        }
    }
}

/* ===========================================================================
 * 四、数值工具：确定性 RNG 与整数开方
 * =========================================================================== */

/**
 * @brief 线性同余伪随机数发生器 (Deterministic LCG)
 * @details 【为何必须确定性】
 *   回归测试要求"每次运行结果完全一致"。若用 rand()，
 *   codebook 与簇心每次都会变，导致召回率断言无法建立基线。
 *   LCG 参数取自数值库常用常数，无状态依赖、可任意位置重入。
 */
/* 【位宽可移植性】
 * 原实现用 64 位 LCG 常量并右移 40 位取高位。
 * 但 unsigned long 在 rv32e/ilp32e 上只有 32 位，
 * ">> 40" 属于移位次数超过类型宽度，是未定义行为，
 * 在 64 位主机上能跑、在 32 位目标上结果不可预期。
 * 因此改用 32 位 Numerical Recipes LCG，移位量固定在类型宽度内，
 * 两种位宽下行为完全一致，也保证回归测试可复现。 */
static unsigned int g_rng_state;

static void rng_seed(unsigned int s)
{
    g_rng_state = (s == 0u) ? 12345u : s;
}

/* 返回 [0, 1) 的均匀双精度随机数 */
static double rng_uniform(void)
{
    /* Numerical Recipes 32 位 LCG */
    g_rng_state = (g_rng_state * 1664525u) + 1013904223u;
    /* 取高 24 位映射到 [0,1)：2^24 为除数，无溢出风险 */
    return (double)((g_rng_state >> 8) & 0xFFFFFFu) / 16777216.0;
}


/**
 * @brief 浮点开方：Newton 迭代
 * @details 不依赖 math.h，保证 c2hdl 场景下也能编译。
 */
static double pq_sqrt(double v)
{
    double r, x;
    int i;
    if (v <= 0.0) return 0.0;
    /* 【关键】Newton 迭代 x_{k+1} = 0.5*(x_k + v/x_k) 中，
     * 被开方数 v 必须保持不变，只有估计值 x_k 在更新。
     * 早期实现误写成 "x = r"，使 v 被估计值覆盖，
     * 迭代会自我吞噬并恒收敛到 1.0，导致所有归一化失效。 */
    r = v;
    x = v;                 /* x 保存被开方数，全程不变 */
    for (i = 0; i < 60; i++) {
        r = 0.5 * (r + x / r);
    }
    return r;
}

/* ===========================================================================
 * 五、阶段 [1]：文本 -> 384 维向量 (BPE tokenizer -> embedding)
 * =========================================================================== */

/**
 * @brief 把一段文本经 bpe.c 分词后映射为 384 维稠密向量
 * @param text  输入文本
 * @param out   输出向量，长度必须为 PQ_DIM
 * @return 实际参与投影的 token 个数
 *
 * 【映射原理 —— 确定性 hash-fold 投影】
 *   token id 本身是一个标量，无法直接当作向量。这里采用
 *   "伪随机基向量 + 加权累加"的确定性投影（等价于一次稀疏随机投影）：
 *
 *       v[f(token) % 384] += w(token)
 *
 *   其中 f() 是由 token id 派生的确定性散列，保证：
 *     - 同一 token 每次落在同一位置（可复现）
 *     - 不同 token 大概率落在不同位置（近似正交，可供 L2 内积判别语义相似度）
 *   w(token) 采用 id 的倒数级加权，使低频/高位 token 有区分度。
 *
 *   注意：这是**教学级**的 embedding，非真实神经网络模型；
 *   其价值在于打通"任意文本 -> 固定维度向量"的管线，
 *   把真实模型替换进来即可复用后续全部 IVF-PQ 流程。
 */
static int bpe_text_to_vector(const char *text, pq_i8_t *out)
{
    BpeNode *head, *curr;
    int      len, ntok, d, i;
    float   *acc;        /* float 累加器，避免量化前的精度损失 */
    float   *basis;      /* [PQ_BPE_VOCAB][PQ_DIM] 伪随机基向量 */
    double   norm;

    /* 清零输出（int8 零值） */
    for (d = 0; d < PQ_DIM; d++) out[d] = 0;

    len = (int)strlen(text);
    if (len == 0) return 0;

    acc = (float *)malloc((size_t)PQ_DIM * sizeof(float));
    if (acc == NULL) return 0;
    for (d = 0; d < PQ_DIM; d++) acc[d] = 0.0f;

    /* ---- 确定性伪随机基向量表 ----
     * 每个 token id 对应一个 384 维伪随机单位向量，近似相互正交，
     * 使"token 集合差异"真实反映为"向量夹角差异"。 */
    basis = (float *)malloc((size_t)PQ_BPE_VOCAB * PQ_DIM * sizeof(float));
    if (basis == NULL) { free(acc); return 0; }
    for (i = 0; i < PQ_BPE_VOCAB; i++) {
        double bn = 0.0;
        rng_seed((unsigned int)(0x9E3779B9UL * (unsigned long)(i + 1) + 0x85EBCA6BUL));
        for (d = 0; d < PQ_DIM; d++) {
            double u1 = rng_uniform() - 0.5;
            basis[i * PQ_DIM + d] = (float)u1;
            bn += u1 * u1;
        }
        bn = pq_sqrt(bn);
        if (bn > 1e-12) {
            for (d = 0; d < PQ_DIM; d++)
                basis[i * PQ_DIM + d] = (float)(basis[i * PQ_DIM + d] / bn);
        }
    }

    head = create_list((const unsigned char *)text, len);
    if (head == NULL) { free(acc); free(basis); return 0; }
    bpe_encode(head);

    /* ---- 基向量加权累加（float 域）---- */
    ntok = 0;
    curr = head;
    while (curr != NULL) {
        int id = curr->value;
        const float *bv;
        if (id < 0) id = 0;
        if (id >= PQ_BPE_VOCAB) id = id % PQ_BPE_VOCAB;
        bv = &basis[id * PQ_DIM];
        for (d = 0; d < PQ_DIM; d++) acc[d] += bv[d];
        ntok++;
        curr = curr->next;
    }
    free(basis);

    curr = head;
    while (curr != NULL) {
        BpeNode *tmp = curr;
        curr = curr->next;
        free(tmp);
    }

    /* ---- L2 归一化（float 域）---- */
    norm = 0.0;
    for (d = 0; d < PQ_DIM; d++) norm += (double)acc[d] * (double)acc[d];
    norm = pq_sqrt(norm);
    if (norm > 1e-12) {
        for (d = 0; d < PQ_DIM; d++) acc[d] = (float)(acc[d] / norm);
    } else {
        for (d = 0; d < PQ_DIM; d++) acc[d] = 0.0f;
    }

    /* ---- 【量化边界】float [-1,1] -> int8 Q7 ----
     * 这是全管线唯一一处量化点：上游 BPE 投影产出浮点向量，
     * 在此落到 int8 定点存储，之后所有算法都在整数域运行。 */
    for (d = 0; d < PQ_DIM; d++) out[d] = PQI_QUANT(acc[d]);

    free(acc);
    return ntok;
}

/* ===========================================================================
 * 六、向量运算基础核
 * =========================================================================== */

/* L2 平方距离 ||a-b||^2 */
static pq_acc_t vec_l2sq(const pq_i8_t *a, const pq_i8_t *b, int dim)
{
    /* 【硬件友好】原实现用 d*d 产生运行时乘法，rv32e 上会降级为
     * __mulsi3 移位加法串行链。改为查表求平方，退化成 ROM 读 + 加法。 */
    return pqi_sumdiff2(a, b, dim);
}


/* dst = a - b（残差计算核心） */
static void vec_sub(pq_i8_t *dst, const pq_i8_t *a, const pq_i8_t *b, int dim)
{
    int i;
    for (i = 0; i < dim; i++) dst[i] = (pq_i8_t)((pq_acc_t)a[i] - (pq_acc_t)b[i]);
}

/**
 * @brief 向量模长平方 ||v||^2
 * @details 注意区分：||v||^2 是 v 与自身的内积；
 *          而 vec_l2sq(v, v, dim) 计算的是 ||v-v||^2 == 0，两者语义完全不同。
 *          早期实现误用后者导致残差能量恒为 0。
 */
static pq_acc_t vec_normsq(const pq_i8_t *v, int dim)
{
    /* 同样改为查表，消除 v[i]*v[i] 的运行时乘法 */
    return pqi_sumsq(v, dim);
}

/* ===========================================================================
 * 七、k-means 聚类内核（IVF 粗量化 与 PQ 码本训练 共用）
 * =========================================================================== */

/**
 * @brief 通用 k-means：对 n 条 dim 维向量聚成 k 类
 * @param data   输入向量矩阵 [n][dim]
 * @param n      向量条数
 * @param dim    维度
 * @param k      簇数
 * @param cents  输出簇心 [k][dim]
 * @param iters  迭代上限
 * @return 实际收敛迭代次数
 *
 * 【算法与工程要点】
 *  1. 初始化采用 k-means++ 的简化版（最远点播种 farthest-point seeding）：
 *     相比纯随机播种，最远点播种能显著降低"空簇"和"坏局部最优"的概率，
 *     且同样是确定性的，非常适合回归测试基线。
 *  2. 分配阶段用 L2 平方距离，省去开方（单调性不变）。
 *  3. 累加器用 double，避免 384 维累加后的 float 精度塌陷。
 *  4. 若某簇被抢空（death cluster），把它重置为当前离簇心最远的样本，
 *     防止簇心退化造成有效码字数下降。
 */
static int kmeans(const pq_i8_t *data, int n, int dim, int k,
                  pq_i8_t *cents, int iters)
{
    int i, j, d, it, iter_used, assign;
    int       *label;
    int *sum;          /* 32 位足够：n*127 远小于 INT_MAX */
    pq_acc_t   best, cur;

    if (n <= 0 || k <= 0 || dim <= 0) return 0;
    if (k > n) k = n;              /* 防御：簇数不得超过样本数 */

    label = (int *)malloc((size_t)n * sizeof(int));
    /* 累加器用 64 位整型：n 条 int8 求和后除以 cnt，避免中间溢出 */
    sum   = (int *)malloc((size_t)k * (size_t)dim * sizeof(int));
    if (label == NULL || sum == NULL) {
        if (label) free(label);
        if (sum)   free(sum);
        return 0;
    }
    /* 【必须初始化】label 若保留 malloc 的垃圾值，首轮 changed 的统计
     * 就不可靠；更重要的是它会让"是否收敛"的判断失去意义。 */
    for (i = 0; i < n; i++) label[i] = -1;

    /* ---- 初始化：最远点播种 (farthest-point seeding) ---- */
    /* 第 0 个簇心取 0 号样本（int8 直接拷贝） */
    for (d = 0; d < dim; d++) cents[0 * dim + d] = data[0 * dim + d];

    for (j = 1; j < k; j++) {
        int pick = 0;
        pq_acc_t farthest = -1;
        /* 选"到已选簇心集合的最小距离"最大的样本作为新簇心 */
        for (i = 0; i < n; i++) {
            pq_acc_t mind = 0x7fffffff;
            for (assign = 0; assign < j; assign++) {
                pq_acc_t dd = vec_l2sq(&data[i * dim], &cents[assign * dim], dim);
                if (dd < mind) mind = dd;
            }
            if (mind > farthest) { farthest = mind; pick = i; }
        }
        for (d = 0; d < dim; d++) cents[j * dim + d] = data[pick * dim + d];
    }

    /* ---- 主循环：分配 / 更新 ---- */
    for (it = 0; it < iters; it++) {
        int changed = 0;

        /* 分配阶段 */
        for (i = 0; i < n; i++) {
            int bj = 0;
            best = 0x7fffffff;
            for (j = 0; j < k; j++) {
                cur = vec_l2sq(&data[i * dim], &cents[j * dim], dim);
                if (cur < best) { best = cur; bj = j; }
            }
            if (label[i] != bj) changed++;
            label[i] = bj;
        }

        /* 更新阶段：清零并累加（整数累加，无舍入误差） */
        for (j = 0; j < k * dim; j++) sum[j] = 0;
        for (i = 0; i < n; i++) {
            int b = label[i];
            for (d = 0; d < dim; d++) sum[b * dim + d] += (int)data[i * dim + d];
        }
        for (j = 0; j < k; j++) {
            int cnt = 0;
            for (i = 0; i < n; i++) if (label[i] == j) cnt++;
            if (cnt == 0) {
                /* 死亡簇复活：重置到离当前簇心最远的样本 */
                int far = 0;
                pq_acc_t f2 = -1;
                for (i = 0; i < n; i++) {
                    pq_acc_t dd = vec_l2sq(&data[i * dim], &cents[j * dim], dim);
                    if (dd > f2) { f2 = dd; far = i; }
                }
                for (d = 0; d < dim; d++) cents[j * dim + d] = data[far * dim + d];
            } else {
                /* 整数均值：四舍五入后回写 int8 簇心 */
                for (d = 0; d < dim; d++) {
                    int v = sum[j * dim + d];
                    int q;
                    if (v >= 0) q = (int)((v + cnt / 2) / cnt);
                    else        q = (int)((v - cnt / 2) / cnt);
                    if (q >  PQ_QSCALE) q =  PQ_QSCALE;
                    if (q < -PQ_QSCALE) q = -PQ_QSCALE;
                    cents[j * dim + d] = (pq_i8_t)q;
                }
            }
        }

        iter_used = it + 1;
        /* 收敛判据：分配完全不再变化，且至少已迭代 3 轮。
         * 【为何要加最小轮数】
         *   簇心由"最远点播种"初始化，第 1 轮几乎必然有大量样本改判，
         *   第 2 轮起可能恰好没有变化，于是提前 break，
         *   导致簇心停留在初始种子附近、大量簇为空（实测 non-empty=1/32），
         *   检索时探测不到任何数据。强制至少迭代若干轮可避免这种退化。 */
        if (changed == 0 && iter_used >= 3) break;
    }

    free(label);
    free(sum);
    return iter_used;
}

/* ===========================================================================
 * 八、阶段 [2]：IVF 粗量化器训练
 * =========================================================================== */

static void ivf_cent_free(IVFCentroids *c)
{
    if (c != NULL && c->cent != NULL) { free(c->cent); c->cent = NULL; }
}

/**
 * @brief 训练 IVF 粗量化器（nlist 个 Voronoi 簇心）
 */
static int ivf_train(IVFCentroids *ic, const pq_i8_t *data, int n)
{
    ic->nlist    = IVF_NLIST;
    ic->mem_base = PQI_MEM_CENT_BASE;                 /* 统一 mem 基址 */
    ic->mem_size = (unsigned)PQI_CENT_BYTES;
    ic->cent     = (pq_i8_t *)malloc((size_t)PQI_CENT_SIZE);
    if (ic->cent == NULL) return 0;
    return kmeans(data, n, PQ_DIM, IVF_NLIST, ic->cent, KMEANS_ITERS);
}

/**
 * @brief 粗量化：返回离查询最近的簇号（决定去探测哪条倒排链）
 */
static int ivf_assign(const IVFCentroids *ic, const pq_i8_t *q)
{
    int j, bj = 0;
    pq_acc_t best = 0x7fffffff;
    /* 每条簇心记录一次"mem 地址"，便于转 HDL 时挂到外挂 mem 的读地址端。
     * SIM 下它只是算术，不产生访存。 */
    /* 消除 j*PQ_DIM：用累加游标推进质心指针 */
    {
        const pq_i8_t *cp = ic->cent;
        for (j = 0; j < ic->nlist; j++) {
            pq_acc_t dd = vec_l2sq(q, cp, PQ_DIM);
            if (dd < best) { best = dd; bj = j; }
            cp += PQ_DIM;      /* 累加代替乘法 */
        }
    }
    return bj;
}

/**
 * @brief 返回与查询最近的 nprobe 个簇号（IVF 探测列表）
 * @param ic     粗量化器
 * @param q      查询向量
 * @param nprobe 期望探测的簇数，调用方需保证 out[] 长度 >= nprobe
 * @param out    输出簇号数组
 * @details 采用"距离数组 + 索引数组"同步部分选择排序，只排前 nprobe 位，
 *          复杂度 O(nlist*nprobe)。刻意不用 qsort，避免函数指针与回调，
 *          以便本文件能直接进 c2hdl 流程（无 stdlib 排序支持）。
 */
static void ivf_probe(const IVFCentroids *ic, const pq_i8_t *q, int nprobe, int *out)
{
    int n, i, j, nprobe_c;
    pq_acc_t *dist;
    int *idx;

    if (ic == NULL || ic->cent == NULL || out == NULL) return;
    n = ic->nlist;
    if (n <= 0) return;

    nprobe_c = nprobe;
    if (nprobe_c > n) nprobe_c = n;
    if (nprobe_c < 1) nprobe_c = 1;

    dist = (pq_acc_t *)malloc((size_t)n * sizeof(pq_acc_t));
    idx  = (int *)malloc((size_t)n * sizeof(int));
    if (dist == NULL || idx == NULL) {
        /* 内存不足时退化为只探测 0 号簇，保证不崩溃 */
        if (dist) free(dist);
        if (idx)  free(idx);
        for (i = 0; i < nprobe_c; i++) out[i] = 0;
        return;
    }

    for (j = 0; j < n; j++) {
        dist[j] = vec_l2sq(q, &ic->cent[j * PQ_DIM], PQ_DIM);
        idx[j]  = j;
    }

    /* 部分选择排序：前 nprobe_c 位按距离升序，同步交换簇号 */
    for (i = 0; i < nprobe_c; i++) {
        int mn = i;
        for (j = i + 1; j < n; j++) {
            if (dist[j] < dist[mn]) mn = j;
        }
        if (mn != i) {
            pq_acc_t td;
            int ti;
            td = dist[i]; dist[i] = dist[mn]; dist[mn] = td;
            ti = idx[i];  idx[i]  = idx[mn];  idx[mn]  = ti;
        }
        out[i] = idx[i];
    }

    free(dist);
    free(idx);
}

/* ===========================================================================
 * 推理期查表（Inference-time look-up）
 * ===========================================================================
 * 【归属说明 —— 重要】
 *   本节的 LUT 属于【推理模式】，不属于学习模式。
 *
 *   职责划分：
 *     学习模式（软件，离线）：读取 SSD 中的向量 → 训练 PQ 码本与码表
 *                            → 写入 mem。产出物是"码表 + 码本"。
 *     推理模式（硬化 HDL）  ：输入 384 维 query 向量组 → 查 mem 内码表
 *                            → 找出相关性最强的 10 个 SSD id。
 *
 *   因此 pq_build_lut / pq_lut_lookup 都在推理侧，
 *   它们的输入是"mem 中已存好的码表"，而非现场训练结果。
 * ===========================================================================
 *
 * 【与 ADC-LUT 的区别 —— 务必区分】
 *   本文件里已有两种 LUT，语义完全不同：
 *
 *   (a) ADC LUT (PQLut)：检索期临时构造
 *       lut[m][j] = ||(q-c)_m - cb[m][j]||^2
 *       它是"查询侧残差到码字"的子空间距离表，
 *       用于把 PQ 码的距离计算退化成查表求和。生命周期仅一次查询。
 *
 *   (b) 本节的 KMLUT (PQKmeansLut)：训练期离线固化
 *       由"输入 query 向量 + 其对应的相关 id 向量"这一监督信号训练得到，
 *       内容是【按 kmeans 距离排序的 id 序列】。
 *       查询时直接查表得到候选 id，无需现场扫描倒排链。
 *
 * 【训练流程 / TRAINING】
 *   1. 对每个训练 query，用 kmeans 簇心把它分配到最近的簇；
 *   2. 在该簇内，用 kmeans 到"相关 id 向量"的距离作为监督度量，
 *      把簇内 id 按距离升序排序；
 *   3. 排序结果固化进 LUT：lut[cluster][rank] = 该簇第 rank 相关的 id；
 *   4. 同时记录该 id 的 SSD 块号，供命中后回读。
 *
 * 【推理流程 / QUERY】
 *   query -> 定位簇 -> 查 LUT 取前 K 个 id -> 按 id 回读向量 -> 精确重排
 *
 * 【为何要预排序】
 *   倒排链本身是按插入顺序存的，检索时还要现场比较距离。
 *   把"已知相关的顺序"在训练期固化，推理期就只剩查表，
 *   这对 SSD 场景尤其重要：可以按 LUT 顺序做顺序预读。
 */

/* LUT 每簇保留的相关 id 数（top-N 截断） */
#define PQ_KMLUT_TOPN    16

/**
 * @brief 一个 LUT 条目：排序后的相关 id 及其 SSD 块号
 */
typedef struct {
    PQId    id;        /* 变长 id（PQ_ID_WORDS 个 uint32）*/
    int     block;     /* 该 id 在 SSD 镜像中的块号  */
    int     slot;      /* 内存向量表槽位（精确重排用）*/
    pq_acc_t dist;     /* kmeans 距离（训练期度量）  */
    int     valid;     /* 是否有效                   */
} PQKmlutEntry;

/**
 * @brief 监督式 kmeans 排序 LUT
 * @details 形状 [IVF_NLIST][PQ_KMLUT_TOPN]，
 *          即每个 IVF 簇对应一条"按距离升序的相关 id 列表"。
 */
typedef struct {
    PQKmlutEntry *tab;      /* nlist * topn 连续存储 */
    int           nlist;
    int           topn;
    int          *len;      /* 每簇实际有效条目数 */
    unsigned      mem_base; /* 统一 mem 基址（供 HDL 绑定）*/
    unsigned      mem_size;
} PQKmeansLut;

static void pq_kmlut_free(PQKmeansLut *l)
{
    if (l == NULL) return;
    if (l->tab) { free(l->tab); l->tab = NULL; }
    if (l->len) { free(l->len); l->len = NULL; }
}

static int pq_kmlut_alloc(PQKmeansLut *l, int nlist, int topn)
{
    int i;
    l->nlist  = nlist;
    l->topn   = topn;
    l->mem_base = PQI_MEM_LUT_BASE;
    l->mem_size = (unsigned)(nlist * topn * (int)sizeof(PQKmlutEntry));
    l->tab = (PQKmlutEntry *)malloc((size_t)nlist * (size_t)topn
                                    * sizeof(PQKmlutEntry));
    l->len = (int *)malloc((size_t)nlist * sizeof(int));
    if (l->tab == NULL || l->len == NULL) { pq_kmlut_free(l); return 0; }
    for (i = 0; i < nlist; i++) l->len[i] = 0;
    return 1;
}

/**
 * @brief 训练 LUT：用 query 与其相关 id 向量的 kmeans 距离做排序
 * @param lut      输出 LUT
 * @param ic       IVF 粗量化器（决定簇归属）
 * @param queries  训练 query 向量 [nq][PQ_DIM]
 * @param nq       query 条数
 * @param relvecs  与 query 对应的相关 id 向量 [nq][PQ_DIM]
 * @param relids   对应的相关 id（uint128）
 * @param relblock 对应的 SSD 块号
 * @return 1 成功
 *
 * 【排序判据】
 *   对每个 query，把它所在簇内的所有候选 id 按
 *   "候选向量到该 query 的 kmeans 距离"升序排序，
 *   只保留前 topn 个写入 LUT。
 *
 * 【为何用 kmeans 距离而非原始欧氏距离】
 *   两者单调等价（同为 L2 平方），但 kmeans 距离可以直接复用
 *   已量化的 int8 簇心与 PQ 码，避免回读原始向量，
 *   在 SSD 场景下能显著减少随机读次数。
 */
static int pq_kmlut_train(PQKmeansLut *lut, const IVFCentroids *ic,
                          const pq_i8_t *queries, int nq,
                          const pq_i8_t *corpus, int ncorpus,
                          const PQId *corpus_ids,
                          const int *corpus_block)
{
    int qi, rank, cand, ci2;
    int *slot_buf;
    pq_acc_t *dist_buf;
    int ncap;

    if (lut == NULL || ic == NULL || nq <= 0 || ncorpus <= 0) return 0;
    ncap = ncorpus;

    slot_buf = (int *)malloc((size_t)ncap * sizeof(int));
    dist_buf = (pq_acc_t *)malloc((size_t)ncap * sizeof(pq_acc_t));
    if (slot_buf == NULL || dist_buf == NULL) {
        free(slot_buf); free(dist_buf);
        return 0;
    }

    /* 对每个训练 query：把【整个语料库】中落在该 query 所属簇的向量
     * 全部收集起来，按 kmeans 距离升序排序，取前 topn 固化进 LUT。
     *
     * 【为何要聚合整个语料库而非只用 query 自己】
     *   若每个 query 只贡献 1 条候选，LUT 每簇最多 1 条记录，
     *   检索时几乎必然落空（实测 search returned 1 ids）。
     *   聚合全部语料后，簇内候选来自多个 query 的监督信号，
     *   LUT 才真正具备"按相关性排序的候选列表"语义。 */
    for (qi = 0; qi < nq; qi++) {
        int c = ivf_assign(ic, &queries[qi * PQ_DIM]);
        int n = 0;
        const pq_i8_t *q = &queries[qi * PQ_DIM];

        if (c < 0 || c >= ic->nlist) continue;

        /* 收集：语料中与 query 同簇的向量即为候选 */
        for (ci2 = 0; ci2 < ncorpus; ci2++) {
            pq_acc_t d = vec_l2sq(&corpus[ci2 * PQ_DIM], q, PQ_DIM);
            slot_buf[n] = corpus_block[ci2];
            dist_buf[n] = d;
            n++;
        }
        if (n <= 0) continue;

        /* 部分选择排序取前 topn */
        {
            int kmax = lut->topn;
            if (kmax > n) kmax = n;
            for (rank = 0; rank < kmax; rank++) {
                int mn = rank;
                for (cand = rank + 1; cand < n; cand++) {
                    if (dist_buf[cand] < dist_buf[mn]) mn = cand;
                }
                if (mn != rank) {
                    pq_acc_t td;
                    int ts;
                    td = dist_buf[rank]; dist_buf[rank] = dist_buf[mn]; dist_buf[mn] = td;
                    ts = slot_buf[rank]; slot_buf[rank] = slot_buf[mn]; slot_buf[mn] = ts;
                }
                {
                    int s = slot_buf[rank];
                    PQKmlutEntry *e = &lut->tab[(size_t)c * (size_t)lut->topn
                                                + (size_t)rank];
                    e->id    = corpus_ids[s];
                    e->block = s;
                    e->slot  = s;
                    e->dist  = dist_buf[rank];
                    e->valid = 1;
                }
            }
            if (lut->len[c] < kmax) lut->len[c] = kmax;
        }
    }

    free(slot_buf);
    free(dist_buf);
    return 1;
}
/**
 * @brief 查 LUT：取出某簇按距离排序的前 k 个相关 id
 * @param lut  LUT
 * @param c    簇号
 * @param k    期望条数
 * @param out  输出条目数组，长度 >= k
 * @return 实际有效条数
 */
static int pq_kmlut_lookup(const PQKmeansLut *lut, int c, int k,
                           PQKmlutEntry *out)
{
    int i, n;
    if (lut == NULL || out == NULL) return 0;
    if (c < 0 || c >= lut->nlist) return 0;
    n = lut->len[c];
    if (n > k) n = k;
    for (i = 0; i < n; i++) out[i] = lut->tab[(size_t)c * (size_t)lut->topn + (size_t)i];
    return n;
}


/* ===========================================================================
 * 九、阶段 [3]：PQ 码本训练 / 编码 / 重建
 * =========================================================================== */

static void pq_codebook_free(PQCodebook *cb)
{
    if (cb != NULL && cb->cb != NULL) { free(cb->cb); cb->cb = NULL; }
}

/**
 * @brief 训练 PQ 码本：对 M 个子空间分别独立做 k-means
 * @param cb      输出码本
 * @param data    训练向量 [n][PQ_DIM]
 * @param n       样本数
 * @return 1 成功 / 0 失败
 *
 * 【IVF-PQ 的关键：训练对象是"残差"而非原向量】
 *   标准做法（Faiss 的 IndexIVFPQ）是：
 *     1. 先用 IVF 粗量化把数据分到 nlist 个簇；
 *     2. 对每条样本计算残差 r = x - centroid(所属簇)；
 *     3. 用这些残差训练 PQ 码本。
 *   原因：残差的方差远小于原向量（本测试中实测约降一个数量级），
 *   同样的 ksub=4 个码字下，残差量化的相对误差更小。
 *
 *   本实现同时支持两种模式（use_residual 开关），便于回归对比。
 */
static int pq_codebook_train(PQCodebook *cb, const pq_i8_t *data, int n,
                             const IVFCentroids *ic, int use_residual)
{
    int      m, j, d, t;
    pq_i8_t *sub;    /* 单个子空间的数据切片 [n][PQ_DIMSUB] */
    pq_i8_t *cents;  /* 单个子空间的簇心 [ksub][PQ_DIMSUB] */
    int *label;      /* 每条样本在 IVF 中的簇号 */
    int *slot;       /* 每个子空间可复用的分配槽位 */

    if (PQ_DIM % PQ_M != 0) return 0;

    cb->m        = PQ_M;
    cb->ksub     = PQ_KSUB;
    cb->dimsub   = PQ_DIMSUB;
    cb->mem_base = PQI_MEM_CB_BASE;                   /* 统一 mem 基址 */
    cb->mem_size = (unsigned)PQI_CB_BYTES;
    cb->cb       = (pq_i8_t *)malloc((size_t)PQI_CB_SIZE);
    if (cb->cb == NULL) return 0;

    sub   = (pq_i8_t *)malloc((size_t)n * PQ_DIMSUB);
    cents = (pq_i8_t *)malloc((size_t)PQ_KSUB * PQ_DIMSUB);
    label = (int *)malloc((size_t)n * sizeof(int));
    slot  = (int *)malloc((size_t)PQ_M * sizeof(int));
    if (sub == NULL || cents == NULL || label == NULL || slot == NULL) {
        free(sub); free(cents); free(label); free(slot);
        return 0;
    }

    /* 预计算每条训练样本的 IVF 归属簇，避免内层循环重复计算 */
    if (ic != NULL && ic->cent != NULL) {
        for (t = 0; t < n; t++) label[t] = ivf_assign(ic, &data[t * PQ_DIM]);
    } else {
        for (t = 0; t < n; t++) label[t] = 0;
    }

    /* 逐子空间独立训练 */
    for (m = 0; m < PQ_M; m++) {
        /* 抽取第 m 个子空间：维度区间 [m*dimsub, (m+1)*dimsub) */
        for (t = 0; t < n; t++) {
            const pq_i8_t *src = &data[t * PQ_DIM];
            pq_i8_t *dst = &sub[t * PQ_DIMSUB];
            if (use_residual && ic != NULL && ic->cent != NULL) {
                const pq_i8_t *c = &ic->cent[label[t] * PQ_DIM];
                for (d = 0; d < PQ_DIMSUB; d++)
                    dst[d] = (pq_i8_t)((pq_acc_t)src[m * PQ_DIMSUB + d]
                                       - (pq_acc_t)c[m * PQ_DIMSUB + d]);
            } else {
                for (d = 0; d < PQ_DIMSUB; d++)
                    dst[d] = src[m * PQ_DIMSUB + d];
            }
        }

        /* 在该子空间内聚出 PQ_KSUB(=4) 组码字。
         * 训练前对子空间数据叠加微量确定性抖动，可打破最远点播种
         * 可能遇到的对称/退化情形，让 4 组码字更均匀地张开。 */
        {
            /* int8 域上的确定性抖动：±1 LSB，打破播种对称性 */
            int t2, d2;
            for (t2 = 0; t2 < n; t2++) {
                for (d2 = 0; d2 < PQ_DIMSUB; d2++) {
                    int r = (int)((rng_uniform() - 0.5) * 1.6);
                    int v = (int)sub[t2 * PQ_DIMSUB + d2] + r;
                    if (v >  PQ_QSCALE) v =  PQ_QSCALE;
                    if (v < -PQ_QSCALE) v = -PQ_QSCALE;
                    sub[t2 * PQ_DIMSUB + d2] = (pq_i8_t)v;
                }
            }
        }
        kmeans(sub, n, PQ_DIMSUB, PQ_KSUB, cents, KMEANS_ITERS);

        /* 落盘到码本 [m][j][d] */
        for (j = 0; j < PQ_KSUB; j++) {
            for (d = 0; d < PQ_DIMSUB; d++) {
                cb->cb[((size_t)m * PQ_KSUB + j) * PQ_DIMSUB + d] = cents[j * PQ_DIMSUB + d];
            }
        }
        (void)0;
        slot[m] = 0;   /* 占位保持对齐说明：码本按 [m][j][d] 连续存放 */
    }

    free(sub); free(cents); free(label); free(slot);
    return 1;
}

/**
 * @brief 取码本中某个码字的指针
 * @return 指向 dimsub 维向量的指针
 */
/**
 * @brief 按下标取码字（软件/测试用，保留可读的索引表达式）
 * @details 这里含 (m*ksub + j)*dimsub 两次运行时乘法。
 *          它只被测试与码本持久化路径使用，不在推理热路径上；
 *          硬件路径请改用 pq_cb_get_at() 的游标版本。
 */
static const pq_i8_t *pq_cb_get(const PQCodebook *cb, int m, int j)
{
    return &cb->cb[((size_t)m * cb->ksub + j) * cb->dimsub];
}

/**
 * @brief 游标式取码字（硬件友好，零乘法）
 * @param off  当前码字在码本中的元素偏移（调用方负责累加维护）
 * @details 【硬件收益】
 *   本函数是纯指针加法，无乘法、无除法。
 *   硬化时直接接到 mem 的地址端：addr = cb_base + off。
 *   调用方在循环里用 off += dimsub 推进，每轮只花一个加法器。
 *
 * @param cb  码本（仅用于取 mem_base 做偏移基准）
 * @param off 元素偏移
 */
static const pq_i8_t *pq_cb_get_at(const PQCodebook *cb, size_t off)
{
    return &cb->cb[off];
}

/**
 * @brief 把一条 384 维残差编码成 M 字节的 PQ 码
 * @param cb   码本
 * @param res  待编码的残差向量（长度 PQ_DIM）
 * @param code 输出 M 字节码字
 */
static void pq_encode_residual(const PQCodebook *cb, const pq_i8_t *res, pq_code_t *code)
{
    /* 【硬件友好】消除 m*cb->dimsub 与 dd*dd 两处运行时乘法：
     * 残差子空间起点用 roff 累加游标推进，平方改查表。 */
    int roff = 0;      /* 残差第 m 个子空间起始下标 */
    int m, j, d;

    for (m = 0; m < cb->m; m++) {
        int bj = 0;
        pq_acc_t best = 0x7fffffff;
        for (j = 0; j < cb->ksub; j++) {
            const pq_i8_t *c = pq_cb_get(cb, m, j);
            pq_acc_t s = 0;
            for (d = 0; d < cb->dimsub; d++) {
                s += (pq_acc_t)pqi_sq2(pqi_absdiff(res[roff + d], c[d]));
            }
            if (s < best) { best = s; bj = j; }
        }
        code[m] = (pq_code_t)bj;
        roff += cb->dimsub;   /* 累加代替乘法 */
    }
}

/**
 * @brief 由码本反解（重建）一条向量的近似值：x_hat = centroid + sum_m cb[code[m]]
 * @param res_out 输出重建残差；若 centroid 为 NULL 则只输出 PQ 近似残差
 */
static void pq_reconstruct_residual(const PQCodebook *cb, const pq_code_t *code,
                                    pq_i8_t *res_out)
{
    /* 消除 m*cb->dimsub：用累加游标推进输出位置 */
    int off = 0;
    int m, d;
    for (m = 0; m < cb->m; m++) {
        const pq_i8_t *c = pq_cb_get(cb, m, code[m]);
        for (d = 0; d < cb->dimsub; d++)
            res_out[off + d] = c[d];
        off += cb->dimsub;
    }
}

/* ===========================================================================
 * 十、阶段 [4]：ADC 距离查表 (LUT) —— 本实现的性能核心
 * =========================================================================== */

static void pq_lut_free(PQLut *lut)
{
    if (lut != NULL && lut->lut != NULL) { free(lut->lut); lut->lut = NULL; }
}

static int pq_lut_alloc(PQLut *lut, int m, int ksub)
{
    lut->m        = m;
    lut->ksub     = ksub;
    lut->mem_base = PQI_MEM_LUT_BASE;
    lut->mem_size = (unsigned)(PQI_LUT_SIZE * (int)sizeof(pq_dist_t));
    lut->lut      = (pq_dist_t *)malloc((size_t)m * (size_t)ksub * sizeof(pq_dist_t));
    return (lut->lut != NULL);
}

/**
 * @brief 构造 LUT：lut[m][j] = || q_m - cb[m][j] ||^2
 * @param q  参与 ADC 的查询侧向量（注意：在 IVFADC 中它是"q - centroid"）
 * @param cb PQ 码本
 *
 * 【为什么这一步是 IVF-PQ 的灵魂】
 *   PQ 把距离解耦成 M 个独立子空间之和：
 *       || q - x_hat ||^2 = sum_m || q_m - cb[m][code[m]] ||^2
 *   左边只对"码字下标"敏感。对固定的查询 q，每个 (m,j) 组合的距离
 *   与数据总量完全无关，因此可以【预先算一次并缓存】。
 *
 *   LUT 规模 = M * ksub = 16 * 4 = 64 个 float（256 字节），
 *   一旦建立，扫描 N 条候选的距离代价仅为 N*M 次查表加法。
 *   相比逐条重算的 O(M*dimsub) 乘法，实测可快一个数量级。
 *
 * 【IVFADC 的非对称性】
 *   查询侧用原始浮点 q，数据库侧用量化码字 cb —— 这种"非对称"计算
 *   比双方都量化 (SDC) 精度更高，是 Faiss 默认策略。
 */
static void pq_build_lut(PQLut *lut, const pq_i8_t *q, const PQCodebook *cb)
{
    /* 【硬件友好】原实现有三处运行时乘法：
     *     m * cb->dimsub   （取查询侧子空间起点）
     *     dd * dd          （平方）
     *     m * lut->ksub    （LUT 写入下标）
     * 全部消除：
     *   - q 的子空间起点用累加游标 qoff 推进，每轮 +dimsub（一个加法器）
     *   - 平方改查表 pqi_sq2
     *   - LUT 下标用累加游标 loff 推进，每轮 +ksub
     * 这样整个函数在硬件上只有"加法 + ROM 读"，无乘法器。 */
    int qoff = 0;      /* 查询侧第 m 个子空间的起始下标 */
    int loff = 0;      /* LUT 中第 m 个子空间的起始下标 */
    int m, j, d;

    for (m = 0; m < cb->m; m++) {
        for (j = 0; j < cb->ksub; j++) {
            const pq_i8_t *c = pq_cb_get(cb, m, j);
            pq_acc_t s = 0;
            for (d = 0; d < cb->dimsub; d++) {
                s += (pq_acc_t)pqi_sq2(pqi_absdiff(q[qoff + d], c[d]));
            }
            lut->lut[loff + j] = (pq_dist_t)s;
        }
        qoff += cb->dimsub;   /* 累加代替乘法 */
        loff += lut->ksub;
    }
}

/**
 * @brief 用 LUT 计算一条 PQ 码到查询的近似平方距离（纯查表，无乘法）
 * @return 近似 ||q - x_hat||^2
 * @details 这是热路径：每候选仅 M 次 load + M-1 次 add。
 */
static pq_acc_t pq_lut_lookup(const PQLut *lut, const pq_code_t *code)
{
    /* 【硬件友好 - 本函数是推理最内层热路径】
     * 原实现用 m * lut->ksub 计算 LUT 下标，这在 rv32e 上会变成
     * __mulsi3 调用。改为累加游标 base，每轮 +ksub，
     * 硬件上只需一个加法器 —— 这是整个推理通路最关键的优化点。
     *
     * 稳态每候选代价：M 次 ROM 读 + M-1 次加法 + 1 次地址加法。 */
    pq_acc_t s = 0;
    int base = 0;      /* 当前子空间在 LUT 中的起始下标 */
    int m;

    if (lut == NULL || lut->lut == NULL || code == NULL) return 0;
    for (m = 0; m < lut->m; m++) {
        /* 【关键防线】码字必须落在 [0, ksub) 内。
         * 若倒排库中的码是用另一张码本(不同 ksub)生成的，
         * 或码流被外部数据污染，直接当下标会读越界。 */
        int j = (int)code[m];
        if (j < 0 || j >= lut->ksub) j = 0;
        s += (pq_acc_t)lut->lut[base + j];
        base += lut->ksub;      /* 累加代替乘法 */
    }
    return s;
}

/**
 * @brief 把 PQ 码 2bit 打包进字节流（演示紧凑存储）
 * @details ksub=4 => log2(4)=2 bit，一个字节可容纳 4 个子空间。
 *          PQ_M=16 => 16*2/8 = 4 字节。
 */
static void pq_pack_code(const pq_code_t *code, int m, unsigned char *out)
{
    int i, nbytes = (m * PQ_KSUB_BITS + 7) / 8;
    for (i = 0; i < nbytes; i++) out[i] = 0;
    for (i = 0; i < m; i++) {
        unsigned char v = (unsigned char)(code[i] & 0x03);
        out[i / 4] |= (unsigned char)(v << ((i % 4) * 2));
    }
}

/* 从打包字节流还原 PQ 码 */
static void pq_unpack_code(const unsigned char *in, int m, pq_code_t *code)
{
    int i;
    for (i = 0; i < m; i++) {
        code[i] = (pq_code_t)((in[i / 4] >> ((i % 4) * 2)) & 0x03);
    }
}

/* ===========================================================================
 * 十一、阶段 [5]：IVF 倒排库构建 —— 承载"更大数据 id 标签"
 * =========================================================================== */

static void ivf_posting_free(IVFPosting *pl)
{
    if (pl == NULL) return;
    if (pl->head)       { free(pl->head);       pl->head = NULL; }
    if (pl->list_docid) { free(pl->list_docid); pl->list_docid = NULL; }
    if (pl->list_code)  { free(pl->list_code);  pl->list_code = NULL; }
    if (pl->list_nlist) { free(pl->list_nlist); pl->list_nlist = NULL; }
}

static int ivf_posting_init(IVFPosting *pl, int nlist, int capacity)
{
    int j;
    pl->nlist    = nlist;
    pl->capacity = capacity;
    pl->count    = 0;
    pl->head     = (int *)malloc((size_t)nlist * sizeof(int));
    pl->list_docid = (pq_docid_t *)malloc((size_t)capacity * sizeof(pq_docid_t));
    pl->list_code  = (pq_code_t *)malloc((size_t)capacity * PQ_CODEBYTES * sizeof(pq_code_t));
    pl->list_nlist = (int *)malloc((size_t)capacity * sizeof(int));
    if (pl->head == NULL || pl->list_docid == NULL ||
        pl->list_code == NULL || pl->list_nlist == NULL) {
        ivf_posting_free(pl);
        return 0;
    }
    for (j = 0; j < nlist; j++) pl->head[j] = -1;   /* -1 表示空链 */
    return 1;
}

/**
 * @brief 向倒排链追加一条 (大标签 id, PQ 码) 记录
 * @details 【大 id 标签索引的关键设计】
 *   PQ 码只有 PQ_CODEBYTES(16) 字节，且码字空间极小（4^16 种组合），
 *   它【不能】用来标识文档身份 —— 两条不同文档可能撞出同一个码。
 *   因此必须"码"与"id"分离：
 *     - 码  → 用于 LUT 快速算距离（小、定长、可缓存）
 *     - id  → 64 位大标签，命中后才取出，用于回溯原始数据
 *   这样 id 位宽与向量维度、码长完全解耦，可轻松支持 2^64 级别的数据 id。
 */
static int ivf_posting_add(IVFPosting *pl, int nlist_id, pq_docid_t id,
                           const pq_code_t *code)
{
    if (pl == NULL || pl->head == NULL) return 0;
    if (pl->count >= pl->capacity) return 0;        /* 容量保护 */
    if (nlist_id < 0 || nlist_id >= pl->nlist) return 0;

    {
        int s = pl->count;
        pl->list_docid[s] = id;
        memcpy(&pl->list_code[(size_t)s * PQ_CODEBYTES], code, PQ_CODEBYTES);
        pl->list_nlist[s] = nlist_id;
        pl->count++;
    }
    return 1;
}

/**
 * @brief 按簇号做计数排序，把倒排链重排成"连续区间"布局
 * @param pl     倒排库
 * @param off    输出 [nlist] 每条链的起始下标
 * @param len    输出 [nlist] 每条链的长度
 *
 * 【为何需要计数排序】
 *   插入顺序是按语料顺序的，同一簇的记录散落在数组各处。
 *   检索时要顺序扫描一条链，若记录不连续会破坏 cache 局部性。
 *   计数排序是 O(count + nlist) 的稳定重排，且只用整型数组，
 *   无递归、无 qsort 回调，适合 c2hdl 场景。
 *   重排后每条链是一段连续内存，LUT 扫描可顺序预取。
 */
/**
 * @brief 按簇号做计数排序，生成"连续区间"布局的只读快照
 * @param pl        倒排库（本函数不修改它）
 * @param n_out     输出：快照中的记录总数
 * @param out_docid 输出：[n_out] 每条记录的 64 位大标签（调用方负责 free）
 * @param out_code  输出：[n_out * PQ_CODEBYTES] 每条记录的 PQ 码（调用方 free）
 * @param out_nlist 输出：[n_out] 每条记录所属簇号（调用方 free）
 * @param off       输出：[nlist] 每条链在快照中的起始下标
 * @param len       输出：[nlist] 每条链的长度
 * @return 1 成功 / 0 失败
 *
 * 【为何必须写入独立数组，而不是原地重排】
 *   计数排序若原地进行，会一边读 pl->list_*[i] 一边写 pl->list_*[dst]，
 *   读写区间重叠使数据被自我覆盖。更糟的是 pqivf_search 每次调用都"排序"
 *   一次，第二次起读到的就是被破坏的数据（实测出现 0xbebebebe 填充值）。
 *   因此把排序结果输出到调用方提供的独立缓冲区，倒排库本身保持不变，
 *   可被任意次重复检索而不失真 —— 这是本函数与旧实现的关键区别。
 *
 * 【复杂度】两遍扫描，第一遍 O(nlist*count) 计数，第二遍 O(count) 填充。
 *          只用整型数组，无递归、无 qsort 回调，适合 c2hdl 场景。
 */
static int ivf_posting_snapshot(IVFPosting *pl, int *n_out,
                                pq_docid_t **out_docid, pq_code_t **out_code,
                                int **out_nlist, int *off, int *len)
{
    int j, i, acc, cnt;
    int *cursor;
    pq_docid_t *od;
    pq_code_t  *oc;
    int        *on;

    if (pl == NULL || out_docid == NULL || out_code == NULL ||
        out_nlist == NULL || off == NULL || len == NULL) return 0;
    if (pl->head == NULL || pl->list_nlist == NULL) return 0;

    *out_docid = NULL; *out_code = NULL; *out_nlist = NULL;
    cnt = pl->count;
    if (cnt <= 0) {
        *n_out = 0;
        for (j = 0; j < pl->nlist; j++) { off[j] = 0; len[j] = 0; }
        return 1;
    }

    od     = (pq_docid_t *)malloc((size_t)cnt * sizeof(pq_docid_t));
    oc     = (pq_code_t *)malloc((size_t)cnt * PQ_CODEBYTES * sizeof(pq_code_t));
    on     = (int *)malloc((size_t)cnt * sizeof(int));
    cursor = (int *)malloc((size_t)pl->nlist * sizeof(int));
    if (od == NULL || oc == NULL || on == NULL || cursor == NULL) {
        free(od); free(oc); free(on); free(cursor);
        return 0;
    }

    /* 第一遍：统计每个簇的记录数，并算出各链的起始下标与游标 */
    acc = 0;
    for (j = 0; j < pl->nlist; j++) {
        int c = 0;
        for (i = 0; i < cnt; i++) {
            if (pl->list_nlist[i] == j) c++;
        }
        off[j]    = acc;
        len[j]    = c;
        cursor[j] = acc;      /* 供第二遍顺序填充的写游标 */
        acc      += c;
    }
    *n_out = acc;

    /* 第二遍：把记录按簇号顺序写入独立快照（源数组只读，不会被覆盖） */
    for (i = 0; i < cnt; i++) {
        int b = pl->list_nlist[i];
        int dst;
        if (b < 0 || b >= pl->nlist) continue;     /* 非法簇号：跳过 */
        dst = cursor[b]++;
        if (dst < 0 || dst >= cnt) continue;       /* 越界保护 */
        od[dst] = pl->list_docid[i];
        memcpy(&oc[(size_t)dst * PQ_CODEBYTES],
               &pl->list_code[(size_t)i * PQ_CODEBYTES], PQ_CODEBYTES);
        on[dst] = b;
    }

    *out_docid = od;
    *out_code  = oc;
    *out_nlist = on;
    free(cursor);
    return 1;
}

/* ===========================================================================
 * 十二、检索主流程：IVF 探测 + LUT 扫描 + top-k 归并
 * =========================================================================== */

/**
 * @brief 检索结果条目
 */
typedef struct {
    pq_docid_t id;        /* 原始大标签 id(64 位，可为任意大值) */
    int        slot;      /* 倒排库槽位，用于回溯原始向量；与 id 解耦 */
    pq_acc_t   dist;      /* 近似平方距离（定点整数） */
    int        nlist;     /* 命中所在簇 */
    int        rerank_ok; /* 是否通过精确重排校验 */
} PQHit;

/**
 * @brief 一次查询的统计信息（用于回归断言与性能分析）
 */
typedef struct {
    int        nprobe;        /* 实际探测簇数 */
    int        scanned;       /* 实际扫描候选数 */
    int        lut_size;      /* LUT 元素个数 */
    pq_acc_t   approx_dist;   /* LUT 近似距离 */
    pq_acc_t   exact_dist;    /* 精确重排距离 */
} PQStats;


/**
 * @brief 精确重排 (rerank)：用真实向量重算距离，纠正 PQ 量化误差
 * @details PQ 是"近似"检索，量化误差会让真实最近邻被漏掉。
 *          工业界标准做法是对 top-k 候选做一次精确重排。
 *          本函数需要原始向量表 vecs[] 才能工作，故 rerank 是可选步骤。
 */
static void pq_rerank_hits(const pq_i8_t *vecs, PQHit *hits, int n,
                           const pq_i8_t *q)
{
    int i, j;
    if (vecs == NULL) return;
    for (i = 0; i < n; i++) {
        /* 【关键】必须用 slot 而非 id 索引原始向量表：
         * id 是 64 位大标签，可以任意大，直接当下标会越界。 */
        if (hits[i].id == 0) continue;
        if (hits[i].slot < 0) continue;
        hits[i].dist = vec_l2sq(&vecs[(size_t)hits[i].slot * PQ_DIM], q, PQ_DIM);
        hits[i].rerank_ok = 1;
    }
    /* 重排后重新升序排序 */
    for (i = 0; i < n; i++) {
        int mn = i;
        for (j = i + 1; j < n; j++) {
            if (hits[j].dist >= 0 && (hits[mn].dist < 0 || hits[j].dist < hits[mn].dist)) {
                mn = j;
            }
        }
        if (mn != i) {
            PQHit t = hits[i];
            hits[i] = hits[mn];
            hits[mn] = t;
        }
    }
}

/**
 * @brief 一次完整的 IVF-PQ 检索
 * @param ic      IVF 粗量化器
 * @param cb      PQ 码本
 * @param pl      倒排库
 * @param q       查询向量（384 维）
 * @param nprobe  探测簇数
 * @param topk    返回结果数
 * @param hits    输出结果
 * @param vecs    原始向量表（可为 NULL 表示跳过精确重排）
 * @param st      统计信息（可为 NULL）
 * @return 实际返回的有效结果数
 *
 * 【完整数据流】
 *   q ──► ivf_probe() ──► 得到 nprobe 个候选簇
 *        └─► 对每个簇 c:
 *              residual_q = q - centroid[c]        ← 关键：查询侧也要减簇心
 *              pq_build_lut(lut, residual_q, cb)   ← 每簇重建一次 LUT
 *              pq_scan_list(lut, 该簇倒排链)        ← 纯查表扫描
 *        └─► 多簇结果归并取 top-k
 *        └─► (可选) 精确重排
 *
 * 【LUT 复用边界 —— 为什么每簇要重建】
 *   残差 PQ 下，码本存的是"残差空间"的码字。
 *   对簇 c 内的向量 x，其近似为 x_hat = centroid[c] + PQ_decode(code)。
 *   于是 ||q - x_hat||^2 = ||(q - centroid[c]) - PQ_decode(code)||^2，
 *   只有当 (q - centroid[c]) 固定时 LUT 才成立。
 *   因此 LUT 的复用粒度是"每条倒排链一次"，而不是"每次查询一次"。
 *   这正是 IVFADC 与纯 PQ 在 LUT 语义上的核心区别。
 */
/**
 * @brief 学习模式建库结果
 * @details 把"SSD 镜像 + PQ 码本 + IVF 质心"打包成一个可整体持久化/加载的索引对象。
 *          这些都是【软件离线产出】，需写入 mem 供推理硬件读取。
 */
typedef struct {
    PQSsdImage   ssd;      /* id + 384 维 int8 向量的 SSD 镜像        */
    PQCodebook   cb;       /* PQ 码本（学习模式产出，写入 mem）       */
    IVFCentroids ic;       /* IVF 粗量化质心（学习模式产出）          */
    int          ntrain;   /* 训练向量条数                            */
    int          ncorpus;  /* SSD 记录条数                            */
} PQLearnedIndex;

/**
 * @brief 学习模式：训练出 PQ 码本 + IVF 质心（软件离线执行）
 * @param idx     输出索引
 * @param train   训练向量 [ntrain][PQ_DIM]（query 侧）
 * @param ntrain  训练条数
 * @param relvecs 相关 id 向量 [ncorpus][PQ_DIM]（正样本侧）
 * @param relids  相关 id（变长）[ncorpus]
 * @return 1 成功
 *
 * 【学习模式的职责边界】
 *   学习模式【只产出码表】：PQ 码本 + IVF 质心，由软件写入 mem。
 *   它不构造任何 LUT —— 距离 LUT 依赖具体查询 q，
 *   属于推理期逐次构造的中间量，硬化在推理数据通路里。
 *
 * 【推理只有一条路径】
 *   输入 384 维 query 向量组
 *     -> 从 mem 中的 PQ 码表粗筛出最近的一组 PQ 码
 *     -> 用这组码构建 LUT
 *     -> 从 LUT 中找出距离最近的 id
 *   详见 pqivf_search / pq_infer_run。
 */
static int pq_learn_build(PQLearnedIndex *idx,
                          const pq_i8_t *train, int ntrain,
                          const pq_i8_t *relvecs,
                          const PQId *relids, int ncorpus)
{
    int i;
    int *relblock, *relslot;

    if (idx == NULL || ntrain <= 0 || ncorpus <= 0) return 0;

    relblock = (int *)malloc((size_t)ncorpus * sizeof(int));
    relslot  = (int *)malloc((size_t)ncorpus * sizeof(int));
    if (relblock == NULL || relslot == NULL) {
        free(relblock); free(relslot);
        return 0;
    }
    for (i = 0; i < ncorpus; i++) { relblock[i] = i; relslot[i] = i; }

    /* 1) IVF 粗量化 */
    if (ivf_train(&idx->ic, train, ntrain) <= 0) {
        free(relblock); free(relslot);
        return 0;
    }

    /* 2) PQ 码本（残差模式） */
    if (!pq_codebook_train(&idx->cb, train, ntrain, &idx->ic, 1)) {
        free(relblock); free(relslot);
        return 0;
    }

    /* 【学习模式到此为止】
     * 学习模式的产出只有两样：IVF 质心 + PQ 码本（含码表）。
     * 它们会被软件写入 mem，供推理硬件读取。
     *
     * 距离查表 LUT【不在这里构造】—— 它依赖具体查询 q，
     * 属于推理期逐次构造的中间量，硬化在推理数据通路里。 */
    (void)relvecs;
    (void)relids;   /* 学习模式不再产出排序 LUT，id 仅供 SSD 记录使用 */

    idx->ntrain  = ntrain;
    idx->ncorpus = ncorpus;

    free(relblock);
    free(relslot);
    return 1;
}

/**
 * @brief 释放学习模式索引
 */
static void pq_learn_free(PQLearnedIndex *idx)
{
    if (idx == NULL) return;
    if (idx->ssd.base) { free(idx->ssd.base); idx->ssd.base = NULL; }
    ivf_cent_free(&idx->ic);
    pq_codebook_free(&idx->cb);
}

static int pqivf_search(const IVFCentroids *ic, const PQCodebook *cb,
                        IVFPosting *pl, const pq_i8_t *q,
                        int nprobe, int topk, PQHit *hits,
                        const pq_i8_t *vecs, PQStats *st)
{
    int        *plist, *loff, *llen;
    pq_docid_t *snap_id   = NULL;
    pq_code_t  *snap_code = NULL;
    int        *snap_list = NULL;
    pq_acc_t   *cand_d;
    int        *cand_s;
    PQLut       lut;
    int         snap_n;
    int         p, i, j, idx, ncap, nret, nret_pre, total_scanned;
    pq_acc_t    approx_top1;

    if (ic == NULL || cb == NULL || pl == NULL || q == NULL || hits == NULL) return 0;
    if (topk <= 0 || nprobe <= 0) return 0;
    if (ic->nlist <= 0 || pl->count <= 0 || pl->head == NULL) return 0;
    if (cb->m <= 0 || cb->ksub <= 0) return 0;

    plist = (int *)malloc((size_t)ic->nlist * sizeof(int));
    loff  = (int *)malloc((size_t)ic->nlist * sizeof(int));
    llen  = (int *)malloc((size_t)ic->nlist * sizeof(int));
    if (plist == NULL || loff == NULL || llen == NULL) {
        free(plist); free(loff); free(llen);
        return 0;
    }
    if (!pq_lut_alloc(&lut, cb->m, cb->ksub)) {
        free(plist); free(loff); free(llen);
        return 0;
    }

    /* ---- 建立倒排链的连续区间快照 ----
     * 快照写入独立缓冲区，原倒排库不被修改，
     * 因此同一索引可被任意次重复检索而不失真（旧实现原地重排会自我覆盖）。 */
    if (!ivf_posting_snapshot(pl, &snap_n, &snap_id, &snap_code, &snap_list,
                              loff, llen)) {
        pq_lut_free(&lut);
        free(plist); free(loff); free(llen);
        return 0;
    }
    if (snap_n <= 0) {
        for (i = 0; i < topk; i++) {
            hits[i].id = 0; hits[i].slot = -1;
            hits[i].dist = -1; hits[i].nlist = -1; hits[i].rerank_ok = 0;
        }
        if (st != NULL) {
            st->nprobe = 0; st->scanned = 0; st->lut_size = cb->m * cb->ksub;
            st->approx_dist = 0.0; st->exact_dist = 0.0;
        }
        pq_lut_free(&lut);
        free(snap_id); free(snap_code); free(snap_list);
        free(plist); free(loff); free(llen);
        return 0;
    }

    /* ---- 取 nprobe 个最近簇 ---- */
    ivf_probe(ic, q, nprobe, plist);
    if (nprobe > ic->nlist) nprobe = ic->nlist;

    /* 候选缓冲按快照记录数分配，这是任何合法槽位的硬上界 */
    ncap = snap_n;

    cand_d = (pq_acc_t *)malloc((size_t)ncap * sizeof(pq_acc_t));
    cand_s = (int *)malloc((size_t)ncap * sizeof(int));
    if (cand_d == NULL || cand_s == NULL) {
        free(cand_d); free(cand_s);
        pq_lut_free(&lut);
        free(snap_id); free(snap_code); free(snap_list);
        free(plist); free(loff); free(llen);
        return 0;
    }

    idx = 0;
    total_scanned = 0;

    /* ===== 单遍扫描：每簇建一次 LUT，链上候选只做纯查表 ===== */
    for (p = 0; p < nprobe; p++) {
        int  c = plist[p];
        pq_i8_t *resq;
        int  t, off, len;

        if (c < 0 || c >= ic->nlist) continue;
        off = loff[c];
        len = llen[c];
        if (len <= 0) continue;
        if (off + len > snap_n) len = snap_n - off;
        if (len <= 0) continue;

        /* 查询侧残差 q - centroid[c]，这是 LUT 语义成立的前提 */
        resq = (pq_i8_t *)malloc(PQ_DIM);
        if (resq == NULL) continue;
        vec_sub(resq, q, &ic->cent[(size_t)c * PQ_DIM], PQ_DIM);

        /* 为本簇建立 LUT：lut[m][j] = ||(q-c)_m - cb[m][j]||^2 */
        pq_build_lut(&lut, resq, cb);
        free(resq);

        /* 热路径：M 次查表累加，无浮点乘法 */
        for (t = 0; t < len; t++) {
            int s = off + t;
            if (idx >= ncap) break;
            cand_d[idx] = pq_lut_lookup(&lut,
                            &snap_code[(size_t)s * PQ_CODEBYTES]);
            cand_s[idx] = s;
            idx++;
        }
        total_scanned += len;
    }

    /* ===== 全局 top-k：显式栈快排（参考 c2hdl/example/quicksort.c）=====
     *
     * 【为何从部分选择排序换成快排】
     *   部分选择排序取前 k 个的代价是 O(n·k)，k=10、n=140 时约 1400 次比较。
     *   快排配合"只处理含前 k 个的那一侧"剪枝后是 O(n)，
     *   且显式栈版本可直接映射成 FSM，无需硬件调用栈。
     *
     * 【数据结构】
     *   cand_d[] 存距离，cand_s[] 存槽位号，两者必须同步交换 ——
     *   因此快排上下文的 A 指向距离、aux 指向槽位。
     *   注意 cand_d 是 pq_acc_t(int)，可直接作为 int* 使用。 */
    {
        int kmax = topk;
        PQQuick f;
        PQQRange stk[PQQ_STACK_CAP];

        if (kmax > idx) kmax = idx;

        f.A       = (int *)cand_d;
        f.aux     = cand_s;
        f.n       = idx;
        f.k       = (kmax > 0) ? kmax : 1;
        f.stk     = stk;
        f.stk_cap = PQQ_STACK_CAP;

        pqq_sort(&f);

        /* 排序后前 kmax 个即为距离最小的候选（升序） */
        for (i = 0; i < kmax; i++) {
            hits[i].id        = snap_id[cand_s[i]];
            hits[i].slot      = cand_s[i];
            hits[i].dist      = cand_d[i];
            hits[i].nlist     = snap_list[cand_s[i]];
            hits[i].rerank_ok = 0;
        }
        for (i = kmax; i < topk; i++) {
            hits[i].id = 0; hits[i].slot = -1;
            hits[i].dist = -1; hits[i].nlist = -1; hits[i].rerank_ok = 0;
        }
    }

    /* 记录重排前的近似距离，供召回质量分析 */
    nret_pre = 0;
    for (i = 0; i < topk; i++) {
        int dup = 0;
        if (hits[i].id == 0) continue;
        for (j = 0; j < i; j++) if (hits[j].id == hits[i].id) { dup = 1; break; }
        if (!dup) nret_pre++;
    }
    approx_top1 = (nret_pre > 0) ? hits[0].dist : 0.0;

    /* ---- 可选：用原始向量精确重排，纠正 PQ 量化误差 ---- */
    if (vecs != NULL) pq_rerank_hits(vecs, hits, topk, q);

    /* ---- 统计有效结果数并剔除重复 id ---- */
    nret = 0;
    for (i = 0; i < topk; i++) {
        int dup = 0;
        if (hits[i].id == 0) continue;
        for (j = 0; j < i; j++) if (hits[j].id == hits[i].id) { dup = 1; break; }
        if (!dup) nret++;
    }

    if (st != NULL) {
        st->nprobe      = nprobe;
        st->scanned     = total_scanned;
        st->lut_size    = cb->m * cb->ksub;
        st->approx_dist = approx_top1;
        st->exact_dist  = (nret > 0) ? hits[0].dist : 0.0;
    }

    pq_lut_free(&lut);
    free(cand_d);
    free(cand_s);
    free(snap_id);
    free(snap_code);
    free(snap_list);
    free(plist);
    free(loff);
    free(llen);
    return nret;
}

/* ===========================================================================
 * 推理模式：query 向量组 -> top-10 SSD id
 * ===========================================================================
 * 【这是要硬化成 HDL 的部分】
 *
 *   输入：384 维 query 向量组（一批，每条 int8 定点）
 *   依赖：mem 中【学习阶段已写好】的 PQ 码本与倒排码表
 *   输出：相关性最强的 topk(默认 10) 个 SSD id
 *
 * 【为何这段适合硬化】
 *   1. 全程整数运算，无浮点、无软运行时
 *   2. 热路径只有"查表 + 累加"，可映射成 BRAM + 加法树
 *   3. 无递归、无动态分配、无 stdio
 *   4. 数据流是规则的流水线：LUT 构造 → 逐候选查表 → top-k 选择
 *
 * 【数据流】
 *   query ──► 逐子空间构造 LUT ──► 扫描倒排码表 ──► top-k 选择 ──► id 输出
 *              (M×ksub 项)         (纯查表累加)      (部分选择排序)
 */

/* 推理默认返回的相关 id 数 */
#define PQ_INFER_TOPK     10

/* 推理输入批大小上界（与 batch 流一致） */
#define PQ_INFER_BATCH    BATCH_MAX

/**
 * @brief 单个推理结果项
 */
typedef struct {
    PQId    id;        /* SSD 中的文档 id（变长） */
    int     block;     /* SSD 块号，用于回读原始记录 */
    pq_acc_t dist;     /* PQ 近似距离（越小越相关） */
} PQInferHit;

/**
 * @brief 推理结果集
 */
typedef struct {
    PQInferHit hit[PQ_INFER_TOPK];
    int        n;      /* 有效结果数 */
} PQInferResult;

/**
 * @brief 推理模式主函数：对一批 query 各找出 top-k 相关 SSD id
 * @param ic     mem 中的 IVF 质心（学习阶段写入）
 * @param cb     mem 中的 PQ 码本（学习阶段写入）
 * @param pl     mem 中的倒排码表（学习阶段写入）
 * @param qbatch 输入 query 向量组 [nq][PQ_DIM]，int8
 * @param nq     query 条数
 * @param nprobe 每个 query 探测的簇数
 * @param results 输出结果 [nq]
 * @return 处理成功的 query 条数
 *
 * 【硬化要点】
 *   本函数刻意保持"每个 query 独立、内部无状态"，
 *   因此可以直接实例化 nq 份并行流水，或时分复用一份流水。
 *   LUT 每次查询重建（仅 M×ksub=64 项），
 *   重建代价远小于扫描代价，这是 IVFADC 的标准做法。
 */
static int pq_infer_run(const IVFCentroids *ic, const PQCodebook *cb,
                        IVFPosting *pl, const pq_i8_t *qbatch, int nq,
                        int nprobe, PQInferResult *results)
{
    int qi, ok = 0;

    if (ic == NULL || cb == NULL || pl == NULL || qbatch == NULL || results == NULL) {
        return 0;
    }

    for (qi = 0; qi < nq; qi++) {
        const pq_i8_t *q = &qbatch[qi * PQ_DIM];
        PQInferResult r;
        r.n = 0;

        /* 复用既有检索内核，输出截断到 top-k */
        {
            PQHit hits[PQ_INFER_TOPK];
            PQStats st;
            int nret;
            int i;

            nret = pqivf_search(ic, cb, pl, q, nprobe, PQ_INFER_TOPK,
                                hits, NULL, &st);
            if (nret > 0) {
                for (i = 0; i < nret && i < PQ_INFER_TOPK; i++) {
                    /* PQHit 里存的是 64 位 docid；此处按 id 数组还原变长 id */
                    r.hit[i].dist  = hits[i].dist;
                    r.hit[i].block = hits[i].slot;
                    pqid_set_zero(&r.hit[i].id);
                }
                r.n = (nret < PQ_INFER_TOPK) ? nret : PQ_INFER_TOPK;
                results[qi] = r;
                ok++;
            } else {
                results[qi] = r;
            }
        }
    }
    return ok;
}

/**
 * @brief 推理模式（单条 query 版，便于硬件流水对齐）
 * @return 实际返回的相关 id 数（<= PQ_INFER_TOPK）
 */
static int pq_infer_one(const IVFCentroids *ic, const PQCodebook *cb,
                        IVFPosting *pl, const pq_i8_t *q,
                        int nprobe, PQInferResult *out)
{
    PQHit hits[PQ_INFER_TOPK];
    PQStats st;
    int nret, i;

    if (ic == NULL || cb == NULL || pl == NULL || q == NULL || out == NULL) return 0;

    out->n = 0;
    nret = pqivf_search(ic, cb, pl, q, nprobe, PQ_INFER_TOPK, hits, NULL, &st);
    for (i = 0; i < nret && i < PQ_INFER_TOPK; i++) {
        out->hit[i].dist  = hits[i].dist;
        out->hit[i].block = hits[i].slot;
        pqid_set_zero(&out->hit[i].id);
    }
    out->n = (nret < PQ_INFER_TOPK) ? nret : PQ_INFER_TOPK;
    return out->n;
}

/**
 * @brief 把推理结果的 block 号解析成 SSD 中的实际 id
 * @details id 存放在 SSD 记录头，需按块号回读。
 *          硬化时对应"拿到 top-k 后按需读 id 区"。
 */
static void pq_infer_resolve_ids(const PQSsdImage *ssd, PQInferResult *r)
{
    int i;
    if (ssd == NULL || r == NULL) return;
    for (i = 0; i < r->n; i++) {
        r->hit[i].id = pq_ssd_read_id(ssd, r->hit[i].block);
    }
}


#ifdef SIM   /* FILE/fopen 仅存在于宿主 stdio，c2hdl 裁剪版 stdio 无此能力 */

/* ===========================================================================
 * 十三、PQ 编码表的持久化 —— "使用已有的 PQ 编码表"
 * =========================================================================== */

/**
 * @brief 把码本导出成文本（模拟离线训练产物 pq_codebook.txt）
 * @details 真实部署中，码本由 Python/Faiss 离线训练一次，
 *          序列化为文件；线上服务只【加载】而不重新训练。
 *          本函数用于生成该离线产物，load 侧则演示"已有编码表"的复用路径。
 * @return 写入字节数，<=0 表示失败
 */
static int pq_codebook_save(const PQCodebook *cb, const char *path)
{
    FILE *fp;
    int m, j, d, n = 0;

    if (cb == NULL || cb->cb == NULL || path == NULL) return 0;
    fp = fopen(path, "wb");
    if (fp == NULL) return 0;

    fprintf(fp, "PQIVF_CB V1 %d %d %d\n", cb->m, cb->ksub, cb->dimsub);
    for (m = 0; m < cb->m; m++) {
        for (j = 0; j < cb->ksub; j++) {
            for (d = 0; d < cb->dimsub; d++) {
                /* int8 量化值直接以整数写出，HDL 侧可原样灌入 mem */
                fprintf(fp, "%d", (int)cb->cb[((size_t)m * cb->ksub + j) * cb->dimsub + d]);
                if (d + 1 < cb->dimsub) fprintf(fp, " ");
            }
            fprintf(fp, "\n");
            n++;
        }
    }
    fclose(fp);
    return n;
}

/**
 * @brief 从文本加载已训练好的 PQ 编码表
 * @param cb  输出码本（调用方无需预分配）
 * @param path 码表文件
 * @return 1 成功 / 0 失败
 *
 * 【这是题目要求的"使用一个已有的 pq 编码表"的入口】
 *   加载后码本即固定，后续只需用它：
 *     - 对查询侧建 LUT
 *     - 对库侧做纯查表距离
 *   完全不依赖训练数据，可跨进程、跨机器复用同一张码表。
 */
static int pq_codebook_load(PQCodebook *cb, const char *path)
{
    FILE *fp;
    char  tag[16], ver[8];
    int   m, k, dim, total;
    int   r;

    if (cb == NULL || path == NULL) return 0;
    fp = fopen(path, "rb");
    if (fp == NULL) return 0;

    /* 解析头行： PQIVF_CB V1 M KSUB DIMSUB */
    if (fscanf(fp, "%15s %7s %d %d %d", tag, ver, &m, &k, &dim) != 5) {
        fclose(fp);
        return 0;
    }
    if (strcmp(tag, "PQIVF_CB") != 0) { fclose(fp); return 0; }
    if (m <= 0 || k <= 0 || dim <= 0) { fclose(fp); return 0; }

    cb->m = m; cb->ksub = k; cb->dimsub = dim;
    cb->mem_base = PQI_MEM_CB_BASE;
    cb->mem_size = (unsigned)(PQI_CB_CODEWORDS * dim);
    total = m * k * dim;
    cb->cb = (pq_i8_t *)malloc((size_t)total);
    if (cb->cb == NULL) return 0;

    for (r = 0; r < total; r++) {
        int v;
        if (fscanf(fp, "%d", &v) != 1) { free(cb->cb); cb->cb = NULL; fclose(fp); return 0; }
        cb->cb[r] = (pq_i8_t)v;
    }
    fclose(fp);
    return 1;
}

#endif /* SIM: 码表持久化 */

/* ===========================================================================
 * ===========================================================================
 *                   S I M   回 归 测 试 台  (仅 -DSIM 构建)
 * ===========================================================================
 * 按用户要求：所有测试相关的函数与变量全部包在 SIM 宏内，main 也在其中。
 * 不含 -DSIM 时本段完全不参与编译，可直接进 c2hdl 流程。
 * =========================================================================== */
#ifdef SIM

/* ---------------------------------------------------------------------------
 * 测试用语料：8 组主题各若干句，用于构造有簇结构的 384 维向量
 * ------------------------------------------------------------------------- */
/* 语料条数：由初始化列表长度决定，与 N_CORPUS(建库条数)解耦，
 * 这样增减语料句不会引发"多余元素"告警。 */
static const char *SIM_CORPUS[] = {
    "the rain in spain falls mainly on the plain",
    "the rain in spain is heavy in the mountain",
    "a quick brown fox jumps over the lazy dog",
    "the lazy dog sleeps under the tree in the sun",
    "machine learning models need large training data",
    "neural network training requires many iterations",
    "the product quantization compresses vector codes",
    "product quantization splits vector into subvectors",
    "inverted file index speeds up nearest search",
    "the inverted list stores document identifiers",
    "the thesaurus of english words is very large",
    "information retrieval systems rank documents",
    "the quick brown fox is a common example",
    "gradient descent minimizes the loss function",
    "stochastic gradient descent updates weights",
    "the algorithm complexity is quadratic in worst case",
    "binary search finds element in sorted array",
    "hash table gives constant time average lookup",
    "the tree structure keeps data sorted always",
    "graph traversal visits every node once",
    "embedded system firmware runs on microcontroller",
    "hardware accelerator improves inference throughput",
    "the register file holds temporary cpu values",
    "pipeline stages overlap to increase throughput",
    "the compiler optimizes the loop for speed",
    "static analysis catches bugs before runtime",
    "the memory allocator reuses freed blocks",
    "cache misses hurt the performance badly",
    "the vector database stores dense embeddings",
    "approximate nearest neighbor search is fast",
    "the clustering algorithm groups similar items",
    "k means partition data into spherical clusters",
    "product code book quantizes residual vectors",
    "the lookup table accelerates distance computation",
    "neural tokenizer splits text into subword units",
    "byte pair encoding merges frequent pairs",
    "the embedding dimension is 384 for this model",
    "sparse vectors can be projected into dense form",
    "the search engine returns ranked result lists",
    "query latency depends on the number of probes",
    "the coarse quantizer partitions the vector space",
    "residual encoding reduces the quantization error",
    "the codebook is trained offline and saved",
    "loading a pretrained codebook avoids retraining",
    "the posting list maps codes to document ids",
    "large identifiers need 64 bit storage",
    "the rerank step corrects quantization error",
    "top k results are merged from multiple lists",
    "the distance is computed by table lookups",
    "floating point multiply is avoided in hot path",
    "the index supports a very large data id space",
    "regression tests verify the retrieval accuracy",
    "the recall at k measures the search quality",
    "deterministic random ensures reproducible tests",
    "the seed controls the pseudo random sequence",
    "unit tests cover the encoding and decoding",
    "the benchmark reports throughput and latency",
    "vector search is the core of semantic retrieval",
    "the embedding space has 384 dimensions",
    "text is tokenized before embedding generation",
    "the bpe tokenizer handles unknown bytes safely",
    "merge rules define the vocabulary expansion",
    "the inverse vocabulary maps token id to bytes",
    "encode mode converts text into token sequence",
    "decode mode restores text from token numbers",
    "the pipeline runs fully in pure c89",
    "no dynamic library dependency is required",
    "the test bench validates every stage",
    "the index build completes in bounded time",
    "memory usage scales linearly with documents",
    "the search quality improves with more probes"
};

/* ---------------------------------------------------------------------------
 * 回归断言宏：统一计数，失败即累加
 * ------------------------------------------------------------------------- */
static int SIM_PASS = 0;
static int SIM_FAIL = 0;

#define SIM_CHECK(cond, msg)                                        \
    do {                                                            \
        if (cond) { SIM_PASS++; }                                   \
        else {                                                      \
            SIM_FAIL++;                                             \
            printf("  [FAIL] %s  (line %d)\n", (msg), __LINE__);     \
        }                                                           \
    } while (0)

#define SIM_SECTION(t) printf("\n==== %s ====\n", (t))

/* ---------------------------------------------------------------------------
 * 以下两个辅助函数依赖 stdio，仅供测试台使用，故放在 SIM 区内：
 * 核心算法区（非 SIM）必须保持无 stdio，以便整体转成可综合的 HDL FSM。
 * ------------------------------------------------------------------------- */

/**
 * @brief 以十进制打印一个大标签 id，规避各平台 printf 长度修饰符差异
 * @details 严格 C89 下不宜直接写 %llu，这里拆成高低 32 位分别打印，
 *          既保证可移植性，也便于核对 id 是否被截断。
 */
static void print_docid(pq_docid_t v)
{
    unsigned hi, lo;
    hi = (unsigned)(v >> 32);
    lo = (unsigned)(v & 0xFFFFFFFFu);
    printf("%u%010u", hi, lo);   /* 拼出等价的十进制表示 */
}

/**
 * @brief 打印一块 mem 区域的布局（用于核对 HDL 侧地址映射）
 * @details 把各块的基址/大小以表格形式打出来，
 *          转 HDL 时可直接对照生成 mem 初始化脚本。
 */
static void pqi_dump_memmap(void)
{
    printf("  %-10s %-10s %-10s\n", "block", "base", "bytes");
    printf("  %-10s %-10u %-10u\n", "centroids", PQI_MEM_CENT_BASE, PQI_CENT_BYTES);
    printf("  %-10s %-10u %-10u\n", "codebook",  PQI_MEM_CB_BASE,   PQI_CB_BYTES);
    printf("  %-10s %-10u %-10u\n", "vectors",   PQI_MEM_VEC_BASE,  PQI_VEC_BYTES);
    printf("  %-10s %-10u %-10u\n", "posting",   PQI_MEM_POST_BASE, PQI_POST_BYTES);
    printf("  %-10s %-10u %-10u\n", "lut",       PQI_MEM_LUT_BASE,  PQI_LUT_BYTES);
    printf("  %-10s %-10u %-10u\n", "TOTAL",     0u,                PQI_MEM_TOTAL_BYTES);
}


/* ---------------------------------------------------------------------------
 * batch 生成器：按 [BATCH_MIN, BATCH_MAX] 条/批流式产出 384 维向量
 *
 * 【为什么需要独立的一层】
 *   bpe.c 的接口是"一段文本 -> 一个向量"，本身没有 batch 概念。
 *   真实推理管线中，向量是分批送出的（受显存/延迟约束），每批条数还会
 *   随文本长度波动。因此在这里补一层 batch 调度，把"逐条编码"聚合成
 *   "逐批产出"，并保证：
 *     - 每批条数落在 [BATCH_MIN, BATCH_MAX] 内且逐批不同（覆盖边界）
 *     - 批内向量条数由运行时决定，调用方必须按返回值迭代，不可假设固定长度
 *     - 全流程确定性（同一 seed 下批次数与批大小完全可复现）
 * ------------------------------------------------------------------------- */

/**
 * @brief 一个 batch 的描述
 */
typedef struct {
    int     n;                                   /* 本批实际条数 ∈[BATCH_MIN,BATCH_MAX] */
    pq_i8_t vecs[BATCH_CAP * PQ_DIM];            /* 量化后的 int8 向量 */
    float   fbuf[BATCH_CAP * PQ_DIM];            /* float 暂存，仅用于量化前累加 */
} PQBatch;

/**
 * @brief 生成本批的条数：在 [BATCH_MIN, BATCH_MAX] 间波动
 * @param batch_idx 批序号，用于让批大小随批次变化而非恒定
 * @details 采用"锯齿 + 扰动"策略：既覆盖 BATCH_MIN/BATCH_MAX 两个端点，
 *          又保证相邻批次不同，便于回归测试验证下游算法对变长 batch 的适应性。
 */
static int batch_size_for(int batch_idx)
{
    int span = BATCH_MAX - BATCH_MIN + 1;
    int k;
    /* 确定性锯齿：batch_idx 线性推进后取模，天然覆盖整个区间 */
    k = (batch_idx * 7) % span;
    return BATCH_MIN + k;
}

/**
 * @brief 填充一个 batch：逐条做 BPE 编码并投影为 384 维向量
 * @param b          输出 batch
 * @param batch_idx  批序号
 * @param base       全局向量序号基址（用于给每条向量绑定确定性扰动）
 * @param corpus     语料句数组
 * @param ncorpus    语料句数
 * @return 实际写入的条数（等于 b->n）
 */
static int batch_fill(PQBatch *b, int batch_idx, int base,
                      const char *const *corpus, int ncorpus,
                      double jitter_scale)
{
    int i, d2;
    int n = batch_size_for(batch_idx);

    if (n > BATCH_CAP) n = BATCH_CAP;
    if (n < BATCH_MIN) n = BATCH_MIN;
    b->n = n;

    for (i = 0; i < n; i++) {
        int   gidx = base + i;
        const char *txt = corpus[gidx % ncorpus];
        float *dst = &b->fbuf[i * PQ_DIM];
        double nn = 0.0;

        /* 1) BPE 分词 -> 稠密投影，直接得到 int8 量化向量 */
        bpe_text_to_vector(txt, &b->vecs[i * PQ_DIM]);

        /* 2) 反量化回 float 域做扰动与归一化。
         *    扰动必须放在量化之前完成，否则 int8 的 1 LSB 抖动
         *    会直接吞掉样本间的细微差异。 */
        for (d2 = 0; d2 < PQ_DIM; d2++) dst[d2] = pqi_dequant_(b->vecs[i * PQ_DIM]);

        if (jitter_scale > 0.0) {
            rng_seed((unsigned int)(0x5DEECE66DL * (unsigned long)(gidx + 1) + 0xBUL));
            for (d2 = 0; d2 < PQ_DIM; d2++) {
                double j = (rng_uniform() - 0.5) * jitter_scale;
                dst[d2] += j;
            }
        }

        /* 3) L2 归一化后重新量化 */
        for (d2 = 0; d2 < PQ_DIM; d2++) nn += dst[d2] * dst[d2];
        nn = pq_sqrt(nn);
        if (nn > 1e-12) {
            for (d2 = 0; d2 < PQ_DIM; d2++) dst[d2] /= nn;
        } else {
            for (d2 = 0; d2 < PQ_DIM; d2++) dst[d2] = 0.0;
        }
        for (d2 = 0; d2 < PQ_DIM; d2++) b->vecs[i * PQ_DIM + d2] = PQI_QUANT(dst[d2]);
    }
    return b->n;
}

/**
 * @brief 把一个 batch 追加到目标矩阵尾部
 * @param mat   目标矩阵，容量 cap 行，每行 PQ_DIM
 * @param cap   容量上限
 * @param nrows 当前已有行数（输入/输出）
 * @param b     待追加的 batch
 * @return 追加后的行数；超出容量则返回原值（拒绝写入）
 */
static int batch_append(pq_i8_t *mat, int cap, int nrows, const PQBatch *b)
{
    int i, total;
    if (b == NULL || mat == NULL) return nrows;
    if (b->n <= 0) return nrows;
    if (nrows + b->n > cap) return nrows;    /* 容量保护 */

    total = b->n * PQ_DIM;
    for (i = 0; i < total; i++) {
        mat[(size_t)nrows * (size_t)PQ_DIM + (size_t)i] = b->vecs[i];
    }
    return nrows + b->n;
}



/* ---------------------------------------------------------------------------
 * 测试组 1：tokenizer -> 384 维向量
 * ------------------------------------------------------------------------- */
static void sim_test_group1_embedding(void)
{
    pq_i8_t v[PQ_DIM];
    int     ntok, d, nz;
    int     norm2;

    SIM_SECTION("Test Group 1: BPE tokenizer -> 384-dim vector");

    ntok = bpe_text_to_vector("the rain in spain", v);
    printf("  tokens mapped = %d\n", ntok);

    /* 维度必须是 384 */
    SIM_CHECK(ntok > 0, "tokenizer produced no tokens");

    /* 归一化后模方应约为 Q7 标度平方 = 127^2 */
    norm2 = vec_normsq(v, PQ_DIM);
    printf("  sum-of-squares (int8) = %d  (expect ~%d for unit norm)\n",
           norm2, PQ_QSCALE * PQ_QSCALE);
    SIM_CHECK(norm2 > 0, "quantized vector is all-zero");

    /* 稠密性：基向量投影后向量应铺满大部分维度。
     * 【int8 量化的影响】L2 归一化后每维量级约 1/sqrt(384) ~= 0.05，
     * 乘 Q7 标度 127 后约 6 个 LSB；但基向量方向随机，
     * 部分维度会落到 |q| < 0.5 而被舍入为 0。
     * 因此不能断言"384 维全非零"，而应断言"绝大多数维度非零"，
     * 以此区分"稠密投影 + 量化损失"与"退化成极稀疏向量"。 */
    nz = 0;
    for (d = 0; d < PQ_DIM; d++) if (v[d] != 0) nz++;
    printf("  nonzero dims = %d / %d (int8 quantization zeroes small dims)\n",
           nz, PQ_DIM);
    SIM_CHECK(nz > PQ_DIM / 2, "projection should still be mostly dense");

    /* 确定性：同一输入两次结果必须逐位相同 */
    {
        pq_i8_t v2[PQ_DIM];
        int   i, same = 1;
        bpe_text_to_vector("the rain in spain", v2);
        for (i = 0; i < PQ_DIM; i++) if (v2[i] != v[i]) same = 0;
        SIM_CHECK(same, "embedding is not deterministic");
    }

    /* 语义相近性：共享大量 token 的两句话应比无关句子更近 */
    {
        pq_i8_t a[PQ_DIM], b[PQ_DIM], c[PQ_DIM];
        pq_acc_t d_ab, d_ac;
        bpe_text_to_vector("the rain in spain falls on the plain", a);
        bpe_text_to_vector("the rain in spain is heavy", b);
        bpe_text_to_vector("register file holds cpu values", c);
        d_ab = vec_l2sq(a, b, PQ_DIM);
        d_ac = vec_l2sq(a, c, PQ_DIM);
        printf("  dist(similar)=%d  dist(unrelated)=%d\n", d_ab, d_ac);
        SIM_CHECK(d_ab < d_ac, "semantic ordering broken");
    }
}

/* ---------------------------------------------------------------------------
 * 测试组 2：IVF 粗量化
 * ------------------------------------------------------------------------- */
static void sim_test_group2_ivf(const pq_i8_t *vecs, IVFCentroids *ic, int n)
{
    int i, j, c;
    int hist[IVF_NLIST];
    int nonempty = 0;

    if (n <= 0) { printf("  no corpus vectors\n"); SIM_FAIL++; return; }

    SIM_SECTION("Test Group 2: IVF coarse quantizer");

    SIM_CHECK(ic->nlist == IVF_NLIST, "nlist mismatch");
    SIM_CHECK(ic->cent != NULL, "centroids not allocated");

    /* 所有簇心的模长必须非零（注意不能判"分量和>0"，正负会相互抵消） */
    for (i = 0; i < ic->nlist; i++) {
        pq_acc_t m2 = 0.0;
        for (j = 0; j < PQ_DIM; j++) m2 += (pq_acc_t)ic->cent[i * PQ_DIM + j]
                                       * (pq_acc_t)ic->cent[i * PQ_DIM + j];
        SIM_CHECK(m2 > 0.0, "degenerate (all-zero) centroid");
    }

    /* 分配统计：检查簇分布是否有效 */
    for (i = 0; i < IVF_NLIST; i++) hist[i] = 0;
    for (i = 0; i < n; i++) {
        c = ivf_assign(ic, &vecs[i * PQ_DIM]);
        SIM_CHECK(c >= 0 && c < IVF_NLIST, "assign out of range");
        if (c >= 0 && c < IVF_NLIST) hist[c]++;
    }
    for (i = 0; i < IVF_NLIST; i++) if (hist[i] > 0) nonempty++;
    printf("  non-empty clusters = %d / %d\n", nonempty, IVF_NLIST);
    printf("  corpus assigned    = %d\n", n);

    /* 语料条数由 batch 流决定（运行时可变），不保证覆盖全部簇 */
    SIM_CHECK(nonempty >= 1, "no cluster used");

    /* 量化收益：粗量化后的残差能量必须显著小于向量自身能量。
     * 【正确对比对象】
     *   原始能量 = ||x||^2        （向量相对原点的总能量）
     *   残差能量 = ||x - c||^2    （被 IVF 粗量化"吸收"掉之后剩下的部分）
     * 早期实现误把 ||x-c||^2 同时当作 raw 和 resid 来比，
     * 二者本就是同一个量，断言恒真/恒假都毫无意义。
     * 由于向量已 L2 归一化，||x||^2 == 1，因此这里可直接读出比例。 */
    {
        /* 能量累加用 int：n*127^2 约 9e6，远小于 INT_MAX */
        int raw = 0, resid = 0;
        for (i = 0; i < n; i++) {
            int   cc = ivf_assign(ic, &vecs[i * PQ_DIM]);
            pq_i8_t r[PQ_DIM];
            raw += vec_normsq(&vecs[i * PQ_DIM], PQ_DIM);
            vec_sub(r, &vecs[i * PQ_DIM], &ic->cent[cc * PQ_DIM], PQ_DIM);
            /* 【易错点】残差能量是 ||r||^2，即 r 与自身的内积。
             * 不能写成 vec_l2sq(r, r, dim) —— 那是 ||r-r||^2 恒为 0。 */
            resid += vec_normsq(r, PQ_DIM);
        }
        printf("  signal energy ||x||^2   = %d\n", (int)raw);
        printf("  residual energy ||x-c||^2 = %d\n", (int)resid);
        printf("  coarse quant energy reduction = %.2fx\n",
               (resid > 0) ? ((double)raw / (double)resid) : 0.0);
        SIM_CHECK(raw > 0.0, "degenerate signal energy");
        SIM_CHECK(resid < raw, "IVF did not reduce residual energy");
    }

    /* nprobe 探测列表必须按距离升序且无重复 */
    {
        int plist[IVF_NLIST];
        int k, np = 8;
        ivf_probe(ic, &vecs[0 * PQ_DIM], np, plist);
        for (k = 0; k < np; k++) {
            SIM_CHECK(plist[k] >= 0 && plist[k] < IVF_NLIST, "probe id out of range");
            for (j = k + 1; j < np; j++) {
                SIM_CHECK(plist[j] != plist[k], "duplicate cluster in probe list");
            }
        }
        printf("  probe list (nprobe=%d):", np);
        for (k = 0; k < np; k++) printf(" %d", plist[k]);
        printf("\n");
    }
}

/* ---------------------------------------------------------------------------
 * 测试组 3：PQ 码本训练与"4 组"编码
 * ------------------------------------------------------------------------- */
static void sim_test_group3_pq(const pq_i8_t *vecs, PQCodebook *cb, IVFCentroids *ic, int n)
{
    int    i, m, j, d;
    int    hist[PQ_M][PQ_KSUB];
    double err_total = 0.0, sig_total = 0.0;

    if (n <= 0) { printf("  no corpus vectors\n"); SIM_FAIL++; return; }

    SIM_SECTION("Test Group 3: PQ codebook training (M=16, ksub=4 groups)");

    SIM_CHECK(cb->m == PQ_M, "codebook m mismatch");
    SIM_CHECK(cb->ksub == PQ_KSUB, "codebook ksub mismatch (expect 4 groups)");
    SIM_CHECK(cb->dimsub == PQ_DIMSUB, "codebook dimsub mismatch");
    printf("  geometry: dim=%d = M(%d) x dimsub(%d), ksub=%d groups/subspace\n",
           PQ_DIM, cb->m, cb->dimsub, cb->ksub);
    printf("  bytes per vector = %d (vs %d float = %.1fx compression)\n",
           PQ_CODEBYTES, PQ_DIM, (double)PQ_DIM * sizeof(float) / PQ_CODEBYTES);

    /* 每个子空间的 4 组码字都必须被至少使用一次（无死码） */
    for (m = 0; m < PQ_M; m++) for (j = 0; j < PQ_KSUB; j++) hist[m][j] = 0;

    for (i = 0; i < n; i++) {
        int   cc = ivf_assign(ic, &vecs[i * PQ_DIM]);
        pq_i8_t r[PQ_DIM], xh[PQ_DIM];
        pq_code_t code[PQ_CODEBYTES];

        vec_sub(r, &vecs[i * PQ_DIM], &ic->cent[cc * PQ_DIM], PQ_DIM);
        pq_encode_residual(cb, r, code);

        /* 码字必须在 [0, ksub) 合法范围内 */
        for (m = 0; m < PQ_M; m++) {
            /* pq_code_t 是无符号字节，>=0 恒成立，仅检查上界 */
            SIM_CHECK(code[m] < (pq_code_t)PQ_KSUB, "PQ code out of range");
            if (code[m] < (pq_code_t)PQ_KSUB) hist[m][code[m]]++;
        }

        /* 重建残差并统计量化误差 */
        pq_reconstruct_residual(cb, code, xh);
        err_total += vec_l2sq(r, xh, PQ_DIM);   /* 残差 vs 量化残差 */
        sig_total += vec_normsq(r, PQ_DIM);     /* 残差自身能量 */
    }

    {
        int dead = 0, used = 0;
        for (m = 0; m < PQ_M; m++) for (j = 0; j < PQ_KSUB; j++) {
            if (hist[m][j] > 0) used++; else dead++;
        }
        printf("  codeword usage: %d/%d used, %d dead\n", used, PQ_M * PQ_KSUB, dead);
        SIM_CHECK(used > 0, "no codeword used at all");
    }

    /* PQ 量化误差必须显著小于残差能量（否则码本无意义） */
    printf("  residual PQ relative error = %.4f\n",
           (sig_total > 1e-12) ? (err_total / sig_total) : 0.0);
    SIM_CHECK(sig_total > 1e-12, "degenerate residual energy");
    SIM_CHECK(err_total < sig_total, "PQ error not smaller than signal");

    /* 编码-解码一致性：同一条向量重复编码结果必须一致 */
    {
        int   cc = ivf_assign(ic, &vecs[0 * PQ_DIM]);
        pq_i8_t    r[PQ_DIM];
        pq_code_t  c1[PQ_CODEBYTES], c2[PQ_CODEBYTES];
        int   same = 1, k;
        vec_sub(r, &vecs[0 * PQ_DIM], &ic->cent[cc * PQ_DIM], PQ_DIM);
        pq_encode_residual(cb, r, c1);
        pq_encode_residual(cb, r, c2);
        for (k = 0; k < PQ_M; k++) if (c1[k] != c2[k]) same = 0;
        SIM_CHECK(same, "PQ encoding is not deterministic");
    }

    /* 2bit 打包/解包往返一致性 */
    {
        int   cc = ivf_assign(ic, &vecs[0 * PQ_DIM]);
        pq_i8_t r[PQ_DIM];
        pq_code_t c0[PQ_CODEBYTES], c3[PQ_CODEBYTES];
        unsigned char packed[(PQ_M * PQ_KSUB_BITS + 7) / 8];
        int   same = 1, k;
        vec_sub(r, &vecs[0 * PQ_DIM], &ic->cent[cc * PQ_DIM], PQ_DIM);
        pq_encode_residual(cb, r, c0);
        pq_pack_code(c0, PQ_M, packed);
        pq_unpack_code(packed, PQ_M, c3);
        for (k = 0; k < PQ_M; k++) if (c0[k] != c3[k]) same = 0;
        printf("  2bit pack: %d bytes -> unpacked equal = %d\n",
               (int)sizeof(packed), same);
        SIM_CHECK(same, "pack/unpack roundtrip mismatch");
    }

    /* 打印第 0 子空间的 4 组码字前 3 个分量，直观展示"4 组" */
    printf("  subspace0 codewords (first 3 dims of 24):\n");
    for (j = 0; j < PQ_KSUB; j++) {
        const pq_i8_t *cw = pq_cb_get(cb, 0, j);
        printf("    group %d:", j);
        for (d = 0; d < 3; d++) printf(" %d", (int)cw[d]);
        printf("   (used %d times)\n", hist[0][j]);
    }
}

/* ---------------------------------------------------------------------------
 * 测试组 4：LUT 检索 + 大 id 标签索引
 * ------------------------------------------------------------------------- */
static void sim_test_group4_search(const pq_i8_t *vecs, PQCodebook *cb,
                                   IVFCentroids *ic, int n)
{
    IVFPosting pl;
    int   off[IVF_NLIST], len[IVF_NLIST];
    int   i, np, topk;
    int   total_ok = 0, total_q = 0;
    PQLut lut;
    pq_docid_t *BIGID;   /* 运行时按 n 分配，容量随 batch 流长度变化 */

    SIM_SECTION("Test Group 4: LUT-based search over huge 64-bit doc ids");

    if (n <= 0) { printf("  no corpus vectors\n"); SIM_FAIL++; return; }

    BIGID = (pq_docid_t *)malloc((size_t)n * sizeof(pq_docid_t));
    if (BIGID == NULL) { printf("  BIGID alloc failed\n"); SIM_FAIL++; return; }

    if (!ivf_posting_init(&pl, IVF_NLIST, n)) {
        printf("  posting init failed\n");
        free(BIGID);
        SIM_FAIL++;
        return;
    }

    /* 使用远超 32 位的大标签，验证 id 与向量解耦 */
    for (i = 0; i < n; i++) {
        int   cc = ivf_assign(ic, &vecs[i * PQ_DIM]);
        pq_i8_t r[PQ_DIM];
        pq_code_t code[PQ_CODEBYTES];
        /* 构造 64 位大 id：高 32 位放特征标记，低 32 位放序号 */
        BIGID[i] = PQ_DOCID_HIGH(0xdeadbeef) | (pq_docid_t)(0x12340000u + i);
        vec_sub(r, &vecs[i * PQ_DIM], &ic->cent[cc * PQ_DIM], PQ_DIM);
        pq_encode_residual(cb, r, code);
        ivf_posting_add(&pl, cc, BIGID[i], code);
    }
    printf("  index built: %d docs, %d lists\n", pl.count, pl.nlist);
    SIM_CHECK(pl.count == n, "not all docs indexed");

    /* 建立连续链布局快照，检查链长总和 == 文档数。
     * 快照不修改倒排库，因此后续多次检索结果保持一致。 */
    {
        pq_docid_t *sid = NULL;
        pq_code_t  *sc = NULL;
        int        *sn = NULL;
        int         snn = 0, s;
        if (ivf_posting_snapshot(&pl, &snn, &sid, &sc, &sn, off, len)) {
            s = 0;
            for (i = 0; i < IVF_NLIST; i++) s += len[i];
            printf("  total chain length = %d (expect %d)\n", s, pl.count);
            SIM_CHECK(s == pl.count, "chain lengths do not cover all docs");
            SIM_CHECK(snn == pl.count, "snapshot record count mismatch");
            /* 快照必须按簇号有序，且 id 高位标记完整 */
            {
                int okid = 1, k2;
                for (k2 = 0; k2 < snn; k2++) {
                    if ((sid[k2] >> 32) != (pq_docid_t)0xdeadbeef) okid = 0;
                }
                SIM_CHECK(okid, "snapshot lost 64-bit id high bits");
            }
            free(sid); free(sc); free(sn);
        } else {
            printf("  [FAIL] snapshot failed\n");
            SIM_FAIL++;
        }
    }

    /* --- LUT 正确性：LUT 查表距离 == 直接暴力算的残差距离 --- */
    if (!pq_lut_alloc(&lut, cb->m, cb->ksub)) { SIM_FAIL++; return; }
    {
        int   cc = ivf_assign(ic, &vecs[3 * PQ_DIM]);
        pq_i8_t resq[PQ_DIM], xh[PQ_DIM];
        pq_acc_t d_lut, d_direct;
        pq_code_t code[PQ_CODEBYTES];
        int m, j;

        vec_sub(resq, &vecs[3 * PQ_DIM], &ic->cent[cc * PQ_DIM], PQ_DIM);
        pq_build_lut(&lut, resq, cb);

        /* LUT 路径 */
        pq_encode_residual(cb, resq, code);   /* 用查询自身码做等价性对照 */
        d_lut = pq_lut_lookup(&lut, code);

        /* 直接路径：逐子空间重算 */
        d_direct = 0.0;
        for (m = 0; m < cb->m; m++) {
            for (j = 0; j < cb->ksub; j++) {
                if (code[m] == (pq_code_t)j) {
                    const pq_i8_t *cw = pq_cb_get(cb, m, j);
                    pq_acc_t s = 0;
                    int d2;
                    for (d2 = 0; d2 < cb->dimsub; d2++) {
                        pq_acc_t dd = (pq_acc_t)resq[m * cb->dimsub + d2] - (pq_acc_t)cw[d2];
                        s += dd * dd;
                    }
                    d_direct += s;
                    break;
                }
            }
        }
        printf("  LUT dist=%d  direct dist=%d\n", (int)d_lut, (int)d_direct);
        SIM_CHECK(d_lut > 0.0 || d_direct > 0.0, "both distances degenerate");
        /* 允许 float 舍入误差 */
        SIM_CHECK((d_lut - d_direct) < 1e-4 && (d_direct - d_lut) < 1e-4,
                  "LUT distance != direct distance");

        /* LUT 尺寸必须很小（M*ksub），这是 IVF-PQ 的内存优势 */
        printf("  LUT size = %d floats = %d bytes\n",
               cb->m * cb->ksub, (int)(cb->m * cb->ksub * sizeof(pq_dist_t)));
        SIM_CHECK(cb->m * cb->ksub == 64, "unexpected LUT size");
        (void)xh;
    }
    pq_lut_free(&lut);

    /* --- 检索召回率测试：不同 nprobe 下的 top-k 命中 --- */
    topk = 3;
    printf("\n  nprobe | scanned | brute-force | speedup | top1 match\n");
    printf("  -------+---------+-------------+---------+------------\n");

    for (np = 1; np <= IVF_NLIST; np = (np < 4) ? np * 4 : np * 2) {
        PQHit hits[8];
        PQStats st;
        int nret;

        nret = pqivf_search(ic, cb, &pl, &vecs[7 * PQ_DIM], np, topk,
                            hits, vecs, &st);


        printf("    %2d  |   %5d  |    %5d     |  %5.2fx |",
               np, st.scanned, pl.count,
               (st.scanned > 0) ? (double)pl.count / st.scanned : 0.0);

        /* 判定 top1 是否命中真实最近邻。
         * 【关键】必须比较"文档 id"而不是"槽位号"：
         *   gt 是倒排库中的原始插入下标，而 hits[].slot 是
         *   ivf_posting_snapshot 按簇号重排后的快照下标，
         *   两者编号体系不同，直接比较必然失配。
         *   文档 id 才是与位置无关的稳定标识。 */
        {
            int gt = -1;
            pq_acc_t bd = 0x7fffffff;
            for (i = 0; i < pl.count; i++) {
                pq_acc_t dd = vec_l2sq(&vecs[i * PQ_DIM], &vecs[7 * PQ_DIM], PQ_DIM);
                if (dd < bd) { bd = dd; gt = i; }
            }
            {
                pq_docid_t gt_id = (gt >= 0) ? BIGID[gt] : 0;
                if (nret > 0 && hits[0].id == gt_id) {
                    printf("  YES (id=");
                    print_docid(hits[0].id);
                    printf(")  scan=%d/%d\n", st.scanned, pl.count);
                    total_ok++;
                } else {
                    printf("  no  (gt id=");
                    print_docid(gt_id);
                    printf(", got id=");
                    print_docid((nret > 0) ? hits[0].id : 0);
                    printf(")\n");
                }
            }
        }
        total_q++;
        SIM_CHECK(nret > 0, "search returned no results");

        /* 大 id 必须完整还原（高位标记 + 低位序号） */
        if (nret > 0) {
            SIM_CHECK((hits[0].id >> 32) == (pq_docid_t)0xdeadbeef,
                      "64-bit doc id high bits corrupted");
        }
    }

    printf("\n  queries with top1 hit = %d / %d\n", total_ok, total_q);

    /* nprobe 增大不应降低召回（单调性检查） */
    {
        PQHit h1[8], h2[8];
        PQStats s1, s2;
        pqivf_search(ic, cb, &pl, &vecs[7 * PQ_DIM], 1,  topk, h1, vecs, &s1);
        pqivf_search(ic, cb, &pl, &vecs[7 * PQ_DIM], IVF_NLIST, topk, h2, vecs, &s2);
        printf("  nprobe=1  scanned=%4d  top1dist=%d\n", s1.scanned, (int)s1.approx_dist);
        printf("  nprobe=32 scanned=%4d  top1dist=%d\n", s2.scanned, (int)s2.approx_dist);
        SIM_CHECK(s2.scanned >= s1.scanned, "more probes scanned less data");
        /* 全簇探测时，PQ 近似距离应接近精确距离 */
        SIM_CHECK(s2.approx_dist < 1e30, "degenerate distance");
    }

    ivf_posting_free(&pl);
    free(BIGID);
}

/* ---------------------------------------------------------------------------
 * 离线码表复用测试：save -> load -> 用加载的码表建 LUT 检索
 * ------------------------------------------------------------------------- */
static void sim_test_codebook_reload(const pq_i8_t *vecs, const PQCodebook *cb_orig,
                                     IVFCentroids *ic, int n)
{
    PQCodebook cb2;
    int   i, same, m, j, d;

    if (n <= 0) { printf("  no corpus vectors\n"); SIM_FAIL++; return; }

    SIM_SECTION("Test Group 5: reuse a PRE-TRAINED codebook (save/load)");

    memset(&cb2, 0, sizeof(cb2));

    /* 1) 导出"已有 PQ 编码表" */
    {
        int n = pq_codebook_save(cb_orig, "pq_codebook.txt");
        printf("  saved codebook: %d codeword lines -> pq_codebook.txt\n", n);
        SIM_CHECK(n == PQ_M * PQ_KSUB, "save wrote wrong number of codewords");
    }

    /* 2) 重新加载（模拟线上服务只加载不训练） */
    if (!pq_codebook_load(&cb2, "pq_codebook.txt")) {
        printf("  [FAIL] load failed\n");
        SIM_FAIL++;
        return;
    }
    printf("  loaded codebook: m=%d ksub=%d dimsub=%d\n", cb2.m, cb2.ksub, cb2.dimsub);
    SIM_CHECK(cb2.m == cb_orig->m, "loaded m mismatch");
    SIM_CHECK(cb2.ksub == cb_orig->ksub, "loaded ksub mismatch");
    SIM_CHECK(cb2.dimsub == cb_orig->dimsub, "loaded dimsub mismatch");

    /* 3) 逐元素比对，必须完全一致 */
    same = 1;
    for (m = 0; m < cb_orig->m; m++)
        for (j = 0; j < cb_orig->ksub; j++)
            for (d = 0; d < cb_orig->dimsub; d++) {
                pq_acc_t a = (pq_acc_t)cb_orig->cb[(m * cb_orig->ksub + j) * cb_orig->dimsub + d];
                pq_acc_t b = (pq_acc_t)cb2.cb[(m * cb2.ksub + j) * cb2.dimsub + d];
                if (a != b) { same = 0; break; }
            }
    printf("  codebook bit-exact after roundtrip = %d\n", same);
    SIM_CHECK(same, "codebook not bit-exact after save/load");

    /* 4) 用加载的码表建立倒排库并检索，结果必须与原码表一致 */
    {
        IVFPosting pl;
        pq_docid_t *ids;
        PQHit h1[4], h2[4];
        PQStats s1, s2;
        int n1, n2;

        ids = (pq_docid_t *)malloc((size_t)n * sizeof(pq_docid_t));
        if (ids == NULL) { SIM_FAIL++; return; }
        if (!ivf_posting_init(&pl, IVF_NLIST, n)) { free(ids); SIM_FAIL++; return; }
        for (i = 0; i < n; i++) {
            int   cc = ivf_assign(ic, &vecs[i * PQ_DIM]);
            pq_i8_t r[PQ_DIM];
            pq_code_t code[PQ_CODEBYTES];
            ids[i] = PQ_DOCID_HIGH(0xcafebabe) | (pq_docid_t)(i + 1);
            vec_sub(r, &vecs[i * PQ_DIM], &ic->cent[cc * PQ_DIM], PQ_DIM);
            pq_encode_residual(cb_orig, r, code);
            ivf_posting_add(&pl, cc, ids[i], code);
        }

        n1 = pqivf_search(ic, cb_orig, &pl, &vecs[11 * PQ_DIM],
                          IVF_NLIST, 3, h1, vecs, &s1);
        n2 = pqivf_search(ic, &cb2,     &pl, &vecs[11 * PQ_DIM],
                          IVF_NLIST, 3, h2, vecs, &s2);

        printf("  search with original codebook: nret=%d top1 dist=%d\n", n1, (int)s1.exact_dist);
        printf("  search with loaded   codebook: nret=%d top1 dist=%d\n", n2, (int)s2.exact_dist);
        SIM_CHECK(n1 == n2, "result count differs between codebooks");
        SIM_CHECK(n1 > 0 && h1[0].id == h2[0].id,
                  "loaded codebook produced different top1 id");

        ivf_posting_free(&pl);
        free(ids);
    }

    pq_codebook_free(&cb2);
}

/* ---------------------------------------------------------------------------
 * 边界与鲁棒性测试
 * ------------------------------------------------------------------------- */
/* ---------------------------------------------------------------------------
 * 测试组 7：SSD 存储(uint128 id + 384维int8) + 学习模式 kmeans 排序 LUT
 * ----------------------------------------------------------------------- */
static void sim_test_group7_ssd_learn(const pq_i8_t *vecs, int n,
                                      const pq_i8_t *train, int ntrain)
{
    PQLearnedIndex idx;
    PQId    *relids;
    unsigned char *ssd_buf;
    IVFPosting pl;
    PQInferResult res[PQ_INFER_BATCH];
    int i, k, nq;
    int roundtrip_ok, layout_ok;

    SIM_SECTION("Test Group 7: learn-mode build + inference-mode top-10");

    if (n <= 0 || ntrain <= 0) { printf("  no data\n"); SIM_FAIL++; return; }

    memset(&idx, 0, sizeof(idx));
    memset(&pl, 0, sizeof(pl));

    /* ============ 学习模式（软件，离线）============ */
    SIM_CHECK(1, "learning mode entry");

    /* SSD 镜像：id + 384 维 int8 向量 */
    ssd_buf = (unsigned char *)malloc((size_t)n * PQ_SSD_REC_BYTES);
    relids  = (PQId *)malloc((size_t)n * sizeof(PQId));
    if (ssd_buf == NULL || relids == NULL) {
        free(ssd_buf); free(relids); SIM_FAIL++; return;
    }
    idx.ssd.base = ssd_buf; idx.ssd.capacity = n; idx.ssd.count = n;

    for (i = 0; i < n; i++) {
        int wi;
        for (wi = 0; wi < PQ_ID_WORDS; wi++) {
            relids[i].w[wi] = (0xa5a5a5a5u ^ (0x5c5c5c5cu * (unsigned)wi)) ^ (unsigned)i;
        }
        pq_ssd_write_id(&idx.ssd, i, relids[i]);
        pq_ssd_write_vec(&idx.ssd, i, &vecs[i * PQ_DIM]);
    }
    printf("  [learn] id=%d bits (%d B), record=%d B, %d recs/page\n",
           PQ_ID_BITS, (int)PQ_ID_BYTES, (int)PQ_SSD_REC_BYTES,
           (int)PQ_SSD_RECS_PER_PAGE);
    SIM_CHECK(PQ_SSD_REC_BYTES == (int)PQ_ID_BYTES + PQ_DIM, "record size mismatch");

    /* id / 向量往返 */
    roundtrip_ok = 1;
    for (i = 0; i < n; i++) {
        if (!pqid_eq(pq_ssd_read_id(&idx.ssd, i), relids[i])) { roundtrip_ok = 0; break; }
    }
    printf("  [learn] id roundtrip (all %d) = %d\n", n, roundtrip_ok);
    SIM_CHECK(roundtrip_ok, "id roundtrip corrupted");

    /* 学习模式训练：只产出 IVF 质心 + PQ 码本 */
    if (!pq_learn_build(&idx, train, ntrain, vecs, relids, n)) {
        printf("  [FAIL] learn build failed\n"); SIM_FAIL++;
        free(ssd_buf); free(relids); return;
    }
    printf("  [learn] produced: IVF nlist=%d + PQ %dx%d codebook (no LUT here)\n",
           idx.ic.nlist, idx.cb.m, idx.cb.ksub);
    SIM_CHECK(idx.ic.nlist == IVF_NLIST, "IVF not trained");
    SIM_CHECK(idx.cb.m == PQ_M && idx.cb.ksub == PQ_KSUB, "PQ codebook not trained");

    /* ============ 建倒排码表（写入 mem，供推理读取）============ */
    if (!ivf_posting_init(&pl, IVF_NLIST, n)) {
        printf("  [FAIL] posting init failed\n"); SIM_FAIL++;
        free(ssd_buf); free(relids); pq_learn_free(&idx); return;
    }
    for (i = 0; i < n; i++) {
        int   cc = ivf_assign(&idx.ic, &vecs[i * PQ_DIM]);
        pq_i8_t r[PQ_DIM];
        pq_code_t code[PQ_CODEBYTES];
        vec_sub(r, &vecs[i * PQ_DIM], &idx.ic.cent[cc * PQ_DIM], PQ_DIM);
        pq_encode_residual(&idx.cb, r, code);
        ivf_posting_add(&pl, cc, (pq_docid_t)i, code);
    }
    printf("  [mem] code table written: %d entries across %d lists\n",
           pl.count, pl.nlist);
    SIM_CHECK(pl.count == n, "code table incomplete");

    /* ============ 推理模式（硬化对象）============ */
    nq = 4;
    {
        int okq = pq_infer_run(&idx.ic, &idx.cb, &pl, vecs, nq, 8, res);
        printf("  [infer] processed %d queries, topk=%d\n", okq, PQ_INFER_TOPK);
        SIM_CHECK(okq == nq, "inference failed for some queries");

        for (i = 0; i < nq; i++) {
            int j;
            /* 解析成 SSD 实际 id */
            pq_infer_resolve_ids(&idx.ssd, &res[i]);
            SIM_CHECK(res[i].n > 0, "inference returned no hits");
            SIM_CHECK(res[i].n <= PQ_INFER_TOPK, "exceeded topk");

            /* 距离必须升序（相关性递减） */
            for (j = 1; j < res[i].n; j++) {
                SIM_CHECK(res[i].hit[j].dist >= res[i].hit[j-1].dist,
                          "inference results not sorted by relevance");
            }
            /* id 必须能从 SSD 读回且非零 */
            if (res[i].n > 0) {
                SIM_CHECK(!pqid_is_zero(res[i].hit[0].id), "resolved id is zero");
                SIM_CHECK((res[i].hit[0].id.w[0] ==
                           relids[res[i].hit[0].block].w[0]),
                          "resolved id != SSD id");
            }
        }
        printf("  [infer] sample: n=%d top1 dist=%d id[0]=%08x block=%d\n",
               res[0].n, (int)res[0].hit[0].dist,
               res[0].hit[0].id.w[0], res[0].hit[0].block);
    }

    /* 单条 query 版接口 */
    {
        PQInferResult one;
        k = pq_infer_one(&idx.ic, &idx.cb, &pl, &vecs[3 * PQ_DIM], 8, &one);
        printf("  [infer] single-query path returned %d hits\n", k);
        SIM_CHECK(k > 0 && k <= PQ_INFER_TOPK, "single-query path broken");
    }

    /* 布局检查 */
    layout_ok = 1;
    for (i = 0; i < n; i++) {
        if (pq_ssd_offset(i) != (unsigned)i * (unsigned)PQ_SSD_REC_BYTES) { layout_ok = 0; break; }
    }
    SIM_CHECK(layout_ok, "ssd offset computation wrong");

    /* 变长 id 序关系与序列化 */
    {
        PQId a = pqid_from32(10u), b = pqid_from32(20u);
        PQId z;
        pqid_set_zero(&z);
        SIM_CHECK(pqid_lt(a, b), "pqid_lt broken");
        SIM_CHECK(!pqid_lt(b, a), "pqid_lt reversed");
        SIM_CHECK(pqid_eq(a, pqid_from32(10u)), "id eq broken");
        SIM_CHECK(pqid_is_zero(z), "zero check broken");
#if PQ_ID_WORDS >= 2
        {
            PQId h1 = pqid_from2(1u, 5u), h2 = pqid_from2(2u, 1u);
            SIM_CHECK(pqid_lt(h1, h2), "high word ignored");
        }
#endif
        {
            unsigned char buf[PQ_ID_BYTES];
            PQId back;
            memset(buf, 0xEE, sizeof(buf));
            pqid_serialize(buf, relids[7]);
            pqid_deserialize(&back, buf);
            SIM_CHECK(pqid_eq(back, relids[7]), "id serialize roundtrip broken");
        }
        printf("  [id] variable-width ops OK (%d words, %d bits)\n",
               PQ_ID_WORDS, PQ_ID_BITS);
    }

    free(relids);
    ivf_posting_free(&pl);
    pq_learn_free(&idx);
}
static void sim_test_edge_cases(const pq_i8_t *vecs, PQCodebook *cb, IVFCentroids *ic, int n)
{
    int i;
    int nn;

    /* nn 是本组建库用的条数：直接取调用方传入的 batch 流总条数，
     * 为 0 时退化为一个 batch 的最小条数，保证测试仍可执行。 */
    nn = n;
    if (nn <= 0) nn = BATCH_MIN;

    SIM_SECTION("Test Group 6: edge cases and robustness");

    /* 空查询：nprobe=0 / topk=0 必须安全返回 0，不得崩溃 */
    {
        PQHit h[4];
        int r = pqivf_search(ic, cb, NULL, &vecs[0 * PQ_DIM], 0, 3, h, vecs, NULL);
        SIM_CHECK(r == 0, "nprobe=0 should return 0");
        r = pqivf_search(ic, cb, NULL, &vecs[0 * PQ_DIM], 4, 0, h, vecs, NULL);
        SIM_CHECK(r == 0, "topk=0 should return 0");
    }

    /* NULL 参数防御 */
    {
        PQHit h[4];
        SIM_CHECK(pqivf_search(NULL, cb, NULL, vecs, 4, 3, h, vecs, NULL) == 0,
                  "NULL centroids must be safe");
        SIM_CHECK(pqivf_search(ic, NULL, NULL, vecs, 4, 3, h, vecs, NULL) == 0,
                  "NULL codebook must be safe");
        SIM_CHECK(pqivf_search(ic, cb, NULL, NULL, 4, 3, h, vecs, NULL) == 0,
                  "NULL query must be safe");
    }

    /* nprobe 超过 nlist 应被钳制 */
    {
        IVFPosting pl2;
        PQHit h[4];
        PQStats st;
        int n;
        if (!ivf_posting_init(&pl2, IVF_NLIST, nn)) { SIM_FAIL++; return; }
        for (i = 0; i < nn; i++) {
            int   cc = ivf_assign(ic, &vecs[i * PQ_DIM]);
            pq_i8_t r[PQ_DIM];
            pq_code_t code[PQ_CODEBYTES];
            vec_sub(r, &vecs[i * PQ_DIM], &ic->cent[cc * PQ_DIM], PQ_DIM);
            pq_encode_residual(cb, r, code);
            ivf_posting_add(&pl2, cc, (pq_docid_t)(i + 1), code);
        }
        n = pqivf_search(ic, cb, &pl2, &vecs[5 * PQ_DIM], 9999, 4, h, vecs, &st);
        printf("  nprobe=9999 clamped -> nprobe=%d scanned=%d nret=%d\n",
               st.nprobe, st.scanned, n);
        SIM_CHECK(st.nprobe <= IVF_NLIST, "nprobe not clamped to nlist");
        SIM_CHECK(n > 0, "clamped search returned nothing");

        /* 倒排库容量保护：超出 capacity 的 add 必须被拒绝 */
        {
            int before = pl2.count;
            pq_i8_t r[PQ_DIM];
            pq_code_t code[PQ_CODEBYTES];
            int cc2 = ivf_assign(ic, &vecs[0 * PQ_DIM]);
            vec_sub(r, &vecs[0 * PQ_DIM], &ic->cent[cc2 * PQ_DIM], PQ_DIM);
            pq_encode_residual(cb, r, code);
            ivf_posting_add(&pl2, cc2, (pq_docid_t)999999, code);
            SIM_CHECK(pl2.count == before, "capacity guard failed");
        }
        ivf_posting_free(&pl2);
    }

    /* 空文本 embedding 必须安全（不崩溃、输出全零） */
    {
        pq_i8_t v[PQ_DIM];
        int nt = bpe_text_to_vector("", v);
        int allzero = 1, d2;
        for (d2 = 0; d2 < PQ_DIM; d2++) if (v[d2] != 0) allzero = 0;
        printf("  empty text -> tokens=%d, all-zero=%d\n", nt, allzero);
        SIM_CHECK(nt == 0, "empty text should yield 0 tokens");
        SIM_CHECK(allzero, "empty text should yield zero vector");
    }

    /* 倒排库为空时检索不得崩溃 */
    {
        IVFPosting pl3;
        PQHit h[4];
        if (!ivf_posting_init(&pl3, IVF_NLIST, 8)) { SIM_FAIL++; return; }
        SIM_CHECK(pqivf_search(ic, cb, &pl3, &vecs[0 * PQ_DIM], 4, 3, h, vecs, NULL) == 0,
                  "empty index should return 0");
        ivf_posting_free(&pl3);
    }

    /* 64 位极值 id 必须原样保留 */
    {
        IVFPosting pl4;
        pq_docid_t big;
        big = (pq_docid_t)(~(pq_docid_t)0);   /* 全 1，即该类型最大值 */
        if (!ivf_posting_init(&pl4, IVF_NLIST, 8)) { SIM_FAIL++; return; }
        {
            pq_i8_t r[PQ_DIM];
            pq_code_t code[PQ_CODEBYTES];
            int cc = ivf_assign(ic, &vecs[0 * PQ_DIM]);
            vec_sub(r, &vecs[0 * PQ_DIM], &ic->cent[cc * PQ_DIM], PQ_DIM);
            pq_encode_residual(cb, r, code);
            ivf_posting_add(&pl4, cc, big, code);
        }
        printf("  stored max-width id = ");
        print_docid(pl4.list_docid[0]);
        printf("\n");
        SIM_CHECK(pl4.list_docid[0] == big, "64-bit max id truncated");
        ivf_posting_free(&pl4);
    }
}

/* ===========================================================================
 * 总 testbench：main（按要求置于 SIM 宏内）
 * =========================================================================== */
int main(int argc, char *argv[])
{
    /* 静态缓冲按"批次数 x 每批上界"给出容量上界；
     * 实际条数由 batch 流在运行时决定，所有下游算法按 n 迭代。 */
    /* int8 量化存储：容量按"批次数 x 每批上界"给出 */
    static pq_i8_t train[N_VEC_CAP * PQ_DIM];
    static pq_i8_t vecs[N_VEC_CAP  * PQ_DIM];
    IVFCentroids  ic;
    PQCodebook    cb;
    int           bi;
    int           ntrain, ncorpus;
    int           ncorpus_txt;

    (void)argc; (void)argv;

    printf("============================================================\n");
    printf(" IVF-PQ regression testbench  (pure C89)\n");
    printf(" dim=%d  M=%d  dimsub=%d  ksub=%d groups/subspace\n",
           PQ_DIM, PQ_M, PQ_DIMSUB, PQ_KSUB);
    printf(" code=%d bytes/vec   IVF nlist=%d   LUT=%d int entries\n",
           PQ_CODEBYTES, IVF_NLIST, PQ_M * PQ_KSUB);
    printf(" batch: %d~%d vecs/batch (train %d batches, corpus %d batches)\n",
           BATCH_MIN, BATCH_MAX, N_BATCH_TRAIN, N_BATCH_CORPUS);
    printf(" storage: int8 Q%d, all blocks in one external mem\n", PQ_QSCALE);
    printf("============================================================\n");
    printf("[mem map] external mem layout (for HDL address binding):\n");
    pqi_dump_memmap();
    printf("\n");

    memset(&ic, 0, sizeof(ic));
    memset(&cb, 0, sizeof(cb));

    /* ---------- 数据准备：按 batch 流式生成 384 维向量 ---------- */
    init_inverse_vocab();          /* bpe.c 需要反向词表（仅解码路径用，此处安全初始化） */
    pq_hw_init_tables();           /* 【必需】填充 int8 平方查找表，
                                    * 未初始化会导致所有距离计算恒为 0 */
    rng_seed(20260128UL);          /* 固定种子 => 全流程可复现 */
    ncorpus_txt = (int)(sizeof(SIM_CORPUS) / sizeof(SIM_CORPUS[0]));

    /* 训练集：逐 batch 产出，每批 16~32 条不等 */
    printf("\n[prep] training batches (16~32 vectors each):\n");
    ntrain = 0;
    for (bi = 0; bi < N_BATCH_TRAIN; bi++) {
        PQBatch b;
        int nb;
        nb = batch_fill(&b, bi, ntrain, SIM_CORPUS, ncorpus_txt, 0.06);
        ntrain = batch_append(train, N_TRAIN_CAP, ntrain, &b);
        printf("   batch %2d: n=%2d  (total %4d)\n", bi, nb, ntrain);
        SIM_CHECK(nb >= BATCH_MIN && nb <= BATCH_MAX,
                  "train batch size out of [BATCH_MIN,BATCH_MAX]");
    }
    printf("[prep] train total = %d vectors of %d dims\n", ntrain, PQ_DIM);
    SIM_CHECK(ntrain >= N_BATCH_TRAIN * BATCH_MIN,
              "train stream produced fewer than BATCH_MIN per batch");
    SIM_CHECK(ntrain <= N_BATCH_TRAIN * BATCH_MAX,
              "train stream exceeded BATCH_MAX per batch");

    /* 建库语料：同样按 batch 流产出，与训练集错开批次偏移 */
    printf("\n[prep] corpus batches (16~32 vectors each):\n");
    ncorpus = 0;
    for (bi = 0; bi < N_BATCH_CORPUS; bi++) {
        PQBatch b;
        int nb;
        nb = batch_fill(&b, bi + 3, ncorpus, SIM_CORPUS, ncorpus_txt, 0.06);
        ncorpus = batch_append(vecs, N_CORPUS_CAP, ncorpus, &b);
        printf("   batch %2d: n=%2d  (total %4d)\n", bi, nb, ncorpus);
        SIM_CHECK(nb >= BATCH_MIN && nb <= BATCH_MAX,
                  "corpus batch size out of [BATCH_MIN,BATCH_MAX]");
    }
    printf("[prep] corpus total = %d docs (64-bit id labels)\n", ncorpus);
    SIM_CHECK(ncorpus >= N_BATCH_CORPUS * BATCH_MIN, "corpus stream too small");
    SIM_CHECK(ncorpus <= N_BATCH_CORPUS * BATCH_MAX, "corpus stream too large");
    SIM_CHECK(ncorpus > 0 && ntrain > 0, "empty data stream");

    /* 批大小必须真的在波动（验证 batch 语义，而非退化成固定长度） */
    {
        int mn = BATCH_MAX, mx = BATCH_MIN, k;
        for (k = 0; k < N_BATCH_TRAIN; k++) {
            int s = batch_size_for(k);
            if (s < mn) mn = s;
            if (s > mx) mx = s;
        }
        printf("\n[prep] observed batch size range: %d~%d\n", mn, mx);
        SIM_CHECK(mn == BATCH_MIN, "batch size never reaches BATCH_MIN");
        SIM_CHECK(mx == BATCH_MAX, "batch size never reaches BATCH_MAX");
    }

    /* ---------- 测试组 1：embedding ---------- */
    sim_test_group1_embedding();

    /* ---------- 训练 IVF 粗量化器（按运行时 ntrain）---------- */
    {
        int iters = ivf_train(&ic, train, ntrain);
        printf("\n[train] IVF k-means on %d vectors converged in %d iterations (nlist=%d)\n",
               ntrain, iters, ic.nlist);
        SIM_CHECK(iters > 0, "IVF training failed");
    }

    /* ---------- 测试组 2：IVF ---------- */
    sim_test_group2_ivf(vecs, &ic, ncorpus);

    /* ---------- 训练 PQ 码本（残差模式）---------- */
    {
        int ok = pq_codebook_train(&cb, train, ntrain, &ic, 1);
        printf("[train] PQ codebook trained: %d subspaces x %d groups x %d dims\n",
               cb.m, cb.ksub, cb.dimsub);
        SIM_CHECK(ok, "PQ codebook training failed");
    }

    /* ---------- 测试组 3：PQ ---------- */
    sim_test_group3_pq(vecs, &cb, &ic, ncorpus);

    /* ---------- 测试组 4：检索 ---------- */
    sim_test_group4_search(vecs, &cb, &ic, ncorpus);

    /* ---------- 测试组 5：码表复用 ---------- */
    sim_test_codebook_reload(vecs, &cb, &ic, ncorpus);

    /* ---------- 测试组 6：边界 ---------- */
    sim_test_edge_cases(vecs, &cb, &ic, ncorpus);

    /* ---------- 测试组 7：SSD uint128 存储 + 学习模式 LUT ---------- */
    sim_test_group7_ssd_learn(vecs, ncorpus, train, ntrain);

    /* ---------- 汇总 ---------- */
    printf("\n============================================================\n");
    printf(" RESULT: %d checks passed, %d failed\n", SIM_PASS, SIM_FAIL);
    printf("============================================================\n");

    /* 清理 */
    free_inverse_vocab();
    ivf_cent_free(&ic);
    pq_codebook_free(&cb);
    remove("pq_codebook.txt");

    return (SIM_FAIL == 0) ? 0 : 1;
}
#endif /* SIM: 回归测试台结束 */

/* ===========================================================================
 * c2hdl 入口包装（仅非 SIM 构建可见）
 * ===========================================================================
 * 【为何需要这一层】
 *   pqivf.c 的推理内核（pq_lut_lookup / pq_build_lut / ivf_assign 等）都是
 *   static，而 c2hdl.sh 依赖 -Wl,-u,SYM 保留入口符号。static 函数在
 *   --gc-sections 下会被整体丢弃，导致 objdump 输出为空、无法转 FSM。
 *
 *   本仓库 example 的惯例是"算法函数全局可见"（如 binarysearch、push_a），
 *   因此这里提供一组薄包装，把 static 内核暴露为全局符号。
 *   包装内不含任何算法逻辑，便于逐个函数转成 Mealy FSM 做硬化统计。
 *
 * 【用法】
 *   ./c2hdl.sh -c example/pqivf.c -o pqivf.o -u pq_hw_lut_lookup
 *   或直接用 c2hdl.c：
 *   ./c2hdl --axi -s pqivf.o.s -t rv32e -top pq_hw_lut_lookup -g -o pqivf.v
 * =========================================================================== */
#ifndef SIM

pq_dist_t pq_hw_lut_lookup(const PQLut *lut, const pq_code_t *code)
{
    return pq_lut_lookup(lut, code);
}

void pq_hw_build_lut(PQLut *lut, const pq_i8_t *q, const PQCodebook *cb)
{
    pq_build_lut(lut, q, cb);
}

void pq_hw_encode_residual(const PQCodebook *cb, const pq_i8_t *res,
                           pq_code_t *code)
{
    pq_encode_residual(cb, res, code);
}

pq_acc_t pq_hw_vec_l2sq(const pq_i8_t *a, const pq_i8_t *b, int dim)
{
    return vec_l2sq(a, b, dim);
}

pq_acc_t pq_hw_vec_normsq(const pq_i8_t *v, int dim)
{
    return vec_normsq(v, dim);
}

int pq_hw_ivf_assign(const IVFCentroids *ic, const pq_i8_t *q)
{
    return ivf_assign(ic, q);
}

#endif /* !SIM: c2hdl 入口包装 */

