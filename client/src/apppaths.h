#pragma once

#include <QString>

namespace apppaths {

QString appDataDirectory();
QString filesDirectory();
QString tempDirectory();
QString databasePath();
QString externalDirectory();
void clearExternalCopies();
QString stagingDirectory();
void clearStaging();
void removeStagedFile(const QString& path);
QString settingsFilePath();

}  // namespace apppaths