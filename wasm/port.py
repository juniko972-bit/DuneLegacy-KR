from pathlib import Path
import os,re
R=Path(os.environ['WASM_ROOT'])
p=Path('CMakeLists.txt')
s=p.read_text().replace('include(cmake/vcpkg-configuration.cmake)', '').replace('set(CMAKE_INTERPROCEDURAL_OPTIMIZATION ON)', 'set(CMAKE_INTERPROCEDURAL_OPTIMIZATION OFF)').replace('add_subdirectory(tests)', '# test targets omitted for browser build')
p.write_text(s)
p=Path('src/CMakeLists.txt')
s=p.read_text()
a=s.index('find_package(SDL2 CONFIG REQUIRED)')
b=s.index('set(LIBS',a)
s=s[:a]+f'''
add_library(wasm_fmt INTERFACE)
target_include_directories(wasm_fmt INTERFACE "{R}/dependencies/fmt/include")
target_compile_definitions(wasm_fmt INTERFACE FMT_HEADER_ONLY)
add_library(wasm_gsl INTERFACE)
target_include_directories(wasm_gsl INTERFACE "{R}/dependencies/gsl/include")
add_library(lodepng STATIC "{R}/dependencies/lodepng/lodepng.cpp")
target_include_directories(lodepng PUBLIC "{R}/dependencies/lodepng")
set(SOXR_INCLUDE_DIR "{R}/wasm-deps/include")
set(SOXR_LIBRARY_DIR "{R}/wasm-deps/lib/libsoxr.a")
'''+s[b:]
for x in ['SDL2::SDL2','SDL2::SDL2_mixer','SDL2::SDL2_ttf']:
 s=re.sub(r'(?m)^\s*'+re.escape(x)+r'\s*\n','\n',s)
s=s.replace('fmt::fmt','wasm_fmt').replace('Microsoft.GSL::GSL','wasm_gsl').replace('if(UNIX)','if(UNIX AND NOT EMSCRIPTEN)').replace('dune SDL2::SDL2main','dune')
s=s.replace('add_executable(dunelegacy ${EXE_SOURCES} ${EXE_HEADERS})','add_executable(dunelegacy ${EXE_SOURCES} ${EXE_HEADERS})\nset_target_properties(dunelegacy PROPERTIES SUFFIX ".js")\ntarget_compile_definitions(dune PUBLIC DUNELEGACY_DATADIR=\\"/game\\")')
p.write_text(s)
p=Path('include/globals.h')
p.write_text('#include <vector>\n'+p.read_text())
p=Path('src/stdafx.h')
p.write_text('#ifdef __cplusplus\n#include <algorithm>\n#include <array>\n#include <limits>\n#include <vector>\n#include <memory>\n#include <string>\n#include <cstring>\n#include <cstdint>\n#include <utility>\n#include <cmath>\n#include <functional>\n#include <unordered_map>\n#include <map>\n#include <set>\n#include <type_traits>\n#include <locale>\n#include <codecvt>\n#endif\n'+p.read_text())
p=Path('src/main.cpp')
s=p.read_text().replace('#    define HAS_ASYNC','#    if !defined(__EMSCRIPTEN__)\n#        define HAS_ASYNC\n#    endif')
s=s.replace('SDL_CreateRenderer(window, -1, SDL_RENDERER_ACCELERATED | SDL_RENDERER_TARGETTEXTURE);','SDL_CreateRenderer(window, -1, SDL_RENDERER_ACCELERATED | SDL_RENDERER_TARGETTEXTURE);\n    if (!renderer) renderer = SDL_CreateRenderer(window, -1, SDL_RENDERER_SOFTWARE | SDL_RENDERER_TARGETTEXTURE);',1)
# Avoid native window resizing and filesystem paths on browser
s=s.replace('DuneHeapDebug heap_debug;','DuneHeapDebug heap_debug;\n    setenv("XDG_CONFIG_HOME", "/persistent", 1);')
p.write_text(s)
p=Path('src/misc/dune_wait_event.cpp')
s=p.read_text().replace('#include <SDL2/SDL.h>','#include <SDL2/SDL.h>\n#include <emscripten.h>')
s=s.replace('return SDL_WaitEventTimeout(event, timeout);','if (SDL_PollEvent(event)) return true;\n    emscripten_sleep(timeout > 8 ? 8 : timeout);\n    return SDL_PollEvent(event) != 0;')
p.write_text(s)
# Yield at render boundaries even with frame limiting disabled.
count=0
for p in Path('src').rglob('*.cpp'):
 s=p.read_text(errors='strict')
 if re.search(r'\b(?:SDL_RenderPresent|Dune_RenderPresent)\([^)]+\);',s):
  s='#include <emscripten.h>\n'+s
  s,n=re.subn(r'(\b(?:SDL_RenderPresent|Dune_RenderPresent)\([^)]+\);)',r'\1 emscripten_sleep(1);',s)
  p.write_text(s);count+=n
