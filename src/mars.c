#include "mars.h"
#include <stdlib.h>
#include <string.h>
#include <stdio.h>
#include <ctype.h>

/* ------------------------------------------------------------------ */
/* Built-in Redcode warriors (ICWS'88 / '94 compatible subset)          */
/* ------------------------------------------------------------------ */

const CWProgram cw_builtin_programs[] = {
    { "imp", "A.K. Dewdney",
      ";name imp\n"
      "        MOV.I   $0, $1\n" },
    { "dwarf", "A.K. Dewdney",
      ";name dwarf\n"
      "start   ADD     #4, bomb\n"
      "        MOV     bomb, @bomb\n"
      "        JMP     start\n"
      "bomb    DAT     #0, #0\n" },
    { "paper", "Core War classic",
      ";name paper\n"
      "start   SPL     6\n"
      "        MOV     -1, 5\n"
      "        MOV     -1, 5\n"
      "        MOV     -1, 5\n"
      "        MOV     -1, 5\n"
      "        MOV     -1, 5\n"
      "        JMP     6\n" },
    { "stone", "Core War classic",
      ";name stone\n"
      "start   SPL     arm\n"
      "        JMP     start\n"
      "arm     ADD     #-37, bomb\n"
      "        MOV     bomb, @bomb\n"
      "        JMP     arm\n"
      "bomb    DAT     #0, #0\n" },
    { "scanner", "Core War classic",
      ";name scanner\n"
      "start   ADD     #12, ptr\n"
      "        CMP     @ptr, bomb\n"
      "        JMP     attack\n"
      "        JMP     start\n"
      "attack  MOV     bomb, @ptr\n"
      "        JMP     start\n"
      "ptr     DAT     #0, #0\n"
      "bomb    DAT     #0, #0\n" },
    { "vampire", "Core War classic",
      ";name vampire\n"
      "start   MOV     gate, @ptr\n"
      "        ADD     #1, ptr\n"
      "        JMP     start\n"
      "gate    SPL     0\n"
      "ptr     DAT     #0, #0\n" }
};
const int cw_builtin_count = (int)(sizeof(cw_builtin_programs) / sizeof(cw_builtin_programs[0]));

/* ------------------------------------------------------------------ */
/* Small deterministic RNG                                              */
/* ------------------------------------------------------------------ */

static uint64_t cw_rand(CWMars *m)
{
    uint64_t x = m->rng;
    x ^= x >> 12;
    x ^= x << 25;
    x ^= x >> 27;
    m->rng = x;
    return x * 0x2545F4914F6CDD1DULL;
}

static int cw_wrap(int x)
{
    int r = x % CW_CORESIZE;
    return r < 0 ? r + CW_CORESIZE : r;
}

/* ------------------------------------------------------------------ */
/* Redcode assembler                                                    */
/* ------------------------------------------------------------------ */

typedef struct { char name[64]; int offset; } CWLabel;

static CWOpcode parse_opcode(const char *s, size_t len, CWModifier *defmod)
{
    char op[16];
    size_t n = len < sizeof(op) - 1 ? len : sizeof(op) - 1;
    memcpy(op, s, n);
    op[n] = '\0';
    for (size_t i = 0; i < n; i++) op[i] = (char)toupper((unsigned char)op[i]);

    if (!strcmp(op, "DAT")) { *defmod = CW_F; return CW_DAT; }
    if (!strcmp(op, "MOV")) { *defmod = CW_I; return CW_MOV; }
    if (!strcmp(op, "ADD")) { *defmod = CW_I; return CW_ADD; }
    if (!strcmp(op, "SUB")) { *defmod = CW_I; return CW_SUB; }
    if (!strcmp(op, "MUL")) { *defmod = CW_I; return CW_MUL; }
    if (!strcmp(op, "DIV")) { *defmod = CW_I; return CW_DIV; }
    if (!strcmp(op, "MOD")) { *defmod = CW_I; return CW_MOD; }
    if (!strcmp(op, "JMP")) { *defmod = CW_B; return CW_JMP; }
    if (!strcmp(op, "JMZ")) { *defmod = CW_B; return CW_JMZ; }
    if (!strcmp(op, "JMN")) { *defmod = CW_B; return CW_JMN; }
    if (!strcmp(op, "DJN")) { *defmod = CW_B; return CW_DJN; }
    if (!strcmp(op, "SPL")) { *defmod = CW_B; return CW_SPL; }
    if (!strcmp(op, "CMP") || !strcmp(op, "SEQ")) { *defmod = CW_I; return CW_CMP; }
    if (!strcmp(op, "SNE")) { *defmod = CW_I; return CW_SNE; }
    if (!strcmp(op, "SLT")) { *defmod = CW_I; return CW_SLT; }
    if (!strcmp(op, "NOP") || !strcmp(op, "LDP") || !strcmp(op, "STP")) {
        *defmod = CW_F; return CW_NOP;
    }
    return (CWOpcode)-1;
}

