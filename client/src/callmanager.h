#pragma once

#include <memory>

#include <QList>
#include <QQmlApplicationEngine>
#include <QQmlComponent>
#include <QQuickItem>
#include <QQuickWindow>
#include <QSet>

#include "framecipher.h"
#include "connectionmanager.h"
#include "corecrypto.h"
#include "opusplayer.h"
#include "opusrecorder.h"

class AppSessionManager;
class AudioDeviceManager;
class DatabaseManager;
class MediaTransport;
class CallVideo;
class MessageModel;
class ContactsModel;
class QScreen;

constexpr int GITTER_DEFAULT_BUFFER_MS = 150;

class CallManager : public QObject {
  Q_OBJECT
  Q_PROPERTY(QObject* video READ video NOTIFY videoChanged)
  Q_PROPERTY(QString callStatus READ callStatus NOTIFY callActivityChanged)
  Q_PROPERTY(QString callTime READ callTime NOTIFY callActivityChanged)
  Q_PROPERTY(bool speakerMuted READ speakerMuted WRITE setSpeakerMuted NOTIFY speakerMutedChanged)
  Q_PROPERTY(bool microphoneMuted READ microphoneMuted WRITE setMicrophoneMuted
                 NOTIFY microphoneMutedChanged)
  Q_PROPERTY(int relayLatencyMs READ relayLatencyMs NOTIFY relayLatencyChanged)
  Q_PROPERTY(int jitterBufferMs READ jitterBufferMs WRITE setJitterBufferMs
                 NOTIFY jitterBufferMsChanged)
  Q_PROPERTY(qreal remoteVoiceLevel READ remoteVoiceLevel NOTIFY
                 remoteVoiceLevelChanged)
 public:
  explicit CallManager(const AppSessionManager& session,
                       QQmlApplicationEngine* engine, QObject* parent = nullptr,
                       ConnectionManager* connectionManager = nullptr,
                       DatabaseManager* db = nullptr,
                       MessageModel* messageModel = nullptr,
                       ContactsModel* contactsModel = nullptr,
                       AudioDeviceManager* audioDeviceManager = nullptr);

  ~CallManager();

  Q_INVOKABLE void startCall(const QString& contactFirstName,
                             const QString& contactAvatar,
                             const QString& contactPubKey,
                             const QString& contactServer);

  Q_INVOKABLE void showCallError(const QString& contactFirstName,
                                 const QString& contactAvatar,
                                 const QString& contactPubKey,
                                 const QString& contactServer,
                                 const QString& errorMessage);

  Q_INVOKABLE void showCallRequest(const QString& contactFirstName,
                                   const QString& contactAvatar,
                                   const QString& contactServer,
                                   const QString& contactPubKey,
                                   const QString& dh_pub, const QString& id,
                                   const uint64_t callId);

  Q_INVOKABLE void discard(const QString& contactServer,
                           const QString& contactPubKey, const uint64_t callId,
                           const bool isOwnCallRequest, const QString& type);

  Q_INVOKABLE void cancel(const QString& contactServer,
                          const QString& contactPubKey, const uint64_t callId,
                          const bool isOwnCallRequest, const QString& type);

  Q_INVOKABLE void accept(const QString& contactServer,
                          const QString& contactPubKey, const QString& dh_pub,
                          const QString& id, const uint64_t callId);

  Q_INVOKABLE void stopAudioStream();
  Q_INVOKABLE void setJitterBufferMs(int ms);
  Q_INVOKABLE void dismissCallUi();
  void lockSession(bool full);
  QString callStatus() const;
  QString callTime() const { return hasCall() ? m_callTime : QString(); }
  bool hasCall() const { return m_currentCallId != 0 && m_callUi; }
  void setPreferredDesktopScreen(QScreen* screen);

  QObject* video() const;
  bool speakerMuted() const { return m_player->muted(); }
  void setSpeakerMuted(bool muted);
  bool microphoneMuted() const { return m_microphoneMuted; }
  void setMicrophoneMuted(bool muted);
  int relayLatencyMs() const { return m_relayLatencyMs; }
  int jitterBufferMs() const { return m_jitterBufferMs; }
  void onAudioFrameReceived(const QByteArray& encryptedFrame);
  void onCallAccepted();
  qreal remoteVoiceLevel() const { return m_remoteVoiceLevel; }

