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