static CWModifier parse_modifier(const char *s, int def)
{
    if (!s) return (CWModifier)def;
    if (!strcasecmp(s, "A")) return CW_A;
    if (!strcasecmp(s, "B")) return CW_B;
    if (!strcasecmp(s, "AB")) return CW_AB;
    if (!strcasecmp(s, "BA")) return CW_BA;
    if (!strcasecmp(s, "F")) return CW_F;
    if (!strcasecmp(s, "X")) return CW_X;
    if (!strcasecmp(s, "I")) return CW_I;
    return (CWModifier)def;
}

static int find_label(const CWLabel *labels, int n, const char *name, size_t len)
{
    for (int i = 0; i < n; i++) {
        if (strlen(labels[i].name) == len && !strncasecmp(labels[i].name, name, len))
            return labels[i].offset;
    }
    return -1;
}

static int parse_operand(const char *s, const CWLabel *labels, int nlabels,
                         int cur_off, char *mode, int32_t *val)
{
    while (*s == ' ' || *s == '\t') s++;
    *mode = '$';
    if (*s == '#' || *s == '$' || *s == '@' || *s == '<' || *s == '>' ||
        *s == '*' || *s == '{' || *s == '}') {
        *mode = *s++;
        while (*s == ' ' || *s == '\t') s++;
    }
    if (!*s) return -1;
    if (isalpha((unsigned char)*s) || *s == '_') {
        const char *end = s;
        while (isalnum((unsigned char)*end) || *end == '_') end++;
        int off = find_label(labels, nlabels, s, (size_t)(end - s));
        if (off < 0) return -1;
        *val = (int32_t)(off - cur_off);
    } else {
        char *endp = NULL;
        long v = strtol(s, &endp, 10);
        if (endp == s) return -1;
        *val = (int32_t)v;
    }
    return 0;
}

static int opcode_of_token(const char *tok, CWModifier *defmod)
{
    const char *dot = strchr(tok, '.');
    CWModifier dm = CW_I;
    CWOpcode op = parse_opcode(tok, dot ? (size_t)(dot - tok) : strlen(tok), &dm);
    if (defmod) *defmod = dm;
    return (int)op;
}

/* Strip an optional label (either "label:" or old-style "label OP").
   Returns a pointer to the opcode token on the same line, or NULL. */
static char *strip_label(char *p, CWLabel *labels, int *nlabels, int cur_off)
{
    while (*p == ' ' || *p == '\t') p++;
    if (!*p) return NULL;
    char *colon = strchr(p, ':');
    if (colon) {
        char *end = colon;
        while (end > p && (end[-1] == ' ' || end[-1] == '\t')) end--;
        if (*nlabels < 128 && end > p) {
            memcpy(labels[*nlabels].name, p, (size_t)(end - p));
            labels[*nlabels].name[end - p] = '\0';
            labels[*nlabels].offset = cur_off;
            (*nlabels)++;
        }
        p = colon + 1;
        while (*p == ' ' || *p == '\t') p++;
        return *p ? p : NULL;
    }
    /* Colon-less label: first word is not an opcode or directive. */
    char *end = p;
    while (*end && *end != ' ' && *end != '\t') end++;
    size_t len = (size_t)(end - p);
    char word[64];
    if (len >= sizeof(word)) len = sizeof(word) - 1;
    memcpy(word, p, len);
    word[len] = '\0';
    CWModifier dm;
    int op = opcode_of_token(word, &dm);
    if (op == -1 && strcasecmp(word, "ORG") && strcasecmp(word, "END") && *end) {
        if (*nlabels < 128) {
            memcpy(labels[*nlabels].name, word, len + 1);
            labels[*nlabels].offset = cur_off;
            (*nlabels)++;
        }
        p = end;
        while (*p == ' ' || *p == '\t') p++;
    }
    return *p ? p : NULL;
}

