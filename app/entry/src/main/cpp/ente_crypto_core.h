#ifndef TAUTHH_ENTE_CRYPTO_CORE_H
#define TAUTHH_ENTE_CRYPTO_CORE_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

enum {
    TAUTHH_ENTE_OK = 0,
    TAUTHH_ENTE_AUTH_FAILED = 1,
    TAUTHH_ENTE_RESOURCE_ERROR = 2,
    TAUTHH_ENTE_INVALID = 3,
    TAUTHH_ENTE_TAG_UNSUPPORTED = 4
};
int tauthh_ente_open(const uint8_t *password, size_t password_len, const uint8_t *salt, size_t salt_len,
    const uint8_t *header, size_t header_len, const uint8_t *sealed, size_t sealed_len,
    size_t mem_limit, unsigned long long ops_limit, uint8_t *plain, size_t plain_capacity);
int tauthh_ente_validate(size_t password_len, size_t salt_len, size_t header_len, size_t sealed_len,
    size_t mem_limit, unsigned long long ops_limit);
#ifdef __cplusplus
}
#endif

#endif
