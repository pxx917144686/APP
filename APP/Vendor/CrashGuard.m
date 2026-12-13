#import "CrashGuard.h"

#import <errno.h>
#import <execinfo.h>
#import <pthread.h>
#import <setjmp.h>
#import <signal.h>
#import <stdlib.h>
#import <string.h>
#import <time.h>
#import <unistd.h>

#pragma mark - 全局状态

static char *cg_log_path = NULL;
static volatile sig_atomic_t cg_installed = 0;
static volatile sig_atomic_t cg_in_handler = 0;

#pragma mark - 线程保护区状态（TLS）

static __thread sigjmp_buf *cg_tls_env = NULL;
static __thread volatile sig_atomic_t cg_tls_armed = 0;
static __thread volatile int32_t cg_tls_caught = 0;

#pragma mark - async-signal-safe 输出（仅 write 系 + 手写格式化）

static void cg_write_fd(int fd, const char *s) {
    size_t len = strlen(s), off = 0;
    while (off < len) {
        ssize_t n = write(fd, s + off, len - off);
        if (n < 0) {
            if (errno == EINTR) continue;
            break;
        }
        off += (size_t)n;
    }
}

static void cg_write_int(int fd, long value) {
    char buf[24];
    size_t i = sizeof(buf);
    unsigned long u = (value < 0) ? (unsigned long)(-(value + 1)) + 1 : (unsigned long)value;
    do {
        buf[--i] = (char)('0' + (u % 10));
        u /= 10;
    } while (u != 0);
    if (value < 0) buf[--i] = '-';
    cg_write_fd(fd, buf + i);
}

static void cg_write_hex(int fd, unsigned long value) {
    static const char digits[] = "0123456789abcdef";
    char buf[20];
    size_t i = sizeof(buf);
    do {
        buf[--i] = digits[value & 0xF];
        value >>= 4;
    } while (value != 0);
    cg_write_fd(fd, "0x");
    cg_write_fd(fd, buf + i);
}

static void cg_write_signal_name(int fd, int sig) {
    const char *name;
    switch (sig) {
        case SIGSEGV: name = "SIGSEGV"; break;
        case SIGBUS:  name = "SIGBUS";  break;
        case SIGILL:  name = "SIGILL";  break;
        case SIGFPE:  name = "SIGFPE";  break;
        case SIGTRAP: name = "SIGTRAP"; break;
        case SIGABRT: name = "SIGABRT"; break;
        default:      name = "UNKNOWN"; break;
    }
    cg_write_fd(fd, name);
}

static void cg_write_record(int sig, siginfo_t *info, int guarded) {
    if (!cg_log_path) return;
    int fd = open(cg_log_path, O_WRONLY | O_CREAT | O_APPEND, 0644);
    if (fd < 0) return;

    cg_write_fd(fd, "\n=== ");
    cg_write_fd(fd, guarded ? "GUARDED SIGNAL " : "FATAL SIGNAL ");
    cg_write_int(fd, sig);
    cg_write_fd(fd, " (");
    cg_write_signal_name(fd, sig);
    cg_write_fd(fd, ") ===\n");

    cg_write_fd(fd, "time: ");
    cg_write_int(fd, (long)time(NULL));
    cg_write_fd(fd, "  pid: ");
    cg_write_int(fd, (long)getpid());
    cg_write_fd(fd, "  tid: ");
    cg_write_hex(fd, (unsigned long)pthread_self());
    cg_write_fd(fd, "\n");

    cg_write_fd(fd, "guarded: ");
    cg_write_fd(fd, guarded ? "yes" : "no");
    cg_write_fd(fd, "\n");

    if (info) {
        cg_write_fd(fd, "si_code: ");
        cg_write_int(fd, (long)info->si_code);
        cg_write_fd(fd, "  si_addr: ");
        cg_write_hex(fd, (unsigned long)(uintptr_t)info->si_addr);
        cg_write_fd(fd, "\n");
    }

    void *frames[32];
    int count = backtrace(frames, 32);
    if (count > 0) {
        cg_write_fd(fd, "backtrace:\n");
        backtrace_symbols_fd(frames, count, fd);
    }
    close(fd);
}

#pragma mark - 信号处理

static void cg_handler(int sig, siginfo_t *info, void *uc) {
    if (cg_in_handler) {
        signal(sig, SIG_DFL);
        raise(sig);
        return;
    }
    cg_in_handler = 1;

    int guarded = (cg_tls_armed && cg_tls_env != NULL);
    cg_write_record(sig, info, guarded);

    if (guarded) {
        sigjmp_buf *env = cg_tls_env;
        cg_tls_armed = 0;
        cg_tls_caught = (int32_t)sig;
        cg_in_handler = 0;
        siglongjmp(*env, 1);
    }

    struct sigaction dfl;
    memset(&dfl, 0, sizeof(dfl));
    dfl.sa_handler = SIG_DFL;
    sigemptyset(&dfl.sa_mask);
    sigaction(sig, &dfl, NULL);
    raise(sig);
    _exit(sig + 128);
}

#pragma mark - 安装

static char cg_alt_stack[SIGSTKSZ];

void CGInstall(const char *logPath) {
    if (cg_installed) return;

    free(cg_log_path);
    cg_log_path = logPath ? strdup(logPath) : NULL;

    stack_t ss;
    memset(&ss, 0, sizeof(ss));
    ss.ss_sp = cg_alt_stack;
    ss.ss_size = SIGSTKSZ;
    ss.ss_flags = 0;
    sigaltstack(&ss, NULL);

    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_sigaction = cg_handler;
    sigemptyset(&sa.sa_mask);
    sa.sa_flags = SA_SIGINFO | SA_ONSTACK | SA_RESTART;

    static const int watched[] = {SIGABRT, SIGSEGV, SIGBUS, SIGILL, SIGFPE, SIGTRAP};
    for (size_t i = 0; i < sizeof(watched) / sizeof(watched[0]); i++) {
        sigaction(watched[i], &sa, NULL);
    }
    cg_installed = 1;
}

#pragma mark - 保护区

BOOL CGRun(void (^work)(void), int32_t *signalOut) {
    if (signalOut) *signalOut = 0;
    cg_tls_caught = 0;

    sigjmp_buf env;
    sigjmp_buf *previous = cg_tls_env;
    cg_tls_env = &env;
    cg_tls_armed = 1;

    if (sigsetjmp(env, 1) != 0) {
        cg_tls_env = previous;
        if (signalOut) *signalOut = cg_tls_caught;
        return NO;
    }

    @try {
        work();
    } @finally {
        cg_tls_env = previous;
        cg_tls_armed = 0;
    }
    return YES;
}

int32_t CGRunLastCaughtSignal(void) {
    return cg_tls_caught;
}

#pragma mark - 自测触发器（仅供 DEBUG UI 使用）

void CGSelfTestNullDeref(void) {
    volatile int *p = (volatile int *)NULL;
    *p = 0x41414141;
}

void CGSelfTestAbort(void) {
    abort();
}
