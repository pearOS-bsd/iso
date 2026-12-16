// lsbom of pearOS: lists a bill of materials, with the command line of the Mac's /usr/bin/lsbom.
// SPDX-License-Identifier: BSD-2-Clause

#include "bom.h"

#include <algorithm>
#include <cstdio>
#include <cstring>
#include <string>
#include <grp.h>
#include <pwd.h>
#include <ctime>
#include <vector>

int main(int argc, char** argv)
{
    bool files = true, dirs = true, links = true, names = false, noOwner = false;
    std::vector<std::string> inputs;
    std::string params;
    for (int i = 1; i < argc; i++) {
        const char* a = argv[i];
        if (!strcmp(a, "-p") && i + 1 < argc) {
            params = argv[++i];
        } else if (!strncmp(a, "--arch", 6)) {
            if (!a[6] && i + 1 < argc)
                i++;
        } else if (a[0] == '-' && a[1]) {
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
            if (!params.empty()) {
                std::string line;
                for (size_t k = 0; k < params.size(); k++) {
                    if (k)
                        line += '\t';
                    char buf[64];
                    switch (params[k]) {
                    case 'f': line += e.path; break;
                    case 'F': line += "\"" + e.path + "\""; break;
                    case 'm': snprintf(buf, sizeof buf, "%o", e.mode); line += buf; break;
                    case 'M': {
                        char s[12] = "---------- ";
                        s[0] = e.isDirectory() ? 'd' : e.isLink() ? 'l' : '-';
                        const char* rwx = "rwxrwxrwx";
                        for (int b = 0; b < 9; b++)
                            if (e.mode & (0400 >> b))
                                s[1 + b] = rwx[b];
                        if (e.mode & 04000) s[3] = (e.mode & 0100) ? 's' : 'S';
                        if (e.mode & 02000) s[6] = (e.mode & 010) ? 's' : 'S';
                        if (e.mode & 01000) s[9] = (e.mode & 1) ? 't' : 'T';
                        line += s;
                        break;
                    }
                    case 'u': snprintf(buf, sizeof buf, "%u", e.uid); line += buf; break;
                    case 'g': snprintf(buf, sizeof buf, "%u", e.gid); line += buf; break;
                    case 'U': { const passwd* pw = getpwuid(e.uid); snprintf(buf, sizeof buf, "%u", e.uid); line += pw ? pw->pw_name : buf; break; }
                    case 'G': { const group* gr = getgrgid(e.gid); snprintf(buf, sizeof buf, "%u", e.gid); line += gr ? gr->gr_name : buf; break; }
                    // the Mac prints nothing of size, time and checksum for a folder
                    case 's': case 'S': if (!e.isDirectory()) { snprintf(buf, sizeof buf, "%u", e.size); line += buf; } break;
                    case 't': if (!e.isDirectory()) { snprintf(buf, sizeof buf, "%u", e.mtime); line += buf; } break;
                    case 'T': {
                        if (e.isDirectory())
                            break;
                        const time_t when = e.mtime;
                        struct tm tm;
                        localtime_r(&when, &tm);
                        strftime(buf, sizeof buf, "%a %b %e %H:%M:%S %Y", &tm);
                        line += buf;
                        break;
                    }
                    case 'c': if (!e.isDirectory()) { snprintf(buf, sizeof buf, "%u", e.checksum); line += buf; } break;
                    case 'l': line += e.link; break;
                    case 'L': snprintf(buf, sizeof buf, "\t%o", e.mode); line += (e.link.empty() ? "" : "\"" + e.link + "\"") + buf; break;   // as the Mac prints it: the quoted target, a tab, the mode
                    default: break;
                    }
                }
                printf("%s\n", line.c_str());
            } else if (names) {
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
