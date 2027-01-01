<p align="center">
  <img src="icons/main.png" width="104" height="104" alt="Patronus">
</p>
<h1 align="center">Patronus</h1>
<p align="center">
  Reclaim your right to privacy in your correspondence and personal life<br>
  Верните себе право на тайну переписки и личной жизни
</p>
<p align="center">
  <a href="#english"><b>English</b></a> · <a href="#русский"><b>Русский</b></a>
</p>
<p align="center">
  <a href="https://github.com/cathxrsys/patronus/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/cathxrsys/patronus?color=386bd9"></a>
  <img alt="Beta" src="https://img.shields.io/badge/status-beta-d99632">
  <img alt="Windows, Linux, macOS, Android" src="https://img.shields.io/badge/Windows_·_Linux_·_macOS_·_Android-343a46">
  <a href="LICENSE"><img alt="All rights reserved" src="https://img.shields.io/badge/license-restricted-566173"></a>
</p>
<p align="center">
  <a href="#downloads"><b>Download · Скачать</b></a> &nbsp;|&nbsp;
  <a href="#host-a-server"><b>Self-host</b></a> · <a href="#свой-сервер"><b>Свой сервер</b></a> &nbsp;|&nbsp;
  <a href="#screenshots">Screenshots · Скриншоты</a>
</p>
<p align="center">
  <a href="docs/assets/screenshots/desktop-chat.png"><img src="docs/assets/screenshots/desktop-chat.png" width="700" alt="Patronus desktop chat with files, video and voice messages"></a>
</p>

<a id="downloads"></a>

## Downloads · Скачать