 signals:
  void videoChanged();
  void callActivityChanged();
  void speakerMutedChanged();
  void microphoneMutedChanged();
  void relayLatencyChanged();
  void jitterBufferMsChanged();
  void audioError(const QString& error);
  void remoteVoiceLevelChanged(qreal level);

 private slots:
  void onAudioFrameEncoded(const QByteArray& opusData);
  void onRecorderError(const QString& error);
  void onPlayerError(const QString& error);
  void onRemoteVoiceLevelChanged(qreal level);
    void onCallDiscardReceived(const QString& serverId,
                               const QString& contactPubKey,
                               uint64_t callId, const QString& reason);
  void onCallCancelReceived(const QString& serverId,
                            const QString& contactPubKey, uint64_t callId);
  void onConnectionAvailabilityChanged(const QString& serverId, bool available);
  void onOfflineSyncStarted(const QString& serverId);
  void onOfflineSyncEnded(const QString& serverId);

 private:
  struct PendingIncomingCall;
  bool callsAllowed() const;
  QObject* createCallUi(bool incoming = false);
  void updateCallVisibility();
  void destroyCallUi();
  void presentCallRequest(const PendingIncomingCall& call);
  // An answer tapped while locked must never be replayed after unlock.
  void applyPendingCallAction();
  void addCallLogMessage(const QString& contactServer,
                         const QString& contactPubKey, quint64 callId,
                         const QString& text, bool isOwnCallRequest);
  bool useEmbeddedCallUi() const;
  QQuickWindow* mainApplicationWindow() const;
  QString activeCallServerId() const;
  void resetCallState(bool closeUi);
  void setCurrentCallIdentity(const QString& contactServer,
                              const QString& contactPubKey,
                              quint64 callId);

  const AppSessionManager& m_session;
  DatabaseManager* m_db = nullptr;
  MessageModel* m_messageModel = nullptr;
  ContactsModel* m_contactsModel = nullptr;
  void startAudioStream();

  ConnectionManager* m_connectionManager;
  QQmlApplicationEngine* m_engine;
  QPointer<QObject> m_callUi;
  CoreCrypto::SessionKeys m_sessionKeys;

  std::unique_ptr<MediaTransport> m_media;
  std::unique_ptr<CallVideo> m_video;
  void bindTransport(MediaTransport* transport, bool video);
  OpusRecorder* m_recorder = nullptr;
  OpusPlayer* m_player = nullptr;

  FrameCipher m_audioCipher;

  bool m_audioActive = false;
  bool m_microphoneMuted = false;
  int m_relayLatencyMs = -1;
  int m_jitterBufferMs = GITTER_DEFAULT_BUFFER_MS;

  qreal m_remoteVoiceLevel = 0.0;
  QPointer<QScreen> m_preferredDesktopScreen;

  QString m_currentContactServer;
  QString m_currentContactPubKey;
  quint64 m_currentCallId = 0;
  QString m_callTime;
  // True while the CURRENT call still owns a live OS-level incoming-call
  // notification/ringer (set from presentCallRequest's externalRing check,
  // cleared once dismissed). resetCallState() only cancels the OS
  // notification when this is true, so ending a call that never had one (a
  // purely in-app call, or one whose notification was already dismissed at
  // accept time) cannot stomp on a different, still-ringing call's
  // notification — see NotificationHelper's single global notification slot.
  bool m_incomingNotificationPending = false;
  // Epoch seconds when the current call became active (accepted); 0 when no
  // call is active. Used to compute and persist the call's duration once it
  // ends, in resetCallState().
  quint64 m_activeCallStartEpoch = 0;

  struct PendingIncomingCall {
    QString firstName;
    QString avatarSource;
    QString contactServer;
    QString contactPubKey;
    QString dh_pub;
    QString id;
    quint64 callId = 0;
  };
  // Incoming calls received while replaying the offline message queue are held
  // here instead of being shown immediately, so that a call_cancel sitting right
  // behind the call_request in the same queue can suppress the ring. They are
  // shown (or dropped) once the sync for their server finishes. Live calls are
  // never buffered and ring instantly.
  QSet<QString> m_syncingServers;
  QList<PendingIncomingCall> m_bufferedIncomingCalls;
};
