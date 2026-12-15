// pkgutil of pearOS: asks the receipts of installed packages (var/db/receipts/ID.plist and ID.bom) with the command line of the Mac's /usr/sbin/pkgutil.
// SPDX-License-Identifier: BSD-2-Clause

#include "bom.h"
#include "package.h"

#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <ctime>
#include <dirent.h>
#include <libxml/parser.h>
#include <map>
#include <regex.h>
#include <string>
#include <unistd.h>
#include <vector>

// Binary property list (bplist00), what the Mac's installer writes for a receipt: the top dictionary's strings, integers and dates as text (dates as XML does).
static uint64_t be(const unsigned char* p, size_t n)
{
    uint64_t v = 0;
    while (n--)
        v = v << 8 | *p++;
    return v;
}

static std::map<std::string, std::string> binaryPlist(const std::string& d)
{
    std::map<std::string, std::string> out;
    if (d.size() < 40)
        return out;
    const unsigned char* b = reinterpret_cast<const unsigned char*>(d.data());
    const unsigned char* t = b + d.size() - 32;
    const size_t offsetSize = t[6], refSize = t[7];
    const uint64_t count = be(t + 8, 8), top = be(t + 16, 8), table = be(t + 24, 8);
    if (!offsetSize || !refSize || offsetSize > 8 || refSize > 8 || count > d.size() || table + count * offsetSize > d.size() - 32 || top >= count)
        return out;
    auto at = [&](uint64_t n) { return be(b + table + n * offsetSize, offsetSize); };
    auto text = [&](uint64_t n) -> std::string {
        const uint64_t o = at(n);
        if (o >= d.size())
            return "";
        const unsigned char m = b[o];
        const unsigned type = m >> 4;
        uint64_t len = m & 15, start = o + 1;
        if (type != 0 && len == 15 && start < d.size()) {
            const size_t w = size_t(1) << (b[start] & 15);
            len = start + 1 + w <= d.size() ? be(b + start + 1, w) : 0;
            start += 1 + w;
        }
        if (type == 5 && start + len <= d.size())
            return d.substr(start, len);
        if (type == 6 && start + len * 2 <= d.size()) {
            std::string u;
            for (uint64_t i = 0; i < len; i++) {
                const uint32_t c = static_cast<uint32_t>(be(b + start + i * 2, 2));
                if (c < 0x80)
                    u += static_cast<char>(c);
                else if (c < 0x800)
                    u += static_cast<char>(0xC0 | c >> 6), u += static_cast<char>(0x80 | (c & 63));
                else
                    u += static_cast<char>(0xE0 | c >> 12), u += static_cast<char>(0x80 | ((c >> 6) & 63)), u += static_cast<char>(0x80 | (c & 63));
            }
            return u;
        }
        if (type == 1 && start <= d.size())
            return std::to_string(static_cast<long long>(be(b + o + 1, size_t(1) << (m & 15))));
        if (type == 3 && o + 9 <= d.size()) {          // seconds since 2001-01-01, a big-endian double
            uint64_t bits = be(b + o + 1, 8);
            double seconds;
            memcpy(&seconds, &bits, 8);
            const time_t when = static_cast<time_t>(seconds) + 978307200;
            char date[32];
            strftime(date, sizeof date, "%Y-%m-%dT%H:%M:%SZ", gmtime(&when));
            return date;
        }
        return "";
    };
    const uint64_t o = at(top);
    if (o >= d.size() || (b[o] >> 4) != 0xD)
        return out;
    uint64_t n = b[o] & 15, start = o + 1;
    if (n == 15 && start < d.size()) {
        const size_t w = size_t(1) << (b[start] & 15);
        n = be(b + start + 1, w);
        start += 1 + w;
    }
    if (start + n * 2 * refSize > d.size())
        return out;
    for (uint64_t i = 0; i < n; i++)
        out[text(be(b + start + i * refSize, refSize))] = text(be(b + start + (n + i) * refSize, refSize));
    return out;
}

