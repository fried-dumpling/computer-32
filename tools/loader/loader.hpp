#ifndef DPICP_LOADER
#define DPICP_LOADER

#include "../common/format.hpp"

namespace loader {
    using u8 = unsigned __int8;
    using u32 = unsigned __int32;

    using Image = format_data::Image;

    int origin = 0;
    // byte order of the output header words (dldr -big / -little, default little).
    // The program bytes are copied as linked (dlnk -big / -little).
    bool bigEndian = false;

    // first image is the boot image
    inline bool load(std::vector<u8>&out, const std::vector<Image>& in) {
        for (int i = 0; i < origin; i++) {
            out.push_back(0);
        }
        
        format_data::Endian endian = bigEndian ? format_data::Endian::BIG : format_data::Endian::LITTLE;
        for (auto it = in.cbegin(); it != in.cend(); it++)
            it->getRaw(out, endian);

        return true;
    }
}

#endif