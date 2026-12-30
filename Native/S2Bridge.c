#include "S2Bridge.h"
#include "Suika/suika.h"
#include <stdarg.h>

// The Swift host serializes access. All script input comes from a bounded, validated UTF-8 buffer.
static struct rfile { const char *next; } reader;
static char problem[300], lineText[4096], speaker[512], background[1024], actor[1024];
static int options;
static bool ended;
void s2_log(const char *format, ...) {
    va_list args;
    va_start(args,format);
    vsnprintf(problem,sizeof(problem),format,args);
    va_end(args);
}
struct rfile *open_rfile(const char *dir,const char *name,bool unused) { return &reader; }
char *gets_rfile(struct rfile *file,char *line,size_t cap) {
    const char *p=file->next;
    if (!p || !*p) return NULL;
    size_t n=strcspn(p,"\r\n");
    if (n>=cap) { s2_log("单行过长"); return NULL; }
    memcpy(line,p,n); line[n]=0;
    p+=n;
    if (*p=='\r') p++;
    if (*p=='\n') p++;
    file->next=p;
    return line;
}
void close_rfile(struct rfile *file) { file->next=NULL; }
int s2_cursor(void) { return get_command_index(); }
int s2_var_count(void) { return VAR_SIZE; }
void s2_export(int32_t *vars) {
    for (int i=0;i<VAR_SIZE;i++) vars[i]=get_variable(i);
}
bool s2_restore(int index,const int32_t *vars) {
    if (!move_to_command_index(index)) return false;
    for (int i=0;i<VAR_SIZE;i++) set_variable(i,vars[i]);
    return true;
}
int s2_count(void) { return options; }
bool s2_last(void) { return ended; }
const char *s2_value(int key) {
    switch (key) {
        case 0: return problem;
        case 1: return lineText;
        case 2: return speaker;
        case 3: return background;
        case 4: return actor;
        default: return key>=5 && key<5+options ? get_string_param(2+2*(key-5)) : "";
    }
}
bool s2_open(const char *text) {
    reader.next=text;
    problem[0]=0;
    init_vars();
    bool ok=init_script();
    reader.next=NULL;
    return ok && !problem[0];
}
// choice -2 starts at the current instruction. -1 advances. Nonnegative selects a branch.
bool s2_step(int choice) {
    lineText[0]=speaker[0]=background[0]=actor[0]=problem[0]=0;
    options=0;
    ended=false;
    if (choice>=0) {
        if (choice>=8 || get_command_type()!=COMMAND_CHOOSE ||
            !*get_string_param(2+2*choice) || !move_to_label(get_string_param(1+2*choice))) return false;
    } else if (choice==-1 && (get_command_type()==COMMAND_CHOOSE || !move_to_next_command())) return false;
    for(int n=0;n<2048;n++) {
        int command=get_command_type();
        switch (command) {
        case COMMAND_MESSAGE:
        case COMMAND_SERIF:
            if (command==COMMAND_SERIF) snprintf(speaker,sizeof(speaker),"%s",get_string_param(SERIF_PARAM_NAME));
            snprintf(lineText,sizeof(lineText),"%s",expand_variable(get_string_param(
                command==COMMAND_SERIF ? SERIF_PARAM_MESSAGE : MESSAGE_PARAM_MESSAGE)));
            ended=is_final_command();
            return true;
        case COMMAND_CHOOSE:
            for (int i=0;i<8 && *get_string_param(1+i*2);i++) {
                if (!*get_string_param(2+i*2)) return false;
                options++;
            }
            return options>0;
        case COMMAND_SET: if (!set_command()) return false; continue;
        case COMMAND_IF: if (!if_command()) return false; continue;
        case COMMAND_GOTO:
            if (!move_to_label(get_string_param(GOTO_PARAM_LABEL))) return false;
            continue;
        case COMMAND_BG: snprintf(background,sizeof(background),"%s",get_string_param(BG_PARAM_FILE)); break;
        case COMMAND_CH: snprintf(actor,sizeof(actor),"%s",get_string_param(CH_PARAM_FILE)); break;
        case COMMAND_CLICK:
        case COMMAND_LABEL:
        case COMMAND_CHAPTER: break;
        default: s2_log("第 %d 行暂不支持此指令",get_line_num()+1); return false;
        }
        if (!move_to_next_command()) { ended=true; return true; }
    }
    s2_log("剧本连续跳转过多");
    return false;
}
