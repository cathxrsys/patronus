# Link the driver directly. QSQLITE from a plugin directory may silently ignore
# key/rekey, and must never be selected for a profile.
if(Qt6_VERSION VERSION_GREATER_EQUAL 6.10)
    find_package(Qt6 REQUIRED COMPONENTS SqlPrivate)
endif()
set(archive "${CMAKE_CURRENT_SOURCE_DIR}/sqlcipher-4.18.0.tar.xz")
file(SHA256 "${archive}" digest)
if(NOT digest STREQUAL "d9b9e0d89c96568f97513243ed4c4c0159c2307dcddf6b0c93cee6617cfbff6b")
    message(FATAL_ERROR "Unexpected SQLCipher source archive")
endif()
if(NOT EXISTS "${CMAKE_CURRENT_BINARY_DIR}/${digest}")
    file(ARCHIVE_EXTRACT INPUT "${archive}" DESTINATION "${CMAKE_CURRENT_BINARY_DIR}")
    file(TOUCH "${CMAKE_CURRENT_BINARY_DIR}/${digest}")
endif()
add_library(profile_sql STATIC "${CMAKE_CURRENT_BINARY_DIR}/sqlite3.c"
    qsql_sqlite.cpp qsql_sqlite_p.h ../../src/cipherstore.cpp)
set_target_properties(profile_sql PROPERTIES AUTOMOC ON POSITION_INDEPENDENT_CODE ON
    C_VISIBILITY_PRESET hidden CXX_VISIBILITY_PRESET hidden)
target_include_directories(profile_sql PRIVATE "${CMAKE_CURRENT_BINARY_DIR}" .)
target_compile_definitions(profile_sql PRIVATE QT_USE_QSTRINGBUILDER QT_PLUGIN SQLITE_HAS_CODEC
    SQLITE_ENABLE_COLUMN_METADATA SQLITE_TEMP_STORE=3 SQLITE_THREADSAFE=1 SQLITE_OMIT_LOAD_EXTENSION
    SQLITE_EXTRA_INIT=sqlcipher_extra_init SQLITE_EXTRA_SHUTDOWN=sqlcipher_extra_shutdown
    SQLCIPHER_CRYPTO_OPENSSL SQLITE_DQS=0
    QSQLiteDriver=PatronusSqlDriver QSQLiteDriverPrivate=PatronusSqlDriverPrivate
    QSQLiteResult=PatronusSqlResult QSQLiteResultPrivate=PatronusSqlResultPrivate)
target_link_libraries(profile_sql PUBLIC Qt6::Sql PRIVATE Qt6::SqlPrivate)
if(ANDROID)
    target_include_directories(profile_sql PRIVATE "${ANDROID_INCLUDE_DIR}")
    target_link_libraries(profile_sql PRIVATE "${OPENSSL_CRYPTO_LIBRARY}")
else()
    target_link_libraries(profile_sql PRIVATE OpenSSL::Crypto)
endif()