int cw_compile(const char *src, CWCell *out, int maxlen, int coresize,
               char *err, size_t errlen)
{
    char buf[CW_MAX_SOURCE];
    CWLabel labels[128];
    int nlabels = 0;
    int ninst = 0;
    int org = 0;
    char *save = NULL;

    if (err && errlen) err[0] = '\0';
    if (strlen(src) >= sizeof(buf)) {
        if (err && errlen) snprintf(err, errlen, "source too long");
        return -1;
    }
    memcpy(buf, src, strlen(src) + 1);

    /* Pass 1: labels, ORG, END */
    for (char *line = strtok_r(buf, "\r\n", &save); line;
         line = strtok_r(NULL, "\r\n", &save)) {
        char *c = strchr(line, ';');
        if (c) *c = '\0';
        char *p = strip_label(line, labels, &nlabels, ninst);
        if (!p) continue;
        char first[32];
        if (sscanf(p, "%31s", first) != 1) continue;
        if (!strcasecmp(first, "ORG")) {
            char arg[64];
            if (sscanf(p, "%*s %63s", arg) == 1) {
                int off = find_label(labels, nlabels, arg, strlen(arg));
                org = (off >= 0) ? off : atoi(arg);
            }
            continue;
        }
        if (!strcasecmp(first, "END")) break;
        CWModifier dm;
        if (opcode_of_token(first, &dm) != -1) ninst++;
    }

#ifdef CW_DEBUG
    printf("[compile] %s: ninst=%d nlabels=%d\n", src, ninst, nlabels);
    for (int i = 0; i < nlabels; i++)
        printf("  label %-12s = %d\n", labels[i].name, labels[i].offset);
#endif
    if (ninst <= 0 || ninst > maxlen) {
        if (err && errlen) snprintf(err, errlen, "no instructions or program too long");
        return -1;
    }

    /* Pass 2: emit cells */
    char *inner = NULL;
    int idx = 0;
    memcpy(buf, src, strlen(src) + 1);
    for (char *line = strtok_r(buf, "\r\n", &save); line;
         line = strtok_r(NULL, "\r\n", &save)) {
        char *cm = strchr(line, ';');
        if (cm) *cm = '\0';
        char *p = strip_label(line, labels, &nlabels, idx);
        if (!p) continue;
        char *optok = strtok_r(p, " \t", &inner);
        if (!optok) continue;
        CWModifier defmod = CW_I;
        int op = opcode_of_token(optok, &defmod);
        if (op == -1) continue; /* ORG / END / metadata */
        char *dot = strchr(optok, '.');
        CWModifier mod = dot ? parse_modifier(dot + 1, (int)defmod) : defmod;

        char *rest = inner ? inner : "";
        while (*rest == ' ' || *rest == '\t') rest++;
        char *comma = strchr(rest, ',');
        char atok[64] = "0", btok[64] = "0";
        if (comma) {
            size_t alen = (size_t)(comma - rest);
            if (alen >= sizeof(atok)) alen = sizeof(atok) - 1;
            memcpy(atok, rest, alen); atok[alen] = '\0';
            snprintf(btok, sizeof(btok), "%s", comma + 1);
        } else if (*rest) {
            snprintf(atok, sizeof(atok), "%s", rest);
        }
        char amode = '$', bmode = '$';
        int32_t aval = 0, bval = 0;
        if (parse_operand(atok, labels, nlabels, idx, &amode, &aval) != 0 ||
            parse_operand(btok, labels, nlabels, idx, &bmode, &bval) != 0) {
            if (err && errlen) snprintf(err, errlen, "bad operand at instruction %d", idx);
            return -1;
        }
        memset(&out[idx], 0, sizeof(out[idx]));
        out[idx].op = (CWOpcode)op;
        out[idx].mod = mod;
        out[idx].amode = amode;
        out[idx].bmode = bmode;
        out[idx].a = aval;
        out[idx].b = bval;
        out[idx].owner = -1;
        out[idx].epoch = 0;
        idx++;
        if (idx >= maxlen) break;
    }
    (void)coresize;
    int org_mod = ((org % idx) + idx) % idx;
    if (org_mod != 0) {
        CWCell tmp[128];
        int n = idx < 128 ? idx : 128;
        memcpy(tmp, out, (size_t)n * sizeof(CWCell));
        for (int i = 0; i < n; i++)
            out[i] = tmp[(i + org_mod) % n];
    }
    return idx;
}

