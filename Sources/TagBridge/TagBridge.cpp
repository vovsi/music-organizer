#include "TagBridge.h"

#include <cstdlib>
#include <cstring>

#include <taglib/fileref.h>
#include <taglib/mpegfile.h>
#include <taglib/tpropertymap.h>
#include <taglib/tstring.h>

struct TBFile {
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

int tb_save(TBFile *file) {
    TagLib::File *f = file->ref.file();
    f->setProperties(file->props);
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

}
