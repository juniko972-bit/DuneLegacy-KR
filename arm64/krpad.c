#define _GNU_SOURCE
#include <SDL2/SDL.h>
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>

static int (*real_poll)(SDL_Event*);
static int (*real_wait)(SDL_Event*, int);
static int busy;
static unsigned key_logs;
__attribute__((constructor)) static void krpad_loaded(void) {
    fprintf(stderr,"[KRPad] v0.3 loaded (virtual cursor focus enabled)\n");
}
Uint32 SDL_GetWindowFlags(SDL_Window *window) {
    static Uint32 (*real_flags)(SDL_Window *);
    if (!real_flags) real_flags = dlsym(RTLD_NEXT,"SDL_GetWindowFlags");
    if (!real_flags) return 0;
    Uint32 f=real_flags(window);
    if (window && !(f & (SDL_WINDOW_HIDDEN | SDL_WINDOW_MINIMIZED))) {
        f |= SDL_WINDOW_MOUSE_FOCUS;
    }
    return f;
}
static int held[4], clicked[2];
static int x, y, w, h, positioned;
static Uint32 win_id, last_move;
static const SDL_Keycode directions[] = { SDLK_F1, SDLK_F2, SDLK_F3, SDLK_F4 };
static const SDL_Keycode buttons[] = { SDLK_F5, SDLK_F6 };
static void resolve(void) {
    if (!real_poll) real_poll = dlsym(RTLD_NEXT, "SDL_PollEvent");
    if (!real_wait) real_wait = dlsym(RTLD_NEXT, "SDL_WaitEventTimeout");
}
static int bounds(void) {
    SDL_Window *win = SDL_GetKeyboardFocus();
    if (!win) win = SDL_GetMouseFocus();
    if (!win && win_id) win = SDL_GetWindowFromID(win_id);
    if (!win) win = SDL_GetWindowFromID(1);
    if (!win) return 0;
    SDL_Renderer *renderer = SDL_GetRenderer(win);
    if (!renderer) return 0;
    int nw = 0, nh = 0;
    SDL_RenderGetLogicalSize(renderer,&nw,&nh);
    if (!nw || !nh) SDL_GetWindowSize(win,&nw,&nh);
    if (nw <= 0 || nh <= 0) return 0;
    win_id = SDL_GetWindowID(win);
    w = nw; h = nh;
    if (x < 0) x = 0;
    if (y < 0) y = 0;
    if (x >= w) x = w-1;
    if (y >= h) y = h-1;
    return 1;
}
static Uint32 mask(void) {
    return (clicked[0] ? SDL_BUTTON_LMASK : 0) | (clicked[1] ? SDL_BUTTON_RMASK : 0);
}
static int move(SDL_Event *out, int force) {
    if (!bounds()) return 0;
    int dx = 0, dy = 0;
    Uint32 now = SDL_GetTicks();
    if (!positioned) {
        x = w/2; y = h/2; positioned = 1;
        fprintf(stderr,"[KRPad] cursor initialized at %d,%d (%dx%d)\n",x,y,w,h);
    } else {
        if (!force && (Uint32)(now-last_move) < 16) return 0;
        dx = (held[3]-held[2])*5; dy = (held[1]-held[0])*5;
        if (!dx && !dy) return 0;
    }
    int ox = x, oy = y;
    x += dx; y += dy;
    if (x < 0) x = 0;
    if (y < 0) y = 0;
    if (x >= w) x = w-1;
    if (y >= h) y = h-1;
    last_move = now;
    memset(out,0,sizeof *out);
    out->motion.type = SDL_MOUSEMOTION; out->motion.timestamp = now;
    out->motion.windowID = win_id;
    out->motion.state = mask();
    out->motion.x = x; out->motion.y = y;
    out->motion.xrel = x-ox; out->motion.yrel = y-oy;
    return 1;
}
static int translate(SDL_Event *e) {
    if (e->type == SDL_WINDOWEVENT) {
        win_id = e->window.windowID;
        if (e->window.event == SDL_WINDOWEVENT_FOCUS_LOST) memset(held,0,sizeof held);
    }
    if (e->type == SDL_MOUSEMOTION && positioned) {
        x = e->motion.x; y = e->motion.y;
    }
    if (e->type != SDL_KEYDOWN && e->type != SDL_KEYUP) return 1;
    int down = e->type == SDL_KEYDOWN;
    if (e->key.windowID) win_id = e->key.windowID;
    for (int i=0;i<4;i++) {
        if (e->key.keysym.sym == directions[i]) {
            int initial = down && !held[i];
            if (initial && key_logs++ < 12) fprintf(stderr,"[KRPad] direction %d\n",i);
            held[i] = down;
            return initial ? move(e,1) : 0;
        }
    }
    for (int i=0;i<2;i++) {
        if (e->key.keysym.sym == buttons[i]) {
            if (clicked[i] == down || !bounds()) return 0;
            clicked[i] = down;
            if (down && key_logs++ < 12) fprintf(stderr,"[KRPad] click %d\n",i);
            if (!positioned) { x=w/2; y=h/2; positioned=1; }
            memset(e,0,sizeof *e);
            e->button.type = down ? SDL_MOUSEBUTTONDOWN : SDL_MOUSEBUTTONUP;
            e->button.timestamp = SDL_GetTicks();
            e->button.windowID = win_id;
            e->button.button = i == 0 ? SDL_BUTTON_LEFT : SDL_BUTTON_RIGHT;
            e->button.state = down ? SDL_PRESSED : SDL_RELEASED;
            e->button.clicks = 1;
            e->button.x = x; e->button.y = y;
            return 1;
        }
    }
    return 1;
}
int SDL_PollEvent(SDL_Event *e) {
    resolve();
    if (!real_poll) return 0;
    if (busy || !e) return real_poll(e);
    busy=1;
    int result=0;
    while (real_poll(e)) { if (translate(e)) { result=1; break; } }
    if (!result) result=move(e,0);
    busy=0; return result;
}
int SDL_WaitEventTimeout(SDL_Event *e,int timeout) {
    resolve();
    if (!real_wait) return 0;
    if (busy || !e) return real_wait(e,timeout);
    if (SDL_PollEvent(e)) return 1;
    if (timeout == 0) return 0;
    Uint32 start=SDL_GetTicks();
    for (;;) {
        int slice=16;
        if (timeout>=0) {
            int remaining=timeout-(int)(SDL_GetTicks()-start);
            if (remaining<=0) return 0;
            if (slice>remaining) slice=remaining;
        }
        busy=1;
        int got=real_wait(e,slice);
        busy=0;
        if (got && translate(e)) return 1;
        if (SDL_PollEvent(e)) return 1;
    }
}
int SDL_WaitEvent(SDL_Event *e) { return SDL_WaitEventTimeout(e,-1); }
