# Сравнение мессенджеров

[Patronus](../../README.md) · [English](../en/COMPARISON.md)

[Таблица и методика подсчёта](../COMPARISON.md)

Сравнение основано на типичных сценариях и опубликованных данных. Знак ❗ означает частичную поддержку, зависимость от настроек или нехватку документации.

![Patronus](../assets/comparison/table_ru.png)

[Текстовая версия](COMPARISON.md) · Сравнение основано на типичных сценариях использования и открытой документации. Жёлтый восклицательный знак означает частичную поддержку, зависимость от настроек или нехватку публичных данных.

**Открытый исходный код** означает доступность исходников для чтения. ✅ — опубликованы и клиент, и сервер, ❗ — только одна из этих частей, ❌ — обе закрыты. [Telegram](https://telegram.org/faq#q-can-i-get-telegram-39s-server-side-code) публикует только клиенты. У Patronus доступны обе части, а условия использования определяет [лицензия](../../LICENSE).

В iMessage на устройствах Apple сквозное шифрование включено по умолчанию. [Локальная защита](https://www.apple.com/legal/privacy/data/ru/messages/) зависит от настроек безопасности устройства. При стандартной защите iCloud [резервная копия может содержать ключ шифрования сообщений](https://support.apple.com/ru-ru/102651).

В WhatsApp сквозное шифрование личной переписки включено по умолчанию. Для резервных копий в Google Drive или iCloud [его можно включить отдельно](https://about.fb.com/news/2021/10/end-to-end-encrypted-backups-on-whatsapp/).

**Регистрация без персональных данных** означает, что аккаунт можно создать без личного номера телефона, электронной почты и настоящего имени. [Patronus](../../client/Main.qml) создаёт фразу восстановления на устройстве. Имя и фамилию можно оставить пустыми. При обычной регистрации в [Telegram](https://telegram.org/blog/ultimate-privacy-topics-2-0) нужен номер телефона (❌). Вариант с покупкой анонимного номера на Fragment мы исключили из-за высокой цены. В [Matrix](https://element-hq.github.io/synapse/latest/usage/configuration/config_documentation.html#registrations_require_3pid) требования зависят от сервера (❗). При подключении сервер по-прежнему может видеть ваш IP-адрес.

**Защита текста в push-уведомлениях** получает ✅, если подтверждено, что текст отсутствует в уведомлении или зашифрован так, что push-сервис не может его прочитать. Приложение может показать текст на экране после того, как само загрузит и расшифрует сообщение. [Patronus](../../server/internal/push/service.go) отправляет в Firebase Cloud Messaging (FCM) общее уведомление о новом сообщении. [iMessage](https://support.apple.com/guide/security/sec70e68c949/web) передаёт сообщения через Apple Push Notification service (APNs) в зашифрованном виде.

В [исследовании Android-приложений 2024 года](https://arxiv.org/pdf/2407.10589#page=10) Signal, WhatsApp и Element передавали через FCM сигнал для синхронизации без текста сообщений. В Telegram даже для обычных облачных чатов FCM получает [зашифрованное уведомление](https://core.telegram.org/api/push-updates), которое [официальный клиент для Android](https://github.com/DrKLO/Telegram/blob/master/TMessagesProj/src/main/java/org/telegram/messenger/PushListenerController.java) расшифровывает на устройстве (✅).

**MAX (❌).** По [отчёту InterSecLab](https://interseclab.org/wp-content/uploads/2026/10/The-Max-Messenger_October2026_RU.pdf#page=28), RKS Global обнаружила в сборке MAX из Google Play передачу содержимого push-уведомлений через FCM в открытом виде. InterSecLab не смогла независимо подтвердить этот вывод. В сборке с сайта MAX уведомления шли через VKPNS, а сообщения доставлялись отдельно. В отчёте не уточняется, был ли в уведомлениях FCM сам текст переписки.

**Системные уведомления без текста сообщений** — здесь оценивается то, что видно на устройстве. [Patronus](../../client/Main.qml) всегда показывает общее уведомление (✅). В [Signal](https://support.signal.org/hc/en-us/articles/360043273491-In-App-Notification-Options), [Telegram](https://translations.telegram.org/screenshots/6584/Notifications), [iMessage](https://support.apple.com/guide/iphone/change-notification-settings-iph7c3d96bab/ios), [WhatsApp](https://faq.whatsapp.com/iphone/troubleshooting/how-to-manage-your-notifications), [Element](https://docs.element.io/latest/element-support/element-webdesktop-client-settings/notification-settings/) и [MAX](https://maxopedia.ru/spravka/akkaunt/uvedomleniya/) показ текста зависит от настроек или платформы (❗). Даже если скрыть текст на экране блокировки, он может остаться в истории уведомлений.

**Видеосообщения** — это короткие «кружочки», которые записывают прямо в чате, как в Telegram и WhatsApp. Обычные видео учитываются в строке **«Медиа»**. В столбце Element / Matrix оцениваются [официальные клиенты Element](https://github.com/element-hq/element-meta/issues/3373).

В приложении «Сообщения» можно начать аудио- или видеозвонок FaceTime прямо из [личного](https://support.apple.com/ru-ru/guide/iphone/iph7801d5771/27/ios/27) или [группового](https://support.apple.com/ru-ru/guide/iphone/iph405ab67de/27/ios/27) чата iMessage.

## Примечания по статусу Patronus

1. Чтобы включить [защиту локальных данных](SECURITY_MODEL.md#защита-локальных-данных) на Linux, Windows или Android, установите пароль в разделе **Настройки → Безопасность** на каждом устройстве. По умолчанию эта защита отключена.
2. Patronus в первую очередь защищает содержание переписки, а не пытается скрыть сам факт коммуникации.
3. На Apple Silicon [скрипт для macOS](../../client/build_macos_release.sh) собирает установщик `.pkg`.
4. iOS остаётся целевой платформой, но клиент для iPhone будет реализован позже, потому что установка такого приложения на iPhone без App Store технически сложна.
