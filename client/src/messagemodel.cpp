#include "messagemodel.h"

#include <QRegularExpression>
#include <algorithm>
#include "emotecatalog.h"
#include "apppaths.h"
#include "contactsmodel.h"
#include "databasemanager.h"
#include "localeutils.h"
#include "textformat.h"
#include "voicecliputils.h"

namespace {

QString formatMessageTime(quint64 timestamp) {
  return QDateTime::fromSecsSinceEpoch(static_cast<qint64>(timestamp))
      .toString("HH:mm");
}

void ensureAudioWaveform(FileMessageData* fileData) {
  if (fileData == nullptr || !filemessage::isAudioMessage(*fileData) ||
      !fileData->waveform.isEmpty() || fileData->localPath.isEmpty()) {
    return;
  }

  fileData->waveform = voiceclip::buildWaveformFromFile(fileData->localPath);
}

// Builds the QML-facing list of album items (structural data only). This must
// stay stable across download-progress ticks, otherwise the QML Repeaters bound
// to it would rebuild every grid/list delegate on each tick and freeze the UI —
// transient download state lives in buildAlbumProgress() instead.
QVariantList buildAlbumItems(const Message& message) {
  QVariantList result;
  if (message.albumData.secret.active()) return result;
  const auto& items = message.albumData.items;
  result.reserve(items.size());
  for (int i = 0; i < items.size(); ++i) {
    const FileMessageData& item = items[i];
    QVariantMap map;
    map["index"] = i;
    map["fileName"] = item.fileName;
    map["fileSize"] = QVariant::fromValue(item.fileSize);
    map["mediaType"] = item.mediaType;
    map["mimeType"] = item.mimeType;
    map["kind"] = filemessage::mediaKind(item);
    map["isImage"] = filemessage::isImageMessage(item);
    map["isVideo"] = filemessage::isVideoMessage(item);
    map["isAudio"] = filemessage::isAudioMessage(item);
    map["localPath"] = item.localPath;
    map["downloaded"] = filemessage::hasLocalFile(item);
    map["durationMs"] = QVariant::fromValue(item.durationMs);
    result.append(map);
  }
  return result;
}

// Per-item transient download state, emitted separately (AlbumProgressRole) so
// frequent progress updates don't invalidate the structural item list.
QVariantList buildAlbumProgress(const Message& message) {
  QVariantList result;
  const int count = message.albumData.items.size();
  result.reserve(count);
  for (int i = 0; i < count; ++i) {
    QVariantMap map;
    map["downloading"] =
        (i < message.albumItemDownloading.size()) && message.albumItemDownloading[i];
    map["progress"] =
        (i < message.albumItemProgress.size()) ? message.albumItemProgress[i] : 0.0;
    result.append(map);
  }
  return result;
}

}  // namespace

MessageModel::MessageModel(QObject* parent, DatabaseManager* dbManager,
                           ContactsModel* contactsModel)
    : QAbstractListModel(parent),
      m_db(dbManager),
      m_contactsModel(contactsModel) {
  if (m_db != nullptr) {
    connect(m_db, &DatabaseManager::messagesLoaded, this,
            &MessageModel::onMessagesLoaded);
  }

  connect(this, &MessageModel::modelReset, this, &MessageModel::pinnedMessagesChanged);
  connect(&MainSignals::instance(), &MainSignals::allMessagesReaded, this,
          &MessageModel::markMessagesAsReaded);
  connect(&MainSignals::instance(), &MainSignals::allOwnMessagesReaded, this,
          &MessageModel::markOwnMessagesAsReaded);

  connect(&MainSignals::instance(), &MainSignals::messageDelete, this,
          &MessageModel::onMessageDelete);
  connect(&MainSignals::instance(), &MainSignals::localMessageDelete, this,
          &MessageModel::onMessageDelete);
  connect(&MainSignals::instance(), &MainSignals::messageDeleteReceived, this,
          &MessageModel::onMessageDelete);

  connect(&MainSignals::instance(), &MainSignals::e2eTextMessageReceived, this,
          [this](const QString& serverId, const QString& fromPubKey,
                 const QString& messageText, quint64 messageId,
                 quint64 timestamp, quint64 replyTo,
                 const QString& replyPreview, const QString& replyKind,
                 bool replyIsOwn, int, const QVariantList& formats) {
            receiveMessage(
                messageId, serverId, fromPubKey, messageText, timestamp,
                ReplyInfo{replyTo, replyPreview, replyKind, replyIsOwn},
                formats);
          });

  auto clearHistoryHandler = [this](const QString& serverId,
                                    const QString& contactPubKey) {
    if (serverId == m_currentContactServer &&
        contactPubKey == m_currentContactPubKey) {
      clear();
    }
    m_contactsModel->setLastMessage(serverId, contactPubKey, Message{});
    m_contactsModel->setUnreadedCount(serverId, contactPubKey, 0);
  };

  auto onSetTimer = [this](const QString& serverId,
                           const QString& contactPubKey, int timerValue) {
    QString text;
    if (serverId == m_currentContactServer &&
        contactPubKey == m_currentContactPubKey) {
      if (timerValue == 0) {
        text = tr("Timer is disabled");
        addInfoMessage(serverId, contactPubKey, text);
      } else {
        text = tr("Timer is set for %1").arg(m_db->getTimerValueS(timerValue));
        addInfoMessage(serverId, contactPubKey, text);
      }
    }
  };

  connect(&MainSignals::instance(), &MainSignals::setTimer, this, onSetTimer);
  connect(&MainSignals::instance(), &MainSignals::setTimerReceived, this,
          onSetTimer);

  connect(&MainSignals::instance(), &MainSignals::clearHistory, this,
          clearHistoryHandler);
  connect(&MainSignals::instance(), &MainSignals::clearHistoryReceived, this,
          clearHistoryHandler);
}

bool MessageModel::hasMessage(quint64 id) const {
  return findMessageIndex(id) >= 0;
}

int MessageModel::indexOfMessageId(quint64 id) const {
  return findMessageIndex(id);
}

QVariantList MessageModel::formatsForReply(quint64 id,
                                           const QString& preview) const {
  // A reply carries a plain-text snapshot. Only reuse UTF-16 style ranges
  // when the original in this chat is still available and matches exactly.
  if (!id || preview.isEmpty()) return {};
  const int index = findMessageIndex(id);
  if (index < 0 || m_messages.at(index).text != preview) return {};
  return m_messages.at(index).formats;
}

