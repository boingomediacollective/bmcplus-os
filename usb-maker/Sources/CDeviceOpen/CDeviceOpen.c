#include "CDeviceOpen.h"

#include <Security/Authorization.h>
#include <Security/AuthorizationTags.h>
#include <errno.h>
#include <fcntl.h>
#include <spawn.h>
#include <stdio.h>
#include <string.h>
#include <sys/disk.h>
#include <sys/ioctl.h>
#include <sys/socket.h>
#include <sys/uio.h>
#include <sys/wait.h>
#include <unistd.h>

static int receive_descriptor(int sock) {
    char data[64];
    union {
        struct cmsghdr header;
        char bytes[CMSG_SPACE(sizeof(int))];
    } control;
    struct iovec vec = { .iov_base = data, .iov_len = sizeof(data) };
    struct msghdr msg = {0};
    msg.msg_iov = &vec;
    msg.msg_iovlen = 1;
    msg.msg_control = &control;
    msg.msg_controllen = sizeof(control);

    ssize_t got;
    do {
        got = recvmsg(sock, &msg, 0);
    } while (got == -1 && errno == EINTR);
    if (got <= 0) return -1;

    struct cmsghdr *header = CMSG_FIRSTHDR(&msg);
    if (!header || header->cmsg_level != SOL_SOCKET || header->cmsg_type != SCM_RIGHTS) return -1;
    int fd = -1;
    memcpy(&fd, CMSG_DATA(header), sizeof(fd));
    return fd;
}

static int run_authopen(const char *device_path, const AuthorizationExternalForm *form) {
    int out[2], in[2];
    if (socketpair(AF_UNIX, SOCK_STREAM, 0, out) != 0) return -1;
    if (pipe(in) != 0) {
        close(out[0]); close(out[1]);
        return -1;
    }
    // authopen could exit before reading the authorization. That must be an
    // error here, not a signal that ends the app.
    fcntl(in[1], F_SETNOSIGPIPE, 1);

    char mode[16];
    snprintf(mode, sizeof(mode), "%d", O_RDWR);
    char *argv[] = { "/usr/libexec/authopen", "-stdoutpipe", "-extauth", "-o", mode,
                     (char *)device_path, NULL };
    char *envp[] = { NULL };

    posix_spawn_file_actions_t actions;
    posix_spawnattr_t attributes;
    posix_spawn_file_actions_init(&actions);
    posix_spawnattr_init(&attributes);
    posix_spawn_file_actions_adddup2(&actions, in[0], STDIN_FILENO);
    posix_spawn_file_actions_adddup2(&actions, out[1], STDOUT_FILENO);
    posix_spawn_file_actions_addopen(&actions, STDERR_FILENO, "/dev/null", O_WRONLY, 0);
    // Nothing else the app has open leaks into the helper.
    posix_spawnattr_setflags(&attributes, POSIX_SPAWN_CLOEXEC_DEFAULT);

    pid_t pid = 0;
    int spawned = posix_spawn(&pid, argv[0], &actions, &attributes, argv, envp);
    posix_spawn_file_actions_destroy(&actions);
    posix_spawnattr_destroy(&attributes);
    close(out[1]);
    close(in[0]);
    if (spawned != 0) {
        close(out[0]); close(in[1]);
        return -1;
    }

    ssize_t sent = write(in[1], form->bytes, sizeof(form->bytes));
    close(in[1]);
    int fd = receive_descriptor(out[0]);
    close(out[0]);

    int status = 0;
    pid_t waited;
    do {
        waited = waitpid(pid, &status, 0);
    } while (waited == -1 && errno == EINTR);

    int ok = sent == (ssize_t)sizeof(form->bytes) && waited == pid && WIFEXITED(status) && WEXITSTATUS(status) == 0;
    if (!ok && fd >= 0) {
        close(fd);
        fd = -1;
    }
    return fd;
}

int bmc_open_device(const char *device_path, const char *prompt) {
    char right[256];
    int length = snprintf(right, sizeof(right), "sys.openfile.readwrite.%s", device_path);
    if (length < 0 || length >= (int)sizeof(right)) return BMC_OPEN_FAILED;

    AuthorizationItem item = { right, 0, NULL, 0 };
    AuthorizationRights rights = { 1, &item };
    AuthorizationItem prompt_item = { kAuthorizationEnvironmentPrompt, strlen(prompt), (void *)prompt, 0 };
    AuthorizationEnvironment environment = { 1, &prompt_item };
    AuthorizationFlags flags = kAuthorizationFlagInteractionAllowed | kAuthorizationFlagExtendRights
        | kAuthorizationFlagPreAuthorize;

    AuthorizationRef authorization = NULL;
    OSStatus status = AuthorizationCreate(&rights, &environment, flags, &authorization);
    if (status == errAuthorizationCanceled || status == errAuthorizationDenied) return BMC_OPEN_CANCELLED;
    if (status != errAuthorizationSuccess) return BMC_OPEN_FAILED;

    AuthorizationExternalForm form;
    int fd = -1;
    if (AuthorizationMakeExternalForm(authorization, &form) == errAuthorizationSuccess) {
        fd = run_authopen(device_path, &form);
    }
    // The right is given back at once: writing again always asks again.
    AuthorizationFree(authorization, kAuthorizationFlagDestroyRights);
    return fd >= 0 ? fd : BMC_OPEN_FAILED;
}

int bmc_device_geometry(int fd, uint64_t *block_count, uint32_t *block_size) {
    if (ioctl(fd, DKIOCGETBLOCKCOUNT, block_count) == -1) return -1;
    return ioctl(fd, DKIOCGETBLOCKSIZE, block_size);
}

int bmc_device_flush(int fd) {
    return ioctl(fd, DKIOCSYNCHRONIZECACHE);
}
