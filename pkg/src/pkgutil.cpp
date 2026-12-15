// pkgutil of pearOS: asks the receipts of installed packages (var/db/receipts/ID.plist and ID.bom) with the command line of the Mac's /usr/sbin/pkgutil.
// SPDX-License-Identifier: BSD-2-Clause

#include "bom.h"

#include <algorithm>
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

static std::map<std::string, std::string> plist(const std::string& path)
{
    std::map<std::string, std::string> out;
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
            if (e.path == "." || (onlyFiles && e.isDirectory()) || (onlyDirs && !e.isDirectory()))
                continue;
            printf("%s\n", e.path.c_str() + 2);
        }
        return 0;
    }
    return usage();
}
