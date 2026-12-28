#include <jni.h>
#include <android/native_window_jni.h>
#include <android/log.h>
#include <EGL/egl.h>
#include <GLES3/gl3.h>
#include <dlfcn.h>
#include <algorithm>
#include <array>
#include <cstring>
#include <string>
#include <map>
#include <vector>
#include "libretro.h"

namespace {
#define API(X) X(set_environment) X(set_video_refresh) X(set_audio_sample) \
 X(set_audio_sample_batch) X(set_input_poll) X(set_input_state) X(init) \
 X(get_system_info) X(load_game) X(set_controller_port_device) \
 X(get_system_av_info) X(reset) X(serialize_size) X(serialize) X(unserialize) X(get_memory_data) X(get_memory_size) \
 X(cheat_reset) X(cheat_set) X(run) X(unload_game) X(deinit)
#define DECLARE(name) decltype(&retro_##name) name = nullptr;
struct Core { API(DECLARE) } core;
void* module = nullptr;
ANativeWindow* screen = nullptr;
std::array<jint, 8> pads{};
int snesMode=-1;
unsigned queried=0;
std::array<int,8> observed{};
void multi(int players) {
    int mode=players>5?2:players>2?1:0;
    if (mode==snesMode) return;
    snesMode=mode;
    for (int i=0;i<2;i++)
        core.set_controller_port_device(i,mode+i>=2 ? RETRO_DEVICE_SUBCLASS(RETRO_DEVICE_JOYPAD,0) : RETRO_DEVICE_JOYPAD);
}
std::array<int16_t, 8192> samples{};
size_t used = 0;
int lastWidth = 0, lastHeight = 0, pointer = 0;
bool n64 = false, loaded = false, initialized = false, reset = false;
retro_pixel_format format = RETRO_PIXEL_FORMAT_0RGB1555;
std::string directory, path;
std::vector<uint8_t> contents;
std::map<std::string,std::string> options;
retro_hw_render_callback hw{};
EGLDisplay display = EGL_NO_DISPLAY;
EGLContext context = EGL_NO_CONTEXT;
EGLSurface window = EGL_NO_SURFACE;

void logCore(retro_log_level level, const char *fmt, ...) {
    if (level < RETRO_LOG_WARN) return;
    va_list args;
    va_start(args,fmt);
    __android_log_vprint(ANDROID_LOG_WARN,"RetroCore",fmt,args);
    va_end(args);
}

bool startGL(int width, int height) {
    display = eglGetDisplay(EGL_DEFAULT_DISPLAY);
    if (!eglInitialize(display,nullptr,nullptr)) return false;
    EGLConfig config{};
    EGLint count = 0;
    const EGLint attrs[] = {EGL_SURFACE_TYPE,EGL_WINDOW_BIT,EGL_RENDERABLE_TYPE,EGL_OPENGL_ES3_BIT,
        EGL_RED_SIZE,8,EGL_GREEN_SIZE,8,EGL_BLUE_SIZE,8,EGL_ALPHA_SIZE,8,
        EGL_DEPTH_SIZE,24,EGL_STENCIL_SIZE,8,EGL_NONE};
    if (!eglChooseConfig(display, attrs, &config, 1, &count) || !count) return false;
    const EGLint version[] = {EGL_CONTEXT_CLIENT_VERSION,3,EGL_NONE};
    context = eglCreateContext(display,config,EGL_NO_CONTEXT,version);
    EGLint visual;
    eglGetConfigAttrib(display, config, EGL_NATIVE_VISUAL_ID, &visual);
    ANativeWindow_setBuffersGeometry(screen,width,height,visual);
    window = eglCreateWindowSurface(display,config,screen,nullptr);
    if (!window || !context || !eglMakeCurrent(display,window,window,context)) return false;
    eglSwapInterval(display,0);
    hw.context_reset();
    reset = true;
    return true;
}

bool environment(unsigned cmd, void* data) {
    switch (cmd) {
        case RETRO_ENVIRONMENT_GET_LOG_INTERFACE:
            static_cast<retro_log_callback*>(data)->log = logCore;
            return true;
        case RETRO_ENVIRONMENT_GET_SYSTEM_DIRECTORY:
        case RETRO_ENVIRONMENT_GET_SAVE_DIRECTORY:
        case RETRO_ENVIRONMENT_GET_CORE_ASSETS_DIRECTORY:
            *static_cast<const char**>(data) = directory.c_str();
            return true;
        case RETRO_ENVIRONMENT_SET_PIXEL_FORMAT:
            format = *static_cast<retro_pixel_format*>(data);
            return format <= RETRO_PIXEL_FORMAT_RGB565;
        case RETRO_ENVIRONMENT_GET_PREFERRED_HW_RENDER:
            *static_cast<retro_hw_context_type*>(data)=RETRO_HW_CONTEXT_OPENGLES3;
            return true;
        case RETRO_ENVIRONMENT_SET_HW_RENDER: {
            auto cb = static_cast<retro_hw_render_callback*>(data);
            if (cb->context_type != RETRO_HW_CONTEXT_OPENGLES3 &&
                cb->context_type != RETRO_HW_CONTEXT_OPENGLES_VERSION &&
                cb->context_type != RETRO_HW_CONTEXT_OPENGLES2) return false;
            cb->get_current_framebuffer = []() -> uintptr_t {return 0;};
            cb->get_proc_address = [](const char* name) -> retro_proc_address_t {
                auto func = eglGetProcAddress(name);
                return func ? reinterpret_cast<retro_proc_address_t>(func) :
                    reinterpret_cast<retro_proc_address_t>(dlsym(RTLD_DEFAULT,name));
            };
            hw = *cb;
            return true;
        }
        case RETRO_ENVIRONMENT_GET_CAN_DUPE:
            *static_cast<bool*>(data) = true;
            return true;
        case RETRO_ENVIRONMENT_GET_VARIABLE_UPDATE:
            *static_cast<bool*>(data) = false;
            return true;
        case RETRO_ENVIRONMENT_GET_CORE_OPTIONS_VERSION:
            *static_cast<unsigned*>(data)=1;
            return true;
        case RETRO_ENVIRONMENT_SET_CORE_OPTIONS:
        case RETRO_ENVIRONMENT_SET_CORE_OPTIONS_INTL: {
            auto def = cmd==RETRO_ENVIRONMENT_SET_CORE_OPTIONS ?
                static_cast<retro_core_option_definition*>(data) :
                static_cast<retro_core_options_intl*>(data)->us;
            for (;def && def->key;def++) {
                const char* value=def->default_value ? def->default_value : def->values[0].value;
                if (value) options.emplace(def->key,value);
            }
            return true;
        }
        case RETRO_ENVIRONMENT_SET_VARIABLES: {
            for (auto v=static_cast<retro_variable*>(data);v && v->key;v++) {
                if (!v->value) continue;
                std::string value=v->value;
                size_t sep=value.find("; ");
                if (sep!=std::string::npos) {
                    value=value.substr(sep+2);
                    options.emplace(v->key,value.substr(0,value.find('|')));
                }
            }
            return true;
        }
        case RETRO_ENVIRONMENT_GET_VARIABLE: {
            auto v=static_cast<retro_variable*>(data);
            auto it=options.find(v->key);
            v->value=it==options.end() ? nullptr : it->second.c_str();
            return v->value!=nullptr;
        }
        case RETRO_ENVIRONMENT_GET_INPUT_BITMASKS:
            return false;
        default: return false;
    }
}

int16_t input(unsigned port, unsigned device, unsigned index, unsigned id) {
    if (port>=pads.size()) return 0;
    const int p=pads[port];
    queried |= 1u<<port;
    if (device==RETRO_DEVICE_POINTER && index==0) {
        if (id==RETRO_DEVICE_ID_POINTER_PRESSED || id==RETRO_DEVICE_ID_POINTER_COUNT) return pointer!=0;
        if (!pointer) return 0;
        if (id==RETRO_DEVICE_ID_POINTER_X) return (pointer&32767)*2-32767;
        if (id==RETRO_DEVICE_ID_POINTER_Y) return ((pointer>>15)&32767)*2-32767;
        return 0;
    }
    if (device==RETRO_DEVICE_ANALOG && (n64 || hw.context_reset)) {
        const int shift=index ? 12 : 0;
        int d=(p>>shift)&15;
        return id==0 ? ((d&8)?32767:(d&4)?-32767:0) : ((d&2)?32767:(d&1)?-32767:0);
    }
    // Libretro B,Y,Select,Start,Up,Down,Left,Right,A,X,L,R,L2.
    constexpr int bit[] = {6,9,4,5,0,1,2,3,7,8,10,11,4};
    if (device!=RETRO_DEVICE_JOYPAD || id>=13) return 0;
    if (n64) {
        if (id<=1) {
            const int shift=id?6:7;
            observed[port] |= p & (1<<shift);
            return (p>>shift)&1;
        }
        if (id==2 || (id>=4 && id<=7)) return 0;
    } else if (id==12) return 0;
    observed[port] |= p & (1<<bit[id]);
    return (p>>bit[id])&1;
}

void video(const void* pixels, unsigned width, unsigned height, size_t pitch) {
    if (!pixels || !screen || !width || !height) return;
    if (pixels==RETRO_HW_FRAME_BUFFER_VALID) {
        if (window) eglSwapBuffers(display,window);
        return;
    }
    if (width>4096 || height>4096 || window) return;
    const bool direct=format==RETRO_PIXEL_FORMAT_RGB565;
    if (int(width)!=lastWidth || int(height)!=lastHeight) {
        if (ANativeWindow_setBuffersGeometry(screen,width,height,direct?WINDOW_FORMAT_RGB_565:WINDOW_FORMAT_RGBA_8888)) return;
        lastWidth=width;
        lastHeight=height;
    }
    ANativeWindow_Buffer buffer;
    if (ANativeWindow_lock(screen,&buffer,nullptr)) return;
    if (direct && buffer.width>=lastWidth && buffer.height>=lastHeight && buffer.format==WINDOW_FORMAT_RGB_565) {
        for(unsigned y=0;y<height;y++)
            std::memcpy(static_cast<uint16_t*>(buffer.bits)+y*buffer.stride,
                        static_cast<const uint8_t*>(pixels)+y*pitch,width*2);
    } else if (buffer.width>=lastWidth && buffer.height>=lastHeight && buffer.format==WINDOW_FORMAT_RGBA_8888) {
        for (unsigned y=0;y<height;y++) {
            auto row=static_cast<const uint8_t*>(pixels)+y*pitch;
            auto dst=static_cast<uint32_t*>(buffer.bits)+y*buffer.stride;
            if (format==RETRO_PIXEL_FORMAT_XRGB8888) {
                auto src=reinterpret_cast<const uint32_t*>(row);
                for (unsigned x=0;x<width;x++) {
                    const auto p=src[x];
                    dst[x]=0xff000000|((p&255)<<16)|(p&0xff00)|((p>>16)&255);
                }
            } else {
                const bool rgb565=format==RETRO_PIXEL_FORMAT_RGB565;
                auto src=reinterpret_cast<const uint16_t*>(row);
                for (unsigned x=0;x<width;x++) {
                    const auto p=src[x];
                    const unsigned r=(p>>(rgb565?11:10))&31;
                    const unsigned g=(p>>5)&(rgb565?63:31);
                    dst[x]=0xff000000|((p&31)<<19)|(g<<(rgb565?10:11))|(r<<3);
                }
            }
        }
    }
    ANativeWindow_unlockAndPost(screen);
}
size_t audio(const int16_t* data, size_t frames) {
    const size_t count = std::min(frames * 2, samples.size() - used);
    if (count) std::memcpy(samples.data() + used, data, count * sizeof(int16_t));
    used += count;
    return frames;
}
void sample(int16_t l, int16_t r) {
    const int16_t pair[2] = {l, r};
    audio(pair, 1);
}
void release() {
    if (loaded) core.unload_game();
    if (reset && hw.context_destroy) hw.context_destroy();
    if (initialized) core.deinit();
    if (display) {
        eglMakeCurrent(display,EGL_NO_SURFACE,EGL_NO_SURFACE,EGL_NO_CONTEXT);
        if (window) eglDestroySurface(display,window);
        if (context) eglDestroyContext(display,context);
        eglTerminate(display);
        eglReleaseThread();
    }
    if (screen) ANativeWindow_release(screen);
    if (module) dlclose(module);
    screen=nullptr;
    module=nullptr;
    window=EGL_NO_SURFACE;
    context=EGL_NO_CONTEXT;
    display=EGL_NO_DISPLAY;
    hw={};
    loaded=initialized=reset=false;
    options.clear();
    std::vector<uint8_t>().swap(contents);
}

bool load(const std::string& location, retro_system_av_info& av) {
    const auto library=location.substr(location.find_last_of('/')+1);
    module=dlopen(location.c_str(), RTLD_NOW | RTLD_LOCAL);
    if (!module) {
        __android_log_print(ANDROID_LOG_ERROR,"RetroDeck","dlopen: %s",dlerror());
        return false;
    }
#define BIND(name) core.name=reinterpret_cast<decltype(core.name)>(dlsym(module,"retro_" #name)); if(!core.name) return false;
    API(BIND)
    n64=library.find("mupen")!=std::string::npos;
    options={{"mupen64plus-43screensize","320x240"},{"mupen64plus-ThreadedRenderer","False"},
             {"desmume_pointer_type","touch"},{"desmume_frameskip","1"},
             {"desmume_screens_layout","top/bottom"}};
#if defined(__arm__)
    // DeSmuME 2015 ARM-JIT, measured on the 32-bit TCL. Other ABIs keep core defaults.
    options.emplace("desmume_cpu_mode","jit");
#endif
    core.set_environment(environment);
    core.set_video_refresh(video);
    core.set_audio_sample(sample);
    core.set_audio_sample_batch(audio);
    core.set_input_poll([]{});
    core.set_input_state(input);
    core.init();
    initialized=true;
    retro_system_info info{};
    core.get_system_info(&info);
    retro_game_info game{path.c_str(),nullptr,0,nullptr};
    if (!info.need_fullpath) {
        FILE* f=fopen(path.c_str(),"rb");
        if (!f) return false;
        fseek(f,0,SEEK_END);
        long length=ftell(f);
        rewind(f);
        if (length<=0 || length>512*1024*1024) {fclose(f);return false;}
        contents.resize(length);
        size_t count=fread(contents.data(),1,contents.size(),f);
        fclose(f);
        if (count!=contents.size()) return false;
        game.data=contents.data();
        game.size=contents.size();
    }
    if (!core.load_game(&game)) return false;
    loaded=true;
    snesMode=-1;
    if(library=="libsnes9x.so") multi(1);
    else for (int i=0;i<(n64?4:library=="libnestopia.so"?2:1);i++)
        core.set_controller_port_device(i,RETRO_DEVICE_JOYPAD);
    core.get_system_av_info(&av);
    if (hw.context_reset && !startGL(n64?320:av.geometry.base_width,n64?240:av.geometry.base_height))
        return false;
    __android_log_print(ANDROID_LOG_INFO,"RetroDeck","%s %ux%u %.2f Hz GL=%d",
        library.c_str(),av.geometry.base_width,av.geometry.base_height,av.timing.fps,reset);
    return av.timing.fps>0 && av.timing.fps<200;
}

std::string stringOf(JNIEnv* env,jstring value) {
    const char* chars=env->GetStringUTFChars(value,nullptr);
    std::string copy(chars);
    env->ReleaseStringUTFChars(value,chars);
    return copy;
}
}

