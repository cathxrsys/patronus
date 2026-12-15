SQLCipher Community v4.18.0 (LICENSE.md). The archive contains only sqlite3.c
and sqlite3.h generated from the upstream tag, no executable code.
Source https://codeload.github.com/sqlcipher/sqlcipher/tar.gz/refs/tags/v4.18.0
SHA-256 1df02d1b346fa27feaf2da2cb2c0d8209e788248e461ec288718aa5d3e9643e5

    ./configure --with-tempstore=yes
    make sqlite3.c
    tar --sort=name --owner=0 --group=0 --mtime='@0' -cJf sqlcipher-4.18.0.tar.xz sqlite3.c sqlite3.h

Qt SQLite driver sources from qtbase v6.11.1, src/plugins/sqldrivers/sqlite
(https://github.com/qt/qtbase/tree/v6.11.1/src/plugins/sqldrivers/sqlite).
See LGPL-3.0-only.txt and Qt's licensing terms. The private Qt SQL headers
must match the Qt installation. CMake renames the classes for static builds.
