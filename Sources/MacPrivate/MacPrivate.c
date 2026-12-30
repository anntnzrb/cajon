#include "MacPrivate.h"

#include <crt_externs.h>
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <spawn.h>
#include <unistd.h>

// libSystem exports this private call, so it links directly. With disclaim set, macOS does not
// count the child as part of cajon, so the child does not get cajon's permission to control
// windows.
extern int responsibility_spawnattrs_setdisclaim(posix_spawnattr_t *attributes, int disclaim);

int cajon_spawn(const char *program, const char *option, const char *line, const char *directory,
    pid_t *identifier)
{
    posix_spawn_file_actions_t actions;
    posix_spawnattr_t attributes;
    int error = posix_spawn_file_actions_init(&actions);
    if (error != 0) {
        return error;
    }
    error = posix_spawnattr_init(&attributes);
    if (error != 0) {
        posix_spawn_file_actions_destroy(&actions);
        return error;
    }

    // cajon ignores SIGTERM, SIGINT and SIGHUP, and a child inherits that. Give the child the
    // default action for each signal, and an empty mask.
    sigset_t defaults;
    sigemptyset(&defaults);
    sigaddset(&defaults, SIGTERM);
    sigaddset(&defaults, SIGINT);
    sigaddset(&defaults, SIGHUP);
    sigaddset(&defaults, SIGPIPE);
    sigset_t empty;
    sigemptyset(&empty);

    // The child gets its own process group, so cajon can stop all of it with one signal.
    // stdin and stdout go to /dev/null, stderr stays, and no other descriptor passes on.
    if (error == 0) {
        error = posix_spawnattr_setflags(&attributes,
            (short)(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK
                | POSIX_SPAWN_CLOEXEC_DEFAULT));
    }
    if (error == 0) {
        error = posix_spawnattr_setpgroup(&attributes, 0);
    }
    if (error == 0) {
        error = posix_spawnattr_setsigdefault(&attributes, &defaults);
    }
    if (error == 0) {
        error = posix_spawnattr_setsigmask(&attributes, &empty);
    }
    if (error == 0) {
        error = responsibility_spawnattrs_setdisclaim(&attributes, 1);
    }
    if (error == 0) {
        error = posix_spawn_file_actions_addopen(&actions, STDIN_FILENO, "/dev/null", O_RDONLY, 0);
    }
    if (error == 0) {
        error = posix_spawn_file_actions_addopen(&actions, STDOUT_FILENO, "/dev/null", O_WRONLY, 0);
    }
    if (error == 0) {
        error = posix_spawn_file_actions_addinherit_np(&actions, STDERR_FILENO);
    }
    if (error == 0) {
        error = posix_spawn_file_actions_addchdir(&actions, directory);
    }
    if (error == 0) {
        char *arguments[4] = { (char *)program, NULL, NULL, NULL };
        int count = 1;
        if (option != NULL) {
            arguments[count++] = (char *)option;
        }
        if (line != NULL) {
            arguments[count++] = (char *)line;
        }
        error = posix_spawn(identifier, program, &actions, &attributes, arguments,
            *_NSGetEnviron());
    }

    int destroyed = posix_spawnattr_destroy(&attributes);
    if (error == 0) {
        error = destroyed;
    }
    destroyed = posix_spawn_file_actions_destroy(&actions);
    if (error == 0) {
        error = destroyed;
    }
    return error;
}
