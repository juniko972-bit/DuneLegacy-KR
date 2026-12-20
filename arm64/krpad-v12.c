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
    fprintf(stderr,"[KRPad] v1.2 loaded (virtual cursor + keyboard)\n");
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
/* SDL2 handheld virtual keyboard. The game receives ordinary SDL text/key events. */
typedef struct _TTF_Font TTF_Font;
static TTF_Font *osk_font;
static TTF_Font *(*font_open)(const char*,int);
static void (*font_close)(TTF_Font*);
static SDL_Surface *(*font_render)(TTF_Font*,const char*,SDL_Color);
static int osk, osk_shift, osk_sel, ctrl_down, shift_down, combo_latch, consume_enter_up;
static SDL_Keycode cheat_menu_key_up;
static SDL_Renderer *osk_renderer;
static SDL_Texture *osk_tex[2][40], *osk_title, *osk_help;
static const char *const osk_labels[2][40] = {
    {"1","2","3","4","5","6","7","8","9","0",
     "q","w","e","r","t","y","u","i","o","p",
     "a","s","d","f","g","h","j","k","l","-",
     "z","x","c","v","b","n","m","SHIFT","SPACE","DEL"},
    {"!","@","#","$","%","^","&","*","(",")",
     "Q","W","E","R","T","Y","U","I","O","P",
     "A","S","D","F","G","H","J","K","L","_",
     "Z","X","C","V","B","N","M","SHIFT","SPACE","DEL"}
};
static void osk_free(void) {
    for(int i=0;i<2;i++) for(int j=0;j<40;j++) {
        if(osk_tex[i][j]) SDL_DestroyTexture(osk_tex[i][j]);
        osk_tex[i][j]=NULL;
    }
    if(osk_title) SDL_DestroyTexture(osk_title);
    if(osk_help) SDL_DestroyTexture(osk_help);
    osk_title=osk_help=NULL;
    if(osk_font && font_close) font_close(osk_font);
    osk_font=NULL; osk_renderer=NULL;
}
static SDL_Texture *osk_text(SDL_Renderer *r,const char *s) {
    SDL_Color c={255,237,193,255};
    SDL_Surface *surface=font_render(osk_font,s,c);
    if(!surface) return NULL;
    SDL_Texture *t=SDL_CreateTextureFromSurface(r,surface);
    SDL_FreeSurface(surface);
    return t;
}
static void osk_draw_text(SDL_Renderer *r,SDL_Texture *t,SDL_Rect rect) {
    int tw,th;
    if(!t || SDL_QueryTexture(t,NULL,NULL,&tw,&th)!=0) return;
    if(tw>rect.w) { th=th*rect.w/tw; tw=rect.w; }
    if(th>rect.h) { tw=tw*rect.h/th; th=rect.h; }
    SDL_Rect dst={rect.x+(rect.w-tw)/2,rect.y+(rect.h-th)/2,tw,th};
    SDL_RenderCopy(r,t,NULL,&dst);
}
void SDL_RenderPresent(SDL_Renderer *r) {
    static void (*real_present)(SDL_Renderer*);
    if(!real_present) real_present=dlsym(RTLD_NEXT,"SDL_RenderPresent");
    if(osk && r && !SDL_GetRenderTarget(r)) {
        if(osk_renderer!=r) {
            osk_free();
            font_open=dlsym(RTLD_DEFAULT,"TTF_OpenFont");
            font_close=dlsym(RTLD_DEFAULT,"TTF_CloseFont");
            font_render=dlsym(RTLD_DEFAULT,"TTF_RenderUTF8_Blended");
            if(font_open && font_close && font_render) osk_font=font_open("DesertKR.otf",16);
            if(osk_font) {
                osk_renderer=r;
                osk_title=osk_text(r,"가상 키보드 / Keyboard");
                osk_help=osk_text(r,"A: 입력   B: 지우기   START: 완료   SELECT: 닫기");
                for(int i=0;i<2;i++) for(int j=0;j<40;j++) osk_tex[i][j]=osk_text(r,osk_labels[i][j]);
            } else { osk=0; fprintf(stderr,"[KRPad] virtual keyboard font unavailable\n"); }
        }
        if(osk_renderer==r) {
            int ww=0,hh=0;
            SDL_RenderGetLogicalSize(r,&ww,&hh);
            if(!ww || !hh) SDL_GetRendererOutputSize(r,&ww,&hh);
            Uint8 rr,gg,bb,aa; SDL_BlendMode blend;
            SDL_GetRenderDrawColor(r,&rr,&gg,&bb,&aa); SDL_GetRenderDrawBlendMode(r,&blend);
            SDL_SetRenderDrawBlendMode(r,SDL_BLENDMODE_NONE);
            int panelw=ww-20; if(panelw>620) panelw=620;
            int cellw=(panelw-12)/10, cellh=34;
            if(hh<300) cellh=24;
            int px=(ww-panelw)/2, py=hh-(4*cellh+74);
            SDL_Rect panel={px,py,panelw,4*cellh+64};
            SDL_SetRenderDrawColor(r,27,23,19,255); SDL_RenderFillRect(r,&panel);
            SDL_Rect title={px,py+2,panelw,24}; osk_draw_text(r,osk_title,title);
            for(int i=0;i<40;i++) {
                SDL_Rect cell={px+6+(i%10)*cellw,py+29+(i/10)*cellh,cellw-2,cellh-2};
                if(i==osk_sel) SDL_SetRenderDrawColor(r,153,99,32,255);
                else SDL_SetRenderDrawColor(r,70,54,38,255);
                SDL_RenderFillRect(r,&cell);
                osk_draw_text(r,osk_tex[osk_shift][i],cell);
            }
            SDL_Rect help={px+2,py+31+4*cellh,panelw-4,26}; osk_draw_text(r,osk_help,help);
            SDL_SetRenderDrawBlendMode(r,blend); SDL_SetRenderDrawColor(r,rr,gg,bb,aa);
        }
    }
    if(real_present) real_present(r);
}
void SDL_DestroyRenderer(SDL_Renderer *r) {
    static void (*real_destroy)(SDL_Renderer*);
    if(!real_destroy) real_destroy=dlsym(RTLD_NEXT,"SDL_DestroyRenderer");
    if(r==osk_renderer) osk_free();
    if(real_destroy) real_destroy(r);
}
static int osk_key(SDL_Event *e,SDL_Keycode key) {
    e->key.keysym.sym=key; e->key.keysym.scancode=SDL_GetScancodeFromKey(key);
    e->key.keysym.mod=KMOD_NONE; e->key.repeat=0; return 1;
}
static int osk_text_event(SDL_Event *e,const char *s) {
    Uint32 id=e->key.windowID;
    memset(e,0,sizeof *e); e->text.type=SDL_TEXTINPUT; e->text.windowID=id;
    e->text.timestamp=SDL_GetTicks(); SDL_strlcpy(e->text.text,s,sizeof e->text.text);
    return 1;
}
static int osk_handle(SDL_Event *e) {
    if(e->type==SDL_MOUSEBUTTONDOWN || e->type==SDL_MOUSEBUTTONUP || e->type==SDL_MOUSEMOTION || e->type==SDL_MOUSEWHEEL)
        return osk ? 0 : -1;
    if(e->type!=SDL_KEYDOWN && e->type!=SDL_KEYUP) return -1;
    SDL_Keycode k=e->key.keysym.sym;
    int down=e->type==SDL_KEYDOWN;
    if(k==SDLK_LCTRL) ctrl_down=down;
    if(k==SDLK_LSHIFT) shift_down=down;
    if(!ctrl_down || !shift_down) combo_latch=0;
    if(!osk && down && ctrl_down && shift_down && !combo_latch && (k==SDLK_LCTRL || k==SDLK_LSHIFT)) {
        combo_latch=1;
        memset(held,0,sizeof held);
        return osk_key(e,SDLK_F7);
    }
    if(k==SDLK_RETURN && !down && consume_enter_up) { consume_enter_up=0; return 0; }
    if(down && k==SDLK_RETURN && shift_down && !ctrl_down && !osk && !clicked[0] && !clicked[1]) {
        if(e->key.repeat) return 0;
        osk=1; osk_sel=0; osk_shift=0; consume_enter_up=1;
        memset(held,0,sizeof held);
        return 0;
    }
    if(!osk) {
        if(!down && k==cheat_menu_key_up) { cheat_menu_key_up=SDLK_UNKNOWN; return 0; }
        SDL_Window *win = SDL_GetWindowFromID(e->key.windowID ? e->key.windowID : win_id);
        if(win && SDL_GetWindowData(win,"kr.cheat.menu")) {
            if(k==SDLK_F1 || k==SDLK_F2 || k==SDLK_F3 || k==SDLK_F4) {
                const SDL_Keycode keys[]={SDLK_UP,SDLK_DOWN,SDLK_LEFT,SDLK_RIGHT};
                return osk_key(e,keys[k-SDLK_F1]);
            }
            if(k==SDLK_F5 || k==SDLK_F6) {
                if(!down || e->key.repeat) return 0;
                cheat_menu_key_up=k;
                return osk_key(e,k==SDLK_F5 ? SDLK_RETURN : SDLK_ESCAPE);
            }
        }
        return -1;
    }
    if(!down) return 0;
    if(k==SDLK_F1 || k==SDLK_UP) osk_sel=(osk_sel+30)%40;
    else if(k==SDLK_F2 || k==SDLK_DOWN) osk_sel=(osk_sel+10)%40;
    else if(k==SDLK_F3 || k==SDLK_LEFT) osk_sel=(osk_sel/10)*10+(osk_sel+9)%10;
    else if(k==SDLK_F4 || k==SDLK_RIGHT) osk_sel=(osk_sel/10)*10+(osk_sel+1)%10;
    else if(k==SDLK_ESCAPE) { osk=0; return 0; }
    else if(k==SDLK_RETURN && !e->key.repeat && !consume_enter_up) { osk=0; consume_enter_up=1; return osk_key(e,SDLK_RETURN); }
    else if(k==SDLK_F6) return osk_key(e,SDLK_BACKSPACE);
    else if(k==SDLK_F5 && !e->key.repeat) {
        if(osk_sel==37) osk_shift=!osk_shift;
        else if(osk_sel==38) return osk_text_event(e," ");
        else if(osk_sel==39) return osk_key(e,SDLK_BACKSPACE);
        else return osk_text_event(e,osk_labels[osk_shift][osk_sel]);
    }
    return 0;
}

static int translate(SDL_Event *e) {
    const int intercepted = osk_handle(e);
    if (intercepted >= 0) return intercepted;
    if (e->type == SDL_WINDOWEVENT) {
        win_id = e->window.windowID;
        if (e->window.event == SDL_WINDOWEVENT_FOCUS_LOST) { memset(held,0,sizeof held); ctrl_down=shift_down=combo_latch=0; osk=0; }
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
    if (!result && !osk) result=move(e,0);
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
