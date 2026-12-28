/*
 * OXI ONE MPC: turns the OXI ONE (MK1) into a control surface for a standalone
 * Akai MPC (MPC OS 3.11), together with the controller script oxiOneMpc.lua.
 *
 * It never touches storage.h: the official firmware's projects stay as they are.
 */
#include "app.h"
#include "controls.h"
#include "debug.h"
#include "display.h"
#include "leds.h"
#include "midi.h"
#include "system.h"

int main(void)
{
    system_init();
    display_init();
    leds_init();
    controls_init();
    midi_init();
    debug_init();   /* after 3 crashes at start-up: back to the bootloader by itself */
    app_init();
    for (;;) {
        app_tick();
        /*
         * Sleep until the next interrupt, at most 1 ms (SysTick): the processor
         * draws less, which matters on a USB port that barely feeds the OXI ONE.
         */
        __asm volatile("wfi");
    }
}
