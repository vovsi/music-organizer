#include "TagBridge.h"

#include <cstdlib>
#include <cstring>

#include <taglib/audioproperties.h>
#include <taglib/fileref.h>
#include <taglib/mp4file.h>
#include <taglib/mp4tag.h>
#include <taglib/mpegfile.h>
#include <taglib/tpropertymap.h>
#include <taglib/tstring.h>
#include <taglib/tvariant.h>

#include <string>

struct TBFile {
    std::string path;
    TagLib::FileRef ref;
    TagLib::PropertyMap props;
};

extern "C" {

TBFile *tb_open(const char *path) {
    TagLib::FileRef ref(path, false);
    if (ref.isNull() || ref.file() == nullptr || !ref.file()->isValid()) {
        return nullptr;
    }
    auto *f = new TBFile();
    f->path = path;
    f->ref = ref;
    f->props = ref.file()->properties();
    return f;
}

void tb_close(TBFile *file) { delete file; }

int tb_value_count(TBFile *file, const char *key) {
    auto it = file->props.find(TagLib::String(key, TagLib::String::UTF8));
    return it == file->props.end() ? 0 : static_cast<int>(it->second.size());
}

char *tb_value(TBFile *file, const char *key, int index) {
    auto it = file->props.find(TagLib::String(key, TagLib::String::UTF8));
    if (it == file->props.end() || index < 0 || index >= static_cast<int>(it->second.size())) {
        return nullptr;
    }
    return strdup(it->second[index].to8Bit(true).c_str());
}

void tb_free_string(char *s) { free(s); }

int tb_set_values(TBFile *file, const char *key, const char *const *values, int count) {
    TagLib::String k(key, TagLib::String::UTF8);
    if (count <= 0) {
        file->props.erase(k);
        return 1;
    }
    TagLib::StringList list;
    for (int i = 0; i < count; i++) {
        list.append(TagLib::String(values[i], TagLib::String::UTF8));
    }
    file->props.replace(k, list);
    return 1;
}

int tb_picture_count(TBFile *file) {
    if (file->ref.isNull()) {
        return 0;
    }
    return static_cast<int>(file->ref.file()->complexProperties("PICTURE").size());
}

int tb_set_front_cover(TBFile *file, const void *data, int size, const char *mimeType) {
    if (file->ref.isNull() || size <= 0) {
        return 0;
    }
    TagLib::VariantMap pic;
    pic.insert("data", TagLib::ByteVector(static_cast<const char *>(data), static_cast<unsigned int>(size)));
    pic.insert("mimeType", TagLib::String(mimeType, TagLib::String::UTF8));
    pic.insert("description", TagLib::String());
    pic.insert("pictureType", TagLib::String("Front Cover"));
    return file->ref.file()->setComplexProperties("PICTURE", {pic}) ? 1 : 0;
}

static int save_file(TBFile *file) {
    if (file->ref.isNull()) {
        return 0;
    }
    TagLib::File *f = file->ref.file();
    f->setProperties(file->props);
    if (auto *mp4 = dynamic_cast<TagLib::MP4::File *>(f)) {
        // A genre may also live in the numeric "gnre" atom, which GENRE removal does not touch.
        if (mp4->tag() && !file->props.contains("GENRE")) {
            mp4->tag()->removeItem("gnre");
            mp4->tag()->removeItem("\251gen");
        }
    }
    if (auto *mpeg = dynamic_cast<TagLib::MPEG::File *>(f)) {
        // Like mutagen: write ID3v2.4, keep an existing ID3v1 in sync, never create new tag types.
        int tags = TagLib::MPEG::File::ID3v2;
        if (mpeg->hasID3v1Tag()) {
            tags |= TagLib::MPEG::File::ID3v1;
        }
        return mpeg->save(tags, TagLib::File::StripNone, TagLib::ID3v2::v4, TagLib::File::DoNotDuplicate) ? 1 : 0;
    }
    return f->save() ? 1 : 0;
}

int tb_save(TBFile *file) {
    int ok = save_file(file);
    // Close the stream so the written data reaches disk, then reopen for further use.
    file->ref = TagLib::FileRef();
    file->ref = TagLib::FileRef(file->path.c_str(), false);
    if (!file->ref.isNull()) {
        file->props = file->ref.file()->properties();
    }
    return ok;
}

int tb_audio_properties(const char *path, int *lengthMs, int *bitrate) {
    TagLib::FileRef ref(path, true, TagLib::AudioProperties::Fast);
    if (ref.isNull() || ref.audioProperties() == nullptr) {
        return 0;
    }
    *lengthMs = ref.audioProperties()->lengthInMilliseconds();
    *bitrate = ref.audioProperties()->bitrate();
    return 1;
}

}
