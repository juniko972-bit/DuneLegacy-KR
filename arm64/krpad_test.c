#include <SDL2/SDL.h>
#include <stdio.h>
#include <assert.h>
#include <string.h>
static void key(SDL_Keycode k, int pressed, Uint32 wid) {
    SDL_Event e; memset(&e,0,sizeof e);
    e.type=pressed ? SDL_KEYDOWN : SDL_KEYUP;
    e.key.windowID=wid; e.key.state=pressed ? SDL_PRESSED : SDL_RELEASED;
    e.key.keysym.sym=k; assert(SDL_PushEvent(&e)==1);
}
static int wait_type(Uint32 type, SDL_Event *e) {
    Uint32 t=SDL_GetTicks();
    while (SDL_GetTicks()-t<200) {
        if (SDL_WaitEventTimeout(e,20) && e->type==type) return 1;
    }
    return 0;
}
int main(void) {
    assert(SDL_Init(SDL_INIT_VIDEO|SDL_INIT_TIMER)==0);
    SDL_Window *win=SDL_CreateWindow("input test",0,0,640,480,0);
    assert(win);
    SDL_Renderer *r=SDL_CreateRenderer(win,-1,SDL_RENDERER_SOFTWARE);
    assert(r);
    assert(SDL_GetWindowFlags(win) & SDL_WINDOW_MOUSE_FOCUS);
    assert(SDL_RenderSetLogicalSize(r,640,480)==0);
    SDL_Event e;
    assert(wait_type(SDL_MOUSEMOTION,&e));
    assert(e.motion.x==320 && e.motion.y==240);
    key(SDLK_F4,1,SDL_GetWindowID(win));
    assert(wait_type(SDL_MOUSEMOTION,&e)); assert(e.motion.x>320);
    int px=e.motion.x;
    assert(wait_type(SDL_MOUSEMOTION,&e)); assert(e.motion.x>px);
    key(SDLK_F4,0,SDL_GetWindowID(win));
    key(SDLK_F5,1,SDL_GetWindowID(win));
    assert(wait_type(SDL_MOUSEBUTTONDOWN,&e)); assert(e.button.button==SDL_BUTTON_LEFT);
    key(SDLK_F5,0,SDL_GetWindowID(win));
    assert(wait_type(SDL_MOUSEBUTTONUP,&e)); assert(e.button.button==SDL_BUTTON_LEFT);
    key(SDLK_F6,1,SDL_GetWindowID(win));
    assert(wait_type(SDL_MOUSEBUTTONDOWN,&e)); assert(e.button.button==SDL_BUTTON_RIGHT);
    key(SDLK_F6,0,SDL_GetWindowID(win));
    assert(wait_type(SDL_MOUSEBUTTONUP,&e)); assert(e.button.button==SDL_BUTTON_RIGHT);
    key(SDLK_RETURN,1,SDL_GetWindowID(win));
    assert(wait_type(SDL_KEYDOWN,&e)); assert(e.key.keysym.sym==SDLK_RETURN);
    SDL_DestroyRenderer(r); SDL_DestroyWindow(win); SDL_Quit();
    puts("KRPad tests passed: virtual mouse focus, centered cursor, hold/repeat, both mouse buttons, enter passthrough");
}
