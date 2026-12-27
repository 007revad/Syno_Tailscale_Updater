/*
 * synotailscaleupdater-helper.c
 *
 * Narrow setuid-root launcher for Tailscale Updater.
 * Installed by DSM owner root:<package>, mode 6550 (setuid), from conf/privilege.
 *
 * It only ever executes one fixed, hardcoded script path, and only with
 * one of the whitelisted no-argument subcommands below. It accepts no
 * other arguments and passes nothing from its caller's environment on.
 */

#define _GNU_SOURCE
#include <unistd.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>

#ifndef TARGET_SCRIPT
#define TARGET_SCRIPT "/var/packages/Tailscale_Updater/target/bin/tailscale_update.sh"
#endif

int main(int argc, char *argv[])
{
    /* update       : run "tailscale update --yes" now and wait for it
     * update_later : start it detached after a short delay and return
     *                straight away (used by postinst/postupgrade)
     * selfheal     : re-secure the package's own scripts (root:root, 555) */
    const char *no_arg[] = { "update", "update_later", "selfheal", NULL };

    if (argc != 2) {
        fprintf(stderr, "synotailscaleupdater-helper: expected exactly one subcommand\n");
        return 1;
    }
    const char *cmd = argv[1];

    int ok = 0;
    for (int i = 0; no_arg[i] != NULL; i++)
        if (strcmp(cmd, no_arg[i]) == 0) { ok = 1; break; }

    if (!ok) {
        fprintf(stderr, "synotailscaleupdater-helper: rejected '%s'\n", cmd);
        return 1;
    }

    /* setuid binary gives us euid=0; promote ruid too so the exec'd
     * script is genuinely root, not just effectively root. */
    if (setuid(0) != 0) {
        perror("synotailscaleupdater-helper: setuid(0) failed");
        return 1;
    }

    /* Sanitize environment: fixed PATH, no inherited surprises. */
    if (clearenv() != 0) {
        fprintf(stderr, "synotailscaleupdater-helper: clearenv failed\n");
        return 1;
    }
    setenv("PATH", "/usr/bin:/bin:/usr/sbin:/sbin:/usr/syno/bin:/usr/syno/sbin", 1);
    setenv("HOME", "/root", 1);

    execl(TARGET_SCRIPT, TARGET_SCRIPT, cmd, (char *)NULL);

    perror("synotailscaleupdater-helper: execl failed");
    return 1;
}
