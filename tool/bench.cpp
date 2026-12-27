// Standalone libretro timing probe, no display or audio pacing. Use only with a test copy.
#include "libretro.h"
#include <cstdio>
#include <cstring>
#include <chrono>
#include <vector>
static const char* mode;
static int rendered=0;
static bool env(unsigned cmd,void* data){
    switch(cmd){
        case RETRO_ENVIRONMENT_GET_SYSTEM_DIRECTORY:
        case RETRO_ENVIRONMENT_GET_SAVE_DIRECTORY: *(const char**)data=".";return true;
        case RETRO_ENVIRONMENT_GET_VARIABLE:{
            auto* v=(retro_variable*)data;
            v->value=nullptr;
            if(!strcmp(v->key,"desmume_cpu_mode")) v->value=mode;
            if(!strcmp(v->key,"desmume_frameskip")) v->value="1";
            if(!strcmp(v->key,"desmume_jit_block_size")) v->value="12";
            return v->value!=nullptr;
        }
        case RETRO_ENVIRONMENT_SET_PIXEL_FORMAT:
        case RETRO_ENVIRONMENT_SET_VARIABLES:return true;
        default:return false;
    }
}
int main(int argc,char**argv){
    if(argc!=3)return 2;
    mode=argv[1];
    retro_set_environment(env);
    retro_set_input_poll([](){});
    retro_set_input_state([](unsigned,unsigned,unsigned,unsigned)->int16_t{return 0;});
    retro_set_video_refresh([](const void* p,unsigned,unsigned,size_t){if(p)rendered++;});
    retro_set_audio_sample([](int16_t,int16_t){});
    retro_set_audio_sample_batch([](const int16_t*,size_t n){return n;});
    retro_init();
    retro_system_info sys{};
    retro_get_system_info(&sys);
    retro_game_info game{argv[2],nullptr,0,nullptr};
    std::vector<char> bytes;
    if(!sys.need_fullpath){
        auto f=fopen(argv[2],"rb"); if(!f)return 3;
        fseek(f,0,SEEK_END);bytes.resize(ftell(f));rewind(f);
        if(fread(bytes.data(),1,bytes.size(),f)!=bytes.size())return 4;
        fclose(f);game.data=bytes.data();game.size=bytes.size();
    }
    if(!retro_load_game(&game))return 5;
    for(int i=0;i<120;i++)retro_run();
    rendered=0;
    auto start=std::chrono::steady_clock::now();
    for(int i=0;i<360;i++)retro_run();
    double s=std::chrono::duration<double>(std::chrono::steady_clock::now()-start).count();
    printf("BENCH %s %.2f emulated/s %.2f displayed/s\n",mode,360/s,rendered/s);
    std::vector<unsigned char> state(retro_serialize_size());
    if(!state.empty() && retro_serialize(state.data(),state.size())) {
        retro_reset();
        if(retro_unserialize(state.data(),state.size())){
            for(int i=0;i<120;i++)retro_run();
            printf("BENCH %s restore ok\n",mode);
        }
    }
    retro_unload_game();retro_deinit();
}
