#ifndef VOICE_HARBOR_BLUE_H
#define VOICE_HARBOR_BLUE_H

#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

// Returns NULL on success; the caller takes ownership of either the audio
// buffer or the error string and must use the matching release function.
char *vh_blue_render(const char *directory, const char *text, const char *language, const char *voice,
                     uint8_t **audio, size_t *audio_size);
void vh_blue_free_audio(uint8_t *audio, size_t audio_size);
void vh_blue_free_error(char *error);

#ifdef __cplusplus
}
#endif
#endif
