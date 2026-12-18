#ifndef TAG_BRIDGE_H
#define TAG_BRIDGE_H

#ifdef __cplusplus
extern "C" {
#endif

/// Opaque handle to an opened audio file.
typedef struct TBFile TBFile;

/// Opens a file for tag reading/writing. Returns NULL when the format is not supported or the file is unreadable.
TBFile *_Nullable tb_open(const char *_Nonnull path);
void tb_close(TBFile *_Nullable file);

/// Number of values stored under a property key (ARTIST, TITLE, GENRE, ALBUMARTIST...).
int tb_value_count(TBFile *_Nonnull file, const char *_Nonnull key);
/// UTF-8 value; free it with tb_free_string.
char *_Nullable tb_value(TBFile *_Nonnull file, const char *_Nonnull key, int index);
void tb_free_string(char *_Nullable s);

/// Replaces all values of a key (count == 0 removes the key). Returns 1 on success.
int tb_set_values(TBFile *_Nonnull file, const char *_Nonnull key, const char *_Nonnull const *_Nullable values, int count);
/// Number of embedded pictures (cover art).
int tb_picture_count(TBFile *_Nonnull file);
/// Replaces embedded pictures with one front cover; written by tb_save. Returns 1 when the format can store it.
int tb_set_front_cover(TBFile *_Nonnull file, const void *_Nonnull data, int size, const char *_Nonnull mimeType);

/// Writes changes to disk. Returns 1 on success.
int tb_save(TBFile *_Nonnull file);

/// Reads length (ms) and bitrate (kbit/s) of an audio file. Returns 1 on success.
int tb_audio_properties(const char *_Nonnull path, int *_Nonnull lengthMs, int *_Nonnull bitrate);

#ifdef __cplusplus
}
#endif

#endif
