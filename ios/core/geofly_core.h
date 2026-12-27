#pragma once
#include <stddef.h>
#include <stdint.h>

typedef struct GFEngine GFEngine;
typedef void (*GFCallback)(void *_Nullable context, const char *_Nonnull json);

char *_Nullable gf_keys_new(void);
char *_Nullable gf_wireguard_config(const char *_Nonnull keys);
void gf_string_free(char *_Nullable string);

GFEngine *_Nullable gf_engine_new(const char *_Nonnull keys, GFCallback _Nonnull callback, void *_Nullable context);
void gf_engine_set(const GFEngine *_Nonnull engine, const uint8_t *_Nullable pairing, size_t length,
                   const char *_Nullable address, double latitude, double longitude);
void gf_engine_clear(const GFEngine *_Nonnull engine);
void gf_engine_free(GFEngine *_Nullable engine);