int MessageModel::findMessageIndex(quint64 id, bool requireFile) const {
  for (int i = 0; i < m_messages.size(); ++i) {
    if (m_messages[i].id == id && (!requireFile || m_messages[i].isFile)) {
      return i;
    }
  }

  return -1;
}

int MessageModel::findLastNonDateMessageIndex() const {
  for (int i = m_messages.size() - 1; i >= 0; --i) {
    if (!m_messages[i].isDate) {
      return i;
    }
  }

  return -1;
}

int MessageModel::rowCount(const QModelIndex& parent) const {
  if (parent.isValid()) return 0;

  return m_messages.count();
}

QVariant MessageModel::data(const QModelIndex& index, int role) const {
  if (!index.isValid() || index.row() >= m_messages.count()) return QVariant();

  const Message& message = m_messages.at(index.row());

  switch (role) {
    case IdRole:
      return message.id;
    case MIdRole:
      return message.id;
    case FormatsRole:
      return message.formats;
    case TextRole:
      return message.text;
    case TimeRole:
      return message.time;
    case PinnedRole: return message.isPinned();
    case OwnReactionRole: return message.ownReaction;
    case PeerReactionRole: return message.peerReaction;
    case TimestampRole:
      return message.t;
    case IsOwnRole:
      return message.isOwn;
    case IsMsgRole:
      return message.isMsg;
    case IsDateRole:
      return message.isDate;
    case IsCallRole:
      return message.isCall;
    case CallDurationRole:
      return QVariant::fromValue(message.callDurationSec);
    case IsSendedRole:
      return message.isSended;
    case IsReadedRole:
      return message.isReaded;
    case IsReceivedRole:
      return message.isReceived;
    case IsInfoRole:
      return message.isInfo;
    case IsFileRole:
      return message.isFile;
    case IsAudioRole:
      return message.isAudio;
    case IsImageRole:
      return filemessage::isImageMessage(message.fileData);
    case VideoNotePlayedRole:
      return message.fileData.videoNotePlayed;
    case IsVideoRole:
      return filemessage::isVideoMessage(message.fileData);
    case FileNameRole:
      return message.fileData.fileName;
    case FileSizeRole:
      return QVariant::fromValue(message.fileData.fileSize);
    case FileMediaTypeRole:
      return message.fileData.mediaType;
    case FileMimeTypeRole:
      return message.fileData.mimeType;
    case AudioDurationRole:
      return QVariant::fromValue(message.fileData.durationMs);
    case AudioWaveformRole: {
      QVariantList waveform;
      waveform.reserve(message.fileData.waveform.size());
      for (int value : message.fileData.waveform) {
        waveform.append(value);
      }
      return waveform;
    }
    case FileLocalPathRole:
      return message.fileData.localPath;
    case FileDownloadedRole:
      return filemessage::hasLocalFile(message.fileData);
    case FileTransferPendingRole:
      return message.fileTransferPending;
    case FileTransferCancelableRole:
      return message.fileTransferCancelable;
    case FileTransferProgressRole:
      return message.fileTransferProgress;
    case FileTransferStatusTextRole:
      return message.fileTransferStatusText;
    case ReplyToRole:
      return QVariant::fromValue(message.replyTo);
    case ReplyPreviewRole:
      return message.replyPreview;
    case ReplyKindRole:
      return message.replyKind;
    case ReplyIsOwnRole:
      return message.replyIsOwn;
    case IsAlbumRole:
      return message.isAlbum;
    case SecretSecondsRole:
      return message.albumData.secret.seconds;
    case SecretPreviewRole:
      return message.albumData.secret.preview;
    case AlbumItemsRole:
      return buildAlbumItems(message);
    case AlbumProgressRole:
      return buildAlbumProgress(message);
    default:
      return QVariant();
  }
}

QHash<int, QByteArray> MessageModel::roleNames() const {
  QHash<int, QByteArray> roles;
  roles[IdRole] = "id";
  roles[MIdRole] = "mid";
  roles[FormatsRole] = "textFormats";
  roles[TextRole] = "text";
  roles[TimeRole] = "time";
  roles[PinnedRole] = "messagePinned";
  roles[OwnReactionRole] = "ownReaction";
  roles[PeerReactionRole] = "peerReaction";
  roles[TimestampRole] = "timestamp";
  roles[IsOwnRole] = "isOwn";
  roles[IsMsgRole] = "isMsg";
  roles[IsDateRole] = "isDate";
  roles[IsCallRole] = "isCall";
  roles[CallDurationRole] = "callDurationSec";
  roles[IsSendedRole] = "isSended";
  roles[IsReadedRole] = "isReaded";
  roles[IsReceivedRole] = "isReceived";
  roles[IsInfoRole] = "isInfo";
  roles[IsFileRole] = "isFile";
  roles[IsAudioRole] = "isAudio";
  roles[IsImageRole] = "isImage";
  roles[VideoNotePlayedRole] = "videoNotePlayed";
  roles[IsVideoRole] = "isVideo";
  roles[FileNameRole] = "fileName";
  roles[FileSizeRole] = "fileSize";
  roles[FileMediaTypeRole] = "fileMediaType";
  roles[FileMimeTypeRole] = "fileMimeType";
  roles[AudioDurationRole] = "audioDurationMs";
  roles[AudioWaveformRole] = "audioWaveform";
  roles[FileLocalPathRole] = "fileLocalPath";
  roles[FileDownloadedRole] = "fileDownloaded";
  roles[FileTransferPendingRole] = "fileTransferPending";
  roles[FileTransferCancelableRole] = "fileTransferCancelable";
  roles[FileTransferProgressRole] = "fileTransferProgress";
  roles[FileTransferStatusTextRole] = "fileTransferStatusText";
  roles[ReplyToRole] = "replyTo";
  roles[ReplyPreviewRole] = "replyPreview";
  roles[ReplyKindRole] = "replyKind";
  roles[ReplyIsOwnRole] = "replyIsOwn";
  roles[IsAlbumRole] = "isAlbum";
  roles[SecretSecondsRole] = "secretSeconds";
  roles[SecretPreviewRole] = "secretPreview";
  roles[AlbumItemsRole] = "albumItems";
  roles[AlbumProgressRole] = "albumProgress";
  return roles;
}

