// SPDX-FileCopyrightText: 2026 Reion Wong <reionwong@gmail.com>
// SPDX-License-Identifier: BSD-3-Clause
//
// Reconstructed from the published binary.
// Modified for pearOS: the scripts of a component and installation of the whole payload into a volume.
// Installer packages: a xar archive, with a cpio archive of files in each component.

#pragma once

#include <cstdint>
#include <functional>
#include <optional>
#include <string>
#include <vector>

namespace cutefish::reef::package {

// A file of the xar archive.
struct Section
{
    uint64_t offset = 0;
    uint64_t length = 0;
    std::string encoding;
};

struct Component
{
    std::string identifier;
    std::string version;
    std::string location;
    Section payload;
    bool hasPayload = false;
    bool hasScripts = false;
    bool hasBom = false;
    Section bom;            // the Bom of the component: the bill of materials the package builder made
    Section scripts;        // the Scripts archive of the component (length 0: none)
};

struct Package
{
    std::string path;
    std::string title;
    std::string version;
    std::vector<Component> components;
};

// What a package puts into the Applications folder.
struct Contents
{
    std::vector<std::string> applications;
    // Files meant for elsewhere.
    uint64_t skipped = 0;
    bool hasScripts = false;
    std::string error;
    bool list = false;                // Modified for pearOS: also collect every name of the archive
    std::vector<std::string> names;
};

// Modified for pearOS: 1 signed (certificates not evaluated), 0 unsigned, -1 not a flat package.
int signatureState(const std::string& path);
// Nothing for what is not an installer package.
std::optional<Package> load(const std::string& path);
Contents contents(const Package& package);
// Puts the applications into the folder; `progress` gets the bytes of the payload read so far.
Contents extract(const Package& package, const std::string& folder, const std::function<void(uint64_t)>& progress);

// Modified for pearOS: all the files of one component under `root` (a volume), as the Mac's installer does; false with `error` set when it cannot.
// `protect`: nothing but directories is written under System, bin, sbin and usr (except usr/local), as System Integrity Protection does.
bool install(const Package& package, const Component& component, const std::string& root, bool protect, std::vector<std::string>& files, std::string& error);
// The Scripts archive of a component into `folder`.
bool extractScripts(const Package& package, const Component& component, const std::string& folder, std::string& error);

// Modified for pearOS: the names of the files of a payload; the members of a flat package into a new folder.
bool payloadFiles(const Package& package, const Component& component, std::vector<std::string>& names, std::string& error);
bool readBom(const Package& package, const Component& component, std::string& data);
bool expand(const std::string& path, const std::string& folder, std::string& error);

} // namespace cutefish::reef::package