/* ------------------------------------------------------------------ */
/* Engine                                                               */
/* ------------------------------------------------------------------ */

static const char *kOpNames[] = {
    "DAT", "MOV", "ADD", "SUB", "MUL", "DIV", "MOD",
    "JMP", "JMZ", "JMN", "DJN", "SPL", "CMP", "SNE", "SLT", "NOP"
};
static const char *kModNames[] = { "A", "B", "AB", "BA", "F", "X", "I" };

const char *cw_opcode_name(CWOpcode op)
{
    return (op >= CW_DAT && op <= CW_NOP) ? kOpNames[op] : "???";
}

const char *cw_modifier_name(CWModifier mod)
{
    return (mod >= CW_A && mod <= CW_I) ? kModNames[mod] : "?";
}

void cw_format_cell(const CWCell *c, char *buf, size_t len)
{
    snprintf(buf, len, "%s.%s %c%d, %c%d",
             cw_opcode_name(c->op), cw_modifier_name(c->mod),
             c->amode, c->a, c->bmode, c->b);
}

static void cw_push_event(CWMars *m, int kind, int warrior, int addr, int pc)
{
    CWEvent *e = &m->events[m->evhead];
    e->cycle = m->cycle;
    e->kind = kind;
    e->warrior = warrior;
    e->addr = addr;
    e->pc = pc;
    m->evhead = (m->evhead + 1) % CW_MAX_EVENTS;
    if (m->evcount < CW_MAX_EVENTS) m->evcount++;
}

static void cw_push_read(CWMars *m, int warrior, int pc, int addr,
                         int is_b, CWOpcode op)
{
    CWReadEvent *r = &m->reads[m->rdhead];
    r->cycle = m->cycle;
    r->warrior = warrior;
    r->pc = pc;
    r->addr = addr;
    r->is_b = is_b;
    r->op = op;
    m->rdhead = (m->rdhead + 1) % CW_MAX_READS;
    if (m->rdcount < CW_MAX_READS) m->rdcount++;
    m->total_reads++;
}

void cw_init(CWMars *m, uint64_t seed)
{
    memset(m, 0, sizeof(*m));
    m->rng = seed ? seed : 0x9E3779B97F4A7C15ULL;
    m->max_cycles = CW_MAX_CYCLES;
    m->winner = -1;
    m->draw = 0;
    m->last_pc = -1;
    m->last_warrior = -1;
    m->last_op = CW_NOP;
    for (int w = 0; w < CW_MAX_WARRIORS; w++) m->start_pos[w] = -1;
    for (int i = 0; i < CW_CORESIZE; i++) {
        memset(&m->core[i], 0, sizeof(m->core[i]));
        m->core[i].op = CW_DAT;
        m->core[i].mod = CW_F;
        m->core[i].amode = '#';
        m->core[i].bmode = '#';
        m->core[i].a = 0;
        m->core[i].b = 0;
        m->core[i].owner = -1;
        m->core[i].epoch = 0;
        m->core[i].write_op = CW_DAT;
    }
}

/* Compiled-program cache so cw_new_round can reload quickly. */
typedef struct { const char *src; CWCell code[128]; int len; } CWCache;
static CWCache cw_cache[32];
static int cw_cache_n = 0;

static const CWCache *cw_get_compiled(const char *src)
{
    for (int i = 0; i < cw_cache_n; i++)
        if (cw_cache[i].src == src) return &cw_cache[i];
    if (cw_cache_n >= 32) return NULL;
    CWCache *e = &cw_cache[cw_cache_n];
    e->src = src;
    e->len = cw_compile(src, e->code, 128, CW_CORESIZE, NULL, 0);
    if (e->len <= 0) return NULL;
    cw_cache_n++;
    return e;
}

