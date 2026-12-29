#ifndef APP_H
#define APP_H
#define APP_VERSION "1.2"
void app_init(void);
/* One pass of the main loop; never waits. */
void app_tick(void);
#endif
