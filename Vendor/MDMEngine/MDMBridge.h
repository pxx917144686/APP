#ifndef MDM_BRIDGE_H
#define MDM_BRIDGE_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef void (*mdm_progress_cb)(void *ctx, uint64_t downloaded, uint64_t total, uint32_t connections);
typedef void (*mdm_done_cb)(void *ctx, int32_t status, const char *error);

void *mdm_start(const char *url, const char *dest, uint32_t connections,
                mdm_progress_cb progress, mdm_done_cb done, void *ctx);
void *mdm_start_resumable(const char *url, const char *dest, uint32_t connections,
                          uint64_t expected_size, uint32_t system_proxy,
                          mdm_progress_cb progress, mdm_done_cb done, void *ctx);
void mdm_discard_state(const char *dest);
void mdm_install_panic_hook(const char *path);
void mdm_cancel(void *engine);
void mdm_free(void *engine);

#ifdef __cplusplus
}
#endif

#endif