void MessageModel::addMessage(const quint64 id, const QString& text,
                              const QString& time, bool isOwn, bool isMsg,
                              bool isDate, bool isCall, bool isSended,
                              bool isReaded, bool isReceived, MESSAGE_TYPE type,
                              const QByteArray& content, quint64 timestamp,
                              const ReplyInfo& reply) {
  const quint64 effectiveTimestamp =
      timestamp > 0 ? timestamp
                    : static_cast<quint64>(QDateTime::currentSecsSinceEpoch());

  Message lastMessage = m_messages.isEmpty() ? Message{} : m_messages.last();

  QDate date1 = QDateTime::fromSecsSinceEpoch(lastMessage.t).date();
  QDate date2 = QDateTime::fromSecsSinceEpoch(effectiveTimestamp).date();

  if (!m_messages.isEmpty() && date1 != date2 && isDate == false) {
    QSettings settings(apppaths::settingsFilePath(), QSettings::IniFormat);
    const QLocale locale = localeutils::qLocaleForUiLanguage(
        settings.value("ui/language", "en").toString());

    addMessage(uniqId(), locale.toString(date2, "d MMMM"), "", false, false,
               true, false, true, true, true);
  }

  Message message;
  message.id = id;
  message.mid = id;
  message.text = text;
  if (type == MESSAGE_TYPE::TEXT)
    message.formats = textformat::decode(text, content);
  message.time = time;
  message.isOwn = isOwn;
  message.isMsg = isMsg;
  message.isInfo = type == MESSAGE_TYPE::INFO;
  message.isDate = isDate;
  message.isCall = isCall;
  message.isFile = (type == MESSAGE_TYPE::FILE || type == MESSAGE_TYPE::AUDIO);
  message.isAudio = (type == MESSAGE_TYPE::AUDIO);
  message.isAlbum = (type == MESSAGE_TYPE::ALBUM);
  message.isSended = isSended;
  message.isReaded = isReaded;
  message.isReceived = isReceived;
  message.t = effectiveTimestamp;
  if (message.isFile) {
    filemessage::deserialize(content, &message.fileData);
    ensureAudioWaveform(&message.fileData);
  }
  if (message.isAlbum) {
    filemessage::deserializeAlbum(content, &message.albumData);
    message.albumItemDownloading =
        QList<bool>(message.albumData.items.size(), false);
    message.albumItemProgress =
        QList<qreal>(message.albumData.items.size(), 0.0);
  }
  message.fileTransferPending = false;
  message.fileTransferCancelable = false;
  message.fileTransferProgress = 0.0;
  message.fileTransferStatusText.clear();
  message.replyTo = reply.replyTo;
  message.replyPreview = reply.preview;
  message.replyKind = reply.kind;
  message.replyIsOwn = reply.isOwn;

  beginInsertRows(QModelIndex(), m_messages.count(), m_messages.count());

  m_messages.append(message);

  endInsertRows();

  if (!message.isInfo) emit chatToBottom();
}

void MessageModel::addInfoMessage(const QString& serverId,
                                  const QString& pubKeyFingerprint,
                                  const QString& text) {
  if (serverId != m_currentContactServer ||
      pubKeyFingerprint != m_currentContactPubKey) {
    return;
  }

  Message lastMessage = m_messages.isEmpty() ? Message{} : m_messages.last();

  Message message;
  message.id = lastMessage.id + 1;
  message.mid = message.id;
  message.text = text;
  message.time = "";
  message.isOwn = false;
  message.isMsg = false;
  message.isDate = false;
  message.isCall = false;
  message.isSended = true;
  message.isReaded = true;
  message.isReceived = true;
  message.t = QDateTime::currentSecsSinceEpoch();
  message.isInfo = true;

  beginInsertRows(QModelIndex(), m_messages.count(), m_messages.count());

  m_messages.append(message);

  endInsertRows();

  emit chatToBottom();
}

void MessageModel::clear() {
  beginResetModel();
  m_messages.clear();
  endResetModel();
}

void MessageModel::loadFromDatabase(const QString& serverId,
                                    const QString& contactPubKey) {
  m_currentContactServer = serverId;
  m_currentContactPubKey = contactPubKey;

  beginResetModel();
  m_messages.clear();
  endResetModel();

  m_contactsModel->setUnreadedCount(serverId, contactPubKey, 0);

  if (m_db != nullptr) {
    m_db->requestMessagesLoad(serverId, contactPubKey);
  }
}

void MessageModel::onMessagesLoaded(const QString& serverId,
                                    const QString& contactPubKey,
                                    const QList<Message>& messages) {
  if (serverId != m_currentContactServer ||
      contactPubKey != m_currentContactPubKey) {
    return;
  }

  setMessages(messages);
}

void MessageModel::setMessages(const QList<Message>& messages) {
  beginResetModel();
  m_messages = messages;
  endResetModel();

  emit chatToBottom();
  emit messagesLoaded(m_currentContactServer, m_currentContactPubKey);
}

void MessageModel::sendMessage(const quint64 id, const QString& serverId,
                               const QString& contactPubKey,
                               const QString& text, quint64 timestamp,
                               quint64 replyTo, const QString& replyPreview,
                               const QString& replyKind, bool replyIsOwn,
                               const QVariantList& formats) {
  if (serverId != m_currentContactServer ||
      contactPubKey != m_currentContactPubKey)
    return;
  const quint64 effectiveTimestamp =
      timestamp > 0 ? timestamp
                    : static_cast<quint64>(QDateTime::currentSecsSinceEpoch());
  const QString timeString = formatMessageTime(effectiveTimestamp);

  const bool local = savedchat::matches(serverId, contactPubKey);
  const ReplyInfo reply{replyTo, replyPreview, replyKind, replyIsOwn};
  const auto content = textformat::encode(formats);
  if (local && (!m_db || m_db->addTypedMessage(
          id, serverId, contactPubKey, text, TEXT, effectiveTimestamp,
          true, true, true, true, content, reply) == quint64(-1))) {
    addInfoMessage(serverId, contactPubKey, tr("Could not save message"));
    return;
  }
  addMessage(id, text, timeString, true, true, false, false, local, local,
             local, TEXT, content, effectiveTimestamp, reply);
  if (m_contactsModel) {
    m_contactsModel->setLastMessageAt(serverId, contactPubKey, text,
                                       effectiveTimestamp, formats, id);
  }
}

