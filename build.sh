#!/usr/bin/env bash
# Shortcut: ./build.sh [dev|quick|debug|profile|check|release|bench|deps|help] is wrentool build (src/tools/wrentool/builder).
# Every other step: ./build/wrentool <command> (help lists them).
cd "$(dirname "$0")" && mkdir -p build && formula build --emit-obj --collection wb=src --collection trame=ext/gui_toolkit/src --collection vendor=ext/gui_toolkit/vendor src/tools/wrentool -o build/wrentool.o && cc -no-pie build/wrentool.o -lm -ldl -lpthread -o build/wrentool && rm -f build/wrentool.o && exec ./build/wrentool build "$@"
