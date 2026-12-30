#!/bin/bash
# pack-libs.sh APP: puts the libraries of Homebrew into the app, so it runs on a Mac without them.
# libkrunfw is opened by its name when the image is built (image.blood). All need macOS 27, like Homebrew's.
set -euo pipefail
contents=$1/Contents
brew=/opt/homebrew/opt
mkdir -p "$contents/Frameworks" "$contents/Resources/licenses"
for lib in libkrun@1/lib/libkrun.1 libkrunfw@5/lib/libkrunfw.5 molten-vk/lib/libMoltenVK libepoxy/lib/libepoxy.0; do
    from=$brew/$lib.dylib to=$contents/Frameworks/$(basename "$lib").dylib
    cp -L "$from" "$to"
    chmod 644 "$to"
    for license in "$brew/${lib%%/*}"/{LICENSE*,COPYING*}; do
        [ ! -e "$license" ] || cp "$license" "$contents/Resources/licenses/${lib%%/*}-$(basename "$license")"
    done
done
for file in "$contents"/Frameworks/*.dylib "$contents/MacOS/bloovm"; do
    otool -L "$file" | awk '/^\t\/opt\/homebrew/ {print $1}' | while read -r old; do
        install_name_tool -change "$old" "@executable_path/../Frameworks/$(basename "$old")" "$file" 2>/dev/null
    done
    case $file in *.dylib)
        install_name_tool -id "@executable_path/../Frameworks/$(basename "$file")" "$file" 2>/dev/null
        codesign --force --sign - "$file" 2>/dev/null ;;
    esac
    if otool -L "$file" | tail -n +2 | grep /opt/homebrew; then echo "$file still needs Homebrew" >&2; exit 1; fi
done
