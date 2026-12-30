#pragma once
#include <stdbool.h>
#include <stdint.h>
#if defined(__clang__)
#define S2_NONNULL _Nonnull
#else
#define S2_NONNULL
#endif
bool s2_open(const char * S2_NONNULL text);
bool s2_step(int choice);
int s2_cursor(void);
int s2_var_count(void);
void s2_export(int32_t * S2_NONNULL vars);
bool s2_restore(int index,const int32_t * S2_NONNULL vars);
const char * S2_NONNULL s2_value(int key);
int s2_count(void);
bool s2_last(void);
#undef S2_NONNULL
