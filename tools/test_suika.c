#include "../Native/S2Bridge.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>
int main(void) {
    int32_t state[11000];
    assert(s2_var_count()==11000);
    assert(s2_open("@set $0 = 3\n@bg sky.png 0\n*Host*Start $0\n@choose a Left b Right\n:a\n@set $0 += 1\n@if $0 == 4 done\n:b\nRight\n:done\nEnd $0\n"));
    assert(s2_step(-2) && !strcmp(s2_value(1),"Start 3") && !strcmp(s2_value(3),"sky.png"));
    assert(s2_step(-1) && s2_count()==2);
    int idx=s2_cursor();
    s2_export(state);
    assert(s2_step(0) && !strcmp(s2_value(1),"End 4") && s2_last());
    assert(s2_restore(idx,state) && s2_step(1) && !strcmp(s2_value(1),"Right"));
    assert(s2_open("@set $0 /= 0\nnever") && !s2_step(-2));
    assert(s2_open(":spin\n@goto spin") && !s2_step(-2));
    assert(!s2_open("@unknown bad"));
    FILE *f = fopen("Catalog/init.txt","rb");
    assert(f);
    char script[8192] = {0};
    assert(fread(script,1,sizeof(script)-1,f)>0);
    fclose(f);
    assert(s2_open(script));
    assert(s2_step(-2) && strcmp(s2_value(3),"night.jpg")==0);
    assert(s2_step(-1) && s2_step(-1) && s2_step(-1) && s2_count()==2);
    idx=s2_cursor();
    s2_export(state);
    assert(s2_step(0) && strstr(s2_value(1),"3"));
    assert(s2_step(-1) && strcmp(s2_value(3),"dawn.jpg")==0);
    assert(s2_step(-1) && s2_step(-1) && s2_last());
    assert(s2_restore(idx,state) && s2_step(1) && s2_step(-1) && s2_step(-1) && s2_last());
    puts("PASS Suika2 native core, branch, variables, restore, bounds");
}