void MessageModel::receiveMessage(const quint64 id, const QString& serverId,
                                  const QString& contactPubKey,
                                  const QString& text, quint64 timestamp,
                                  const ReplyInfo& reply,
                                  const QVariantList& formats) {
  if (serverId != m_currentContactServer ||
      contactPubKey != m_currentContactPubKey)
    return;
  const quint64 effectiveTimestamp =
      timestamp > 0 ? timestamp
                    : static_cast<quint64>(QDateTime::currentSecsSinceEpoch());
  const QString timeString = formatMessageTime(effectiveTimestamp);

  addMessage(id, text, timeString, false, true, false, false, false, false,
             false, MESSAGE_TYPE::TEXT, textformat::encode(formats),
             effectiveTimestamp, reply);
}

void MessageModel::sendFileMessage(const quint64 id, const QString& serverId,
                                   const QString& contactPubKey,
                                   const QString& text,
                                   const QByteArray& content, quint64 timestamp,
                                   const ReplyInfo& reply) {
  if (serverId != m_currentContactServer ||
      contactPubKey != m_currentContactPubKey)
    return;
  const quint64 effectiveTimestamp =
      timestamp > 0 ? timestamp
                    : static_cast<quint64>(QDateTime::currentSecsSinceEpoch());
  const QString timeString = formatMessageTime(effectiveTimestamp);
  addMessage(id, text, timeString, true, true, false, false, false, false,
             false, MESSAGE_TYPE::FILE, content, effectiveTimestamp, reply);
}

void MessageModel::receiveFileMessage(const quint64 id, const QString& serverId,
                                      const QString& contactPubKey,
                                      const QString& text,
                                      const QByteArray& content,
                                      quint64 timestamp,
                                      const ReplyInfo& reply) {
  if (serverId != m_currentContactServer ||
      contactPubKey != m_currentContactPubKey)
    return;
  const quint64 effectiveTimestamp =
      timestamp > 0 ? timestamp
                    : static_cast<quint64>(QDateTime::currentSecsSinceEpoch());
  const QString timeString = formatMessageTime(effectiveTimestamp);
  addMessage(id, text, timeString, false, true, false, false, false, false,
             false, MESSAGE_TYPE::FILE, content, effectiveTimestamp, reply);
}

void MessageModel::addPendingFileMessage(
    const quint64 id, const QString& serverId, const QString& contactPubKey,
    const QString& text, const QByteArray& content, quint64 timestamp,
    const ReplyInfo& reply) {
  if (serverId != m_currentContactServer ||
      contactPubKey != m_currentContactPubKey) {
    return;
  }

  const quint64 effectiveTimestamp =
      timestamp > 0 ? timestamp
                    : static_cast<quint64>(QDateTime::currentSecsSinceEpoch());
  const QString timeString = formatMessageTime(effectiveTimestamp);
  addMessage(id, text, timeString, true, true, false, false, false, false,
             false, MESSAGE_TYPE::FILE, content, effectiveTimestamp, reply);

  const int messageIndex = findMessageIndex(id);
  if (messageIndex >= 0) {
    m_messages[messageIndex].fileTransferPending = true;
    m_messages[messageIndex].fileTransferCancelable = true;
    m_messages[messageIndex].fileTransferProgress = 0.0;
    m_messages[messageIndex].fileTransferStatusText = tr("Uploading 0%");
    emit dataChanged(index(messageIndex), index(messageIndex),
                     {FileTransferPendingRole, FileTransferCancelableRole,
                      FileTransferProgressRole, FileTransferStatusTextRole});
  }
}

void MessageModel::sendAudioMessage(const quint64 id, const QString& serverId,
                                    const QString& contactPubKey,
                                    const QString& text,
                                    const QByteArray& content, quint64 timestamp,
                                    const ReplyInfo& reply) {
  if (serverId != m_currentContactServer ||
      contactPubKey != m_currentContactPubKey)
    return;
  const quint64 effectiveTimestamp =
      timestamp > 0 ? timestamp
                    : static_cast<quint64>(QDateTime::currentSecsSinceEpoch());
  const QString timeString = formatMessageTime(effectiveTimestamp);
  addMessage(id, text, timeString, true, true, false, false, false, false,
             false, MESSAGE_TYPE::AUDIO, content, effectiveTimestamp, reply);
}

void MessageModel::receiveAudioMessage(
    const quint64 id, const QString& serverId, const QString& contactPubKey,
    const QString& text, const QByteArray& content, quint64 timestamp,
    const ReplyInfo& reply) {
  if (serverId != m_currentContactServer ||
      contactPubKey != m_currentContactPubKey)
    return;
  const quint64 effectiveTimestamp =
      timestamp > 0 ? timestamp
                    : static_cast<quint64>(QDateTime::currentSecsSinceEpoch());
  const QString timeString = formatMessageTime(effectiveTimestamp);
  addMessage(id, text, timeString, false, true, false, false, false, false,
             false, MESSAGE_TYPE::AUDIO, content, effectiveTimestamp, reply);
}

void MessageModel::addPendingAudioMessage(
    const quint64 id, const QString& serverId, const QString& contactPubKey,
    const QString& text, const QByteArray& content, quint64 timestamp,
    const ReplyInfo& reply) {
  if (serverId != m_currentContactServer ||
      contactPubKey != m_currentContactPubKey) {
    return;
  }

  const quint64 effectiveTimestamp =
      timestamp > 0 ? timestamp
                    : static_cast<quint64>(QDateTime::currentSecsSinceEpoch());
  const QString timeString = formatMessageTime(effectiveTimestamp);
  addMessage(id, text, timeString, true, true, false, false, false, false,
             false, MESSAGE_TYPE::AUDIO, content, effectiveTimestamp, reply);

  const int messageIndex = findMessageIndex(id);
  if (messageIndex >= 0) {
    m_messages[messageIndex].fileTransferPending = true;
    m_messages[messageIndex].fileTransferCancelable = true;
    m_messages[messageIndex].fileTransferProgress = 0.0;
    m_messages[messageIndex].fileTransferStatusText = tr("Uploading 0%");
    emit dataChanged(index(messageIndex), index(messageIndex),
                     {FileTransferPendingRole, FileTransferCancelableRole,
                      FileTransferProgressRole, FileTransferStatusTextRole});
  }
}

