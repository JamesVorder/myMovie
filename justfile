# Build and launch myMovie
run: build
    open myMovie.app

build:
    mkdir -p myMovie.app/Contents/MacOS
    swiftc -target arm64-apple-macosx14.0 -swift-version 5 -suppress-warnings Movie.swift Project.swift Style.swift Fonts.swift Editor.swift -o myMovie.app/Contents/MacOS/myMovie
    cp Info.plist myMovie.app/Contents/
    codesign --force --sign - myMovie.app

test:
    mkdir -p .build test
    swiftc -target arm64-apple-macosx14.0 -swift-version 5 -suppress-warnings Movie.swift Project.swift Style.swift Fonts.swift Test.swift -o .build/test
    .build/test

# Package a clean, optimized Apple silicon build for distribution.
dmg:
    #!/bin/bash
    set -euo pipefail
    mkdir -p .build
    stage=$(mktemp -d .build/package.XXXXXX)
    trap 'rm -rf "$stage"' EXIT
    version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
    name="myMovie-$version-arm64.dmg"
    app="$stage/volume/myMovie.app"
    mkdir -p "$app/Contents/MacOS"
    swiftc -O -target arm64-apple-macosx14.0 -swift-version 5 -suppress-warnings Movie.swift Project.swift Style.swift Fonts.swift Editor.swift -o "$app/Contents/MacOS/myMovie"
    cp Info.plist "$app/Contents/"
    codesign --force --sign - "$app"
    codesign --verify --strict "$app"
    ln -s /Applications "$stage/volume/Applications"
    hdiutil create -quiet -volname "myMovie $version" -srcfolder "$stage/volume" -fs HFS+ -format UDZO "$stage/$name"
    hdiutil verify -quiet "$stage/$name"
    mv "$stage/$name" .build/
    cd .build
    shasum -a 256 "$name" > "$name.sha256"
