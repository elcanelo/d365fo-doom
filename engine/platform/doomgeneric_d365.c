// doomgeneric platform layer for the D365 F&O extensible control.
// No SDL: SDL listens to keyboard events on the whole page and would swallow F&O shortcuts.
// Frames are handed to JS (Module.onFrame) and keys are pushed in by JS (d365_push_key) only while the game has focus.
// The DG_* functions implement the porting interface described in engine/doomgeneric/README.md.
//
// SPDX-License-Identifier: GPL-2.0-or-later

#include "doomgeneric.h"

#include <emscripten.h>
#include <stdint.h>

// Ring buffer of key events: bit 8 = pressed, bits 0-7 = doomgeneric key code (doomkeys.h).
// One slot always stays empty to tell a full queue from an empty one.
#define KEYQUEUE_SIZE 64

static unsigned short keyQueue[KEYQUEUE_SIZE];
static unsigned int keyWrite = 0;
static unsigned int keyRead = 0;
static int paused = 0;

// Hands JS a live view of the frame buffer (0x00RRGGBB per pixel); valid only for the duration of the call.
EM_JS(void, js_draw_frame, (uint32_t * pixels, int width, int height), {
    if (Module.onFrame) {
        var start = pixels >>> 2;
        Module.onFrame(HEAPU32.subarray(start, start + width * height), width, height);
    }
});

// Passes the window title to the optional Module.onTitle callback; the FOOM player does not set one.
EM_JS(void, js_set_title, (const char *title), {
    if (Module.onTitle) {
        Module.onTitle(UTF8ToString(title));
    }
});

// Nothing to set up: the JS player owns the canvas and the input events.
void DG_Init()
{
}

// Called by the engine when DG_ScreenBuffer holds a finished frame.
void DG_DrawFrame()
{
    js_draw_frame(DG_ScreenBuffer, DOOMGENERIC_RESX, DOOMGENERIC_RESY);
}

// The browser cannot block; the engine's wait loops are bounded to one tic, so returning immediately is safe.
void DG_SleepMs(uint32_t ms)
{
}

// Milliseconds since the page's time origin; the engine only uses differences.
uint32_t DG_GetTicksMs()
{
    return (uint32_t)emscripten_get_now();
}

// Takes the next key event from the queue. Returns 0 when the queue is empty.
int DG_GetKey(int *pressed, unsigned char *doomKey)
{
    if (keyRead == keyWrite)
    {
        return 0;
    }

    unsigned short keyData = keyQueue[keyRead];
    keyRead = (keyRead + 1) % KEYQUEUE_SIZE;

    *pressed = keyData >> 8;
    *doomKey = keyData & 0xFF;
    return 1;
}

void DG_SetWindowTitle(const char *title)
{
    js_set_title(title);
}

// Exported to JS: queues a key event. pressed is nonzero for key down, 0 for key up.
EMSCRIPTEN_KEEPALIVE void d365_push_key(int pressed, int doomKey)
{
    unsigned int next = (keyWrite + 1) % KEYQUEUE_SIZE;

    if (next == keyRead)
    {
        return; // queue full, drop the key
    }

    keyQueue[keyWrite] = (unsigned short)(((pressed ? 1 : 0) << 8) | (doomKey & 0xFF));
    keyWrite = next;
}

// Exported to JS: pauses (nonzero) or resumes (0) the game loop. The FOOM player does not call it yet.
EMSCRIPTEN_KEEPALIVE void d365_pause(int pause)
{
    if (pause && !paused)
    {
        emscripten_pause_main_loop();
    }
    else if (!pause && paused)
    {
        emscripten_resume_main_loop();
    }
    paused = pause;
}

// Exported to JS: stops the game loop for good. Called when the player is destroyed.
EMSCRIPTEN_KEEPALIVE void d365_quit()
{
    emscripten_cancel_main_loop();
}

int main(int argc, char **argv)
{
    doomgeneric_Create(argc, argv);

    // 0 = run at the browser's requestAnimationFrame rate; 1 = do not return, so main's state stays alive.
    emscripten_set_main_loop(doomgeneric_Tick, 0, 1);

    return 0;
}
