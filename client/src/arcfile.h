#pragma once
#include <QIODevice>
#include <functional>
#include <memory>

class QSqlDatabase;

namespace arc {
constexpr int Block = 65536;
constexpr int Tag = 16;
constexpr int Header = 25;
constexpr int Key = 32;
inline const QString format =
    QStringLiteral("chacha20poly1305-ietf-chunked-v1");
using Progress = std::function<void(quint64, quint64)>;
QString target(const QString& directory = {});
bool isSecret(const QString& path);
QString secretTarget();
bool managed(const QString& path);
bool validateHeader(const QByteArray& header, quint64 expected);
QByteArray nonce(const QByteArray& prefix, quint64 index);
bool seal(QIODevice& source, const QString& target, QString& encodedKey,
          const Progress& progress = {}, QByteArray* digest = nullptr);
void remember(const QString& path, const QString& encodedKey, quint64 size,
              const QString& name);
void revoke();
QString displayName(const QString& path);
std::unique_ptr<QIODevice> reader(const QString& path);
bool copyOut(const QString& path, const QString& destination);
bool migrate(QSqlDatabase& db, QStringList& created);
bool cleanupLegacy(QSqlDatabase& db);
void forget(const QString& path);
}  // namespace arc