static std::map<std::string, std::string> plist(const std::string& path)
{
    std::map<std::string, std::string> out;
    if (FILE* f = fopen(path.c_str(), "rb")) {
        char head[8] = {};
        const size_t got = fread(head, 1, 8, f);
        if (got == 8 && !memcmp(head, "bplist00", 8)) {
            std::string all(head, 8);
            char buf[4096];
            for (size_t k; (k = fread(buf, 1, sizeof buf, f)) > 0;)
                all.append(buf, k);
            fclose(f);
            return binaryPlist(all);
        }
        fclose(f);
    }
    xmlDoc* doc = xmlReadFile(path.c_str(), nullptr, XML_PARSE_NONET | XML_PARSE_NOENT);
    if (!doc)
        return out;
    xmlNode* root = xmlDocGetRootElement(doc);
    xmlNode* dict = nullptr;
    for (xmlNode* n = root ? root->children : nullptr; n; n = n->next) {
        if (n->type == XML_ELEMENT_NODE && !xmlStrcmp(n->name, reinterpret_cast<const xmlChar*>("dict")))
            dict = n;
    }
    std::string key;
    for (xmlNode* n = dict ? dict->children : nullptr; n; n = n->next) {
        if (n->type != XML_ELEMENT_NODE)
            continue;
        xmlChar* text = xmlNodeGetContent(n);
        const std::string value = text ? reinterpret_cast<const char*>(text) : "";
        xmlFree(text);
        if (!xmlStrcmp(n->name, reinterpret_cast<const xmlChar*>("key")))
            key = value;
        else
            out[key] = value;
    }
    xmlFreeDoc(doc);
    return out;
}

static std::string receipts;

static std::vector<std::string> packages()
{
    std::vector<std::string> ids;
    if (DIR* d = opendir(receipts.c_str())) {
        while (const dirent* e = readdir(d)) {
            const std::string name = e->d_name;
            if (name.size() > 6 && name.compare(name.size() - 6, 6, ".plist") == 0)
                ids.push_back(name.substr(0, name.size() - 6));
        }
        closedir(d);
    }
    std::sort(ids.begin(), ids.end());
    return ids;
}

static int usage()
{
    fprintf(stderr, "Usage: pkgutil [--volume PATH] [--pkgs[=REGEX]] [--pkg-info ID] [--files ID] [--only-files] [--only-dirs] [--forget ID]\n");
    return 1;
}

