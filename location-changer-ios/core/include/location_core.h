// The Rust library in ../src. Every function blocks. Those that return int return an LCResult and, on failure,
// write a short technical detail into `message`.
#ifndef LOCATION_CORE_H
#define LOCATION_CORE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

enum LCResult {
    LCResultOK = 0,
    LCResultPairing = 1,
    LCResultUnreachable = 2,
    LCResultImageNeeded = 3,
    LCResultImage = 4,
    LCResultLost = 5,
};

typedef struct LCSession LCSession;

int lc_check_pairing(const uint8_t *bytes, size_t length, char *message, size_t capacity);

int lc_open(const uint8_t *pairing, size_t pairing_length, const char *address,
            const uint16_t *ports, size_t port_count, const char *image_folder, bool cryptex,
            LCSession **out, char *message, size_t capacity);

int lc_set(const LCSession *session, double latitude, double longitude, char *message, size_t capacity);

int lc_clear(const LCSession *session, char *message, size_t capacity);

void lc_close(LCSession *session);

#endif
