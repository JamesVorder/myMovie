run: build
    open myMovie.app

build:
    mkdir -p myMovie.app/Contents/MacOS
    swiftc -swift-version 5 -suppress-warnings Movie.swift Editor.swift -o myMovie.app/Contents/MacOS/myMovie
    cp Info.plist myMovie.app/Contents/
    codesign --force --sign - myMovie.app

test:
    mkdir -p .build
    swiftc -swift-version 5 -suppress-warnings Movie.swift Test.swift -o .build/test
    .build/test
