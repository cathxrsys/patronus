#pragma once

#include <QSqlDatabase>
#include <functional>

namespace cipherstore {
// All handles are owned by the database thread. Never return an open handle
// until the codec and the first authenticated page have been checked.
bool open(QSqlDatabase& db, const QString& path, const QByteArray& pass,
          bool create = false, bool readOnly = false);
void close(QSqlDatabase& db);
bool verify(const QString& path, const QByteArray& pass);
bool replace(QSqlDatabase& db, const QByteArray& current,
             const QByteArray& next,
             const std::function<bool(QSqlDatabase&)>& prepare = {});
}  // namespace cipherstore
