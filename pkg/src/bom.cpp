// Bill of materials: reader and writer.  The layout (a "BOMStore" of numbered blocks, a table of named trees) is the one that the Mac's tools read.
// SPDX-License-Identifier: BSD-2-Clause

#include "bom.h"

#include <algorithm>
#include <cerrno>
#include <cstdio>
#include <cstring>
#include <dirent.h>
#include <map>
#include <sys/stat.h>
#include <unistd.h>

namespace bom {

uint32_t cksum(const void* data, size_t size)
{
    static uint32_t table[256];
    if (!table[1]) {
        for (uint32_t i = 0; i < 256; i++) {
            uint32_t c = i << 24;
            for (int k = 0; k < 8; k++)
                c = c & 0x80000000u ? (c << 1) ^ 0x04C11DB7u : c << 1;
            table[i] = c;
        }
    }
    uint32_t crc = 0;
    const unsigned char* p = static_cast<const unsigned char*>(data);
    for (size_t i = 0; i < size; i++)
        crc = (crc << 8) ^ table[(crc >> 24) ^ p[i]];
    for (uint64_t n = size; n; n >>= 8)
        crc = (crc << 8) ^ table[(crc >> 24) ^ (n & 0xff)];
    return ~crc;
}

bool cksumFile(const std::string& path, uint32_t& sum, std::string& error)
{
    FILE* in = fopen(path.c_str(), "rb");
    if (!in) {
        error = path + ": " + strerror(errno);
        return false;
    }
    static uint32_t table[256];
    if (!table[1]) {
        for (uint32_t i = 0; i < 256; i++) {
            uint32_t c = i << 24;
            for (int k = 0; k < 8; k++)
                c = c & 0x80000000u ? (c << 1) ^ 0x04C11DB7u : c << 1;
            table[i] = c;
        }
    }
    uint32_t crc = 0;
    uint64_t total = 0;
    unsigned char buffer[65536];
    for (size_t n; (n = fread(buffer, 1, sizeof buffer, in)) > 0;) {
        for (size_t i = 0; i < n; i++)
            crc = (crc << 8) ^ table[(crc >> 24) ^ buffer[i]];
        total += n;
    }
    const bool bad = ferror(in);
    fclose(in);
    if (bad) {
        error = path + ": read error";
        return false;
    }
    for (uint64_t n = total; n; n >>= 8)
        crc = (crc << 8) ^ table[(crc >> 24) ^ (n & 0xff)];
    sum = ~crc;
    return true;
}

// ---- writing

namespace {

struct Out
{
    std::string bytes;
    void u8(uint32_t v) { bytes += static_cast<char>(v); }
    void u16(uint32_t v) { u8(v >> 8); u8(v); }
    void u32(uint32_t v) { u16(v >> 16); u16(v); }
    void text(const std::string& s) { bytes += s; }
};

struct Store
{
    std::vector<std::string> blocks = {std::string()};  // block 0 is empty
    uint32_t add(const std::string& data)
    {
        blocks.push_back(data);
        return static_cast<uint32_t>(blocks.size() - 1);
    }
};

std::string tree(uint32_t child, uint32_t count)
{
    Out o;
    o.text("tree");
    o.u32(1);
    o.u32(child);
    o.u32(4096);
    o.u32(count);
    o.u8(0);
    return o.bytes;
}

std::string emptyLeaf()
{
    Out o;
    o.u16(1);
    o.u16(0);
    o.u32(0);
    o.u32(0);
    return o.bytes;
}

std::vector<std::string> split(const std::string& path)
{
    std::vector<std::string> parts;
    size_t start = 0;
    while (start <= path.size()) {
        const size_t slash = path.find('/', start);
        parts.push_back(path.substr(start, slash == std::string::npos ? std::string::npos : slash - start));
        if (slash == std::string::npos)
            break;
        start = slash + 1;
    }
    return parts;
}

} // namespace

bool write(const std::string& file, const std::vector<Entry>& given, std::string& error)
{
    std::vector<Entry> entries = given;
    std::stable_sort(entries.begin(), entries.end(), [](const Entry& a, const Entry& b) { return split(a.path) < split(b.path); });
    if (entries.empty() || entries.front().path != ".") {
        error = "a bill of materials needs the root entry \".\"";
        return false;
    }
    std::map<std::string, uint32_t> ids;
    Store store;
    std::vector<std::pair<uint32_t, uint32_t>> records;  // (path info, file) per path, in the order of the ids
    for (size_t n = 0; n < entries.size(); n++) {
        const Entry& e = entries[n];
        const uint32_t id = static_cast<uint32_t>(n + 1);
        uint32_t parent = 0;
        std::string name = e.path;
        if (n > 0) {
            const size_t slash = e.path.rfind('/');
            if (slash == std::string::npos || e.path.compare(0, 2, "./") != 0) {
                error = "bad path: " + e.path;
                return false;
            }
            const auto up = ids.find(e.path.substr(0, slash));
            if (up == ids.end()) {
                error = "no parent for " + e.path;
                return false;
            }
            parent = up->second;
            name = e.path.substr(slash + 1);
        }
        ids[e.path] = id;
        Out file2;
        file2.u32(parent);
        file2.text(name);
        file2.u8(0);
        const uint32_t fileBlock = store.add(file2.bytes);
        Out info;
        info.u8(e.isDirectory() ? 2 : e.isLink() ? 3 : (e.mode & 0170000) == 0100000 ? 1 : 4);
        info.u8(1);
        info.u16(0x0f);
        info.u16(e.mode);
        info.u32(e.uid);
        info.u32(e.gid);
        info.u32(e.mtime);
        info.u32(e.isDirectory() ? 0 : e.size);
        info.u8(1);
        info.u32(e.isDirectory() ? 0 : e.checksum);
        info.u32(e.isLink() ? static_cast<uint32_t>(e.link.size() + 1) : 0);
        if (e.isLink()) {
            info.text(e.link);
            info.u8(0);
        }
        const uint32_t info2 = store.add(info.bytes);
        Out info1;
        info1.u32(id);
        info1.u32(info2);
        records.push_back({store.add(info1.bytes), fileBlock});
    }
    // The tree is searched by (parent, name) as the Mac's tools do: the leaves are in that order, not in the order of the ids.
    {
        std::vector<size_t> order(records.size());
        std::vector<std::pair<uint32_t, std::string>> keys(records.size());
        for (size_t n = 0; n < entries.size(); n++) {
            const std::string& pa = entries[n].path;
            const size_t slash = pa.rfind('/');
            keys[n] = {n == 0 ? 0 : ids[pa.substr(0, slash)], n == 0 ? pa : pa.substr(slash + 1)};
            order[n] = n;
        }
        std::stable_sort(order.begin(), order.end(), [&](size_t a, size_t b) { return keys[a] < keys[b]; });
        std::vector<std::pair<uint32_t, uint32_t>> sorted;
        for (size_t n : order)
            sorted.push_back(records[n]);
        records = sorted;
    }
    // leaves of the Paths tree, linked forward and back; a root above them when there are several
    const size_t perLeaf = 128;
    std::vector<size_t> leafAt;
    const size_t leaves = (records.size() + perLeaf - 1) / perLeaf;
    const uint32_t firstLeaf = static_cast<uint32_t>(store.blocks.size());
    std::vector<uint32_t> leafBlocks;
    for (size_t l = 0; l < leaves; l++)
        leafBlocks.push_back(firstLeaf + static_cast<uint32_t>(l));
    for (size_t l = 0; l < leaves; l++) {
        const size_t from = l * perLeaf, to = std::min(records.size(), from + perLeaf);
        Out o;
        o.u16(1);
        o.u16(static_cast<uint32_t>(to - from));
        o.u32(l + 1 < leaves ? leafBlocks[l + 1] : 0);
        o.u32(l > 0 ? leafBlocks[l - 1] : 0);
        for (size_t i = from; i < to; i++) {
            o.u32(records[i].first);
            o.u32(records[i].second);
        }
        store.add(o.bytes);
    }
    uint32_t root = leafBlocks[0];
    if (leaves > 1) {
        Out o;
        o.u16(0);
        o.u16(static_cast<uint32_t>(leaves));
        o.u32(0);
        o.u32(0);
        for (size_t l = 0; l < leaves; l++) {
            const size_t last = std::min(records.size(), (l + 1) * perLeaf) - 1;
            o.u32(leafBlocks[l]);
            o.u32(records[last].second);
        }
        root = store.add(o.bytes);
    }
    const uint32_t paths = store.add(tree(root, static_cast<uint32_t>(entries.size())));
    Out bomInfo;
    bomInfo.u32(1);
    bomInfo.u32(static_cast<uint32_t>(entries.size()));
    bomInfo.u32(0);
    const uint32_t infoBlock = store.add(bomInfo.bytes);
    const uint32_t hlLeaf = store.add(emptyLeaf()), hlTree = store.add(tree(hlLeaf, 0));
    const uint32_t sizeLeaf = store.add(emptyLeaf()), sizeTree = store.add(tree(sizeLeaf, 0));
    const uint32_t vLeaf = store.add(emptyLeaf()), vTree = store.add(tree(vLeaf, 0));
    Out vindex;
    vindex.u32(1);
    vindex.u32(vTree);
    vindex.u32(0);
    vindex.u8(0);
    const uint32_t vindexBlock = store.add(vindex.bytes);
    const std::vector<std::pair<std::string, uint32_t>> vars = {{"BomInfo", infoBlock}, {"Paths", paths}, {"HLIndex", hlTree}, {"VIndex", vindexBlock}, {"Size64", sizeTree}};

    // layout: header, blocks, index, variables
    Out body;
    std::vector<std::pair<uint32_t, uint32_t>> table(store.blocks.size());
    for (size_t i = 1; i < store.blocks.size(); i++) {
        table[i] = {static_cast<uint32_t>(512 + body.bytes.size()), static_cast<uint32_t>(store.blocks[i].size())};
        body.text(store.blocks[i]);
    }
    Out index;
    index.u32(static_cast<uint32_t>(store.blocks.size()));
    for (const auto& t : table) {
        index.u32(t.first);
        index.u32(t.second);
    }
    for (int i = 0; i < 128; i++)  // room for the blocks that the Mac's tools add
        index.u32(0);
    Out v;
    v.u32(static_cast<uint32_t>(vars.size()));
    for (const auto& var : vars) {
        v.u32(var.second);
        v.u8(static_cast<uint32_t>(var.first.size()));
        v.text(var.first);
    }
    Out out;
    out.text("BOMStore");
    out.u32(1);
    out.u32(static_cast<uint32_t>(store.blocks.size() - 1));
    const uint32_t indexOffset = static_cast<uint32_t>(512 + body.bytes.size());
    out.u32(indexOffset);
    out.u32(static_cast<uint32_t>(index.bytes.size()));
    out.u32(indexOffset + static_cast<uint32_t>(index.bytes.size()));
    out.u32(static_cast<uint32_t>(v.bytes.size()));
    out.bytes.resize(512, '\0');
    out.text(body.bytes);
    out.text(index.bytes);
    out.text(v.bytes);
    FILE* f = fopen(file.c_str(), "wb");
    if (!f) {
        error = file + ": " + strerror(errno);
        return false;
    }
    const bool ok = fwrite(out.bytes.data(), 1, out.bytes.size(), f) == out.bytes.size();
    if (fclose(f) != 0 || !ok) {
        error = file + ": " + strerror(errno);
        return false;
    }
    return true;
}

// ---- reading

namespace {

struct In
{
    const std::string& d;
    size_t at;
    bool bad = false;
    uint32_t u8() { if (at + 1 > d.size()) { bad = true; return 0; } return static_cast<unsigned char>(d[at++]); }
    uint32_t u16() { const uint32_t a = u8(); return a << 8 | u8(); }
    uint32_t u32() { const uint32_t a = u16(); return a << 16 | u16(); }
};

struct Image
{
    std::string data;
    std::vector<std::pair<uint32_t, uint32_t>> blocks;
    bool block(uint32_t n, std::string& out) const
    {
        if (n == 0 || n >= blocks.size())
            return false;
        const auto& b = blocks[n];
        if (static_cast<uint64_t>(b.first) + b.second > data.size())
            return false;
        out = data.substr(b.first, b.second);
        return true;
    }
};

} // namespace

bool read(const std::string& file, std::vector<Entry>& entries, std::string& error)
{
    Image im;
    FILE* f = fopen(file.c_str(), "rb");
    if (!f) {
        error = file + ": " + strerror(errno);
        return false;
    }
    char buffer[65536];
    for (size_t n; (n = fread(buffer, 1, sizeof buffer, f)) > 0;)
        im.data.append(buffer, n);
    fclose(f);
    if (im.data.size() < 32 || im.data.compare(0, 8, "BOMStore") != 0) {
        error = file + ": not a bill of materials";
        return false;
    }
    In h{im.data, 16};
    const uint32_t indexOffset = h.u32(), indexLength = h.u32(), varsOffset = h.u32(), varsLength = h.u32();
    if (static_cast<uint64_t>(indexOffset) + indexLength > im.data.size() || static_cast<uint64_t>(varsOffset) + varsLength > im.data.size()) {
        error = file + ": truncated";
        return false;
    }
    In ix{im.data, indexOffset};
    const uint32_t count = ix.u32();
    if (count > indexLength / 8) {
        error = file + ": bad block table";
        return false;
    }
    for (uint32_t i = 0; i < count; i++) {
        const uint32_t a = ix.u32(), l = ix.u32();
        im.blocks.push_back({a, l});
    }
    In vr{im.data, varsOffset};
    const uint32_t vars = vr.u32();
    uint32_t pathsBlock = 0;
    for (uint32_t i = 0; i < vars && !vr.bad; i++) {
        const uint32_t idx = vr.u32(), len = vr.u8();
        std::string name;
        for (uint32_t k = 0; k < len; k++)
            name += static_cast<char>(vr.u8());
        if (name == "Paths")
            pathsBlock = idx;
    }
    std::string treeBlock;
    if (!im.block(pathsBlock, treeBlock) || treeBlock.size() < 21 || treeBlock.compare(0, 4, "tree") != 0) {
        error = file + ": no list of paths";
        return false;
    }
    In t{treeBlock, 8};
    uint32_t node = t.u32();
    // down to the first leaf
    for (int depth = 0; depth < 32; depth++) {
        std::string b;
        if (!im.block(node, b) || b.size() < 12) {
            error = file + ": bad node";
            return false;
        }
        In n{b, 0};
        const uint32_t leaf = n.u16(), c = n.u16();
        if (leaf)
            break;
        if (c == 0) {
            error = file + ": empty branch";
            return false;
        }
        n.at = 12;
        node = n.u32();
    }
    std::map<uint32_t, std::pair<uint32_t, std::string>> byId;   // id -> parent, name
    struct Raw { uint32_t id; Entry e; };
    std::vector<Raw> raws;
    for (int guard = 0; node && guard < 1000000; guard++) {
        std::string b;
        if (!im.block(node, b) || b.size() < 12) {
            error = file + ": bad leaf";
            return false;
        }
        In n{b, 0};
        n.u16();
        const uint32_t c = n.u16(), forward = n.u32();
        n.u32();
        for (uint32_t i = 0; i < c; i++) {
            const uint32_t v = n.u32(), k = n.u32();
            if (n.bad) {
                error = file + ": bad leaf";
                return false;
            }
            std::string p1, nm, p2;
            if (!im.block(v, p1) || !im.block(k, nm) || p1.size() < 8 || nm.size() < 5) {
                error = file + ": bad path record";
                return false;
            }
            In a{p1, 0};
            const uint32_t id = a.u32(), info = a.u32();
            if (!im.block(info, p2) || p2.size() < 31) {
                error = file + ": bad path info";
                return false;
            }
            In c2{p2, 0}, nn{nm, 0};
            Raw r;
            r.id = id;
            const uint32_t type = c2.u8();
            c2.u8();
            c2.u16();
            r.e.mode = static_cast<uint16_t>(c2.u16());
            r.e.uid = c2.u32();
            r.e.gid = c2.u32();
            r.e.mtime = c2.u32();
            r.e.size = c2.u32();
            c2.u8();
            r.e.checksum = c2.u32();
            const uint32_t linkLength = c2.u32();
            if (type == 3 && linkLength > 0 && 31 + linkLength <= p2.size())
                r.e.link = p2.substr(31, linkLength - 1);
            const uint32_t parent = nn.u32();
            byId[id] = {parent, nm.substr(4, nm.find('\0', 4) == std::string::npos ? std::string::npos : nm.find('\0', 4) - 4)};
            raws.push_back(r);
        }
        node = forward;
    }
    for (Raw& r : raws) {
        std::string path;
        uint32_t id = r.id;
        for (int depth = 0; id && depth < 4096; depth++) {
            const auto it = byId.find(id);
            if (it == byId.end())
                break;
            path = path.empty() ? it->second.second : it->second.second + "/" + path;
            id = it->second.first;
        }
        r.e.path = path;
        entries.push_back(r.e);
    }
    return true;
}

bool scan(const std::string& folder, std::vector<Entry>& entries, std::string& error)
{
    struct Walk
    {
        std::vector<Entry>& entries;
        std::string& error;
        bool visit(const std::string& real, const std::string& name)
        {
            struct stat st;
            if (lstat(real.c_str(), &st) != 0) {
                error = real + ": " + strerror(errno);
                return false;
            }
            Entry e;
            e.path = name;
            e.mode = static_cast<uint16_t>(st.st_mode & 0177777);
            e.uid = st.st_uid;
            e.gid = st.st_gid;
            e.mtime = static_cast<uint32_t>(st.st_mtime);
            e.size = static_cast<uint32_t>(st.st_size);
            if (S_ISLNK(st.st_mode)) {
                char target[4096];
                const ssize_t n = readlink(real.c_str(), target, sizeof target - 1);
                if (n < 0) {
                    error = real + ": " + strerror(errno);
                    return false;
                }
                e.link.assign(target, n);
                e.size = static_cast<uint32_t>(n);
                e.checksum = cksum(target, n);
            } else if (S_ISREG(st.st_mode) && !cksumFile(real, e.checksum, error)) {
                return false;
            }
            entries.push_back(e);
            if (!S_ISDIR(st.st_mode))
                return true;
            DIR* d = opendir(real.c_str());
            if (!d) {
                error = real + ": " + strerror(errno);
                return false;
            }
            std::vector<std::string> names;
            while (const dirent* de = readdir(d)) {
                if (strcmp(de->d_name, ".") != 0 && strcmp(de->d_name, "..") != 0)
                    names.push_back(de->d_name);
            }
            closedir(d);
            std::sort(names.begin(), names.end());
            for (const std::string& n : names) {
                if (!visit(real + "/" + n, name + "/" + n))
                    return false;
            }
            return true;
        }
    } walk{entries, error};
    return walk.visit(folder, ".");
}

} // namespace bom
