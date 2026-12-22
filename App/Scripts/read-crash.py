#!/usr/bin/env python3
"""Names the functions in the stack of a crash that a problem report holds ("The last crash, as iOS reported it").

usage: App/Scripts/read-crash.py <binary> [report.txt]
  binary: the app's from the same build, out of its .ipa (Payload/Mudlet.app/Mudlet), or for lines of code as well its
  dSYM's (Mudlet.app.dSYM/Contents/Resources/DWARF/Mudlet). The report comes from the file, or else standard input.

Prints the report's crash with each of Mudlet's frames named. Fails if the binary is another build's, by its UUID.
Needs llvm-symbolizer and llvm-objdump, which LLVM and Swift's toolchains for Linux have, or on a Mac atos and dwarfdump.
"""
import re
import shutil
import subprocess
import sys

# Where a 64-bit iOS app's __TEXT segment is linked, which a report's offsets are from
TEXT = 0x100000000
FRAME = re.compile(r"^\s*(\d+) Mudlet \+ 0x([0-9a-f]+)$")
UUID = re.compile(r"[0-9A-F]{8}(?:-[0-9A-F]{4}){3}-[0-9A-F]{12}")


def run(*command, given=None):
    return subprocess.run(command, input=given, check=True, capture_output=True, text=True).stdout


def binary_uuid(binary):
    if shutil.which("dwarfdump") and shutil.which("atos"):
        said = run("dwarfdump", "--uuid", binary)
    else:
        said = run("llvm-objdump", "--macho", "--private-headers", binary)
        said = said[said.index("LC_UUID"):]
    return UUID.search(said).group()


def names(binary, offsets):
    """The function of each offset, and its file and line where the binary has them"""
    if shutil.which("atos"):
        return run("atos", "-arch", "arm64", "-o", binary, "-l", hex(TEXT),
                   *[hex(TEXT + o) for o in offsets]).splitlines()
    said = run("llvm-symbolizer", "--output-style=GNU", "--no-inlines", f"--obj={binary}",
               given="".join(f"{hex(TEXT + o)}\n" for o in offsets)).splitlines()
    pairs = [(said[i], said[i + 1]) for i in range(0, len(said) - 1, 2)]
    functions = "\n".join(name for name, _ in pairs)
    if shutil.which("swift-demangle"):
        functions = run("swift-demangle", "--simplified", given=functions)
    return [name if place.startswith("??") else f"{name} at {place}"
            for name, (_, place) in zip(functions.splitlines(), pairs)]


def main():
    if len(sys.argv) not in (2, 3):
        sys.exit(__doc__.strip())
    binary = sys.argv[1]
    if len(sys.argv) == 3:
        with open(sys.argv[2], encoding="utf-8") as f:
            report = f.read()
    else:
        report = sys.stdin.read()
    start = report.find("The last crash, as iOS reported it:")
    if start < 0:
        sys.exit("read-crash: the report holds no crash")
    crash = report[start:].split("\n\n", 1)[0].splitlines()
    reported = next((UUID.search(line).group() for line in crash if re.match(r"\s*Mudlet [0-9A-F]{8}-", line)), None)
    if reported and binary_uuid(binary) != reported:
        sys.exit(f"read-crash: {binary} is build {binary_uuid(binary)}, the crash's is {reported}")
    # Each frame but the first is of where its call returns to, which may be the next line, or function: the call is
    # before it
    offsets = [int(m.group(2), 16) - (m.group(1) != "0") for m in map(FRAME.match, crash) if m]
    named = iter(names(binary, offsets) if offsets else [])
    for line in crash:
        print(f"{line}  {next(named)}" if FRAME.match(line) else line)


if __name__ == "__main__":
    main()
