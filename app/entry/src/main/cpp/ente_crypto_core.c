#include "ente_crypto_core.h"

#include <sodium.h>

int tauthh_ente_validate(size_t password_len, size_t salt_len, size_t header_len, size_t sealed_len,
    size_t mem_limit, unsigned long long ops_limit)
{
    return password_len > 0 && password_len <= 1024 &&
        salt_len == crypto_pwhash_SALTBYTES && header_len == crypto_secretstream_xchacha20poly1305_HEADERBYTES &&
        sealed_len >= crypto_secretstream_xchacha20poly1305_ABYTES &&
        sealed_len <= (4U * 1024U * 1024U + crypto_secretstream_xchacha20poly1305_ABYTES) &&
        mem_limit >= 8192 && mem_limit <= (1024U * 1024U * 1024U) && mem_limit % 1024U == 0 &&
        ops_limit >= 1 && ops_limit <= 32 && (uint64_t)mem_limit * ops_limit <= UINT64_C(4294967296);
}

int tauthh_ente_open(const uint8_t *password, size_t password_len, const uint8_t *salt, size_t salt_len,
    const uint8_t *header, size_t header_len, const uint8_t *sealed, size_t sealed_len,
    size_t mem_limit, unsigned long long ops_limit, uint8_t *plain, size_t plain_capacity)
{
    if (!tauthh_ente_validate(password_len, salt_len, header_len, sealed_len, mem_limit, ops_limit) ||
        plain_capacity < sealed_len - crypto_secretstream_xchacha20poly1305_ABYTES || plain == NULL) {
        return TAUTHH_ENTE_INVALID;
    }
    if (sodium_init() < 0) {
        return TAUTHH_ENTE_RESOURCE_ERROR;
    }
    uint8_t key[crypto_secretstream_xchacha20poly1305_KEYBYTES] = {0};
    if (crypto_pwhash(key, sizeof key, (const char *)password, password_len, salt, ops_limit, mem_limit,
                  crypto_pwhash_ALG_ARGON2ID13) != 0) {
        sodium_memzero(key, sizeof key);
        return TAUTHH_ENTE_RESOURCE_ERROR;
    }
    crypto_secretstream_xchacha20poly1305_state state;
    const int init = crypto_secretstream_xchacha20poly1305_init_pull(&state, header, key);
    sodium_memzero(key, sizeof key);
    unsigned long long plain_len = 0;
    unsigned char tag = 0;
    const int opened = init == 0 ?
        crypto_secretstream_xchacha20poly1305_pull(&state, plain, &plain_len, &tag, sealed, sealed_len, NULL, 0) : -1;
    sodium_memzero(&state, sizeof state);
    if (opened != 0 || plain_len != sealed_len - crypto_secretstream_xchacha20poly1305_ABYTES) {
        sodium_memzero(plain, plain_capacity);
        return TAUTHH_ENTE_AUTH_FAILED;
    }
    // Ente v1 is one authenticated message. Older official backups omit FINAL.
    if (tag != crypto_secretstream_xchacha20poly1305_TAG_FINAL &&
        tag != crypto_secretstream_xchacha20poly1305_TAG_MESSAGE) {
        sodium_memzero(plain, plain_capacity);
        return TAUTHH_ENTE_TAG_UNSUPPORTED;
    }
    return TAUTHH_ENTE_OK;
}