void cw_new_round(CWMars *m, const CWProgram *programs, int count)
{
    if (count > CW_MAX_WARRIORS) count = CW_MAX_WARRIORS;
    uint64_t rng = m->rng;
    int wins[CW_MAX_WARRIORS];
    memcpy(wins, m->wins, sizeof(wins));
    uint32_t round = m->round;
    cw_init(m, rng);
    m->rng = rng + (uint64_t)(round + 1) * 0x9E3779B97F4A7C15ULL;
    memcpy(m->wins, wins, sizeof(wins));
    m->round = round + 1;
    m->nwarriors = count;
    m->winner = -1;
    m->draw = 0;

    int starts[CW_MAX_WARRIORS];
#ifdef CW_DEBUG
    printf("[new_round] round=%u rng=%llx starts=", m->round, (unsigned long long)m->rng);
#endif
    int minsep = CW_CORESIZE / (count * 2);
    for (int w = 0; w < count; w++) {
        int pos = 0;
        for (int tries = 0; tries < 2000; tries++) {
            pos = (int)(cw_rand(m) % CW_CORESIZE);
            int ok = 1;
            for (int j = 0; j < w; j++) {
                int d = abs(pos - starts[j]);
                if (d > CW_CORESIZE / 2) d = CW_CORESIZE - d;
                if (d < minsep) { ok = 0; break; }
            }
            if (ok) break;
        }
        starts[w] = pos;
        m->start_pos[w] = pos;
#ifdef CW_DEBUG
        printf("%d ", pos);
#endif
        const CWCache *c = cw_get_compiled(programs[w].src);
        if (!c) continue;
        for (int i = 0; i < c->len; i++) {
            int cell = cw_wrap(pos + i);
            m->core[cell] = c->code[i];
            m->core[cell].owner = w;
            m->core[cell].epoch = 0;
        }
        m->procs[m->ptail].warrior = w;
        m->procs[m->ptail].pc = pos;
        m->procs[m->ptail].pid = m->next_pid++;
        m->ptail = (m->ptail + 1) % CW_MAX_PROCESSES;
        m->pnprocs++;
        m->alive[w] = 1;
    }
}

static void cw_kill_process(CWMars *m, int warrior)
{
    m->alive[warrior]--;
}

static int cw_resolve(CWMars *m, int pc, int32_t field, char mode, int is_b,
                      int *addr_out, int32_t *imm_out)
{
    if (mode == '#') {
        *imm_out = field;
        *addr_out = 0;
        return 1;
    }
    int ptr;
    if (mode == '$' || mode == '@' || mode == '<' || mode == '>') {
        ptr = cw_wrap(pc + field);
    } else {
        ptr = cw_wrap(pc + (is_b ? m->core[pc].b : field));
    }
    int addr;
    switch (mode) {
        case '$':
            addr = ptr;
            break;
        case '@':
        case '*':
            addr = cw_wrap(ptr + m->core[ptr].b);
            break;
        case '<':
            m->core[ptr].b -= 1;
            m->core[ptr].epoch = m->cycle;
            addr = cw_wrap(ptr + m->core[ptr].b);
            break;
        case '>':
            addr = cw_wrap(ptr + m->core[ptr].b);
            m->core[ptr].b += 1;
            m->core[ptr].epoch = m->cycle;
            break;
        case '{':
            m->core[ptr].b -= 1;
            m->core[ptr].epoch = m->cycle;
            addr = cw_wrap(ptr + m->core[ptr].b);
            break;
        case '}':
            addr = cw_wrap(ptr + m->core[ptr].b);
            m->core[ptr].b += 1;
            m->core[ptr].epoch = m->cycle;
            break;
        default:
            addr = ptr;
            break;
    }
    *addr_out = addr;
    *imm_out = 0;
    return 0;
}