int main(int argc, char** argv)
{
    std::string volume = "/", command, argument, pattern;
    bool onlyFiles = false, onlyDirs = false, havePattern = false;
    for (int i = 1; i < argc; i++) {
        const std::string a = argv[i];
        if (a == "--volume" && i + 1 < argc)
            volume = argv[++i];
        else if (a == "--only-files")
            onlyFiles = true;
        else if (a == "--only-dirs")
            onlyDirs = true;
        else if (a == "--pkgs")
            command = "pkgs";
        else if (a.compare(0, 7, "--pkgs=") == 0 || a.compare(0, 11, "--packages=") == 0)
            command = "pkgs", havePattern = true, pattern = a.substr(a.find('=') + 1);
        else if (a == "--packages")
            command = "pkgs";
        else if (a == "--expand" && i + 2 < argc)
            command = "expand", argument = argv[i + 1], pattern = argv[i + 2], i += 2;
        else if ((a == "--payload-files" || a == "--file-info" || a == "--check-signature") && i + 1 < argc)
            command = a.substr(2), argument = argv[++i];
        else if ((a == "--pkg-info" || a == "--files" || a == "--forget" || a == "--pkg-info-plist" || a == "--lsbom") && i + 1 < argc)
            command = a.substr(2), argument = argv[++i];
        else
            return usage();
    }
    while (volume.size() > 1 && volume.back() == '/')
        volume.pop_back();
    receipts = (volume == "/" ? "" : volume) + "/var/db/receipts";
    if (command == "pkgs") {
        regex_t re;
        if (havePattern && regcomp(&re, pattern.c_str(), REG_EXTENDED | REG_NOSUB) != 0) {
            fprintf(stderr, "pkgutil: bad regular expression\n");
            return 1;
        }
        for (const std::string& id : packages()) {
            if (!havePattern || regexec(&re, id.c_str(), 0, nullptr, 0) == 0)
                printf("%s\n", id.c_str());
        }
        return 0;
    }
    if (command == "check-signature") {
        const int state = cutefish::reef::package::signatureState(argument);
        if (state < 0) {
            fprintf(stderr, "pkgutil: cannot read '%s' as a package\n", argument.c_str());
            return 1;
        }
        const size_t slash = argument.rfind('/');
        printf("Package \"%s\":\n", argument.c_str() + (slash == std::string::npos ? 0 : slash + 1));
        if (state == 0) {
            printf("   Status: no signature\n");
            return 0;
        }
        printf("   Status: signed (certificate chain not evaluated)\n");
        return 0;
    }
    if (command == "expand" || command == "payload-files") {
        std::string error;
        if (command == "expand") {
            if (!cutefish::reef::package::expand(argument, pattern, error)) {
                fprintf(stderr, "pkgutil: %s\n", error.c_str());
                return 1;
            }
            return 0;
        }
        const auto package = cutefish::reef::package::load(argument);
        if (!package) {
            fprintf(stderr, "pkgutil: cannot read '%s' as a package\n", argument.c_str());
            return 1;
        }
        for (const auto& component : package->components) {
            std::vector<std::string> names;
            if (!cutefish::reef::package::payloadFiles(*package, component, names, error)) {
                fprintf(stderr, "pkgutil: %s\n", error.c_str());
                return 1;
            }
            for (const std::string& n : names)
                printf("%s\n", n.c_str());
        }
        return 0;
    }
    if (command == "file-info") {
        std::string path = argument;
        if (path.size() > 1 && path.back() == '/')
            path.pop_back();
        std::string inside = path;
        if (volume != "/" && path.compare(0, volume.size(), volume) == 0)
            inside = path.substr(volume.size());
        bool found = false;
        for (const std::string& id : packages()) {
            std::vector<bom::Entry> entries;
            std::string error;
            if (!bom::read(receipts + "/" + id + ".bom", entries, error))
                continue;
            for (const bom::Entry& e : entries) {
                if (e.path == "." || e.path.compare(2, std::string::npos, inside.substr(1)) != 0)
                    continue;
                const auto p = plist(receipts + "/" + id + ".plist");
                auto get = [&](const char* k) { const auto it = p.find(k); return it == p.end() ? std::string() : it->second; };
                struct tm tm = {};
                long when = 0;
                if (strptime(get("InstallDate").c_str(), "%Y-%m-%dT%H:%M:%SZ", &tm))
                    when = static_cast<long>(timegm(&tm));
                printf("volume: %s\npath: %s\n\npkgid: %s\npkg-version: %s\ninstall-time: %ld\nuid: %u\ngid: %u\nmode: %o\n", volume.c_str(), inside.c_str(), id.c_str(),
                    get("PackageVersion").c_str(), when, e.uid, e.gid, e.mode);
                found = true;
            }
        }
        if (!found)
            printf("volume: %s\npath: %s\n\nNo receipt for '%s'.\n", volume.c_str(), inside.c_str(), inside.c_str());
        return 0;
    }
    if (command.empty() || argument.empty() || argument.find('/') != std::string::npos)
        return usage();
    const std::string base = receipts + "/" + argument;
    if (access((base + ".plist").c_str(), F_OK) != 0) {
        fprintf(stderr, "No receipt for '%s' found at '%s'.\n", argument.c_str(), volume.c_str());
        return 1;
    }
    if (command == "pkg-info") {
        const auto p = plist(base + ".plist");
        auto get = [&](const char* k) { const auto it = p.find(k); return it == p.end() ? std::string() : it->second; };
        struct tm tm = {};
        const std::string date = get("InstallDate");
        long when = 0;
        if (strptime(date.c_str(), "%Y-%m-%dT%H:%M:%SZ", &tm))
            when = static_cast<long>(timegm(&tm));
        printf("package-id: %s\nversion: %s\nvolume: %s\nlocation: %s\ninstall-time: %ld\n", get("PackageIdentifier").c_str(), get("PackageVersion").c_str(), volume.c_str(),
            get("InstallPrefixPath").c_str(), when);
        return 0;
    }
    if (command == "forget") {
        const bool a = unlink((base + ".plist").c_str()) == 0;
        unlink((base + ".bom").c_str());
        if (a)
            printf("Forgot package '%s' on '%s'.\n", argument.c_str(), volume.c_str());
        return a ? 0 : 1;
    }
    if (command == "files" || command == "lsbom") {
        std::vector<bom::Entry> entries;
        std::string error;
        if (!bom::read(base + ".bom", entries, error)) {
            fprintf(stderr, "pkgutil: %s\n", error.c_str());
            return 1;
        }
        for (const bom::Entry& e : entries) {
            if (e.path == "." || (onlyFiles && !e.isFile()) || (onlyDirs && !e.isDirectory()))
                continue;
            printf("%s\n", e.path.c_str() + 2);
        }
        return 0;
    }
    return usage();
}
