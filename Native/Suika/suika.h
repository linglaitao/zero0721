// Minimal iOS host headers for the vendored Suika2 scenario core.
#pragma once
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>
#include <time.h>
#include <limits.h>
#include <assert.h>
#include "script.h"
#include "vars.h"
#define U8(s) s
#define SCRIPT_DIR "txt"
#define INIT_FILE "init.txt"
#define UNUSED_PARAMETER(x) (void)(x)
struct rfile;
struct rfile *open_rfile(const char *,const char *,bool);
char *gets_rfile(struct rfile *,char *,size_t);
void close_rfile(struct rfile *);
bool set_command(void);
bool if_command(void);
void s2_log(const char *, ...);
#define log_memory(...) s2_log("内存不足")
#define log_script_no_command(...) s2_log("剧本为空")
#define log_script_label_not_found(x) s2_log("找不到标签 %s",x)
#define log_script_exec_footer(...) ((void)0)
#define log_script_size(...) s2_log("脚本超过行数限制")
#define log_script_command_not_found(x) s2_log("未知指令 %s",x)
#define log_script_parse_footer(...) ((void)0)
#define log_script_empty_string(...) s2_log("参数为空")
#define log_script_param_mismatch(...) s2_log("参数不匹配")
#define log_script_too_few_param(...) s2_log("缺少参数")
#define log_script_too_many_param(...) s2_log("参数过多")
#define log_script_empty_serif(...) s2_log("对话无效")
#define log_script_not_variable(...) s2_log("变量无效")
#define log_script_lhs_not_variable(...) s2_log("需要变量")
#define log_script_var_index(...) s2_log("变量越界")
#define log_script_op_error(...) s2_log("操作符无效")
