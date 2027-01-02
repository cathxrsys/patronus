#include "accountmanager.h"
#include <sodium.h>

#include <corecrypto.h>

#include <QBuffer>
#include <QSet>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QImageReader>
#include <cmath>
#include <QImage>
#include <QPainter>
#include <QStandardPaths>

#include "apppaths.h"
#include "avatarpalette.h"
#include "databasemanager.h"
#include "filepicker.h"
#include "inviteutils.h"
#include "mainsignals.h"
#include "pq.h"
#include "settingsmanager.h"

QVariantList AccountManager::avatarWaveColors(const QString& url) const {
  const QString prefix = QStringLiteral("image://avatars/");
  if (!m_avatarProvider || !url.startsWith(prefix)) return {};
  const auto id = url.mid(prefix.size()).section('?', 0, 0);
  const auto thumbnail = m_avatarProvider->requestImage(
      id + QStringLiteral("?circle=48"), nullptr, {});
  return avatarpalette::waveColors(thumbnail);
}

QString AccountManager::prepareAvatarExport(const QString& url) {
  const QString prefix = QStringLiteral("image://avatars/");
  if (!m_avatarProvider || !url.startsWith(prefix)) return {};
  const QImage image = m_avatarProvider->requestImage(url.mid(prefix.size()), nullptr, {});
  const auto dir = apppaths::externalDirectory();
  if (dir.isEmpty() || !QDir().mkpath(dir)) return {};
  auto file = std::make_unique<QTemporaryFile>(
      QDir(dir).filePath(QStringLiteral("patronus-XXXXXX.png")));
  if (image.isNull() || !file->open() || !image.save(file.get(), "PNG") ||
      !file->flush()) return {};
  file->close();
  avatarExport_ = std::move(file);
  return avatarExport_->fileName();
}

AccountManager::AccountManager(DatabaseManager* db, QObject* parent,
                               SettingsManager* settingsManager,
                               AvatarProvider* avatarProvider)
    : QObject(parent),
      m_db(db),
      m_settingsManager(settingsManager),
      m_avatarProvider(avatarProvider),
      m_settingsService(db) {
  connect(&MainSignals::instance(), &MainSignals::avatarDeleted, this,
          &AccountManager::onAvatarDeleted);
  connect(m_db, &DatabaseManager::databaseClosed, this, [this] {
    for (auto* key : {&privateKeyRaw_, &inviteSecretRaw_}) {
      sodium_memzero(key->data(), key->size());
      key->clear();
    }
    publicKeyRaw_.clear();
    publicKey_.clear();
    discardAvatarSelection();
    clearAvatarExport();
  });
  connect(m_db, &DatabaseManager::databaseOpened, this,
          [this]() { reloadIdentityCache(); });
}

void AccountManager::reloadIdentityCache() {
  publicKeyRaw_ = m_settingsService.loadBlobValue(QStringLiteral("public_key"));
  privateKeyRaw_ =
      m_settingsService.loadBlobValue(QStringLiteral("private_key"));
  inviteSecretRaw_ =
      m_settingsService.loadBlobValue(QStringLiteral("invite_secret"));

  if (publicKeyRaw_.isEmpty()) {
    publicKey_.clear();
    return;
  }

  std::vector<uint8_t> pubkeyVec(publicKeyRaw_.begin(), publicKeyRaw_.end());
  publicKey_ = QString::fromStdString(CoreCrypto::to_hex(pubkeyVec));
}

bool AccountManager::create(const QString& mnemonicphrase) {
  if (!CoreCrypto::mnemonicphrase_check(mnemonicphrase.toStdString())) {
    return false;
  }

  std::vector<uint8_t> seed =
      CoreCrypto::mnemonicphrase_to_seed(mnemonicphrase.toStdString());
  CoreCrypto::SignKeyPair keypair = CoreCrypto::seed_to_keypair(seed);

  m_settingsService.saveBlobValue(
      QStringLiteral("public_key"),
      QByteArray(reinterpret_cast<const char*>(keypair.pubkey.data()),
                 static_cast<int>(keypair.pubkey.size())));
  m_settingsService.saveBlobValue(
      QStringLiteral("private_key"),
      QByteArray(reinterpret_cast<const char*>(keypair.privkey.data()),
                 static_cast<int>(keypair.privkey.size())));

  // Generate the invite secret up front, alongside the identity, so it is
  // present and stable from the very first use (QR, sessions) with no lazy
  // generation racing between paths.
  const std::vector<uint8_t> invite =
      CoreCrypto::random(inviteutils::kInviteSecretSize);
  const QByteArray inviteQ(reinterpret_cast<const char*>(invite.data()),
                           static_cast<int>(invite.size()));
  m_settingsService.saveBlobValue(QStringLiteral("invite_secret"), inviteQ);

  m_db->commitTransaction();

  inviteSecretRaw_ = inviteQ;
  publicKeyRaw_ =
      QByteArray(reinterpret_cast<const char*>(keypair.pubkey.data()),
                 static_cast<int>(keypair.pubkey.size()));
  privateKeyRaw_ =
      QByteArray(reinterpret_cast<const char*>(keypair.privkey.data()),
                 static_cast<int>(keypair.privkey.size()));
  std::vector<uint8_t> pubkeyVec(keypair.pubkey.begin(), keypair.pubkey.end());
  publicKey_ = QString::fromStdString(CoreCrypto::to_hex(pubkeyVec));

  return true;
}

