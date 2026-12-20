#include <SDL2/SDL.h>
#include <assert.h>
#include <stdio.h>
#include <string.h>
static void key(SDL_Keycode k,int down,Uint32 id) {
    SDL_Event e; memset(&e,0,sizeof e); e.type=down?SDL_KEYDOWN:SDL_KEYUP;
    e.key.windowID=id;e.key.state=down?SDL_PRESSED:SDL_RELEASED;e.key.keysym.sym=k;
    assert(SDL_PushEvent(&e)==1);
}
static int next(SDL_Event *e,Uint32 type,SDL_Keycode k) {
    Uint32 s=SDL_GetTicks();
    while(SDL_GetTicks()-s<250) if(SDL_WaitEventTimeout(e,20) && e->type==type
        && (type!=SDL_KEYDOWN || e->key.keysym.sym==k)) return 1;
    return 0;
}
int main(void) {
    assert(SDL_Init(SDL_INIT_VIDEO|SDL_INIT_TIMER)==0);
    SDL_Window *w=SDL_CreateWindow("test",0,0,640,480,0);assert(w);
    SDL_Renderer *r=SDL_CreateRenderer(w,-1,SDL_RENDERER_SOFTWARE);assert(r);
    assert(SDL_RenderSetLogicalSize(r,640,480)==0);
    Uint32 id=SDL_GetWindowID(w); SDL_Event e;
    assert(next(&e,SDL_MOUSEMOTION,0));
    key(SDLK_LCTRL,1,id);key(SDLK_LSHIFT,1,id);
    assert(next(&e,SDL_KEYDOWN,SDLK_F7));
    key(SDLK_LCTRL,0,id);key(SDLK_LSHIFT,0,id);
    SDL_SetWindowData(w,"kr.cheat.menu",w);
    key(SDLK_F2,1,id); assert(next(&e,SDL_KEYDOWN,SDLK_DOWN)); key(SDLK_F2,0,id);
    key(SDLK_F5,1,id); assert(next(&e,SDL_KEYDOWN,SDLK_RETURN)); key(SDLK_F5,0,id);
    key(SDLK_F6,1,id); assert(next(&e,SDL_KEYDOWN,SDLK_ESCAPE)); key(SDLK_F6,0,id);
    SDL_SetWindowData(w,"kr.cheat.menu",NULL);
    key(SDLK_LSHIFT,1,id);key(SDLK_RETURN,1,id);key(SDLK_RETURN,0,id);key(SDLK_LSHIFT,0,id);
    key(SDLK_F5,1,id);key(SDLK_F5,0,id);
    assert(next(&e,SDL_TEXTINPUT,0));assert(!strcmp(e.text.text,"1"));
    key(SDLK_F4,1,id);key(SDLK_F4,0,id);key(SDLK_F5,1,id);key(SDLK_F5,0,id);
    assert(next(&e,SDL_TEXTINPUT,0));assert(!strcmp(e.text.text,"2"));
    key(SDLK_F6,1,id);key(SDLK_F6,0,id);assert(next(&e,SDL_KEYDOWN,SDLK_BACKSPACE));
    key(SDLK_RETURN,1,id);key(SDLK_RETURN,0,id);assert(next(&e,SDL_KEYDOWN,SDLK_RETURN));
    key(SDLK_F5,1,id);assert(next(&e,SDL_MOUSEBUTTONDOWN,0));key(SDLK_F5,0,id);assert(next(&e,SDL_MOUSEBUTTONUP,0));
    SDL_DestroyRenderer(r);SDL_DestroyWindow(w);SDL_Quit();
    puts("v1.2 tests: cheat chord, menu navigation, virtual keyboard input, delete, submit, cursor restored");
}