void MessageModel::updateMessageTimestamp(const QString& serverId,
                                          const QString& contactPubKey,
                                          const quint64 id, quint64 timestamp) {
  if (timestamp == 0 || serverId != m_currentContactServer ||
      contactPubKey != m_currentContactPubKey) {
    return;
  }

  const int messageIndex = findMessageIndex(id);
  if (messageIndex < 0) {
    return;
  }

  m_messages[messageIndex].t = timestamp;
  m_messages[messageIndex].time = formatMessageTime(timestamp);
  emit dataChanged(index(messageIndex), index(messageIndex), {TimeRole, TimestampRole});
  if (m_messages[messageIndex].isPinned()) emit pinnedMessagesChanged();
}

void MessageModel::updateMessageSendedStatus(const QString& serverId,
                                             const QString& contactPubKey,
                                             const quint64 id) {
  if (m_contactsModel) {
    m_contactsModel->updateLastMessageStatus(
        serverId, contactPubKey, ContactsModel::Receipt::Sent, id);
  }
  if (serverId != m_currentContactServer ||
      contactPubKey != m_currentContactPubKey) {
    return;
  }

  const int messageIndex = findMessageIndex(id);
  if (messageIndex >= 0) {
    m_messages[messageIndex].isSended = true;
    emit messageStatusUpdated(messageIndex);
    emit dataChanged(index(messageIndex), index(messageIndex), {IsSendedRole});
  }
}

void MessageModel::updateMessageSentStatus(const QString& serverId,
                                           const QString& contactPubKey,
                                           const quint64 id) {
  updateMessageSendedStatus(serverId, contactPubKey, id);
}

void MessageModel::updateMessageDeliveredStatus(const QString& serverId,
                                                const QString& contactPubKey,
                                                const quint64 id) {
  if (m_contactsModel) {
    m_contactsModel->updateLastMessageStatus(
        serverId, contactPubKey, ContactsModel::Receipt::Delivered, id);
  }
  if (serverId != m_currentContactServer ||
      contactPubKey != m_currentContactPubKey) {
    return;
  }

  const int messageIndex = findMessageIndex(id);
  if (messageIndex >= 0) {
    m_messages[messageIndex].isReceived = true;
    emit messageStatusUpdated(messageIndex);
    emit dataChanged(index(messageIndex), index(messageIndex),
                     {IsReceivedRole});
  }
}

void MessageModel::updateCallDuration(const QString& serverId,
                                      const QString& contactPubKey,
                                      const quint64 id, quint64 durationSec) {
  if (serverId != m_currentContactServer ||
      contactPubKey != m_currentContactPubKey) {
    return;
  }

  const int messageIndex = findMessageIndex(id);
  if (messageIndex < 0) {
    return;
  }

  m_messages[messageIndex].callDurationSec = durationSec;
  emit dataChanged(index(messageIndex), index(messageIndex),
                   {CallDurationRole});
}

void MessageModel::addCallStatusMessageIfCurrentChat(
    const QString& serverId, const QString& contactPubKey, const quint64 id,
    const QString& text, bool isOwn) {
  if (serverId != m_currentContactServer ||
      contactPubKey != m_currentContactPubKey) {
    return;
  }

  addMessage(id, text, QDateTime::currentDateTime().toString("HH:mm"), isOwn,
             true, false, true, true, true, true);
}

void MessageModel::markVideoNotePlayed(quint64 id) {
  const int row = findMessageIndex(id, true);
  if (row < 0 || !m_db) return;
  auto& file = m_messages[row].fileData;
  if (file.mediaType != "video_note" || file.videoNotePlayed) return;
  file.videoNotePlayed = true;
  m_db->updateMessageContent(m_currentContactServer, m_currentContactPubKey, id,
                             filemessage::serialize(file));
  emit dataChanged(index(row), index(row), {VideoNotePlayedRole});
}

void MessageModel::updateFileLocalPath(const QString& serverId,
                                       const QString& contactPubKey,
                                       const quint64 id,
                                       const QString& localPath) {
  if (serverId != m_currentContactServer ||
      contactPubKey != m_currentContactPubKey) {
    return;
  }

  const int messageIndex = findMessageIndex(id, true);
  if (messageIndex >= 0) {
    m_messages[messageIndex].fileData.localPath = localPath;
    if (m_messages[messageIndex].isPinned()) emit pinnedMessagesChanged();
    ensureAudioWaveform(&m_messages[messageIndex].fileData);
    emit dataChanged(
        index(messageIndex), index(messageIndex),
        {FileLocalPathRole, FileDownloadedRole, AudioWaveformRole});
  }
}

void MessageModel::updateFileTransferProgress(const quint64 id,
                                              qreal progress) {
  const qreal bounded = qBound<qreal>(0.0, progress, 1.0);

  const int messageIndex = findMessageIndex(id, true);
  if (messageIndex >= 0) {
    if (qFuzzyCompare(m_messages[messageIndex].fileTransferProgress, bounded)) {
      return;
    }

    m_messages[messageIndex].fileTransferProgress = bounded;
    emit dataChanged(index(messageIndex), index(messageIndex),
                     {FileTransferProgressRole});
  }
}

void MessageModel::setFileTransferState(const QString& serverId,
                                        const QString& contactPubKey,
                                        const quint64 id, bool pending,
                                        bool cancelable, qreal progress,
                                        const QString& statusText) {
  if (serverId != m_currentContactServer ||
      contactPubKey != m_currentContactPubKey) {
    return;
  }

  const qreal bounded = qBound<qreal>(0.0, progress, 1.0);

  const int messageIndex = findMessageIndex(id, true);
  if (messageIndex >= 0) {
    m_messages[messageIndex].fileTransferPending = pending;
    m_messages[messageIndex].fileTransferCancelable = cancelable;
    m_messages[messageIndex].fileTransferProgress = bounded;
    m_messages[messageIndex].fileTransferStatusText = statusText;
    emit dataChanged(index(messageIndex), index(messageIndex),
                     {FileTransferPendingRole, FileTransferCancelableRole,
                      FileTransferProgressRole, FileTransferStatusTextRole});
  }
}

void MessageModel::completePendingFileMessage(const QString& serverId,
                                              const QString& contactPubKey,
                                              const quint64 id,
                                              const QByteArray& content) {
  if (serverId != m_currentContactServer ||
      contactPubKey != m_currentContactPubKey) {
    return;
  }

  const int messageIndex = findMessageIndex(id, true);
  if (messageIndex >= 0) {
    filemessage::deserialize(content, &m_messages[messageIndex].fileData);
    ensureAudioWaveform(&m_messages[messageIndex].fileData);
    m_messages[messageIndex].fileTransferPending = false;
    m_messages[messageIndex].fileTransferCancelable = false;
    m_messages[messageIndex].fileTransferProgress = 1.0;
    m_messages[messageIndex].fileTransferStatusText.clear();
    emit dataChanged(index(messageIndex), index(messageIndex),
                     {FileNameRole, FileSizeRole, IsImageRole, IsVideoRole,
                      FileMediaTypeRole, FileMimeTypeRole, AudioDurationRole,
                      AudioWaveformRole, FileLocalPathRole, FileDownloadedRole,
                      FileTransferPendingRole, FileTransferCancelableRole,
                      FileTransferProgressRole, FileTransferStatusTextRole});
  }
}

