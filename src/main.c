#include <stdio.h>
#include <string.h>

#include "ui_assets.h"

extern int browser_run(const char *page, const char *overlay, const char *address, int smoke);

int main(int argc, char **argv)
{
    if (argc > 2) {
        fputs("Usage: gizlet-browser [URL | --smoke]\n", stderr);
        return 1;
    }
    const char *first = argc == 2 ? argv[1] : "";
    int smoke = strcmp(first, "--smoke") == 0;
    const char *address = smoke ? "" : first;
    return browser_run((const char *)browser_start_page,
        (const char *)browser_overlay_js, address, smoke) == 0 ? 0 : 1;
}
