#ifndef COREWAR_MARS_H
#define COREWAR_MARS_H

#include <stdint.h>
#include <stddef.h>

#define CW_CORESIZE      8000
#define CW_MAX_WARRIORS  8
#define CW_MAX_PROCESSES 256
#define CW_MAX_CYCLES    120000
#define CW_MAX_SOURCE    4096
#define CW_MAX_EVENTS    48
#define CW_MAX_READS    160
#define CW_MAX_TRACE     20

typedef enum {
    CW_A = 0, CW_B, CW_AB, CW_BA, CW_F, CW_X, CW_I
} CWModifier;

typedef enum {
    CW_DAT, CW_MOV, CW_ADD, CW_SUB, CW_MUL, CW_DIV, CW_MOD,
    CW_JMP, CW_JMZ, CW_JMN, CW_DJN, CW_SPL,
    CW_CMP, CW_SNE, CW_SLT, CW_NOP
} CWOpcode;

typedef enum {
    CW_EV_WRITE = 0,    /* ordinary instruction written into core */
    CW_EV_BOMB,         /* DAT written into core (bomb drop) */
    CW_EV_KILL,         /* process executed DAT and died */
    CW_EV_SPLIT,        /* SPL forked a new process */
    CW_EV_ROUND         /* round ended */
} CWEventKind;

typedef struct {
    uint32_t cycle;
    int kind;
    int warrior;
    int addr;
    int pc;
} CWEvent;

/* Read-side observability kept in its own ring so it never displaces
   WRITE/BOMB/KILL/SPLIT/ROUND events or changes engine semantics.
   Used by the X-ray core view to draw read rays; engine values unchanged. */
typedef struct {
    uint32_t cycle;
    int warrior;
    int pc;
    int addr;
    int is_b;
    CWOpcode op;
} CWReadEvent;

typedef struct {
    CWOpcode op;
    CWModifier mod;
    char amode;
    char bmode;
    int32_t a;
    int32_t b;
    int32_t owner;      /* -1 = untouched */
    uint32_t epoch;     /* cycle of last write */
    CWOpcode write_op;  /* opcode carried by the write that set owner/epoch */
    uint8_t bomb_flag;  /* 1 when a MOV dropped a DAT bomb here */
} CWCell;

typedef struct {
    char name[64];
    char author[64];
    const char *src;
} CWProgram;

typedef struct {
    int warrior;
    int pc;
    int pid;            /* stable identity for presentation-layer thread trails */
} CWProcess;

typedef struct {
    uint32_t cycle;
    int warrior;
    int addr;
    CWOpcode op;
    char text[48];
} CWTraceLine;

typedef struct {
    CWCell core[CW_CORESIZE];
    CWProcess procs[CW_MAX_PROCESSES];
    int phead, ptail, pnprocs;
    int nwarriors;
    int alive[CW_MAX_WARRIORS];
    int wins[CW_MAX_WARRIORS];
    int start_pos[CW_MAX_WARRIORS];
    int winner;
    int draw;
    uint32_t cycle;
    uint32_t round;
    uint64_t rng;
    int max_cycles;

    /* Observability: events and live instruction trace. */
    CWEvent events[CW_MAX_EVENTS];
    int evhead, evcount;
    CWReadEvent reads[CW_MAX_READS];
    int rdhead, rdcount;
    uint32_t total_reads;
    int next_pid;
    uint32_t total_writes, total_bombs, total_kills, total_splits;
    int last_pc, last_warrior;
    CWOpcode last_op;
    CWTraceLine trace[CW_MAX_TRACE];
    int trace_head, trace_count;

    /* Per-step key-point classification for the presentation layer:
       0=none, 1=bomb, 2=kill, 3=split, 4=scan-hit, 5=round-end. */
    int step_key;
    int step_key_addr;
} CWMars;

void cw_init(CWMars *m, uint64_t seed);
int  cw_compile(const char *src, CWCell *out, int maxlen, int coresize,
                char *err, size_t errlen);
void cw_new_round(CWMars *m, const CWProgram *programs, int count);
int  cw_step(CWMars *m);
const char *cw_opcode_name(CWOpcode op);
const char *cw_modifier_name(CWModifier mod);
void cw_format_cell(const CWCell *c, char *buf, size_t len);

extern const CWProgram cw_builtin_programs[];
extern const int cw_builtin_count;

#endif