void MessageModel::receiveAlbumMessage(
    const quint64 id, const QString& serverId, const QString& contactPubKey,
    const QString& caption, const QByteArray& content, quint64 timestamp,
    const ReplyInfo& reply) {
  if (serverId != m_currentContactServer ||
      contactPubKey != m_currentContactPubKey)
    return;
  const quint64 effectiveTimestamp =
      timestamp > 0 ? timestamp
                    : static_cast<quint64>(QDateTime::currentSecsSinceEpoch());
  const QString timeString = formatMessageTime(effectiveTimestamp);
  addMessage(id, caption, timeString, false, true, false, false, false, false,
             false, MESSAGE_TYPE::ALBUM, content, effectiveTimestamp, reply);
}

void MessageModel::addPendingAlbumMessage(
    const quint64 id, const QString& serverId, const QString& contactPubKey,
    const QString& caption, const QByteArray& content, quint64 timestamp,
    const ReplyInfo& reply) {
  if (serverId != m_currentContactServer ||
      contactPubKey != m_currentContactPubKey)
    return;
  const quint64 effectiveTimestamp =
      timestamp > 0 ? timestamp
                    : static_cast<quint64>(QDateTime::currentSecsSinceEpoch());
  const QString timeString = formatMessageTime(effectiveTimestamp);
  addMessage(id, caption, timeString, true, true, false, false, false, false,
             false, MESSAGE_TYPE::ALBUM, content, effectiveTimestamp, reply);

  const int messageIndex = findMessageIndex(id);
  if (messageIndex >= 0) {
    m_messages[messageIndex].fileTransferPending = true;
    m_messages[messageIndex].fileTransferCancelable = false;
    m_messages[messageIndex].fileTransferProgress = 0.0;
    m_messages[messageIndex].fileTransferStatusText = tr("Uploading 0%");
    emit dataChanged(index(messageIndex), index(messageIndex),
                     {FileTransferPendingRole, FileTransferCancelableRole,
                      FileTransferProgressRole, FileTransferStatusTextRole});
  }
}

void MessageModel::completePendingAlbumMessage(const QString& serverId,
                                               const QString& contactPubKey,
                                               const quint64 id,
                                               const QByteArray& content) {
  if (serverId != m_currentContactServer ||
      contactPubKey != m_currentContactPubKey)
    return;
  const int messageIndex = findMessageIndex(id);
  if (messageIndex >= 0) {
    filemessage::deserializeAlbum(content, &m_messages[messageIndex].albumData);
    const int itemCount = m_messages[messageIndex].albumData.items.size();
    m_messages[messageIndex].albumItemDownloading = QList<bool>(itemCount, false);
    m_messages[messageIndex].albumItemProgress = QList<qreal>(itemCount, 0.0);
    m_messages[messageIndex].fileTransferPending = false;
    m_messages[messageIndex].fileTransferCancelable = false;
    m_messages[messageIndex].fileTransferProgress = 1.0;
    m_messages[messageIndex].fileTransferStatusText.clear();
    emit dataChanged(index(messageIndex), index(messageIndex),
                     {AlbumItemsRole, AlbumProgressRole, SecretSecondsRole, SecretPreviewRole, FileTransferPendingRole,
                      FileTransferCancelableRole, FileTransferProgressRole,
                      FileTransferStatusTextRole});
  }
}

void MessageModel::updateAlbumItemLocalPath(const QString& serverId,
                                            const QString& contactPubKey,
                                            const quint64 id, int itemIndex,
                                            const QString& localPath) {
  if (serverId != m_currentContactServer ||
      contactPubKey != m_currentContactPubKey)
    return;
  const int messageIndex = findMessageIndex(id);
  if (messageIndex < 0) {
    return;
  }
  Message& message = m_messages[messageIndex];
  if (itemIndex < 0 || itemIndex >= message.albumData.items.size()) {
    return;
  }
  message.albumData.items[itemIndex].localPath = localPath;
  if (message.isPinned()) emit pinnedMessagesChanged();
  if (itemIndex < message.albumItemDownloading.size()) {
    message.albumItemDownloading[itemIndex] = false;
  }
  if (itemIndex < message.albumItemProgress.size()) {
    message.albumItemProgress[itemIndex] = 1.0;
  }
  emit dataChanged(index(messageIndex), index(messageIndex),
                   {AlbumItemsRole, AlbumProgressRole});
}

void MessageModel::setAlbumItemDownloading(const QString& serverId,
                                           const QString& contactPubKey,
                                           const quint64 id, int itemIndex,
                                           bool downloading, qreal progress) {
  if (serverId != m_currentContactServer ||
      contactPubKey != m_currentContactPubKey)
    return;
  const int messageIndex = findMessageIndex(id);
  if (messageIndex < 0) {
    return;
  }
  Message& message = m_messages[messageIndex];
  if (itemIndex < 0 || itemIndex >= message.albumData.items.size()) {
    return;
  }
  const qreal bounded = qBound<qreal>(0.0, progress, 1.0);
  bool changed = false;
  if (itemIndex < message.albumItemDownloading.size() &&
      message.albumItemDownloading[itemIndex] != downloading) {
    message.albumItemDownloading[itemIndex] = downloading;
    changed = true;
  }
  if (itemIndex < message.albumItemProgress.size()) {
    // Throttle to whole-percent changes so a fast (local) server can't flood
    // dataChanged and stall the UI thread.
    const int oldPct = qRound(message.albumItemProgress[itemIndex] * 100.0);
    const int newPct = qRound(bounded * 100.0);
    if (oldPct != newPct) {
      message.albumItemProgress[itemIndex] = bounded;
      changed = true;
    }
  }
  if (changed) {
    emit dataChanged(index(messageIndex), index(messageIndex),
                     {AlbumProgressRole});
  }
}

