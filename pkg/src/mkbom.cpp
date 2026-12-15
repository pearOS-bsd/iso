// mkbom of pearOS: makes the bill of materials of a folder, with the command line of the Mac's /usr/bin/mkbom.
// SPDX-License-Identifier: BSD-2-Clause

#include "bom.h"

#include <cstdio>
#include <cstring>
#include <string>
#include <vector>

int main(int argc, char** argv)
{
    bool root = false;
    std::vector<std::string> names;
    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "-u"))
            root = true;
        else if (!strcmp(argv[i], "-i") || !strcmp(argv[i], "-s"))
            continue;
        else
            names.push_back(argv[i]);
    }
    if (names.size() != 2) {
        fprintf(stderr, "usage: mkbom [-u] [-s] source_directory bom_file\n");
        return 1;
    }
    std::vector<bom::Entry> entries;
    std::string error;
    if (!bom::scan(names[0], entries, error)) {
        fprintf(stderr, "mkbom: %s\n", error.c_str());
        return 1;
    }
    if (root) {
        for (bom::Entry& e : entries)
            e.uid = e.gid = 0;
    }
    if (!bom::write(names[1], entries, error)) {
        fprintf(stderr, "mkbom: %s\n", error.c_str());
        return 1;
    }
    return 0;
}
