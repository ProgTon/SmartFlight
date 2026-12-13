#!/usr/bin/env bash
set -e

SRC="/home/antonk/repos/SmartFlight"
DST="/mnt/c/Program Files (x86)/World of Warcraft/_forever_/Interface/AddOns/SmartFlight"

mkdir -p "$DST"
cp -f "$SRC"/*.toc "$SRC"/*.lua "$SRC"/*.tga "$SRC"/*.blp "$SRC"/*.xml "$DST"/ 2>/dev/null || true

echo "Synced SmartFlight to $DST"