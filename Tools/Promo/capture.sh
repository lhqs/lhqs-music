#!/bin/bash
set -eu
cd "$(dirname "$0")"
app=../../App
build="$app/.build/debug"
if [ ! -d "$build/GRDB.build" ]; then swift build --package-path "$app" --target Features; fi
mkdir -p .build/{src,art}
# Compile isolated copies to inject sample data, without changing the shipped app.
for f in "$app"/Sources/Core/*/*.swift "$app"/Sources/Features/{*,*/*}.swift; do
 sed -e '/^import Core$/d' -e 's/public private(set)/public internal(set)/g' -e 's/private var selectedItem: SidebarItem? = .allTracks/private var selectedItem: SidebarItem? = .albums/' "$f" > ".build/src/${f##*/}"
done
swiftc -swift-version 6 -parse-as-library -whole-module-optimization -I "$build/Modules" -I "$app/.build/checkouts/GRDB.swift/Sources/GRDBSQLite" -target "$(uname -m)-apple-macosx14.0" .build/src/*.swift Plates.swift "$build"/GRDB.build/*.swift.o -lsqlite3 -o .build/plates
.build/plates
