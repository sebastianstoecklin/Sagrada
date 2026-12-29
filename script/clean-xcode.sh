#!/usr/bin/env bash
cd "$(dirname "$0")/.."
source ./script/setup.sh

./script/check-uncommitted-files.sh

rm -rf ~/Library/Developer/Xcode/DerivedData/Sagrada-*
rm -rf ./.xcode-build

rm -rf xcode/sagrada.xcodeproj
./script/generate.sh
