#pragma once
#include <stdbool.h>
#include <stdint.h>
bool s2_open(const char * _Nonnull text);
bool s2_step(int choice);
int s2_cursor(void);
int s2_var_count(void);
void s2_export(int32_t * _Nonnull vars);
bool s2_restore(int index,const int32_t * _Nonnull vars);
const char * _Nonnull s2_value(int key);
int s2_count(void);
bool s2_last(void);
