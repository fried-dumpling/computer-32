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
    // dldr -disk: write the output as a disk image instead of a flat file
    bool disk = false;

    // disk image format (external/file/file.py, img.bin): a list of records
    // [tag:4][data:512], tag = block number, always little-endian.
    constexpr size_t DISK_BLOCK_SIZE = 512;
    constexpr size_t DISK_TAG_SIZE = 4;

    // img -> blocks 0, 1, 2, ... (the last block padded with zeros, at least one block)
    inline void formatDisk(std::vector<u8>& img) {
        size_t blocks = (img.size() + DISK_BLOCK_SIZE - 1) / DISK_BLOCK_SIZE;
        if (blocks == 0)
            blocks = 1;
        img.resize(blocks * DISK_BLOCK_SIZE, 0);

        std::vector<u8> out;
        out.reserve(blocks * (DISK_TAG_SIZE + DISK_BLOCK_SIZE));
        for (size_t b = 0; b < blocks; b++) {
            u32 tag = (u32)b;
            for (size_t i = 0; i < DISK_TAG_SIZE; i++)
                out.push_back((u8)(tag >> (8 * i)));
            auto first = img.cbegin() + b * DISK_BLOCK_SIZE;
            out.insert(out.end(), first, first + DISK_BLOCK_SIZE);
        }
        img.swap(out);
    }

    // first image is the boot image
    inline bool load(std::vector<u8>&out, const std::vector<Image>& in) {
        for (int i = 0; i < origin; i++) {
            out.push_back(0);
        }
        
        format_data::Endian endian = bigEndian ? format_data::Endian::BIG : format_data::Endian::LITTLE;
        for (auto it = in.cbegin(); it != in.cend(); it++)
            it->getRaw(out, endian);

        if (disk)
            formatDisk(out);

        return true;
    }
}

#endif