extern "C" JNIEXPORT jdoubleArray JNICALL
Java_dev_retrodecktv_app_Emulator_open(JNIEnv* env,jobject,jstring file,jstring library,jobject surface) {
    if (screen) return nullptr;
    screen=ANativeWindow_fromSurface(env,surface);
    if (!screen) return nullptr;
    lastWidth=lastHeight=pointer=0;
    format=RETRO_PIXEL_FORMAT_0RGB1555;
    path=stringOf(env,file);
    directory=path.substr(0,path.find_last_of('/'));
    retro_system_av_info av{};
    if (!load(stringOf(env,library),av)) {release();return nullptr;}
    auto result=env->NewDoubleArray(3);
    const double timing[]={av.timing.fps,av.timing.sample_rate,
        av.geometry.aspect_ratio>0?av.geometry.aspect_ratio:
        double(av.geometry.base_width)/std::max(1u,av.geometry.base_height)};
    env->SetDoubleArrayRegion(result,0,3,timing);
    return result;
}

extern "C" JNIEXPORT jint JNICALL
Java_dev_retrodecktv_app_Emulator_runFrame(JNIEnv* env,jobject,jintArray keys,jint pen,jshortArray out) {
    env->GetIntArrayRegion(keys,0,8,pads.data());
    jint highest;
    env->GetIntArrayRegion(keys,8,1,&highest);
    if(snesMode>=0) multi(highest);
    queried=0;
    observed.fill(0);
    pointer=pen;
    used=0;
    core.run();
    env->SetShortArrayRegion(out,0,used,samples.data());
    return used;
}

