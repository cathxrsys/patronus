# Messenger comparison

[Patronus](../../README.md) · [Русский](../ru/COMPARISON.md)

[Table and scoring](../COMPARISON.md)

The comparison reflects typical use and published information. ❗ indicates partial support, settings that affect availability or limited documentation.

![Patronus](../assets/comparison/table_en.png)

**Public source code** covers the official client and server. ✅ means both are public, ❗ means only one is public, and ❌ means neither is public. [Telegram](https://telegram.org/faq#q-can-i-get-telegram-39s-server-side-code) publishes only its clients. Patronus publishes both under a [restricted license](../../LICENSE).

iMessage uses end-to-end encryption by default on Apple devices. [Local protection](https://www.apple.com/legal/privacy/data/en/messages/) depends on device security settings. With standard iCloud protection, [iCloud Backup can include the Messages encryption key](https://support.apple.com/en-us/102651).

WhatsApp uses end-to-end encryption by default for personal chats. For backups in Google Drive or iCloud, [end-to-end encryption is optional](https://about.fb.com/news/2021/10/end-to-end-encrypted-backups-on-whatsapp/).

**Sign-up without personal data** means you can create an account without giving a personal phone number, email address or real name. [Patronus](../../client/Main.qml) generates a recovery phrase on your device and lets you leave both name fields blank. Standard [Telegram](https://telegram.org/blog/ultimate-privacy-topics-2-0) sign-up requires a phone number (❌). We exclude the option of buying a costly anonymous number on Fragment. [Matrix](https://element-hq.github.io/synapse/latest/usage/configuration/config_documentation.html#registrations_require_3pid) requirements vary by homeserver (❗). The server may still see your IP address when you connect.

**Push privacy** gets a ✅ when there is evidence that the push contains no message text or the provider cannot decrypt it. The app can still display a preview after it fetches and decrypts the message on the phone. [Patronus](../../server/internal/push/service.go) sends Firebase Cloud Messaging (FCM) a generic alert. [iMessage](https://support.apple.com/guide/security/sec70e68c949/web) sends encrypted messages through Apple Push Notification service (APNs).

In a [2024 study of Android apps](https://arxiv.org/pdf/2407.10589#page=10), Signal, WhatsApp and Element used FCM to trigger a sync without including message text. Even for regular cloud chats, FCM receives an [encrypted payload](https://core.telegram.org/api/push-updates) that the [official Telegram Android app](https://github.com/DrKLO/Telegram/blob/master/TMessagesProj/src/main/java/org/telegram/messenger/PushListenerController.java) decrypts on the device (✅).

**MAX (❌).** According to [InterSecLab](https://interseclab.org/wp-content/uploads/2026/10/The-Max-Messenger_September2026_v1-1.pdf#page=26), RKS Global reported plaintext push content in FCM notifications from the Google Play build of MAX. InterSecLab could not independently verify this finding. The build from the MAX website used VKPNS for notifications and delivered messages separately. The report does not specify whether the FCM payload included chat text.

**No message text in system notifications** covers what appears on the device. [Patronus](../../client/Main.qml) always shows a generic alert (✅). In [Signal](https://support.signal.org/hc/en-us/articles/360043273491-In-App-Notification-Options), [Telegram](https://translations.telegram.org/screenshots/6584/Notifications), [iMessage](https://support.apple.com/guide/iphone/change-notification-settings-iph7c3d96bab/ios), [WhatsApp](https://faq.whatsapp.com/iphone/troubleshooting/how-to-manage-your-notifications), [Element](https://docs.element.io/latest/element-support/element-webdesktop-client-settings/notification-settings/) and [MAX](https://maxopedia.ru/spravka/akkaunt/uvedomleniya/), previews depend on settings or platform (❗). Hiding a preview on the lock screen alone does not guarantee that the system omits the text from notification history.

**Round video messages** are short videos recorded directly in chat, as in Telegram and WhatsApp. Regular video attachments count as **Media**. The Element / Matrix column covers the [official Element clients](https://github.com/element-hq/element-meta/issues/3373).

In the Messages app, you can start a FaceTime audio or video call directly from a [one-on-one](https://support.apple.com/guide/iphone/iph7801d5771/ios) or [group](https://support.apple.com/guide/iphone/iph405ab67de/ios) iMessage chat.

## Implementation notes for Patronus

1. To [protect local data](SECURITY_MODEL.md#local-data-protection) on Linux, Windows or Android, set a password under **Settings → Security** on each device. This protection is off by default.
2. Patronus prioritizes secrecy of message content over hiding the fact that communication took place.
3. On Apple Silicon, use [the macOS package script](../../client/build_macos_release.sh) to build a `.pkg` installer.
4. iOS remains a target platform, but the iPhone client will be implemented later because installing such an application on iPhone without the App Store is technically difficult.
