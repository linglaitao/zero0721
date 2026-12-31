// Deterministic host HAL. Only time, inputs and platform devices are supplied here.
#include "../Native/Software.h"
#include <sys/stat.h>

#define REQUIRE(x) do { if (!(x)) { fprintf(stderr,"FAIL %d %s\n",__LINE__,#x); exit(1); } } while(0)
static uint64_t now;
static struct wave *playing[MIXER_STREAMS];
static int heard[MIXER_STREAMS];
static int fades;

void notify_image_update(struct image *image) {}
void notify_image_free(struct image *image) {}
#define BLIT(name,mode) \
void render_image_##name(int x,int y,int w,int h,struct image *im,int sx,int sy,int sw,int sh,int alpha) { \
 if(alpha>0 && alpha<255 && im->width==conf_window_width) fades++; \
 s2_blit(mode,x,y,w,h,im,sx,sy,sw,sh,alpha); }
BLIT(normal,S2_NORMAL)
BLIT(add,S2_ADD)
BLIT(dim,S2_DIM)
#define QUAD(name,mode) \
void render_image_3d_##name(float a,float b,float c,float d,float e,float f,float g,float h,struct image *im,int x,int y,int w,int height,int alpha) { \
 s2_quad(mode,a,b,c,d,e,f,g,h,im,x,y,w,height,alpha); }
QUAD(normal,S2_NORMAL)
QUAD(add,S2_ADD)
void render_image_rule(struct image *s,struct image *r,int t){draw_image_rule(s2_surface,s,r,t);}
void render_image_melt(struct image *s,struct image *r,int t){draw_image_melt(s2_surface,s,r,t);}
void reset_lap_timer(uint64_t *p){*p=now;}
uint64_t get_lap_timer_millisec(uint64_t *p){return now-*p;}
#define LOG(l) bool log_##l(const char *fmt,...) { va_list ap; va_start(ap,fmt); vfprintf(stderr,fmt,ap); va_end(ap); fputc('\n',stderr); return true; }
LOG(error)
LOG(warn)
LOG(info)
bool make_sav_dir(void){return true;}
char *make_valid_path(const char *dir,const char *name){
    char path[1024];
    snprintf(path,sizeof(path),"%s%s%s",dir?dir:"",dir?"/":"",name?name:"");
    return strdup(path);
}
const char *get_system_locale(void){return "zh";}
bool play_sound(int stream,struct wave *w){playing[stream]=w;return true;}
bool stop_sound(int stream){playing[stream]=NULL;return true;}
bool set_sound_volume(int stream,float v){return true;}
bool is_sound_finished(int stream){return !playing[stream];}
bool play_video(const char *s,bool b){return false;}
void stop_video(void){}
bool is_video_playing(void){return false;}
bool is_full_screen_supported(void){return false;}
bool is_full_screen_mode(void){return false;}
void enter_full_screen_mode(void){}
void leave_full_screen_mode(void){}
void update_window_title(void){}
void speak_text(const char *s){}
bool exit_dialog(void){return true;}
bool default_dialog(void){return true;}
bool overwrite_dialog(void){return true;}
bool delete_dialog(void){return true;}
bool title_dialog(void){return true;}
static void tick(int count){
    for(int i=0;i<count;i++){
        now+=250;
        REQUIRE(on_event_frame());
        for(int j=0;j<MIXER_STREAMS;j++) if(playing[j]){
            uint32_t pcm[512];
            int n=get_wave_samples(playing[j],pcm,512);
            for(int k=0;k<n;k++) if(pcm[k]) heard[j]++;
        }
    }
}
static void tap(void) {
    on_event_mouse_press(MOUSE_LEFT,800,450);
    on_event_mouse_release(MOUSE_LEFT,800,450);
}
static void boot(void){
    init_locale_code();
    REQUIRE(init_file());
    REQUIRE(init_conf());
    REQUIRE(on_event_init());
    s2_surface=create_image(conf_window_width,conf_window_height);
    REQUIRE(s2_surface);
}
static void end_session(void){
    save_global_data();
    save_seen();
    on_event_cleanup();
    cleanup_conf();
    cleanup_file();
    destroy_image(s2_surface);
    s2_surface=NULL;
}
int main(void) {
    setbuf(stdout,NULL);
    boot();
    tick(16);
    printf("intro %s %s\n",get_script_file_name(),get_line_string());
    REQUIRE(get_command_type()==COMMAND_SERIF && heard[BGM_STREAM]>0);
    pixel_t night=s2_surface->pixels[300000];
    int index=get_command_index();
    draw_stage_to_thumb();
    REQUIRE(quick_save(false));
    tap();
    tick(28);
    printf("advance %s %s\n",get_script_file_name(),get_line_string());
    REQUIRE(!strcmp(get_script_file_name(),"dawn.txt"));
    REQUIRE(fades>1 && heard[SE_STREAM]>0 && s2_surface->pixels[300000]!=night);
    tap(); tick(10);
    REQUIRE(get_command_type()==COMMAND_MESSAGE);
    tap(); tick(10);

    REQUIRE(get_command_type()==COMMAND_CHOOSE);
    draw_stage_to_thumb();
    REQUIRE(quick_save(true));
    for(int i=0;i<2;i++){
        if(i) {
            REQUIRE(quick_load(true));
            if(is_in_command_repetition())stop_command_repetition();
            clear_input_state();
            tick(10);
        }
        int x=800, y=i ? 476 : 335;
        on_event_mouse_move(x,y);
        tick(2);
        on_event_mouse_press(MOUSE_LEFT,x,y);
        on_event_mouse_release(MOUSE_LEFT,x,y);
        tick(8);

        REQUIRE(get_command_type()==(i?COMMAND_MESSAGE:COMMAND_SERIF));
        tap();tick(9);
        REQUIRE(get_command_type()==(i?COMMAND_SERIF:COMMAND_MESSAGE));
    }
    REQUIRE(quick_load(false));
    if(is_in_command_repetition())stop_command_repetition();
    clear_input_state();
    tick(10);
    REQUIRE(!strcmp(get_script_file_name(),"init.txt") && get_command_index()==index);
    REQUIRE(s2_surface->pixels[300000]==night);
    end_session();
    boot();
    tick(10);
    REQUIRE(have_quick_save_data());
    end_session();
    printf("PASS full Suika2: event loop, glyph, 2 scripts, both branches, %d blended frames, BGM %d + SE %d PCM samples, quick save + load, reboot\n",
           fades,heard[BGM_STREAM],heard[SE_STREAM]);
    return 0;
}