print('Browser render yield sites',count)
assert count
# X11-specific screen/window workarounds are not applicable in a browser.
for p in Path('src').rglob('*.cpp'):
 s=p.read_text()
 if '#include <X11/' in s or 'include <X11/' in s:
  print('X11 source:',p)
  # Existing conditionals are typically Linux-only; exclude Emscripten.
  s=re.sub(r'(?m)^(\s*#\s*(?:if|elif)\s+.*?)(?=\n)',lambda m:m[0]+' && !defined(__EMSCRIPTEN__)' if '__linux__' in m[0] and '__EMSCRIPTEN__' not in m[0] else m[0],s)
  p.write_text(s)
p=Path('src/Menu/MainMenu.cpp')
s=p.read_text().replace('    MultiPlayerMenu multiPlayerMenu;\n    multiPlayerMenu.showMenu();','    // Browser test: raw UDP connections are deliberately disabled.')
p.write_text(s)

# ENet's CMake size test does not detect Emscripten socklen_t.
p=Path('external/enet/enet/unix.c')
s=p.read_text().replace('typedef int socklen_t;', '#if !defined(__EMSCRIPTEN__)\ntypedef int socklen_t;\n#endif')
p.write_text(s)

# On wasm32 va_list is a pointer type. Overloading a variadic entry with
# readdata(int, va_list) makes the single SDL_RWops* overload bind to va_list.
# Give the va_list implementation a different name so it receives a real list.
p=Path('include/FileClasses/Wsafile.h')
s=p.read_text()
assert 'void readdata(int numFiles, va_list args);' in s
p.write_text(s.replace('void readdata(int numFiles, va_list args);','void readdataVA(int numFiles, va_list args);'))
p=Path('src/FileClasses/Wsafile.cpp')
s=p.read_text()
assert s.count('readdata(num, args);') == 1 and s.count('readdata(numFiles, args);') == 1
assert s.count('void Wsafile::readdata(int numFiles, va_list args)') == 1
s=s.replace('readdata(num, args);','readdataVA(num, args);').replace('readdata(numFiles, args);','readdataVA(numFiles, args);').replace('void Wsafile::readdata(int numFiles, va_list args)','void Wsafile::readdataVA(int numFiles, va_list args)')
p.write_text(s)
print('Fixed WSA va_list overload collision')

# The native desktop-resolution clamp is wrong for phones: SDL's Emscripten
# desktop mode is in CSS pixels (e.g. 375x812), not framebuffer pixels.
# Also SDL_WINDOW_RESIZABLE makes the SDL backend resize the real canvas
# backing store to its CSS dimensions. Keep the full logical 640x480 frame
# independent of browser orientation, safe areas and immersive layout.
p=Path('src/main.cpp')
s=p.read_text()
start=s.index('void setVideoMode(int displayIndex) {')
end=s.index('    sdl2::log_info("Creating %dx%d', start)
assert 'SDL_GetDesktopDisplayMode' in s[start:end]
assert 'SDL_WINDOW_RESIZABLE' in s[start:end]
s=s[:start]+'''void setVideoMode(int displayIndex) {
    const int videoFlags = 0;
    settings.video.fullscreen = false;
    settings.video.physicalWidth = settings.video.width = 640;
    settings.video.physicalHeight = settings.video.height = 480;
    sdl2::log_info("Browser framebuffer locked to 640x480 (CSS display independent)");
'''+s[end:]
# Browser fullscreen is controlled by the launcher, never by SDL.
assert '    pendingFullscreen = !pendingFullscreen;' in s
s=s.replace('    pendingFullscreen = !pendingFullscreen;', '    pendingFullscreen = false; // Browser launcher owns fullscreen.')
# First-run auto-selection must not override the browser resolution.
assert 'if (bFirstGamestart && bFirstInit) {' in s
s=s.replace('if (bFirstGamestart && bFirstInit) {', 'if (false && bFirstGamestart && bFirstInit) {')
p.write_text(s)
print('Fixed browser framebuffer and logical window geometry')

