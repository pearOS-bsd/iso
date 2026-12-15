// installer of pearOS: installs an installer package (.pkg) with the command line of the Mac's /usr/sbin/installer, and records the receipt where the Mac does
// (var/db/receipts/IDENTIFIER.plist).  The reading of the archive is package.cpp (reef-src).  README.md.
// SPDX-License-Identifier: BSD-2-Clause

#include "package.h"
#include "bom.h"

#include <cerrno>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <ctime>
#include <filesystem>
#include <map>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

using namespace cutefish::reef;

static std::string xml(const std::string& text)
{
    std::string out;
    for (const char c : text)
        out += c == '&' ? "&amp;" : c == '<' ? "&lt;" : c == '>' ? "&gt;" : std::string(1, c);
    return out;
}

// preinstall and postinstall get the arguments the Mac's installer gives: the package, the folder of the component, the volume, the root of the system.
static bool script(const std::string& folder, const char* name, const package::Package& package, const std::string& location, const std::string& volume)
{
    const std::string path = folder + "/" + name;
    if (access(path.c_str(), F_OK) != 0)
        return true;
    fflush(stdout);
    const pid_t pid = fork();
    if (pid == 0) {
        setenv("PACKAGE_PATH", package.path.c_str(), 1);
        setenv("SCRIPT_NAME", name, 1);
        setenv("INSTALLER_TEMP", folder.c_str(), 1);
        if (chdir(folder.c_str()) == 0)
            execl(path.c_str(), path.c_str(), package.path.c_str(), location.c_str(), volume.c_str(), "/", static_cast<char*>(nullptr));
        fprintf(stderr, "installer: %s: %s\n", name, strerror(errno));
        _exit(127);
    }
    int status = 0;
    if (pid < 0 || waitpid(pid, &status, 0) != pid)
        return false;
    return WIFEXITED(status) && WEXITSTATUS(status) == 0;
}

static bool receipt(const package::Package& package, const package::Component& component, const std::string& root, std::string& error)
{
    const std::string& identifier = component.identifier;
    if (identifier.empty() || identifier[0] == '.' || identifier.find('/') != std::string::npos) {
        error = "The package identifier cannot be recorded.";
        return false;
    }
    const std::string folder = root + "/var/db/receipts";
    std::error_code code;
    std::filesystem::create_directories(folder, code);
    char date[32];
    const time_t now = time(nullptr);
    strftime(date, sizeof date, "%Y-%m-%dT%H:%M:%SZ", gmtime(&now));
    std::string prefix = component.location;
    while (!prefix.empty() && prefix.front() == '/')
        prefix.erase(0, 1);
    while (!prefix.empty() && prefix.back() == '/')
        prefix.pop_back();
    if (prefix.empty())
        prefix = "/";
    const std::string path = folder + "/" + identifier + ".plist";
    FILE* out = fopen(path.c_str(), "w");
    if (!out) {
        error = path + ": " + strerror(errno);
        return false;
    }
    fprintf(out,
        "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n"
        "<plist version=\"1.0\">\n<dict>\n"
        "\t<key>InstallDate</key>\n\t<date>%s</date>\n"
        "\t<key>InstallPrefixPath</key>\n\t<string>%s</string>\n"
        "\t<key>InstallProcessName</key>\n\t<string>installer</string>\n"
        "\t<key>PackageFileName</key>\n\t<string>%s</string>\n"
        "\t<key>PackageIdentifier</key>\n\t<string>%s</string>\n"
        "\t<key>PackageVersion</key>\n\t<string>%s</string>\n"
        "</dict>\n</plist>\n",
        date, xml(prefix).c_str(), xml(std::filesystem::path(package.path).filename().string()).c_str(), xml(identifier).c_str(), xml(component.version).c_str());
    return fclose(out) == 0;
}