| Platform · Платформа | Architecture · Архитектура | Latest release · Последняя версия |
| --- | --- | --- |
| Windows | x86-64 | [Portable EXE](https://github.com/cathxrsys/patronus/releases/latest/download/patronus.exe) |
| Linux | x86-64 | [AppImage](https://github.com/cathxrsys/patronus/releases/latest/download/patronus-x86_64.AppImage) |
| macOS | Apple Silicon | [Installer PKG](https://github.com/cathxrsys/patronus/releases/latest/download/patronus-macos-arm64.pkg) |
| Android | ARM64 | [APK](https://github.com/cathxrsys/patronus/releases/latest/download/patronus_signed.apk) |
| Linux Server | x86-64 · ARM64 | [AMD64](https://github.com/cathxrsys/patronus/releases/latest/download/patronus-server-linux-amd64) · [ARM64](https://github.com/cathxrsys/patronus/releases/latest/download/patronus-server-linux-arm64) |

[All releases · Все версии](https://github.com/cathxrsys/patronus/releases) · [SHA-256 — GitHub API, `assets[].digest`](https://api.github.com/repos/cathxrsys/patronus/releases/latest) · [Build from source · Сборка](BUILD.md)

## English

Patronus is a privacy-first end-to-end encrypted messenger built around one central idea: security and secrecy of correspondence come first.

This project is not trying to imitate Telegram or WhatsApp. Its goal is to provide a communication channel that users can treat as maximally protected against interception, disclosure, and infrastructure-level pressure.

Messages, attachments, voice and video calls are end-to-end encrypted. You can create an account without a phone number or email address. A contact can invite you to their server by QR code.

[First conversation](docs/en/GETTING_STARTED.md) · [Host a server](#host-a-server) · [Comparison](docs/en/COMPARISON.md) · [Documentation](#documentation)

<a id="quick-start"></a>

### Get started

1. [Download your client](#downloads), create an account and save the recovery phrase privately.
2. **Have an invitation?** Scan your contact’s QR or paste their contact code, then choose **Start session**. A new profile adopts the invited server.
3. **Hosting?** Enter `host:port` under **Settings → General → Server Address**. Wait for **Connected**, then share **My QR** privately.
4. Set a local password under **Settings → Security** on each device. The recovery phrase restores your identity. It cannot recover chat history or unlock a password-protected database.

<a id="self-hosted-server"></a>

### Host a server

The server is not a side feature. It is a core part of the architecture, and it should be self-hosted.

Use Debian or Ubuntu with systemd on AMD64 or ARM64. For automatic TLS, point your domain to the host and allow TCP 80 and 443. You need `curl` and sudo access. [Review the installer](server_install.sh).

```bash
curl -fsSL https://raw.githubusercontent.com/cathxrsys/patronus/main/server_install.sh -o server_install.sh &&
chmod +x server_install.sh &&
sudo ./server_install.sh
```

The installer verifies the release binary, configures PostgreSQL and TLS, and enables the service on boot. **Access defaults to open.** Every authenticated user gets full membership. Choose `private` and paste your public key from **Settings → Profile** for an invitation-based server.

Use `sudo patronus-server status` to check the service. [Setup and management](docs/en/SELF_HOSTING.md) · [Configuration](docs/en/SERVER_CONFIG.md)

<a id="security-model"></a>

### Privacy and status

- The relay can observe IP addresses, which public keys communicate, timing and delivery information. It queues encrypted data for offline delivery. Android push via Firebase is optional.
- The local database is unencrypted until you set a password. The current client can ignore TLS certificate errors. Review [security limitations](SECURITY.md) and the [security model](docs/en/SECURITY_MODEL.md).
- **Beta** builds can change or regress. Update clients and servers together when the protocol changes. Current protocol **5** supports separate audio and video connections. Group chats and the iOS client are not available yet. iOS remains a target platform.
- The project is free of charge for non-commercial use. We do not charge subscription fees, we do not sell paid plans, and we want the code to remain open for independent security review and rapid improvement.

[License](LICENSE) · [Disclaimer](#disclaimer) · [Contribute](CONTRIBUTING.md) · [Support Patronus](DONATE.md) · [Contact @cathxrsys](https://github.com/cathxrsys)

## Русский

Patronus — это мессенджер с приоритетом на безопасность и тайну переписки.

Проект не пытается мимикрировать под Telegram или WhatsApp. Его задача — дать пользователю такой канал связи, который он может считать максимально защищённым от перехвата, раскрытия содержимого переписки и давления на инфраструктуру.

Переписка, файлы, голосовые и видеозвонки защищены сквозным шифрованием. Для регистрации не нужны номер телефона и почта. Можно подключиться к серверу собеседника по QR-коду.

[Первая переписка](docs/ru/GETTING_STARTED.md) · [Свой сервер](#свой-сервер) · [Сравнение](docs/ru/COMPARISON.md) · [Документация](#documentation)

### Быстрый старт

1. [Скачайте клиент](#downloads), создайте аккаунт и сохраните фразу восстановления в месте, доступном только вам.
2. **Есть приглашение?** Отсканируйте QR-код собеседника или вставьте код контакта и нажмите **«Начать сессию»**. Новый профиль автоматически выберет сервер из приглашения.
3. **У вас свой сервер?** Введите `домен:порт` в разделе **Настройки → Общие → Адрес сервера**. Дождитесь статуса «Подключено» и отправьте собеседнику код из раздела **«Мой QR»** по закрытому каналу.
4. Задайте локальный пароль в разделе **Настройки → Безопасность** на каждом устройстве. Фраза восстановления возвращает доступ к аккаунту. Восстановить с её помощью историю чатов или открыть защищённую паролем базу нельзя.

<a id="собственный-сервер"></a>

### Свой сервер

Сервер здесь не второстепенная опция. Это ключевая часть архитектуры, и его можно и нужно разворачивать самостоятельно.

Подойдёт Debian или Ubuntu с systemd на AMD64 или ARM64. Для автоматического TLS направьте домен на сервер и откройте TCP-порты 80 и 443. Понадобятся `curl` и права sudo. [Код установщика](server_install.sh).

```bash
curl -fsSL https://raw.githubusercontent.com/cathxrsys/patronus/main/server_install.sh -o server_install.sh &&
chmod +x server_install.sh &&
sudo ./server_install.sh
```

Установщик проверит контрольную сумму сервера, настроит PostgreSQL и TLS, запустит службу и включит автозапуск. **По умолчанию доступ открыт** всем пользователям Patronus, подтвердившим свой ключ. Для доступа по приглашениям выберите `private` и вставьте свой публичный ключ из **Настройки → Профиль**.

Проверить службу можно командой `sudo patronus-server status`. [Установка и управление](docs/ru/SELF_HOSTING.md) · [Настройки сервера](docs/ru/SERVER_CONFIG.md)

<a id="модель-безопасности"></a>

### Приватность и статус проекта

- Сервер видит IP-адреса, взаимодействующие публичные ключи, время активности и сведения о доставке. Он временно хранит зашифрованные данные для получателей вне сети. Push-уведомления Android через Firebase опциональны.
- Пока пароль не задан, локальная база хранится в открытом виде. Текущий клиент может игнорировать ошибки сертификатов TLS. Подробнее в [ограничениях безопасности](SECURITY.md) и [модели защиты](docs/ru/SECURITY_MODEL.md).
- **Бета-версия.** Возможны ошибки и изменения. При смене протокола обновляйте сервер и клиенты вместе. Текущая версия протокола **5** поддерживает отдельные соединения для аудио и видео. Групповых чатов и клиента для iOS пока нет. iOS остаётся целевой платформой.
- Проект полностью бесплатен для некоммерческого использования. Мы не продаём подписки, не берём оплату за использование и хотим, чтобы код оставался открытым для независимого аудита безопасности и быстрого исправления найденных проблем.

[Лицензия](LICENSE) · [Дисклеймер](#дисклеймер) · [Вклад в проект](CONTRIBUTING.md) · [Поддержать](DONATE.md) · [Связаться с @cathxrsys](https://github.com/cathxrsys)

<a id="documentation"></a>

## Documentation · Документация

| English | Русский |
| --- | --- |
| [First conversation](docs/en/GETTING_STARTED.md) | [Первая переписка](docs/ru/GETTING_STARTED.md) |
| [Install and operate](docs/en/SELF_HOSTING.md) · [Settings](docs/en/SERVER_CONFIG.md) | [Установка и управление](docs/ru/SELF_HOSTING.md) · [Настройки](docs/ru/SERVER_CONFIG.md) |
| [Build](docs/en/BUILD.md) · [Android](docs/en/ANDROID_BUILD.md) | [Сборка](docs/ru/BUILD.md) · [Android](docs/ru/ANDROID_BUILD.md) |
| [Development and tests](docs/en/DEVELOPMENT.md) · [Updates](docs/en/UPDATES.md) | [Разработка и тесты](docs/ru/DEVELOPMENT.md) · [Обновления](docs/ru/UPDATES.md) |
| [Security model](docs/en/SECURITY_MODEL.md) · [Protocol](docs/en/PROTOCOL.md) | [Модель безопасности](docs/ru/SECURITY_MODEL.md) · [Протокол](docs/ru/PROTOCOL.md) |
| [Comparison and sources](docs/en/COMPARISON.md) | [Сравнение и источники](docs/ru/COMPARISON.md) |

<details>
<summary>Project and roadmap · Проект и дорожная карта</summary>

### License and support

The source code is published under a restricted all-rights-reserved model for audit, source builds, and contributions to the official repository. See [LICENSE](LICENSE) and [CONTRIBUTING.md](CONTRIBUTING.md) for the exact rules.

We are also actively looking for foundations and institutions willing to sponsor the project and help move it into a more official and sustainable direction. [Contact @cathxrsys](https://github.com/cathxrsys)

### Roadmap

1. Improve usability without weakening privacy.
2. Reduce bug count and eliminate unstable behavior.
3. Refactor critical parts of the codebase.
4. Improve deployment ergonomics for self-hosted servers.
5. Keep moving toward the practical standards people expect from a high-quality messenger.

### Лицензия и поддержка

Исходный код опубликован по ограниченной модели all rights reserved для аудита, сборки из исходников и вклада в официальный репозиторий. Точные правила смотрите в [LICENSE](LICENSE) и [CONTRIBUTING.md](CONTRIBUTING.md).

Мы также активно ищем фонды и организации, готовые проспонсировать проект и помочь вывести его в более официальное и устойчивое русло. [Связаться с @cathxrsys](https://github.com/cathxrsys)

### Дорожная карта

1. Повышать удобство использования без ослабления приватности.
2. Снижать количество багов и убирать нестабильное поведение.
3. Рефакторить критические части кодовой базы.
4. Упрощать эксплуатацию self-hosted серверов.
5. Продолжать приближать проект к практическим стандартам, которым должен соответствовать качественный мессенджер.

</details>

<details>
<summary>Comparison · Сравнение</summary>

[![English comparison](docs/assets/comparison/table_en.png)](docs/en/COMPARISON.md)
[![Сравнение на русском](docs/assets/comparison/table_ru.png)](docs/ru/COMPARISON.md)

[Text table · Текстовая таблица](docs/COMPARISON.md)

</details>

<a id="screenshots"></a>

## Screenshots · Скриншоты

### Desktop · Десктоп

<a href="docs/assets/screenshots/desktop-chat-media.png"><img src="docs/assets/screenshots/desktop-chat-media.png" width="640" alt="Video and photo album in a desktop conversation"></a>

<a href="docs/assets/screenshots/desktop-chat-files.png"><img src="docs/assets/screenshots/desktop-chat-files.png" width="640" alt="Desktop chat with TXT and CSV attachments and a round video message showing lilacs"></a>

<a href="docs/assets/screenshots/desktop-chat-formatting.png"><img src="docs/assets/screenshots/desktop-chat-formatting.png" width="640" alt="Bold, italic and monospace text with a syntax-highlighted C++ code block on desktop"></a>

<p>
<a href="docs/assets/screenshots/desktop-call.png"><img src="docs/assets/screenshots/desktop-call.png" width="316" title="Incoming call · Входящий звонок" alt="Incoming call from qwecloud on desktop"></a>
<a href="docs/assets/screenshots/desktop-call-active.png"><img src="docs/assets/screenshots/desktop-call-active.png" width="316" title="Active call · Во время звонка" alt="Desktop call with qwecloud showing the verification code and call controls"></a>
</p>

### Mobile · Мобильная версия

<p>
<a href="docs/assets/screenshots/mobile-chats.png"><img src="docs/assets/screenshots/mobile-chats.png" width="150" title="Chats · Чаты" alt="Chat list with two pinned conversations"></a>
<a href="docs/assets/screenshots/mobile-chat.png"><img src="docs/assets/screenshots/mobile-chat.png" width="150" title="Conversation · Переписка" alt="Mobile chat with a round video message showing a sunset, a ZIP archive and a voice message"></a>
<a href="docs/assets/screenshots/mobile-chat-media.png"><img src="docs/assets/screenshots/mobile-chat-media.png" width="150" title="Media · Медиа" alt="Video preview and a two-photo album"></a>
<a href="docs/assets/screenshots/mobile-chat-files.png"><img src="docs/assets/screenshots/mobile-chat-files.png" width="150" title="Files · Файлы" alt="Mobile chat with TXT and CSV attachments and a round video message showing lilacs"></a>
</p>

<p>
<a href="docs/assets/screenshots/mobile-call.png"><img src="docs/assets/screenshots/mobile-call.png" width="220" title="Incoming call · Входящий звонок" alt="Incoming call from qwecloud on mobile"></a>
<a href="docs/assets/screenshots/mobile-call-active.png"><img src="docs/assets/screenshots/mobile-call-active.png" width="220" title="Active call · Во время звонка" alt="Mobile call with qwecloud showing the verification code and call controls"></a>
</p>

## Disclaimer

In many countries, privacy of correspondence and private life is recognized as a basic right. Even so, we do not accept responsibility for possible violations of local law in jurisdictions where the use, possession, deployment, or operation of such software is restricted.

Responsibility for using the program lies solely with the person who uses it.

You are responsible for understanding your local laws before deploying or using this software.

## Дисклеймер

Хотя во многих странах тайна переписки и частная жизнь признаются базовым правом человека, мы не несем ответственности за возможные нарушения местного законодательства в юрисдикциях, где использование, хранение, развёртывание или эксплуатация такого программного обеспечения ограничены.

Ответственность за использование программы лежит исключительно на том, кто её использует.

Перед использованием или развёртыванием этого ПО вы обязаны самостоятельно проверить применимое к вам местное законодательство.