static void cw_write(CWMars *m, int dst, CWCell src, CWModifier mod,
                     int warrior, int is_bomb)
{
    CWCell *d = &m->core[dst];
    int32_t na = d->a, nb = d->b;
    CWOpcode nop = d->op;
    CWModifier nmod = d->mod;
    char nam = d->amode, nbm = d->bmode;

    switch (mod) {
        case CW_A:  na = src.a; break;
        case CW_B:  nb = src.b; break;
        case CW_AB: na = src.b; break;
        case CW_BA: nb = src.a; break;
        case CW_F:  na = src.a; nb = src.b; break;
        case CW_X:  na = src.b; nb = src.a; break;
        case CW_I:
            nop = src.op; nmod = src.mod;
            nam = src.amode; nbm = src.bmode;
            na = src.a; nb = src.b;
            break;
    }
    d->op = nop; d->mod = nmod;
    d->amode = nam; d->bmode = nbm;
    d->a = na; d->b = nb;
    d->owner = warrior;
    d->epoch = m->cycle;
    d->write_op = src.op;
    d->bomb_flag = (uint8_t)(is_bomb ? 1 : 0);
    if (is_bomb) {
        m->total_bombs++;
        cw_push_event(m, CW_EV_BOMB, warrior, dst, -1);
    } else {
        m->total_writes++;
        cw_push_event(m, CW_EV_WRITE, warrior, dst, -1);
    }
}