QString AccountManager::getPublicKey() {
  if (publicKey_.isEmpty() && m_db->isOpen()) {
    reloadIdentityCache();
  }
  return publicKey_;
}

QByteArray AccountManager::getPublicKeyRaw() {
  if (publicKeyRaw_.isEmpty() && m_db->isOpen()) {
    reloadIdentityCache();
  }
  return publicKeyRaw_;
}

QByteArray AccountManager::getPrivateKey() {
  if (privateKeyRaw_.isEmpty() && m_db->isOpen()) {
    reloadIdentityCache();
  }
  return privateKeyRaw_;
}

QByteArray AccountManager::getOrCreateInviteSecret() {
  if (inviteSecretRaw_.size() == inviteutils::kInviteSecretSize) {
    return inviteSecretRaw_;
  }

  if (m_db != nullptr && m_db->isOpen()) {
    const QByteArray stored =
        m_settingsService.loadBlobValue(QStringLiteral("invite_secret"));
    if (stored.size() == inviteutils::kInviteSecretSize) {
      inviteSecretRaw_ = stored;
      return stored;
    }
  }

  // Fallback for accounts created before invites existed: generate and persist
  // synchronously (blobvalues), so this exact value is what both the QR and the
  // receiver-side ratchet seed read from now on.
  const std::vector<uint8_t> fresh =
      CoreCrypto::random(inviteutils::kInviteSecretSize);
  const QByteArray secret(reinterpret_cast<const char*>(fresh.data()),
                          static_cast<int>(fresh.size()));
  m_settingsService.saveBlobValue(QStringLiteral("invite_secret"), secret);
  m_db->commitTransaction();
  inviteSecretRaw_ = secret;
  return secret;
}

void AccountManager::rotateInviteSecret() {
  const std::vector<uint8_t> fresh =
      CoreCrypto::random(inviteutils::kInviteSecretSize);
  const QByteArray secret(reinterpret_cast<const char*>(fresh.data()),
                          static_cast<int>(fresh.size()));
  m_settingsService.saveBlobValue(QStringLiteral("invite_secret"), secret);
  m_db->commitTransaction();
  inviteSecretRaw_ = secret;
  emit inviteChanged();
}

QString AccountManager::contactShareString() {
  const QString server =
      m_settingsManager != nullptr
          ? m_settingsManager->getTextSetting(QStringLiteral("serverAddress"))
          : QString();
  return inviteutils::buildContactString(getPublicKeyRaw(),
                                         getOrCreateInviteSecret(), server);
}

QVariantMap AccountManager::parseContactString(const QString& text) const {
  const inviteutils::ParsedContact parsed =
      inviteutils::parseContactString(text);
  QVariantMap map;
  map[QStringLiteral("valid")] = parsed.valid;
  map[QStringLiteral("pubKey")] = parsed.pubkeyHex;
  map[QStringLiteral("server")] = parsed.server;
  map[QStringLiteral("invite")] =
      QString::fromLatin1(parsed.inviteSecret.toHex());
  return map;
}