# Browser map zoom commands use the existing native zoom levels and preserve
# the map center. No change to the SDL canvas size, menus or sidebar.
p=Path('src/Game.cpp')
s=p.read_text()
anchor='        case SDLK_F10: {'
assert s.count(anchor)==1 and 'case SDLK_F8:' not in s and 'case SDLK_F9:' not in s
s=s.replace(anchor,'''        case SDLK_F8:
        case SDLK_F9: {
            const int delta = keyboardEvent.keysym.sym == SDLK_F9 ? 1 : -1;
            const int nextZoom = std::clamp(currentZoomlevel + delta, 0, 2);
            if (nextZoom != currentZoomlevel) {
                const auto oldCenterCoord = screenborder->getCurrentCenter();
                currentZoomlevel = nextZoom;
                screenborder->adjustScreenBorderToMapsize(map->getSizeX(), map->getSizeY());
                screenborder->setNewScreenCenter(oldCenterCoord);
            }
        } break;

'''+anchor,1)
p.write_text(s)
print('Added browser map zoom out/in commands (F8/F9)')

# v0.1.8: keep the browser cheat panel open and run commands in the regular
# simulation cycle, preserving command history, replay and save semantics.
p=Path('src/Game.cpp')
s=p.read_text()
def replace_once(old,new):
    global s
    assert s.count(old)==1, (old[:100],s.count(old))
    s=s.replace(old,new,1)

start=s.index('bool Game::handleKrPadCheatMenu(SDL_Event& event)')
end=s.index('void Game::doInput(',start)
menu=s[start:end]
assert menu.count('pauseGame();')==1 and menu.count('resumeGame();')==1
menu=menu.replace('        pauseGame();','        krWebPan = false; // Keep the simulation running so cheats execute immediately.')
menu=menu.replace('        resumeGame();','')
menu=menu.replace('if (keydown && (key==SDLK_F7 || key==SDLK_ESCAPE)) { close(); return true; }','if (keydown && key==SDLK_ESCAPE) { close(); return true; }')
menu=menu.replace('event.type==SDL_MOUSEMOTION || event.type==SDL_MOUSEBUTTONDOWN','event.type==SDL_MOUSEMOTION || event.type==SDL_MOUSEBUTTONDOWN || event.type==SDL_MOUSEBUTTONUP')
menu=menu.replace('''        if (event.type==SDL_MOUSEBUTTONDOWN && event.button.button==SDL_BUTTON_RIGHT) {
            close(); return true;
        }
''','')
menu=menu.replace('} else if (event.type==SDL_MOUSEBUTTONDOWN) return true;','} else if (event.type!=SDL_MOUSEMOTION) return true;')
menu=menu.replace('event.type==SDL_MOUSEBUTTONDOWN && event.button.button==SDL_BUTTON_LEFT','event.type==SDL_MOUSEBUTTONUP && event.button.button==SDL_BUTTON_LEFT')
menu=menu.replace('            close(); return true;\n        }\n        if ((action==KrAction::Win','            return true;\n        }\n        if ((action==KrAction::Win')
menu=menu.replace('        close();\n        if (krOfflineSession()','        krPadCheatConfirm = -1;\n        if (krOfflineSession()')
assert menu.count('close();')==3, menu # quit, escape, explicit close row
s=s[:start]+menu+s[end:]
replace_once('{"게임 계속", KrAction::None, 0}', '{"닫기", KrAction::None, 0}')
replace_once('label("치트 메뉴", panel.y+5, 18);','label("치트 메뉴 (게임 진행 중)", panel.y+5, 18);')
replace_once('label("A: 선택    B: 닫기    십자키: 이동", panel.y+panel.h-20, 12);','label("선택: 클릭 / Enter    닫기: ESC", panel.y+panel.h-20, 12);')

# Share the existing three native zoom levels across buttons and wheel.
replace_once('''            const int nextZoom = std::clamp(currentZoomlevel + delta, 0, 2);
            if (nextZoom != currentZoomlevel) {
                const auto oldCenterCoord = screenborder->getCurrentCenter();
                currentZoomlevel = nextZoom;
                screenborder->adjustScreenBorderToMapsize(map->getSizeX(), map->getSizeY());
                screenborder->setNewScreenCenter(oldCenterCoord);
            }''','''            changeKrWebZoom(delta);''')