void MessageModel::removeTransientMessage(const QString& serverId,
                                          const QString& contactPubKey,
                                          const quint64 id) {
  deleteMessage(serverId, contactPubKey, id);
}

void MessageModel::markMessagesAsReaded(const QString& serverId,
                                        const QString& contactPubKey) {
  if (serverId != m_currentContactServer ||
      contactPubKey != m_currentContactPubKey)
    return;

  for (int i = 0; i < m_messages.size(); ++i) {
    if (m_messages[i].isMsg && (!m_messages[i].isOwn) &&
        !m_messages[i].isReaded) {
      m_messages[i].isReaded = true;
      emit messageStatusUpdated(i);
      emit dataChanged(index(i), index(i), {IsReadedRole});
    }
  }
}

void MessageModel::markMessagesAsRead(const QString& serverId,
                                      const QString& contactPubKey) {
  markMessagesAsReaded(serverId, contactPubKey);
}

void MessageModel::markOwnMessagesAsReaded(const QString& serverId,
                                           const QString& contactPubKey) {
  if (m_contactsModel) {
    m_contactsModel->updateLastMessageStatus(
        serverId, contactPubKey, ContactsModel::Receipt::Read, 0);
  }
  if (serverId != m_currentContactServer ||
      contactPubKey != m_currentContactPubKey)
    return;

  for (int i = 0; i < m_messages.size(); ++i) {
    if (m_messages[i].isMsg && (m_messages[i].isOwn) &&
        !m_messages[i].isReaded) {
      m_messages[i].isReaded = true;
      emit messageStatusUpdated(i);
      emit dataChanged(index(i), index(i), {IsReadedRole});
    }
  }
}

void MessageModel::markOwnMessagesAsRead(const QString& serverId,
                                         const QString& contactPubKey) {
  markOwnMessagesAsReaded(serverId, contactPubKey);
}

bool MessageModel::hasUnreadMessages(const QString& serverId,
                                     const QString& contactPubKey) {
  if (serverId != m_currentContactServer ||
      contactPubKey != m_currentContactPubKey) {
    return false;
  }

  for (int i = 0; i < m_messages.size(); ++i) {
    if (m_messages[i].isMsg && !m_messages[i].isOwn &&
        !m_messages[i].isReaded) {
      return true;
    }
  }
  return false;
}

bool MessageModel::isCurrentChat(const QString& serverId,
                                 const QString& contactPubKey) const {
  return serverId == m_currentContactServer &&
         contactPubKey == m_currentContactPubKey;
}

void MessageModel::closeCurrentChat() {
  m_currentContactServer.clear();
  m_currentContactPubKey.clear();
  clear();
}

quint64 MessageModel::uniqId() {
  // Per-message id, unique within a conversation. The PK is
  // (serverAddress, fromPubKey, id); the previous scheme used only 16 random
  // bits within a one-second window, so an id could occasionally collide with
  // an existing message (own or the peer's) — the INSERT then failed and the
  // message never persisted, even though the contact's last-message preview
  // (stored separately) still updated. Messages are ordered by their timestamp
  // (`t`), not by id, so the id can be fully random: 48 random bits keep it well
  // within JS/QML's safe-integer range (< 2^53) while making collisions
  // astronomically unlikely.
  quint64 id = QRandomGenerator::global()->generate64() & 0xFFFFFFFFFFFFULL;
  return id == 0 ? 1 : id;
}

void MessageModel::deleteMessage(const QString& serverId,
                                 const QString& contactPubKey,
                                 const quint64 id) {
  if (serverId != m_currentContactServer ||
      contactPubKey != m_currentContactPubKey) {
    return;
  }

  // Pin notices reference their source instead of storing a second copy.
  // Remove both on deletion, including disappearing messages.
  bool removedPin = false;
  for (int i = m_messages.size() - 1; i >= 0; --i) {
    const auto& m = m_messages.at(i);
    if (m.isDate || (m.id != id && !(m.isInfo && m.replyKind == "pin" && m.replyTo == id)))
      continue;
    removedPin |= m.isPinned();
    const bool lastOnDate = i > 0 && m_messages.at(i - 1).isDate &&
        (i + 1 == m_messages.size() || m_messages.at(i + 1).isDate);
    const int first = lastOnDate ? i - 1 : i;
    beginRemoveRows(QModelIndex(), first, i);
    m_messages.remove(first, i - first + 1);
    endRemoveRows();
    i = first;
  }
  if (removedPin) emit pinnedMessagesChanged();

  if (m_messages.isEmpty()) {
    m_contactsModel->setLastMessage(serverId, contactPubKey, Message{});
    return;
  }

  const int lastMessageIndex = findLastNonDateMessageIndex();
  if (lastMessageIndex >= 0) {
    m_contactsModel->setLastMessage(serverId, contactPubKey,
                                    m_messages.at(lastMessageIndex));
  }
}

void MessageModel::onMessageDelete(const quint64 message_id,
                                   const QString& serverId,
                                   const QString& contactPubKey) {
  deleteMessage(serverId, contactPubKey, message_id);
}

static QVariantMap describePin(const Message& m) {
  QString text = m.text, kind, thumbnail;
  if (m.albumData.secret.active()) return {{"mid", m.id}, {"text", QObject::tr("Secret media")}};
  if (m.isFile || m.isAlbum) {
    const auto& file = m.isAlbum && !m.albumData.items.isEmpty()
                           ? m.albumData.items.first() : m.fileData;
    kind = m.isAlbum && m.albumData.items.size() > 1
               ? QStringLiteral("album") : filemessage::mediaKind(file);
    text = m.isAlbum ? m.albumData.caption : QString();
    if (text.isEmpty() && kind == "file") text = file.fileName;
    if (filemessage::isImageMessage(file)) thumbnail = file.localPath;
  }
  return {{"mid", m.id}, {"text", text.left(256)}, {"kind", kind},
          {"thumbnail", thumbnail}, {"call", m.isCall}};
}

QVariantMap MessageModel::pinPreview(quint64 id) const {
  const int row = findMessageIndex(id);
  return row < 0 ? QVariantMap{} : describePin(m_messages.at(row));
}

QVariantList MessageModel::pinnedMessages() const {
  QList<const Message*> pins;
  for (const auto& m : m_messages)
    if (m.isPinned()) pins.append(&m);
  std::stable_sort(pins.begin(), pins.end(), [](const Message* a, const Message* b) {
    return a->t < b->t;
  });
  QVariantList result;
  for (const auto* m : pins) result.append(describePin(*m));
  return result;
}

