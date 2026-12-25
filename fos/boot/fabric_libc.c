#include <stddef.h>
#include <stdint.h>

extern double fabric_strlen(const char *text);
extern double fabric_strcmp(const char *left, const char *right);
extern double fabric_strncmp(const char *left, const char *right, double limit);

size_t strlen(const char *text) {
    return (size_t)fabric_strlen(text);
}

int strcmp(const char *left, const char *right) {
    return (int)fabric_strcmp(left, right);
}

int strncmp(const char *left, const char *right, size_t limit) {
    return (int)fabric_strncmp(left, right, (double)limit);
}