// The bill of materials of a component beside its receipt (var/db/receipts/IDENTIFIER.bom), made from the files as installed: paths relative to the install location.
static bool receiptBom(const package::Package& pkg, const package::Component& component, const std::string& root, const std::vector<std::string>& files, std::string& error)
{
    // the Mac's installer keeps the package's own Bom as the receipt's
    std::string own;
    if (package::readBom(pkg, component, own)) {
        std::filesystem::create_directories(root + "/var/db/receipts");
        if (FILE* f = fopen((root + "/var/db/receipts/" + component.identifier + ".bom").c_str(), "wb")) {
            const bool ok = fwrite(own.data(), 1, own.size(), f) == own.size();
            fclose(f);
            if (ok)
                return true;
        }
    }
    std::string prefix = component.location;
    while (!prefix.empty() && prefix.front() == '/')
        prefix.erase(0, 1);
    while (!prefix.empty() && prefix.back() == '/')
        prefix.pop_back();
    const std::string base = root + (prefix.empty() ? "" : "/" + prefix);
    std::vector<bom::Entry> entries;
    std::map<std::string, bool> seen;
    std::vector<bom::Entry> all;
    bom::Entry top;
    struct stat status;
    if (stat(base.c_str(), &status) != 0) {
        error = base + ": " + strerror(errno);
        return false;
    }
    top.path = ".";
    top.mode = static_cast<uint16_t>(status.st_mode & 0177777);
    top.uid = status.st_uid;
    top.gid = status.st_gid;
    top.mtime = static_cast<uint32_t>(status.st_mtime);
    entries.push_back(top);
    for (std::string name : files) {
        if (!prefix.empty()) {
            if (name.compare(0, prefix.size() + 1, prefix + "/") != 0)
                continue;
            name.erase(0, prefix.size() + 1);
        }
        if (name.empty() || seen[name])
            continue;
        seen[name] = true;
        std::vector<bom::Entry> one;
        const std::string real = base + "/" + name;
        struct stat st;
        if (lstat(real.c_str(), &st) != 0)
            continue;
        bom::Entry e;
        e.path = "./" + name;
        e.mode = static_cast<uint16_t>(st.st_mode & 0177777);
        e.uid = st.st_uid;
        e.gid = st.st_gid;
        e.mtime = static_cast<uint32_t>(st.st_mtime);
        e.size = static_cast<uint32_t>(st.st_size);
        if (S_ISLNK(st.st_mode)) {
            char target[4096];
            const ssize_t n = readlink(real.c_str(), target, sizeof target - 1);
            if (n >= 0) {
                e.link.assign(target, n);
                e.size = static_cast<uint32_t>(n);
                e.checksum = bom::cksum(target, n);
            }
        } else if (S_ISREG(st.st_mode) && !bom::cksumFile(real, e.checksum, error)) {
            return false;
        }
        entries.push_back(e);
    }
    return bom::write(root + "/var/db/receipts/" + component.identifier + ".bom", entries, error);
}

static int usage()
{
    fprintf(stderr, "Usage: installer [-pkginfo] [-verbose] [-allowUntrusted] -pkg <pathToPackage> -target <volume>\n");
    return 1;
}

int main(int argc, char** argv)
{
    std::string path, target;
    bool info = false, verbose = false;
    for (int i = 1; i < argc; i++) {
        const std::string argument = argv[i];
        if ((argument == "-pkg" || argument == "-package") && i + 1 < argc)
            path = argv[++i];
        else if ((argument == "-target" || argument == "-tgt") && i + 1 < argc)
            target = argv[++i];
        else if (argument == "-pkginfo")
            info = true;
        else if (argument == "-verbose" || argument == "-verboseR")
            verbose = true;
        else if (argument != "-allowUntrusted" && argument != "-dumplog")
            return usage();
    }
    if (path.empty() || (target.empty() && !info))
        return usage();
    std::error_code code;
    path = std::filesystem::absolute(path, code).string();
    const auto package = package::load(path);
    if (!package) {
        fprintf(stderr, "installer: Error - the package path specified was invalid: '%s'.\n", path.c_str());
        return 1;
    }
    if (info) {
        printf("%s\n", package->title.c_str());
        return 0;
    }
    std::string root = target;
    if (target == "CurrentUserHomeDirectory") {
        const char* home = getenv("HOME");
        root = home ? home : "";
    }
    struct stat status;
    if (root.empty() || root[0] != '/' || stat(root.c_str(), &status) != 0 || !S_ISDIR(status.st_mode)) {
        fprintf(stderr, "installer: Error - the target volume specified was invalid: '%s'.\n", target.c_str());
        return 1;
    }
    while (root.size() > 1 && root.back() == '/')
        root.pop_back();
    const bool system = root == "/";
    if (system && geteuid() != 0) {
        fprintf(stderr, "installer: Must be run as root to install this package.\n");
        return 1;
    }
    printf("installer: Package name is %s\n", package->title.c_str());
    printf("installer: %s at base path %s\n", "Installing", root.c_str());
    for (const package::Component& component : package->components) {
        char temporary[] = "/tmp/PKInstallSandbox.XXXXXX";
        if (!mkdtemp(temporary)) {
            fprintf(stderr, "installer: %s\n", strerror(errno));
            return 1;
        }
        std::string error;
        std::vector<std::string> files;
        const std::string location = system ? component.location : root + component.location;
        bool done = package::extractScripts(*package, component, temporary, error);
        if (done && !script(temporary, "preinstall", *package, location, root))
            done = false, error = "The preinstall script of " + component.identifier + " failed.";
        if (done)
            done = package::install(*package, component, root, true, files, error);
        if (done && verbose) {
            for (const std::string& file : files)
                printf("installer: ./%s\n", file.c_str());
        }
        if (done && !script(temporary, "postinstall", *package, location, root))
            done = false, error = "The postinstall script of " + component.identifier + " failed.";
        if (done)
            done = receipt(*package, component, root, error) && receiptBom(*package, component, root, files, error);
        std::filesystem::remove_all(temporary, code);
        if (!done) {
            fprintf(stderr, "installer: %s\ninstaller: The install failed.\n", error.c_str());
            return 1;
        }
    }
    printf("installer: The install was successful.\n");
    return 0;
}
