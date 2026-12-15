// lsbom of pearOS: lists a bill of materials, with the command line of the Mac's /usr/bin/lsbom.
// SPDX-License-Identifier: BSD-2-Clause

#include "bom.h"

#include <algorithm>
#include <cstdio>
#include <cstring>
#include <string>
#include <vector>

int main(int argc, char** argv)
{
    bool files = true, dirs = true, links = true, names = false, noOwner = false;
    std::vector<std::string> inputs;
    for (int i = 1; i < argc; i++) {
        const char* a = argv[i];
        if (a[0] == '-' && a[1]) {
            for (const char* c = a + 1; *c; c++) {
                switch (*c) {
                case 'f': dirs = links = false; break;
                case 'd': files = links = false; break;
                case 'l': files = dirs = false; break;
                case 's': names = true; break;
                case 'b': case 'c': case 'm': case 'x': break;
                default:
                    fprintf(stderr, "usage: lsbom [-bcfldsx] [-p parameters] [--arch archVal] bom ...\n");
                    return 1;
                }
            }
        } else {
            inputs.push_back(a);
        }
    }
    (void)noOwner;
    if (inputs.empty()) {
        fprintf(stderr, "usage: lsbom [-bcfldsx] [-p parameters] [--arch archVal] bom ...\n");
        return 1;
    }
    int status = 0;
    for (const std::string& file : inputs) {
        std::vector<bom::Entry> entries;
        std::string error;
        if (!bom::read(file, entries, error)) {
            fprintf(stderr, "lsbom: %s\n", error.c_str());
            status = 1;
            continue;
        }
        // the Mac's order: folder by folder, names in byte order
        auto parts = [](const std::string& path) {
            std::vector<std::string> v;
            size_t start = 0;
            for (size_t slash; (slash = path.find('/', start)) != std::string::npos; start = slash + 1)
                v.push_back(path.substr(start, slash - start));
            v.push_back(path.substr(start));
            return v;
        };
        std::stable_sort(entries.begin(), entries.end(), [&](const bom::Entry& a, const bom::Entry& b) { return parts(a.path) < parts(b.path); });
        for (const bom::Entry& e : entries) {
            if (!((e.isDirectory() && dirs) || (e.isLink() && links) || (!e.isDirectory() && !e.isLink() && files)))
                continue;
            if (names) {
                printf("%s\n", e.path.c_str());
            } else if (e.isDirectory()) {
                printf("%s\t%o\t%u/%u\n", e.path.c_str(), e.mode, e.uid, e.gid);
            } else if (e.isLink()) {
                printf("%s\t%o\t%u/%u\t%u\t%u\t%s\n", e.path.c_str(), e.mode, e.uid, e.gid, e.size, e.checksum, e.link.c_str());
            } else {
                printf("%s\t%o\t%u/%u\t%u\t%u\n", e.path.c_str(), e.mode, e.uid, e.gid, e.size, e.checksum);
            }
        }
    }
    return status;
}
