// Bill of materials (.bom): the list of files of an installer package, as the Mac's /usr/bin/mkbom writes it and /usr/bin/lsbom and pkgutil read it.
// SPDX-License-Identifier: BSD-2-Clause
#pragma once

#include <cstdint>
#include <string>
#include <vector>

namespace bom {

struct Entry
{
    std::string path;       // "." for the root, "./usr/bin/tool" below it
    uint16_t mode = 0;      // with the file type bits (0100644, 040755, 0120777)
    uint32_t uid = 0, gid = 0, mtime = 0, size = 0;
    uint32_t checksum = 0;  // `cksum` of a file's contents (of the target of a link)
    std::string link;       // target of a link
    bool isDirectory() const { return (mode & 0170000) == 0040000; }
    bool isLink() const { return (mode & 0170000) == 0120000; }
    bool isFile() const { return (mode & 0170000) == 0100000; }
};

// POSIX cksum(1) of a buffer, the checksum of the Mac's bill of materials.
uint32_t cksum(const void* data, size_t size);
bool cksumFile(const std::string& path, uint32_t& sum, std::string& error);

bool write(const std::string& file, const std::vector<Entry>& entries, std::string& error);
bool read(const std::string& file, std::vector<Entry>& entries, std::string& error);
// The entries of the files of a folder (the root is "."), what `mkbom folder out.bom` records.  `owner`: record uid/gid 0/0 as the package builders do for root.
bool scan(const std::string& folder, std::vector<Entry>& entries, std::string& error);

} // namespace bom