void MessageModel::setPinned(quint64 id, bool pinned, bool onlyForMe) {
  const int row = findMessageIndex(id);
  if (row < 0) return;
  const auto& m = m_messages.at(row);
  if (!m.isMsg || m.isPinned() == pinned || (m.fileTransferPending && m.isOwn)) return;
  const bool local = savedchat::matches(m_currentContactServer, m_currentContactPubKey)
                     || (pinned ? onlyForMe : !m.pinned);
  applyPin(m_currentContactServer, m_currentContactPubKey, id, pinned,
           local ? PinScope::Local : PinScope::Outgoing);
}

void MessageModel::applyPin(const QString& server, const QString& peer,
                            quint64 id, bool pinned, PinScope scope) {
  if (!id || !m_db) return;
  Message notice;
  const bool notify = pinned && scope == PinScope::Incoming;
  if (notify) {
    notice.id = notice.mid = uniqId();
    notice.t = QDateTime::currentSecsSinceEpoch();
    notice.isInfo = notice.isReaded = notice.isReceived = notice.isSended = true;
    notice.replyTo = id;
    notice.replyKind = QStringLiteral("pin");
    const auto contact = m_contactsModel->getContact(server, peer);
    const auto name = contact ? (contact->firstName + " " + contact->lastName).simplified() : QString();
    notice.text = tr("%1 pinned a message").arg(name.isEmpty() ? tr("Anonymous") : name);
  }
  if (!m_db->updatePin(server, peer, id, pinned, scope, notice)) return;
  const int row = isCurrentChat(server, peer) ? findMessageIndex(id) : -1;
  if (row >= 0) {
    auto& m = m_messages[row];
    if (scope == PinScope::Local) m.localPinned = pinned;
    else m.pinned = pinned;
    if (scope == PinScope::Outgoing && !pinned) m.localPinned = false;
    emit dataChanged(index(row), index(row), {PinnedRole});
    emit pinnedMessagesChanged();
    if (notify)
      addMessage(notice.id, notice.text, {}, notice.isOwn, false, false, false,
                 true, true, true, INFO, {}, notice.t, {id, {}, notice.replyKind, false});
  }
  if (notify) m_contactsModel->setLastMessage(server, peer, notice);
  if (scope == PinScope::Outgoing) emit sendUpdate(server, peer, id, pinned);
}

void MessageModel::toggleReaction(quint64 id, const QString& emoji) {
  const int row = findMessageIndex(id);
  if (row < 0 || emoji.isEmpty()) return;
  applyReaction(m_currentContactServer, m_currentContactPubKey, id,
              m_messages.at(row).ownReaction == emoji ? QStringLiteral("") : emoji, false);
}

void MessageModel::receiveUpdate(const QString& server, const QString& peer,
                                 quint64 id, const QVariant& value) {
  if (savedchat::matches(server, peer)) return;
  if (value.typeId() == QMetaType::Bool) {
    applyPin(server, peer, id, value.toBool(), PinScope::Incoming);
    return;
  }
  if (value.typeId() != QMetaType::QString) return;
  const auto code = value.toString();
  // Only one emoji cluster or an installed emote shortcode. Never use a
  // remote path or render peer-provided markup in a reaction.
  static const QRegularExpression emoji(
      QStringLiteral(R"(^[\p{So}\p{Sk}0-9#*]\x{FE0F}?\p{M}*.*$)"));
  static const QRegularExpression cluster(QStringLiteral(R"(\A\X\z)"));
  if (code.size() > 96 ||
      (!code.isEmpty() && EmoteCatalog::instance().lookup(code).isEmpty() &&
       (!emoji.match(code).hasMatch() || !cluster.match(code).hasMatch()))) return;
  applyReaction(server, peer, id, code, true);
}

// Store absolute values so retries are idempotent and can be coalesced.
void MessageModel::applyReaction(const QString& server, const QString& peer,
                                  quint64 id, const QString& value, bool incoming) {
  if (!m_db || !id) return;
  const int row = isCurrentChat(server, peer) ? findMessageIndex(id) : -1;
  if (!incoming && (row < 0 || !m_messages.at(row).isMsg ||
                    (m_messages.at(row).fileTransferPending && m_messages.at(row).isOwn))) return;
  const bool pending = !incoming && !savedchat::matches(server, peer);
  const QString fields = incoming ? "peerReaction = ?" : "ownReaction = ?, reactionPending = ?";
  QVariantList args{value};
  if (!incoming) args.append(int(pending));
  args << server << peer << id;
  if (!m_db->execute("UPDATE messages SET " + fields +
                      " WHERE serverAddress = ? AND fromPubKey = ? AND id = ? AND type != 2",
                      args)) return;
  if (row >= 0) {
    auto& m = m_messages[row];
    if (incoming) m.peerReaction = value;
    else m.ownReaction = value;
    emit dataChanged(index(row), index(row),
                     {incoming ? PeerReactionRole : OwnReactionRole});
  }
  if (pending) emit sendUpdate(server, peer, id, value);
}

void MessageModel::retryUpdates(const QString& server) {
  if (!m_db || server == savedchat::server) return;
  const auto rows = m_db->select(
      "SELECT fromPubKey,id,pinned,ownReaction,pinPending,reactionPending FROM messages "
      "WHERE serverAddress = ? AND (pinPending = 1 OR reactionPending = 1)", {server});
  for (const auto& entry : rows) {
    const auto row = entry.toMap();
    const auto peer = row.value("fromPubKey").toString();
    const auto id = row.value("id").toULongLong();
    if (row.value("pinPending").toBool())
      emit sendUpdate(server, peer, id, row.value("pinned").toBool());
    if (row.value("reactionPending").toBool())
      emit sendUpdate(server, peer, id, row.value("ownReaction").toString());
  }
}

void MessageModel::acknowledgeUpdate(const QString& server, const QString& peer,
                                     quint64 id, const QVariant& value) {
  // A late acknowledgement must not discard a newer edit.
  if (!m_db) return;
  const bool pin = value.typeId() == QMetaType::Bool;
  m_db->execute(pin ? "UPDATE messages SET pinPending=0 WHERE serverAddress=? AND fromPubKey=? AND id=? AND pinned=?"
                    : "UPDATE messages SET reactionPending=0 WHERE serverAddress=? AND fromPubKey=? AND id=? AND ownReaction=?",
                {server, peer, id, value});
}