// Only answer about outstanding IDs offered by this relay. A failed read
// must abort reconciliation, never turn into "all local keys are missing".
QByteArray AccountManager::prekeyInventory(const QByteArray& ids) const {
  constexpr int idSize = 32;
  if (!m_db->isOpen() || publicKeyRaw_.size() != 32 || ids.isEmpty() ||
      ids.size() % idSize || ids.size() > 100 * idSize)
    return {};
  QStringList slotsSql;
  QVariantList params;
  for (int i = 0; i < ids.size(); i += idSize) {
    slotsSql << QStringLiteral("(?)");
    params << ids.mid(i, idSize);
  }
  std::unique_ptr<OQS_KEM, decltype(&OQS_KEM_free)> kem(
      OQS_KEM_new(pq::MLKEM_ALG), OQS_KEM_free);
  if (!kem) return {};
  params << publicKeyRaw_ << int(kem->length_secret_key) << int(kem->length_public_key);
  const auto rows = m_db->select(
      "WITH requested(id) AS (VALUES " + slotsSql.join(',') + ") "
      "SELECT requested.id AS id, p.id IS NOT NULL AS present "
      "FROM requested LEFT JOIN prekeys p ON p.id = requested.id "
      "AND p.ed25519_pub = ? AND length(p.dh_priv) = 32 AND length(p.dh_pub) = 32 "
      "AND length(p.pq_priv) = ? AND length(p.pq_pub) = ?",
      params);
  if (rows.size() != slotsSql.size()) return {};
  QSet<QByteArray> present;
  for (const auto& value : rows) {
    const auto row = value.toMap();
    if (row["present"].toBool()) present.insert(row["id"].toByteArray());
  }
  QByteArray flags;
  for (int i = 0; i < ids.size(); i += idSize)
    flags.append(char(present.contains(ids.mid(i, idSize))));
  return flags;
}

prekeys::PreKey AccountManager::generatePreKey(bool _commit) {
  qDebug() << "[AccountManager] Generating new prekey";
  prekeys::PreKey prekey;

  pqdh::KeyPairs keypairs = pqdh::generate_keypairs();

  prekey.dh_pub = keypairs.dh_pub;
  prekey.pq_pub = keypairs.pq_pk;

  QByteArray ed25519_pubkey = this->getPublicKeyRaw();
  std::vector<uint8_t> ed25519_pubkey_vec(ed25519_pubkey.begin(),
                                          ed25519_pubkey.end());
  prekey.Ed25519_pub = ed25519_pubkey_vec;

  std::vector<uint8_t> to_id;

  to_id.reserve(prekey.dh_pub.size() + prekey.pq_pub.size() +
                prekey.Ed25519_pub.size());
  to_id.insert(to_id.end(), prekey.dh_pub.begin(), prekey.dh_pub.end());
  to_id.insert(to_id.end(), prekey.pq_pub.begin(), prekey.pq_pub.end());
  to_id.insert(to_id.end(), prekey.Ed25519_pub.begin(),
               prekey.Ed25519_pub.end());

  prekey.id = CoreCrypto::sha256(to_id);

  std::vector<uint8_t> to_sign;

  to_sign.reserve(prekey.id.size() + prekey.dh_pub.size() +
                  prekey.pq_pub.size() + prekey.Ed25519_pub.size());
  to_sign.insert(to_sign.end(), prekey.id.begin(), prekey.id.end());
  to_sign.insert(to_sign.end(), prekey.dh_pub.begin(), prekey.dh_pub.end());
  to_sign.insert(to_sign.end(), prekey.pq_pub.begin(), prekey.pq_pub.end());
  to_sign.insert(to_sign.end(), prekey.Ed25519_pub.begin(),
                 prekey.Ed25519_pub.end());

  QByteArray privkey = AccountManager::getPrivateKey();
  std::vector<uint8_t> privkeyVec(privkey.begin(), privkey.end());

  std::vector<uint8_t> signature = CoreCrypto::sign(privkeyVec, to_sign);

  prekey.signature = signature;

  QVariantList params;
  params << QByteArray(reinterpret_cast<const char*>(prekey.id.data()),
                       static_cast<int>(prekey.id.size()))
         << QByteArray(reinterpret_cast<const char*>(prekey.dh_pub.data()),
                       static_cast<int>(prekey.dh_pub.size()))
         << QByteArray(reinterpret_cast<const char*>(prekey.pq_pub.data()),
                       static_cast<int>(prekey.pq_pub.size()))
         << QByteArray(reinterpret_cast<const char*>(prekey.Ed25519_pub.data()),
                       static_cast<int>(prekey.Ed25519_pub.size()))
         << QByteArray(reinterpret_cast<const char*>(prekey.signature.data()),
                       static_cast<int>(prekey.signature.size()))
         << QByteArray(reinterpret_cast<const char*>(keypairs.dh_priv.data()),
                       static_cast<int>(keypairs.dh_priv.size()))
         << QByteArray(reinterpret_cast<const char*>(keypairs.pq_sk.data()),
                       static_cast<int>(keypairs.pq_sk.size()));

  if (!m_db->execute(
      "INSERT INTO prekeys (id, dh_pub, pq_pub, ed25519_pub, signature, "
      "dh_priv, pq_priv) VALUES (?, ?, ?, ?, ?, ?, ?)",
      params)) return {};

  if (_commit) {
    m_db->commitTransaction();
  }

  return prekey;
}

