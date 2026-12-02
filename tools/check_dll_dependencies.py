"""List the DLL imports of every executable/DLL in a Windows build folder and flag any that a
clean Windows 10/11 installation does not provide.

Usage (from the project root):  python tools/check_dll_dependencies.py build/windows
Exit 0 = every import is a Windows system DLL or is shipped in the folder; 1 = something is missing.

A DLL counts as "system" when it is an API set (api-ms-*/ext-ms-*) or exists in System32 and is
not a known redistributable that only appears there after installing extra software (MSVC
runtime, MinGW runtime, DirectX extras...). Standard library only.
"""
import os
import struct
import sys

# Present in System32 on many developer PCs, but NOT part of a clean Windows installation.
NOT_IN_CLEAN_WINDOWS = {
    "vcruntime140.dll", "vcruntime140_1.dll", "msvcp140.dll", "msvcp140_1.dll", "msvcp140_2.dll",
    "msvcp140_atomic_wait.dll", "msvcp140_codecvt_ids.dll", "concrt140.dll", "vccorlib140.dll",
    "vcomp140.dll", "msvcr120.dll", "msvcp120.dll", "msvcr110.dll", "msvcp110.dll", "msvcr100.dll",
    "msvcp100.dll", "libstdc++-6.dll", "libgcc_s_seh-1.dll", "libwinpthread-1.dll",
    "d3dcompiler_43.dll", "xinput1_3.dll", "d3dx9_43.dll", "xaudio2_7.dll",
}


def imports(path):
    data = open(path, "rb").read()
    pe = struct.unpack_from("<I", data, 0x3C)[0]
    if data[pe:pe + 4] != b"PE\0\0":
        return []
    nsec = struct.unpack_from("<H", data, pe + 6)[0]
    opt_size = struct.unpack_from("<H", data, pe + 20)[0]
    opt = pe + 24
    magic = struct.unpack_from("<H", data, opt)[0]
    dd = opt + (112 if magic == 0x20B else 96)
    sections = []
    sec = opt + opt_size
    for i in range(nsec):
        vsize, va, raw_size, raw_ptr = struct.unpack_from("<IIII", data, sec + i * 40 + 8)
        sections.append((va, max(vsize, raw_size), raw_ptr))

    def off(rva):
        for va, size, raw in sections:
            if va <= rva < va + size:
                return rva - va + raw
        return None

    names = []
    for index in (1, 13):  # import table, delay-load import table
        rva, size = struct.unpack_from("<II", data, dd + index * 8)
        if not rva:
            continue
        pos = off(rva)
        step = 20 if index == 1 else 32
        name_field = 12 if index == 1 else 4
        image_base = struct.unpack_from("<Q", data, opt + 24)[0] if magic == 0x20B else struct.unpack_from("<I", data, opt + 28)[0]
        while pos is not None:
            name_rva = struct.unpack_from("<I", data, pos + name_field)[0]
            if name_rva == 0:
                break
            if index == 13 and not (struct.unpack_from("<I", data, pos)[0] & 1):
                name_rva -= image_base  # old-style delay-load descriptors store VAs
            p = off(name_rva)
            if p is not None:
                names.append(data[p:data.index(b"\0", p)].decode("ascii", "replace").lower())
            pos += step
    return sorted(set(names))


def main():
    folder = sys.argv[1] if len(sys.argv) > 1 else "build/windows"
    system32 = os.path.join(os.environ.get("SystemRoot", r"C:\Windows"), "System32")
    shipped = {f.lower() for f in os.listdir(folder)}
    missing_any = False
    for f in sorted(os.listdir(folder)):
        if not f.lower().endswith((".exe", ".dll")):
            continue
        problems, deps = [], imports(os.path.join(folder, f))
        for dep in deps:
            if dep.startswith(("api-ms-", "ext-ms-")) or dep in shipped:
                continue
            if dep in NOT_IN_CLEAN_WINDOWS or not os.path.exists(os.path.join(system32, dep)):
                problems.append(dep)
        status = "OK" if not problems else "NEEDS " + ", ".join(problems)
        print("%-48s %s   [imports: %s]" % (f, status, ", ".join(deps)))
        missing_any = missing_any or bool(problems)
    print("RESULT:", "every dependency is available on clean Windows" if not missing_any else "MISSING DEPENDENCIES")
    return 1 if missing_any else 0


if __name__ == "__main__":
    sys.exit(main())
