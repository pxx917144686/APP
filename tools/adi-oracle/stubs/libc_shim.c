#define _GNU_SOURCE
extern void *dlvsym(void *handle, const char *symbol, const char *version);
#ifndef RTLD_NEXT
#define RTLD_NEXT ((void *) -1l)
#endif
unsigned long __sF[128];

int *__errno(void) {
    extern int *__errno_location(void);
    return __errno_location();
}

int __system_property_get(const char *name, char *value) {
    static const char str[] = "no s/n number";
    for (unsigned long i = 0; i < sizeof(str) - 1; i++) value[i] = str[i];
    value[sizeof(str) - 1] = 0;
    return (int)(sizeof(str) - 1);
}
static unsigned long (*real_0)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long __cxa_atexit(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_0) real_0 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "__cxa_atexit", "GLIBC_2.2.5");
    if (!real_0) real_0 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "__cxa_atexit", "GLIBC_2.34");
    if (real_0) return real_0(a,b,c,d);
    return 0;
}
static unsigned long (*real_1)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long __cxa_finalize(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_1) real_1 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "__cxa_finalize", "GLIBC_2.2.5");
    if (!real_1) real_1 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "__cxa_finalize", "GLIBC_2.34");
    if (real_1) return real_1(a,b,c,d);
    return 0;
}
static unsigned long (*real_2)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long __memcpy_chk(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_2) real_2 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "__memcpy_chk", "GLIBC_2.2.5");
    if (!real_2) real_2 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "__memcpy_chk", "GLIBC_2.34");
    if (real_2) return real_2(a,b,c,d);
    return 0;
}
static unsigned long (*real_3)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long __memmove_chk(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_3) real_3 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "__memmove_chk", "GLIBC_2.2.5");
    if (!real_3) real_3 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "__memmove_chk", "GLIBC_2.34");
    if (real_3) return real_3(a,b,c,d);
    return 0;
}
static unsigned long (*real_4)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long __stack_chk_fail(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_4) real_4 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "__stack_chk_fail", "GLIBC_2.2.5");
    if (!real_4) real_4 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "__stack_chk_fail", "GLIBC_2.34");
    if (real_4) return real_4(a,b,c,d);
    return 0;
}
static unsigned long (*real_5)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long abort(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_5) real_5 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "abort", "GLIBC_2.2.5");
    if (!real_5) real_5 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "abort", "GLIBC_2.34");
    if (real_5) return real_5(a,b,c,d);
    return 0;
}
static unsigned long (*real_6)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long arc4random(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_6) real_6 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "arc4random", "GLIBC_2.2.5");
    if (!real_6) real_6 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "arc4random", "GLIBC_2.34");
    if (real_6) return real_6(a,b,c,d);
    return 0;
}
static unsigned long (*real_7)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long atof(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_7) real_7 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "atof", "GLIBC_2.2.5");
    if (!real_7) real_7 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "atof", "GLIBC_2.34");
    if (real_7) return real_7(a,b,c,d);
    return 0;
}
static unsigned long (*real_8)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long calloc(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_8) real_8 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "calloc", "GLIBC_2.2.5");
    if (!real_8) real_8 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "calloc", "GLIBC_2.34");
    if (real_8) return real_8(a,b,c,d);
    return 0;
}
static unsigned long (*real_9)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long chmod(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_9) real_9 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "chmod", "GLIBC_2.2.5");
    if (!real_9) real_9 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "chmod", "GLIBC_2.34");
    if (real_9) return real_9(a,b,c,d);
    return 0;
}
static unsigned long (*real_10)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long close(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_10) real_10 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "close", "GLIBC_2.2.5");
    if (!real_10) real_10 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "close", "GLIBC_2.34");
    if (real_10) return real_10(a,b,c,d);
    return 0;
}
static unsigned long (*real_11)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long ctime(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_11) real_11 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "ctime", "GLIBC_2.2.5");
    if (!real_11) real_11 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "ctime", "GLIBC_2.34");
    if (real_11) return real_11(a,b,c,d);
    return 0;
}
static unsigned long (*real_12)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long dl_iterate_phdr(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_12) real_12 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "dl_iterate_phdr", "GLIBC_2.2.5");
    if (!real_12) real_12 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "dl_iterate_phdr", "GLIBC_2.34");
    if (real_12) return real_12(a,b,c,d);
    return 0;
}
static unsigned long (*real_13)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long dlclose(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_13) real_13 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "dlclose", "GLIBC_2.2.5");
    if (!real_13) real_13 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "dlclose", "GLIBC_2.34");
    if (real_13) return real_13(a,b,c,d);
    return 0;
}
static unsigned long (*real_14)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long dlopen(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_14) real_14 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "dlopen", "GLIBC_2.2.5");
    if (!real_14) real_14 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "dlopen", "GLIBC_2.34");
    if (real_14) return real_14(a,b,c,d);
    return 0;
}
static unsigned long (*real_15)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long dlsym(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_15) real_15 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "dlsym", "GLIBC_2.2.5");
    if (!real_15) real_15 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "dlsym", "GLIBC_2.34");
    if (real_15) return real_15(a,b,c,d);
    return 0;
}
static unsigned long (*real_16)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long fflush(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_16) real_16 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "fflush", "GLIBC_2.2.5");
    if (!real_16) real_16 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "fflush", "GLIBC_2.34");
    if (real_16) return real_16(a,b,c,d);
    return 0;
}
static unsigned long (*real_17)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long fprintf(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_17) real_17 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "fprintf", "GLIBC_2.2.5");
    if (!real_17) real_17 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "fprintf", "GLIBC_2.34");
    if (real_17) return real_17(a,b,c,d);
    return 0;
}
static unsigned long (*real_18)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long free(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_18) real_18 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "free", "GLIBC_2.2.5");
    if (!real_18) real_18 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "free", "GLIBC_2.34");
    if (real_18) return real_18(a,b,c,d);
    return 0;
}
static unsigned long (*real_19)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long fstat(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_19) real_19 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "fstat", "GLIBC_2.2.5");
    if (!real_19) real_19 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "fstat", "GLIBC_2.34");
    if (real_19) return real_19(a,b,c,d);
    return 0;
}
static unsigned long (*real_20)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long ftruncate(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_20) real_20 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "ftruncate", "GLIBC_2.2.5");
    if (!real_20) real_20 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "ftruncate", "GLIBC_2.34");
    if (real_20) return real_20(a,b,c,d);
    return 0;
}
static unsigned long (*real_21)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long fwrite(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_21) real_21 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "fwrite", "GLIBC_2.2.5");
    if (!real_21) real_21 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "fwrite", "GLIBC_2.34");
    if (real_21) return real_21(a,b,c,d);
    return 0;
}
static unsigned long (*real_22)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long gettimeofday(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_22) real_22 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "gettimeofday", "GLIBC_2.2.5");
    if (!real_22) real_22 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "gettimeofday", "GLIBC_2.34");
    if (real_22) return real_22(a,b,c,d);
    return 0;
}
static unsigned long (*real_23)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long lstat(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_23) real_23 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "lstat", "GLIBC_2.2.5");
    if (!real_23) real_23 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "lstat", "GLIBC_2.34");
    if (real_23) return real_23(a,b,c,d);
    return 0;
}
static unsigned long (*real_24)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long malloc(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_24) real_24 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "malloc", "GLIBC_2.2.5");
    if (!real_24) real_24 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "malloc", "GLIBC_2.34");
    if (real_24) return real_24(a,b,c,d);
    return 0;
}
static unsigned long (*real_25)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long memchr(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_25) real_25 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "memchr", "GLIBC_2.2.5");
    if (!real_25) real_25 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "memchr", "GLIBC_2.34");
    if (real_25) return real_25(a,b,c,d);
    return 0;
}
static unsigned long (*real_26)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long memcmp(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_26) real_26 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "memcmp", "GLIBC_2.2.5");
    if (!real_26) real_26 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "memcmp", "GLIBC_2.34");
    if (real_26) return real_26(a,b,c,d);
    return 0;
}
static unsigned long (*real_27)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long memcpy(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_27) real_27 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "memcpy", "GLIBC_2.2.5");
    if (!real_27) real_27 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "memcpy", "GLIBC_2.34");
    if (real_27) return real_27(a,b,c,d);
    return 0;
}
static unsigned long (*real_28)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long memmove(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_28) real_28 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "memmove", "GLIBC_2.2.5");
    if (!real_28) real_28 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "memmove", "GLIBC_2.34");
    if (real_28) return real_28(a,b,c,d);
    return 0;
}
static unsigned long (*real_29)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long memset(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_29) real_29 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "memset", "GLIBC_2.2.5");
    if (!real_29) real_29 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "memset", "GLIBC_2.34");
    if (real_29) return real_29(a,b,c,d);
    return 0;
}
static unsigned long (*real_30)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long mkdir(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_30) real_30 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "mkdir", "GLIBC_2.2.5");
    if (!real_30) real_30 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "mkdir", "GLIBC_2.34");
    if (real_30) return real_30(a,b,c,d);
    return 0;
}
static unsigned long (*real_31)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long open(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_31) real_31 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "open", "GLIBC_2.2.5");
    if (!real_31) real_31 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "open", "GLIBC_2.34");
    if (real_31) return real_31(a,b,c,d);
    return 0;
}
static unsigned long (*real_32)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long pthread_once(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_32) real_32 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "pthread_once", "GLIBC_2.2.5");
    if (!real_32) real_32 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "pthread_once", "GLIBC_2.34");
    if (real_32) return real_32(a,b,c,d);
    return 0;
}
static unsigned long (*real_33)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long pthread_rwlock_destroy(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_33) real_33 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "pthread_rwlock_destroy", "GLIBC_2.2.5");
    if (!real_33) real_33 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "pthread_rwlock_destroy", "GLIBC_2.34");
    if (real_33) return real_33(a,b,c,d);
    return 0;
}
static unsigned long (*real_34)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long pthread_rwlock_init(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_34) real_34 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "pthread_rwlock_init", "GLIBC_2.2.5");
    if (!real_34) real_34 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "pthread_rwlock_init", "GLIBC_2.34");
    if (real_34) return real_34(a,b,c,d);
    return 0;
}
static unsigned long (*real_35)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long pthread_rwlock_rdlock(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_35) real_35 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "pthread_rwlock_rdlock", "GLIBC_2.2.5");
    if (!real_35) real_35 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "pthread_rwlock_rdlock", "GLIBC_2.34");
    if (real_35) return real_35(a,b,c,d);
    return 0;
}
static unsigned long (*real_36)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long pthread_rwlock_unlock(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_36) real_36 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "pthread_rwlock_unlock", "GLIBC_2.2.5");
    if (!real_36) real_36 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "pthread_rwlock_unlock", "GLIBC_2.34");
    if (real_36) return real_36(a,b,c,d);
    return 0;
}
static unsigned long (*real_37)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long pthread_rwlock_wrlock(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_37) real_37 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "pthread_rwlock_wrlock", "GLIBC_2.2.5");
    if (!real_37) real_37 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "pthread_rwlock_wrlock", "GLIBC_2.34");
    if (real_37) return real_37(a,b,c,d);
    return 0;
}
static unsigned long (*real_38)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long read(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_38) real_38 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "read", "GLIBC_2.2.5");
    if (!real_38) real_38 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "read", "GLIBC_2.34");
    if (real_38) return real_38(a,b,c,d);
    return 0;
}
static unsigned long (*real_39)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long realloc(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_39) real_39 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "realloc", "GLIBC_2.2.5");
    if (!real_39) real_39 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "realloc", "GLIBC_2.34");
    if (real_39) return real_39(a,b,c,d);
    return 0;
}
static unsigned long (*real_40)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long sscanf(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_40) real_40 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "sscanf", "GLIBC_2.2.5");
    if (!real_40) real_40 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "sscanf", "GLIBC_2.34");
    if (real_40) return real_40(a,b,c,d);
    return 0;
}
static unsigned long (*real_41)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long strcasecmp(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_41) real_41 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "strcasecmp", "GLIBC_2.2.5");
    if (!real_41) real_41 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "strcasecmp", "GLIBC_2.34");
    if (real_41) return real_41(a,b,c,d);
    return 0;
}
static unsigned long (*real_42)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long strcmp(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_42) real_42 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "strcmp", "GLIBC_2.2.5");
    if (!real_42) real_42 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "strcmp", "GLIBC_2.34");
    if (real_42) return real_42(a,b,c,d);
    return 0;
}
static unsigned long (*real_43)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long strlen(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_43) real_43 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "strlen", "GLIBC_2.2.5");
    if (!real_43) real_43 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "strlen", "GLIBC_2.34");
    if (real_43) return real_43(a,b,c,d);
    return 0;
}
static unsigned long (*real_44)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long strncmp(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_44) real_44 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "strncmp", "GLIBC_2.2.5");
    if (!real_44) real_44 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "strncmp", "GLIBC_2.34");
    if (real_44) return real_44(a,b,c,d);
    return 0;
}
static unsigned long (*real_45)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long strncpy(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_45) real_45 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "strncpy", "GLIBC_2.2.5");
    if (!real_45) real_45 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "strncpy", "GLIBC_2.34");
    if (real_45) return real_45(a,b,c,d);
    return 0;
}
static unsigned long (*real_46)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long strtod(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_46) real_46 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "strtod", "GLIBC_2.2.5");
    if (!real_46) real_46 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "strtod", "GLIBC_2.34");
    if (real_46) return real_46(a,b,c,d);
    return 0;
}
static unsigned long (*real_47)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long strtol(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_47) real_47 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "strtol", "GLIBC_2.2.5");
    if (!real_47) real_47 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "strtol", "GLIBC_2.34");
    if (real_47) return real_47(a,b,c,d);
    return 0;
}
static unsigned long (*real_48)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long strtoll(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_48) real_48 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "strtoll", "GLIBC_2.2.5");
    if (!real_48) real_48 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "strtoll", "GLIBC_2.34");
    if (real_48) return real_48(a,b,c,d);
    return 0;
}
static unsigned long (*real_49)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long strtoull(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_49) real_49 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "strtoull", "GLIBC_2.2.5");
    if (!real_49) real_49 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "strtoull", "GLIBC_2.34");
    if (real_49) return real_49(a,b,c,d);
    return 0;
}
static unsigned long (*real_50)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long umask(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_50) real_50 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "umask", "GLIBC_2.2.5");
    if (!real_50) real_50 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "umask", "GLIBC_2.34");
    if (real_50) return real_50(a,b,c,d);
    return 0;
}
static unsigned long (*real_51)(unsigned long,unsigned long,unsigned long,unsigned long);
unsigned long write(unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    if (!real_51) real_51 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "write", "GLIBC_2.2.5");
    if (!real_51) real_51 = (unsigned long (*)(unsigned long,unsigned long,unsigned long,unsigned long))dlvsym(RTLD_NEXT, "write", "GLIBC_2.34");
    if (real_51) return real_51(a,b,c,d);
    return 0;
}
long _ZN13mediaplatform10TrimStringERKNSt6__ndk112basic_stringIcNS0_11char_traitsIcEENS0_9allocatorIcEEEE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform11HTTPMessage16removeHTTPHeaderERKNSt6__ndk112basic_stringIcNS1_11char_traitsIcEENS1_9allocatorIcEEEE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform11HTTPMessage32setHeaderValueComparisonOperatorERKNSt6__ndk112basic_stringIcNS1_11char_traitsIcEENS1_9allocatorIcEEEERKNS1_8functionIFbS9_S9_EEE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform11HTTPMessageC1ENSt6__ndk112basic_stringIcNS1_11char_traitsIcEENS1_9allocatorIcEEEES7_(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform11HTTPRequest13cancelRequestEv(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform11HTTPRequest14setMaxBodySizeEi(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform11HTTPRequest16setCacheBehaviorENS0_13CacheBehaviorE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform11HTTPRequest18requestWithMessageENSt6__ndk110shared_ptrINS_11HTTPMessageEEENS2_INS_9WorkQueueEEE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform11HTTPRequest18setResponseHandlerENSt6__ndk18functionIFvNS1_10shared_ptrIS0_EEEEE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform11HTTPRequest19continueRedirectionENSt6__ndk110shared_ptrINS_11HTTPMessageEEE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform11HTTPRequest21setRedirectionHandlerENSt6__ndk18functionIFvRNS1_10shared_ptrIS0_EERNS3_INS_11HTTPMessageEEEEEE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform11HTTPRequest22setResponseBodyHandlerENSt6__ndk18functionIFvNS1_10shared_ptrIS0_EEPKvRKmEEE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform11HTTPRequest23setAuthenticationMethodENS0_20AuthenticationMethodE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform11HTTPRequest23startRequestWithTimeoutENSt6__ndk16chrono8durationIdNS1_5ratioILl1ELl1EEEEE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform11HTTPRequest25setCachingResponseEnabledEb(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform11HTTPRequest33setCertificateAuthorityBundlePathERKNS_8FilePathE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform11HTTPRequest8setCacheENSt6__ndk18weak_ptrINS_9HTTPCacheEEE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform11HTTPRequest8setProxyERKNS_9HTTPProxyE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform12Base64DecodeEPK10__CFString(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform12Base64EncodeEPK8__CFData(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform12PropertyListC1ERKNS_8FilePathE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform13FormatOptionsC1EPPKc(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform13MakeLowercaseERKNSt6__ndk112basic_stringIcNS0_11char_traitsIcEENS0_9allocatorIcEEEE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform14ErrorCondition8categoryE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform14ErrorCondition8toStringERKNS_13FormatOptionsE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform14ErrorConditionC1ERKNS_9ErrorCodeERKNSt6__ndk112basic_stringIcNS4_11char_traitsIcEENS4_9allocatorIcEEEE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform14ErrorConditionC1ERKS0_(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform14ErrorConditionD1Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform14OperationQueue10operationsEv(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform14OperationQueue12addOperationENSt6__ndk110shared_ptrINS_9OperationEEE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform14OperationQueue19cancelAllOperationsEv(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform14OperationQueue31setMaxConcurrentOperationsCountEm(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform14OperationQueue6createEv(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform14OperationQueue6resumeEv(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform14OperationQueue7setNameERKNSt6__ndk112basic_stringIcNS1_11char_traitsIcEENS1_9allocatorIcEEEE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform14OperationQueue7suspendEv(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform17DatabaseStatement11columnValueINSt6__ndk112basic_stringIcNS2_11char_traitsIcEENS2_9allocatorIcEEEEEET_j(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform17DatabaseStatement11columnValueIbEET_j(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform17DatabaseStatement11columnValueIdEET_j(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform17DatabaseStatement11columnValueIiEET_j(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform17DatabaseStatement11columnValueIlEET_j(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform17DatabaseStatement13bindParameterINSt6__ndk112basic_stringIcNS2_11char_traitsIcEENS2_9allocatorIcEEEEEEvT_j(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform17DatabaseStatement13bindParameterIbEEvT_j(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform17DatabaseStatement13bindParameterIdEEvT_j(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform17DatabaseStatement13bindParameterIiEEvT_j(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform17DatabaseStatement13bindParameterIlEEvT_j(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform17DatabaseStatement4stepEv(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform17DatabaseStatement5resetEv(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform18DatabaseConnection17_executeStatementENSt6__ndk110shared_ptrINS_17DatabaseStatementEEE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform18DatabaseConnection17_prepareStatementERKNSt6__ndk112basic_stringIcNS1_11char_traitsIcEENS1_9allocatorIcEEEE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform18DatabaseConnection18currentUserVersionEv(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform18DatabaseConnection18performTransactionENSt6__ndk18functionIFbvEEENS_27DatabaseTransactionBehaviorE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform18DatabaseConnection21setCurrentUserVersionEi(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform18DatabaseConnection23_ensureConnectionIsOpenEv(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform18DatabaseConnection4openEv(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform18DatabaseConnection5closeEv(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform18DatabaseConnectionC1ERKNSt6__ndk112basic_stringIcNS1_11char_traitsIcEENS1_9allocatorIcEEEEb(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform18DatabaseConnectionD1Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform19CryptoDigestForDataERKNSt6__ndk110shared_ptrINS_4DataEEENS_10CryptoTypeE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform20Base16RepresentationERKNS_4DataE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform21CryptoDigestForStringERKNSt6__ndk112basic_stringIcNS0_11char_traitsIcEENS0_9allocatorIcEEEENS_10CryptoTypeE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform22CFPropertyListFromDataEPK8__CFDatamRNS_17CFRetainedPointerIP9__CFErrorEE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform23CryptoHexStringFromDataERKNSt6__ndk110shared_ptrINS_4DataEEE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform24_DebugLogRenderedMessageENS_11LogPriorityEPKcS2_jRKNSt6__ndk112basic_stringIcNS3_11char_traitsIcEENS3_9allocatorIcEEEE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform25CopyFormatSectionToResultEPKcRNSt6__ndk112basic_stringIcNS2_11char_traitsIcEENS2_9allocatorIcEEEEmmb(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform25TrimNonAlphaNumericStringERKNSt6__ndk112basic_stringIcNS0_11char_traitsIcEENS0_9allocatorIcEEEE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform26DebugLogEnabledForPriorityENS_11LogPriorityE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform27ComponentsSeparatedByStringERKNSt6__ndk112basic_stringIcNS0_11char_traitsIcEENS0_9allocatorIcEEEES8_(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform27FormatPointerImplementationENSt6__ndk112basic_stringIcNS0_11char_traitsIcEENS0_9allocatorIcEEEEPv(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform27StringsEqualCaseInsensitiveERKNSt6__ndk112basic_stringIcNS0_11char_traitsIcEENS0_9allocatorIcEEEES8_(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform28CFTypeFromJSONRepresentationERKNS_17CFRetainedPointerIPK10__CFStringEE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform28JSONRepresentationFromCFTypeEPKv(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform33CryptoDataFromBase64EncodedStringERKNSt6__ndk112basic_stringIcNS0_11char_traitsIcEENS0_9allocatorIcEEEE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform35DatabaseErrorImpliesRetryableActionERKNS_14ErrorConditionE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform4DataC1EPKvmb(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform4DataC1Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform4DataD1Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform4File15createDirectoryERKNS_8FilePathEbi(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform4FileC1ERKNS_8FilePathE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform4FileD1Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform8FilePath8toStringERKNS_13FormatOptionsE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform8FilePathC1ERKNSt6__ndk112basic_stringIcNS1_11char_traitsIcEENS1_9allocatorIcEEEE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform8FilePathC1ERKSt16initializer_listINSt6__ndk112basic_stringIcNS2_11char_traitsIcEENS2_9allocatorIcEEEEE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform9HTTPCache21setCacheStateObserverENSt6__ndk18functionIFvRKNS1_12basic_stringIcNS1_11char_traitsIcEENS1_9allocatorIcEEEERKNS_14ErrorConditionEEEE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform9HTTPCache4initERKNSt6__ndk112basic_stringIcNS1_11char_traitsIcEENS1_9allocatorIcEEEE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform9HTTPCache5resetEv(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform9HTTPCacheC1Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform9HTTPCacheD1Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform9HTTPProxyC1ENS0_4TypeERKNSt6__ndk112basic_stringIcNS2_11char_traitsIcEENS2_9allocatorIcEEEERKt(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform9Operation10isFinishedEv(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform9Operation11isCancelledEv(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform9Operation11isExecutingEv(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform9Operation21setCompletionCallbackENSt6__ndk18functionIFvvEEE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform9Operation6cancelEv(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform9OperationC2Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform9OperationD2Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform9Semaphore4waitENSt6__ndk16chrono8durationIdNS1_5ratioILl1ELl1EEEEE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform9Semaphore6signalEv(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform9SemaphoreC1Ei(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform9SemaphoreD1Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform9WorkQueue13makeWorkQueueERKNSt6__ndk112basic_stringIcNS1_11char_traitsIcEENS1_9allocatorIcEEEENS0_13WorkQueueTypeE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform9WorkQueue15sharedWorkQueueERKNSt6__ndk112basic_stringIcNS1_11char_traitsIcEENS1_9allocatorIcEEEENS0_13WorkQueueTypeE(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatform9WorkQueue22defaultConcurrentQueueEv(long a, long b, long c, long d, long e) { return 0; }
long _ZN13mediaplatformlsERNSt6__ndk113basic_ostreamIcNS0_11char_traitsIcEEEERKNS_4DataE(long a, long b, long c, long d, long e) { return 0; }
long _ZNK13mediaplatform11HTTPRequest18retrievedFromCacheEv(long a, long b, long c, long d, long e) { return 0; }
long _ZNK13mediaplatform11HTTPRequest5errorEv(long a, long b, long c, long d, long e) { return 0; }
long _ZNK13mediaplatform11HTTPRequest7metricsEv(long a, long b, long c, long d, long e) { return 0; }
long _ZNK13mediaplatform11HTTPRequest8responseEv(long a, long b, long c, long d, long e) { return 0; }
long _ZNK13mediaplatform12PropertyList16propertyListDataE20CFPropertyListFormat(long a, long b, long c, long d, long e) { return 0; }
long _ZNK13mediaplatform13ContentBundle13resourcesPathEv(long a, long b, long c, long d, long e) { return 0; }
long _ZNK13mediaplatform13ContentBundle16languageOrderingEv(long a, long b, long c, long d, long e) { return 0; }
long _ZNK13mediaplatform17DatabaseStatement18hasColumnValueDataEv(long a, long b, long c, long d, long e) { return 0; }
long _ZNK13mediaplatform4Data5bytesEv(long a, long b, long c, long d, long e) { return 0; }
long _ZNK13mediaplatform4Data6lengthEv(long a, long b, long c, long d, long e) { return 0; }
long _ZNK13mediaplatform4File10isWritableEv(long a, long b, long c, long d, long e) { return 0; }
long _ZNK13mediaplatform4File4pathEv(long a, long b, long c, long d, long e) { return 0; }
long _ZNK13mediaplatform4File6existsEv(long a, long b, long c, long d, long e) { return 0; }
long _ZNK13mediaplatform8FilePath3strEv(long a, long b, long c, long d, long e) { return 0; }
long _ZNK13mediaplatform8FilePath5emptyEv(long a, long b, long c, long d, long e) { return 0; }
long _ZNK13mediaplatform8FilePathplERKNSt6__ndk112basic_stringIcNS1_11char_traitsIcEENS1_9allocatorIcEEEE(long a, long b, long c, long d, long e) { return 0; }
long _ZNKSt13runtime_error4whatEv(long a, long b, long c, long d, long e) { return 0; }
long _ZNKSt6__ndk112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE7compareEmmPKcm(long a, long b, long c, long d, long e) { return 0; }
long _ZNKSt6__ndk114error_category10equivalentERKNS_10error_codeEi(long a, long b, long c, long d, long e) { return 0; }
long _ZNKSt6__ndk114error_category10equivalentEiRKNS_15error_conditionE(long a, long b, long c, long d, long e) { return 0; }
long _ZNKSt6__ndk114error_category23default_error_conditionEi(long a, long b, long c, long d, long e) { return 0; }
long _ZNKSt6__ndk115error_condition7messageEv(long a, long b, long c, long d, long e) { return 0; }
long _ZNKSt6__ndk119__shared_weak_count13__get_deleterERKSt9type_info(long a, long b, long c, long d, long e) { return 0; }
long _ZNKSt6__ndk120__vector_base_commonILb1EE20__throw_length_errorEv(long a, long b, long c, long d, long e) { return 0; }
long _ZNKSt6__ndk120__vector_base_commonILb1EE20__throw_out_of_rangeEv(long a, long b, long c, long d, long e) { return 0; }
long _ZNKSt6__ndk121__basic_string_commonILb1EE20__throw_length_errorEv(long a, long b, long c, long d, long e) { return 0; }
long _ZNKSt6__ndk123__match_any_but_newlineIcE6__execERNS_7__stateIcEE(long a, long b, long c, long d, long e) { return 0; }
long _ZNKSt6__ndk16locale4nameEv(long a, long b, long c, long d, long e) { return 0; }
long _ZNKSt6__ndk16locale9use_facetERNS0_2idE(long a, long b, long c, long d, long e) { return 0; }
long _ZNKSt6__ndk18ios_base6getlocEv(long a, long b, long c, long d, long e) { return 0; }
long _ZNKSt9exception4whatEv(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt11logic_errorC2EPKc(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt12length_errorD1Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt13runtime_errorC1EPKc(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt13runtime_errorC2ERKNSt6__ndk112basic_stringIcNS0_11char_traitsIcEENS0_9allocatorIcEEEE(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt13runtime_errorD1Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt13runtime_errorD2Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk111__call_onceERVmPvPFvS2_E(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk111regex_errorC1ENS_15regex_constants10error_typeE(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk111regex_errorD1Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk112__next_primeEm(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk112bad_weak_ptrD1Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE5eraseEmm(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE6appendEPKc(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE6appendEPKcm(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE6assignEPKc(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE6insertEmPKc(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE6insertEmPKcm(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE6insertEmmc(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE6resizeEmc(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE7replaceEmmPKc(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEE9push_backEc(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEEC1ERKS5_(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEEC1ERKS5_mmRKS4_(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEED2Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEEaSERKS5_(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk112basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEEaSEc(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk113basic_istreamIcNS_11char_traitsIcEEED0Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk113basic_istreamIcNS_11char_traitsIcEEED1Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk113basic_ostreamIcNS_11char_traitsIcEEE3putEc(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk113basic_ostreamIcNS_11char_traitsIcEEE5flushEv(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk113basic_ostreamIcNS_11char_traitsIcEEE6sentryC1ERS3_(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk113basic_ostreamIcNS_11char_traitsIcEEE6sentryD1Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk113basic_ostreamIcNS_11char_traitsIcEEED0Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk113basic_ostreamIcNS_11char_traitsIcEEED1Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk113basic_ostreamIcNS_11char_traitsIcEEED2Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk113basic_ostreamIcNS_11char_traitsIcEEElsEb(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk113basic_ostreamIcNS_11char_traitsIcEEElsEd(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk113basic_ostreamIcNS_11char_traitsIcEEElsEi(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk113basic_ostreamIcNS_11char_traitsIcEEElsEl(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk113basic_ostreamIcNS_11char_traitsIcEEElsEm(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk113random_deviceC1ERKNS_12basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEEE(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk113random_deviceD1Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk113random_deviceclEv(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk114basic_iostreamIcNS_11char_traitsIcEEED0Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk114basic_iostreamIcNS_11char_traitsIcEEED1Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk114basic_iostreamIcNS_11char_traitsIcEEED2Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk114error_categoryD2Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk115__get_classnameEPKcb(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk115basic_streambufIcNS_11char_traitsIcEEE4syncEv(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk115basic_streambufIcNS_11char_traitsIcEEE5imbueERKNS_6localeE(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk115basic_streambufIcNS_11char_traitsIcEEE5uflowEv(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk115basic_streambufIcNS_11char_traitsIcEEE6setbufEPcl(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk115basic_streambufIcNS_11char_traitsIcEEE6xsgetnEPcl(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk115basic_streambufIcNS_11char_traitsIcEEE6xsputnEPKcl(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk115basic_streambufIcNS_11char_traitsIcEEE9showmanycEv(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk115basic_streambufIcNS_11char_traitsIcEEEC2Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk115basic_streambufIcNS_11char_traitsIcEEED2Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk116generic_categoryEv(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk119__shared_weak_count14__release_weakEv(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk119__shared_weak_count4lockEv(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk119__shared_weak_countD2Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk120__get_collation_nameEPKc(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk14coutE(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk15ctypeIcE2idE(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk15mutex4lockEv(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk15mutex6unlockEv(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk15mutexD1Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk15stollERKNS_12basic_stringIcNS_11char_traitsIcEENS_9allocatorIcEEEEPmi(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk16chrono12system_clock3nowEv(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk16localeC1ERKS0_(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk16localeC1Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk16localeD1Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk17collateIcE2idE(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk18ios_base33__set_badbit_and_consider_rethrowEv(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk18ios_base4initEPv(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk18ios_base5clearEj(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk19basic_iosIcNS_11char_traitsIcEEED2Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk19to_stringEi(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk19to_stringEj(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk19to_stringEl(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk19to_stringEm(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk19to_stringEx(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt6__ndk1plIcNS_11char_traitsIcEENS_9allocatorIcEEEENS_12basic_stringIT_T0_T1_EEPKS6_RKS9_(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt9exceptionD1Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZNSt9exceptionD2Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZSt9terminatev(long a, long b, long c, long d, long e) { return 0; }
long _ZTIN13mediaplatform14ErrorConditionE(long a, long b, long c, long d, long e) { return 0; }
long _ZTIN13mediaplatform17DatabaseStatementE(long a, long b, long c, long d, long e) { return 0; }
long _ZTIN13mediaplatform9OperationE(long a, long b, long c, long d, long e) { return 0; }
long _ZTINSt6__ndk111regex_errorE(long a, long b, long c, long d, long e) { return 0; }
long _ZTINSt6__ndk112bad_weak_ptrE(long a, long b, long c, long d, long e) { return 0; }
long _ZTINSt6__ndk113basic_istreamIcNS_11char_traitsIcEEEE(long a, long b, long c, long d, long e) { return 0; }
long _ZTINSt6__ndk113basic_ostreamIcNS_11char_traitsIcEEEE(long a, long b, long c, long d, long e) { return 0; }
long _ZTINSt6__ndk114basic_iostreamIcNS_11char_traitsIcEEEE(long a, long b, long c, long d, long e) { return 0; }
long _ZTINSt6__ndk114error_categoryE(long a, long b, long c, long d, long e) { return 0; }
long _ZTINSt6__ndk115basic_streambufIcNS_11char_traitsIcEEEE(long a, long b, long c, long d, long e) { return 0; }
long _ZTINSt6__ndk119__shared_weak_countE(long a, long b, long c, long d, long e) { return 0; }
long _ZTISt12length_error(long a, long b, long c, long d, long e) { return 0; }
long _ZTISt13runtime_error(long a, long b, long c, long d, long e) { return 0; }
long _ZTISt9exception(long a, long b, long c, long d, long e) { return 0; }
long _ZTVN10__cxxabiv117__class_type_infoE(long a, long b, long c, long d, long e) { return 0; }
long _ZTVN10__cxxabiv120__si_class_type_infoE(long a, long b, long c, long d, long e) { return 0; }
long _ZTVN10__cxxabiv121__vmi_class_type_infoE(long a, long b, long c, long d, long e) { return 0; }
long _ZTVN13mediaplatform12PropertyListE(long a, long b, long c, long d, long e) { return 0; }
long _ZTVN13mediaplatform8FilePathE(long a, long b, long c, long d, long e) { return 0; }
long _ZTVNSt6__ndk112bad_weak_ptrE(long a, long b, long c, long d, long e) { return 0; }
long _ZTVNSt6__ndk113basic_ostreamIcNS_11char_traitsIcEEEE(long a, long b, long c, long d, long e) { return 0; }
long _ZTVSt12length_error(long a, long b, long c, long d, long e) { return 0; }
long _ZTVSt9exception(long a, long b, long c, long d, long e) { return 0; }
long _ZThn16_NSt6__ndk114basic_iostreamIcNS_11char_traitsIcEEED0Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZThn16_NSt6__ndk114basic_iostreamIcNS_11char_traitsIcEEED1Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZTv0_n24_NSt6__ndk113basic_istreamIcNS_11char_traitsIcEEED0Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZTv0_n24_NSt6__ndk113basic_istreamIcNS_11char_traitsIcEEED1Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZTv0_n24_NSt6__ndk113basic_ostreamIcNS_11char_traitsIcEEED0Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZTv0_n24_NSt6__ndk113basic_ostreamIcNS_11char_traitsIcEEED1Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZTv0_n24_NSt6__ndk114basic_iostreamIcNS_11char_traitsIcEEED0Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZTv0_n24_NSt6__ndk114basic_iostreamIcNS_11char_traitsIcEEED1Ev(long a, long b, long c, long d, long e) { return 0; }
long _ZdlPv(long a, long b, long c, long d, long e) { return 0; }
long _Znwm(long a, long b, long c, long d, long e) { return 0; }
long __CFConstantStringClassReference(long a, long b, long c, long d, long e) { return 0; }
long __cxa_allocate_exception(long a, long b, long c, long d, long e) { return 0; }
long __cxa_begin_catch(long a, long b, long c, long d, long e) { return 0; }
long __cxa_end_catch(long a, long b, long c, long d, long e) { return 0; }
long __cxa_free_exception(long a, long b, long c, long d, long e) { return 0; }
long __cxa_get_exception_ptr(long a, long b, long c, long d, long e) { return 0; }
long __cxa_guard_abort(long a, long b, long c, long d, long e) { return 0; }
long __cxa_guard_acquire(long a, long b, long c, long d, long e) { return 0; }
long __cxa_guard_release(long a, long b, long c, long d, long e) { return 0; }
long __cxa_rethrow(long a, long b, long c, long d, long e) { return 0; }
long __cxa_throw(long a, long b, long c, long d, long e) { return 0; }
long __dynamic_cast(long a, long b, long c, long d, long e) { return 0; }
long __gxx_personality_v0(long a, long b, long c, long d, long e) { return 0; }
long deflate(long a, long b, long c, long d, long e) { return 0; }
long deflateEnd(long a, long b, long c, long d, long e) { return 0; }
long deflateInit2_(long a, long b, long c, long d, long e) { return 0; }
long kCFAbsoluteTimeIntervalSince1970(long a, long b, long c, long d, long e) { return 0; }
long kCFAllocatorDefault(long a, long b, long c, long d, long e) { return 0; }
long kCFAllocatorNull(long a, long b, long c, long d, long e) { return 0; }
long kCFBooleanFalse(long a, long b, long c, long d, long e) { return 0; }
long kCFBooleanTrue(long a, long b, long c, long d, long e) { return 0; }
long kCFLocaleLanguageCode(long a, long b, long c, long d, long e) { return 0; }
long kCFNull(long a, long b, long c, long d, long e) { return 0; }
long kCFTypeArrayCallBacks(long a, long b, long c, long d, long e) { return 0; }
long kCFTypeDictionaryKeyCallBacks(long a, long b, long c, long d, long e) { return 0; }
long kCFTypeDictionaryValueCallBacks(long a, long b, long c, long d, long e) { return 0; }
long kCFTypeSetCallBacks(long a, long b, long c, long d, long e) { return 0; }
