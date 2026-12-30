#pragma once

#include <QSqlDatabase>
#include <QVariantList>

namespace secretstore {
bool removeOriginal(const QString& original, const QByteArray& digest);
// Run only on the profile writer. A locked vault can accept a new file using
// its public key without keeping the private key in the application session.
bool initialize(QSqlDatabase& db, const QByteArray& pass, bool firstPassword = false);
bool authenticate(QSqlDatabase& db, const QByteArray& pass, QVariantList& items,
                  const QByteArray* replacement = nullptr);
bool consume(QSqlDatabase& db, const QString& server, const QString& peer,
             quint64 id, const QString& path);
}  // namespace secretstore