replace_once('void Game::doInput(const GameContext& context, SDL_Event& event) {','''void Game::changeKrWebZoom(int delta) {
    const int nextZoom = std::clamp(currentZoomlevel + delta, 0, 2);
    if (nextZoom == currentZoomlevel) return;
    const auto oldCenterCoord = screenborder->getCurrentCenter();
    currentZoomlevel = nextZoom;
    screenborder->adjustScreenBorderToMapsize(map->getSizeX(), map->getSizeY());
    screenborder->setNewScreenCenter(oldCenterCoord);
    krWebPanRemainderX = krWebPanRemainderY = 0;
}

void Game::doInput(const GameContext& context, SDL_Event& event) {''')
replace_once('''    if (handleKrPadCheatMenu(event)) return;
    // check for a key press''','''    if (handleKrPadCheatMenu(event)) return;

    // Middle-button grab panning uses logical SDL coordinates, not CSS pixels.
    if (event.type == SDL_WINDOWEVENT && (event.window.event == SDL_WINDOWEVENT_FOCUS_LOST
            || event.window.event == SDL_WINDOWEVENT_LEAVE)) krWebPan = false;
    if (pInGameMenu || pInGameMentat || pWaitingForOtherPlayers || chatMode || finished) krWebPan = false;
    if (event.type == SDL_MOUSEBUTTONUP && event.button.button == SDL_BUTTON_MIDDLE) {
        krWebPan = false;
        return;
    }
    if (!pInGameMenu && !pInGameMentat && !pWaitingForOtherPlayers && !chatMode && !finished) {
        if (event.type == SDL_MOUSEBUTTONDOWN && event.button.button == SDL_BUTTON_MIDDLE) {
            const SDL_Point point{event.button.x, event.button.y};
            const auto& board = screenborder->getGameBoard();
            if (SDL_PointInRect(&point, &board)) {
                krWebPan = true;
                krWebPanX = point.x;
                krWebPanY = point.y;
                krWebPanRemainderX = krWebPanRemainderY = 0;
                selectionMode = false;
                scrollDownMode = scrollUpMode = scrollLeftMode = scrollRightMode = false;
            }
            return;
        }
        if (krWebPan && event.type == SDL_MOUSEMOTION) {
            if (!(event.motion.state & SDL_BUTTON_MMASK)) {
                krWebPan = false;
            } else {
                const int x = event.motion.x, y = event.motion.y;
                const int scale = currentZoomlevel + 1;
                krWebPanRemainderX += krWebPanX - x;
                krWebPanRemainderY += krWebPanY - y;
                const int dx = krWebPanRemainderX / scale, dy = krWebPanRemainderY / scale;
                krWebPanRemainderX %= scale;
                krWebPanRemainderY %= scale;
                krWebPanX = x;
                krWebPanY = y;
                drawnMouseX = std::clamp(x, 0, settings.video.width - 1);
                drawnMouseY = std::clamp(y, 0, settings.video.height - 1);
                if (dx || dy) {
                    auto center = screenborder->getCurrentCenter();
                    center.x += dx;
                    center.y += dy;
                    screenborder->setNewScreenCenter(center);
                }
                return;
            }
        }
        if (krWebPan && (event.type == SDL_MOUSEBUTTONDOWN || event.type == SDL_MOUSEBUTTONUP)) return;
    }
    // check for a key press''')
replace_once('''                if (event.wheel.y != 0) {
                    pInterface->handleMouseWheel(drawnMouseX, drawnMouseY, (event.wheel.y > 0));
                }''','''                if (event.wheel.y != 0) {
                    const SDL_Point point{drawnMouseX, drawnMouseY};
                    const auto& board = screenborder->getGameBoard();
                    if (SDL_PointInRect(&point, &board) && !chatMode && !finished && !krWebPan) {
                        changeKrWebZoom(event.wheel.y > 0 ? 1 : -1);
                    } else if (!krWebPan) {
                        pInterface->handleMouseWheel(drawnMouseX, drawnMouseY, (event.wheel.y > 0));
                    }
                }''')
replace_once('''    if ((pInGameMenu == nullptr) && (pInGameMentat == nullptr) && (pWaitingForOtherPlayers == nullptr)
        && (SDL_GetWindowFlags(window) & SDL_WINDOW_INPUT_FOCUS)) {''','''    if (!krWebPan && (pInGameMenu == nullptr) && (pInGameMentat == nullptr) && (pWaitingForOtherPlayers == nullptr)
        && (SDL_GetWindowFlags(window) & SDL_WINDOW_INPUT_FOCUS)) {''')
p.write_text(s)
p=Path('include/Game.h')
s=p.read_text()
replace_once('    bool krPadCheatMenu = false;','''    bool krPadCheatMenu = false;
    bool krWebPan = false;
    int krWebPanX = 0, krWebPanY = 0;
    int krWebPanRemainderX = 0, krWebPanRemainderY = 0;
    void changeKrWebZoom(int delta);''')
p.write_text(s)
print('Browser persistent cheat panel, map wheel zoom, middle-button panning')