void AccountManager::setContactAvatar(const QString& serverId,
                                      const QString& contactPubKey,
                                      const QByteArray& avatarBlob) {
  if (m_avatarProvider == nullptr) {
    return;
  }

  m_avatarProvider->addAvatar(contactAvatarId(serverId, contactPubKey),
                              avatarBlob);
}

void AccountManager::clearContactAvatar(const QString& serverId,
                                        const QString& contactPubKey) {
  if (m_avatarProvider == nullptr) {
    return;
  }

  m_avatarProvider->removeAvatar(contactAvatarId(serverId, contactPubKey));
}

void AccountManager::selectAvatar() {
  filepicker::pickOpenFile(
      this, tr("Choose avatar"),
      QStandardPaths::writableLocation(QStandardPaths::PicturesLocation),
      QStringLiteral("Images (*.png *.jpg *.jpeg)"),
      [this](const QString& filePath) { editAvatar(filePath); });
}

void AccountManager::editAvatar(const QString& filePath) {
  if (filePath.isEmpty()) return;
  selectedAvatarPath_ = filePath;
  emit avatarSelected(QUrl::fromLocalFile(filePath));
}

void AccountManager::discardAvatarSelection() {
#ifdef Q_OS_ANDROID
  // Both pickers and the camera give the cropper a private working copy.
  // Never remove an original or a file outside the app's temporary tree.
  const QString temp = apppaths::tempDirectory();
  const QString root = temp.isEmpty() ? QString() : QDir(temp).canonicalPath();
  const QFileInfo source(selectedAvatarPath_);
  const QString dir = source.canonicalPath();
  if (!root.isEmpty() && source.canonicalFilePath().startsWith(root + '/') &&
      QFile::remove(selectedAvatarPath_) && dir != root)
    QDir().rmdir(dir);
#endif
  selectedAvatarPath_.clear();
}

bool AccountManager::saveAvatarCrop(double centerX, double centerY, double zoom,
                                    int turns) {
  if (selectedAvatarPath_.isEmpty() || !std::isfinite(centerX) ||
      !std::isfinite(centerY) || !std::isfinite(zoom) || zoom < 1 || zoom > 4)
    return false;

  QImageReader reader(selectedAvatarPath_);
  reader.setAutoTransform(true);
  const QImage source = reader.read();
  if (source.isNull())
    return false;

  const double side = std::min(source.width(), source.height()) / zoom;
  const double left = qBound(0., centerX * source.width() - side / 2,
                             source.width() - side);
  const double top = qBound(0., centerY * source.height() - side / 2,
                            source.height() - side);
  const int pixels = qBound(1, qRound(side), 512);
  QImage avatar(pixels, pixels, QImage::Format_RGB32);
  avatar.fill(Qt::white);
  QPainter painter(&avatar);
  painter.setRenderHint(QPainter::SmoothPixmapTransform);
  painter.translate(pixels / 2., pixels / 2.);
  painter.rotate((turns % 4) * 90);
  painter.drawImage(QRectF(-pixels / 2., -pixels / 2., pixels, pixels),
                    source, QRectF(left, top, side, side));
  painter.end();

  QByteArray blob;
  QBuffer buffer(&blob);
  if (!buffer.open(QIODevice::WriteOnly) || !avatar.save(&buffer, "JPEG", 85))
    return false;
  m_settingsManager->setBlobSetting("avatar", blob);
  m_avatarProvider->addAvatar("0", blob);
  emit avatarChanged();
  return true;
}

void AccountManager::loadOwnAvatar() {
  QByteArray blob =
      this->m_settingsManager->getBlobSetting("avatar", QByteArray());
  if (!blob.isEmpty()) {
    qDebug() << "[AccountManager] Loaded own avatar from database, size:"
             << blob.size();
    m_avatarProvider->addAvatar(
        "0",
        blob);  // "0" is the current user ID, and the current user is 0
    emit avatarChanged();
  } else {
    qDebug() << "[AccountManager] No avatar found in database.";
  }
}
