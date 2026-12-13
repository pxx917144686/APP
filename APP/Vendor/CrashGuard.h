#ifndef CrashGuard_h
#define CrashGuard_h

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

void CGInstall(const char *logPath);

BOOL CGRun(void (^work)(void), int32_t * _Nullable signalOut);

int32_t CGRunLastCaughtSignal(void);

void CGSelfTestNullDeref(void);
void CGSelfTestAbort(void);

NS_ASSUME_NONNULL_END

#endif