extern "C" JNIEXPORT void JNICALL
Java_dev_retrodecktv_app_Emulator_close(JNIEnv*,jobject) {release();}

// All calls below execute between frames on the core thread.
extern "C" JNIEXPORT jintArray JNICALL
Java_dev_retrodecktv_app_Emulator_probe(JNIEnv* env,jobject) {
    auto a=env->NewIntArray(9);
    jint mask=queried;
    env->SetIntArrayRegion(a,0,8,observed.data());
    env->SetIntArrayRegion(a,8,1,&mask);
    return a;
}
extern "C" JNIEXPORT jbyteArray JNICALL
Java_dev_retrodecktv_app_Emulator_snapshot(JNIEnv* env,jobject,jboolean ram) {
    size_t n=ram?core.get_memory_size(RETRO_MEMORY_SAVE_RAM):core.serialize_size();
    if(!n || n>32*1024*1024) return nullptr;
    auto data=env->NewByteArray(n);
    if(!data) return nullptr;
    if(ram) {
        auto ptr=static_cast<const jbyte*>(core.get_memory_data(RETRO_MEMORY_SAVE_RAM));
        if(!ptr) return nullptr;
        env->SetByteArrayRegion(data,0,n,ptr);
    } else {
        auto buf=env->GetByteArrayElements(data,nullptr);
        if(!buf) return nullptr;
        bool ok=core.serialize(buf,n);
        env->ReleaseByteArrayElements(data,buf,ok?0:JNI_ABORT);
        if(!ok) return nullptr;
    }
    return data;
}
extern "C" JNIEXPORT jboolean JNICALL
Java_dev_retrodecktv_app_Emulator_restore(JNIEnv* env,jobject,jbyteArray data,jboolean ram) {
    size_t n=env->GetArrayLength(data);
    if(!n) return false;
    if(ram) {
        auto ptr=static_cast<jbyte*>(core.get_memory_data(RETRO_MEMORY_SAVE_RAM));
        if(!ptr || n!=core.get_memory_size(RETRO_MEMORY_SAVE_RAM)) return false;
        env->GetByteArrayRegion(data,0,n,ptr);
        return true;
    }
    if(n!=core.serialize_size()) return false;
    auto buf=env->GetByteArrayElements(data,nullptr);
    if(!buf) return false;
    bool ok=core.unserialize(buf,n);
    env->ReleaseByteArrayElements(data,buf,JNI_ABORT);
    return ok;
}
extern "C" JNIEXPORT void JNICALL
Java_dev_retrodecktv_app_Emulator_change(JNIEnv* env,jobject,jstring command) {
    auto s=stringOf(env,command);
    if(s=="reset") core.reset();
    else {
        core.cheat_reset();
        if(!s.empty()) core.cheat_set(0,true,s.c_str());
    }
}

extern "C" JNIEXPORT jstring JNICALL
Java_dev_retrodecktv_app_Cores_processAbi(JNIEnv* env,jobject) {
#if defined(__aarch64__)
    return env->NewStringUTF("arm64-v8a");
#elif defined(__arm__)
    return env->NewStringUTF("armeabi-v7a");
#elif defined(__x86_64__)
    return env->NewStringUTF("x86_64");
#else
#error Unsupported RetroDeck TV ABI
#endif
}
