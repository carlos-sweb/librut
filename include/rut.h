#ifndef RUT_H
#define RUT_H

#include <stddef.h>
#include <stdint.h>

#if defined(_WIN32) || defined(__CYGWIN__)
#  if defined(RUT_STATIC)
#    define RUT_API
#  elif defined(RUT_BUILD_SHARED)
#    define RUT_API __declspec(dllexport)
#  else
#    define RUT_API __declspec(dllimport)
#  endif
#elif defined(__GNUC__) || defined(__clang__)
#  define RUT_API __attribute__((visibility("default")))
#else
#  define RUT_API
#endif

#ifdef __cplusplus
extern "C" {
#endif

RUT_API uint8_t rut_dv(const char *s, size_t len);

#ifdef __cplusplus
}
#endif

#endif