int cw_step(CWMars *m)
{
    if (m->winner >= 0 || m->draw) return 1;
    if (m->pnprocs <= 0) { m->draw = 1; return 1; }

    CWProcess p = m->procs[m->phead];
    m->phead = (m->phead + 1) % CW_MAX_PROCESSES;
    m->pnprocs--;
    m->cycle++;
    m->step_key = 0;
    m->step_key_addr = -1;
    uint32_t bombs_before = m->total_bombs;
    uint32_t splits_before = m->total_splits;

    int pc = cw_wrap(p.pc);
    CWCell ins = m->core[pc];
    m->last_pc = pc;
    m->last_warrior = p.warrior;
    m->last_op = ins.op;
    {
        CWTraceLine *t = &m->trace[m->trace_head];
        t->cycle = m->cycle;
        t->warrior = p.warrior;
        t->addr = pc;
        t->op = ins.op;
        cw_format_cell(&ins, t->text, sizeof(t->text));
        m->trace_head = (m->trace_head + 1) % CW_MAX_TRACE;
        if (m->trace_count < CW_MAX_TRACE) m->trace_count++;
    }
    int32_t aimm = 0, bimm = 0;
    int aptr = 0, bptr = 0;
    int aimm_flag = cw_resolve(m, pc, ins.a, ins.amode, 0, &aptr, &aimm);
    int bimm_flag = cw_resolve(m, pc, ins.b, ins.bmode, 1, &bptr, &bimm);

    CWCell ainst, binst;
    memset(&ainst, 0, sizeof(ainst));
    memset(&binst, 0, sizeof(binst));
    if (aimm_flag) { ainst.op = CW_DAT; ainst.a = aimm; ainst.b = aimm; }
    else {
        ainst = m->core[aptr];
        cw_push_read(m, p.warrior, pc, aptr, 0, ins.op);
    }
    if (bimm_flag) { binst.op = CW_DAT; binst.a = bimm; binst.b = bimm; }
    else {
        binst = m->core[bptr];
        cw_push_read(m, p.warrior, pc, bptr, 1, ins.op);
    }

    int nextpc = cw_wrap(pc + 1);
    int killed = 0;
    int spawned = 0;
    int spawnpc = 0;

    switch (ins.op) {
        case CW_DAT:
            killed = 1;
            break;
        case CW_MOV:
            if (!bimm_flag) cw_write(m, bptr, ainst, ins.mod, p.warrior,
                                     (ainst.op == CW_DAT) ? 1 : 0);
            break;
        case CW_ADD:
        case CW_SUB:
        case CW_MUL:
        case CW_DIV:
        case CW_MOD: {
            if (bimm_flag) break;
            CWCell res = binst;
            int32_t x = 0, y = 0;
            if (ins.mod == CW_A || ins.mod == CW_AB) { x = ainst.a; y = res.a; }
            else if (ins.mod == CW_B || ins.mod == CW_BA) { x = ainst.a; y = res.b; }
            else if (ins.mod == CW_X) { x = ainst.b; y = res.a; }
            else { x = ainst.a; y = res.b; }
            int32_t v = y;
            if (ins.op == CW_ADD) v = x + y;
            else if (ins.op == CW_SUB) v = y - x;
            else if (ins.op == CW_MUL) v = x * y;
            else if (ins.op == CW_DIV) v = (x == 0) ? 0 : (y / x);
            else if (ins.op == CW_MOD) v = (x == 0) ? 0 : (y % x);
            if (ins.mod == CW_A || ins.mod == CW_AB || ins.mod == CW_X) res.a = v;
            else res.b = v;
            cw_write(m, bptr, res, ins.mod, p.warrior, 0);
            break;
        }
        case CW_JMP:
            nextpc = aptr;
            break;
        case CW_JMZ:
            nextpc = (binst.b == 0) ? aptr : nextpc;
            break;
        case CW_JMN:
            nextpc = (binst.b != 0) ? aptr : nextpc;
            break;
        case CW_DJN: {
            CWCell res = binst;
            res.b -= 1;
            if (!bimm_flag) cw_write(m, bptr, res, ins.mod == CW_I ? CW_B : ins.mod,
                                     p.warrior, 0);
            nextpc = (res.b != 0) ? aptr : nextpc;
            break;
        }
        case CW_SPL:
            spawned = 1;
            spawnpc = aptr;
            m->total_splits++;
            cw_push_event(m, CW_EV_SPLIT, p.warrior, spawnpc, pc);
            break;
        case CW_CMP:
        case CW_SNE:
        case CW_SLT: {
            int eq = (ainst.a == binst.a && ainst.b == binst.b &&
                      ainst.op == binst.op && ainst.mod == binst.mod);
            int lt = (ainst.a < binst.a && ainst.b < binst.b);
            int match = (ins.op == CW_CMP) ? eq : ((ins.op == CW_SNE) ? !eq : lt);
            if (match) {
                nextpc = cw_wrap(pc + 2);
                m->step_key = 4;
                m->step_key_addr = pc;
            }
            break;
        }
        case CW_NOP:
        default:
            break;
    }

    if (m->total_bombs > bombs_before) {
        m->step_key = 1;
        m->step_key_addr = -1;
        for (int k = m->evcount - 1; k >= 0; k--) {
            CWEvent *e = &m->events[(m->evhead - m->evcount + k + CW_MAX_EVENTS) % CW_MAX_EVENTS];
            if (e->kind == CW_EV_BOMB) { m->step_key_addr = e->addr; break; }
        }
    } else if (m->total_splits > splits_before) {
        m->step_key = 3;
        m->step_key_addr = spawnpc;
    }
    if (killed) {
        cw_kill_process(m, p.warrior);
        m->total_kills++;
        cw_push_event(m, CW_EV_KILL, p.warrior, pc, pc);
        m->step_key = 2;
        m->step_key_addr = pc;
    } else {
        m->procs[m->ptail].warrior = p.warrior;
        m->procs[m->ptail].pc = nextpc;
        m->procs[m->ptail].pid = p.pid;
        m->ptail = (m->ptail + 1) % CW_MAX_PROCESSES;
        m->pnprocs++;
    }
    if (spawned && m->pnprocs < CW_MAX_PROCESSES) {
        m->procs[m->ptail].warrior = p.warrior;
        m->procs[m->ptail].pc = spawnpc;
        m->procs[m->ptail].pid = m->next_pid++;
        m->ptail = (m->ptail + 1) % CW_MAX_PROCESSES;
        m->pnprocs++;
        m->alive[p.warrior]++;
    }

    int live = 0, last = -1;
    for (int i = 0; i < m->nwarriors; i++) {
        if (m->alive[i] > 0) { live++; last = i; }
    }
    if (live <= 1 || m->cycle >= (uint32_t)m->max_cycles) {
        if (live == 1) { m->winner = last; m->wins[last]++; }
        else m->draw = 1;
        cw_push_event(m, CW_EV_ROUND, last, -1, pc);
        m->step_key = 5;
        m->step_key_addr = -1;
        return 1;
    }
    return 0;
}
