#include "mars.h"
#include <stdio.h>
#include <stdlib.h>

int main(int argc, char **argv)
{
    int preset = argc > 1 ? atoi(argv[1]) : 0;
    int rounds = argc > 2 ? atoi(argv[2]) : 10;
    int idx[6];
    int n;
    if (preset == 0) { idx[0] = 0; idx[1] = 1; n = 2; }
    else if (preset == 1) { idx[0]=0; idx[1]=1; idx[2]=2; idx[3]=3; idx[4]=4; idx[5]=5; n = 6; }
    else { idx[0]=2; idx[1]=3; idx[2]=4; n = 3; }

    CWProgram progs[CW_MAX_WARRIORS];
    for (int i = 0; i < n; i++) progs[i] = cw_builtin_programs[idx[i]];

    CWMars m;
    cw_init(&m, 123456789ULL);
    for (int r = 0; r < rounds; r++) {
        cw_new_round(&m, progs, n);
        int steps = 0;
        while (!cw_step(&m) && steps < 1000000) steps++;
        printf("round %d: cycle=%u steps=%d winner=%d draw=%d alive=[",
               r + 1, m.cycle, steps, m.winner, m.draw);
        for (int i = 0; i < n; i++) printf("%s%d", i ? "," : "", m.alive[i]);
        printf("]\n");
    }
    printf("wins:");
    for (int i = 0; i < n; i++) printf(" %s=%d", progs[i].name, m.wins[i]);
    printf("\n");
    return 0;
}
