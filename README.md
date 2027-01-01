<p align="center">
  <img src="icons/main.png" width="104" height="104" alt="Patronus">
</p>
<h1 align="center">Patronus</h1>
<p align="center">
  Reclaim your right to privacy in your correspondence and personal life<br>
  Верните себе право на тайну переписки и личной жизни
</p>
<p align="center">
  Our goal is to combine <b>Signal’s security</b> and <b>Telegram’s ease of use</b> in a messenger <b>you can host yourself</b>.<br>
  Наша цель — совместить <b>безопасность Signal</b> и <b>удобство Telegram</b> в мессенджере, который работает <b>на ваших серверах</b>.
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
  <a href="docs/assets/screenshots/desktop-chat.png"><img src="docs/assets/screenshots/desktop-chat.png" width="71%" alt="Patronus on desktop · Чат на компьютере"></a>
  <a href="docs/assets/screenshots/mobile-chat.png"><img src="docs/assets/screenshots/mobile-chat.png" width="24%" alt="Patronus on Android · Чат на Android"></a>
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

Our goal is to protect private conversations against interception, disclosure and pressure on the infrastructure that carries them.

We designed the interface, protocol and server software specifically for Patronus.
If you use Telegram, the layout and gestures should feel familiar from the first launch.
Our aim is to make the switch feel almost seamless.

[Features](#features) · [Get started](#quick-start) · [Host a server](#host-a-server) · [Security](#security-model) · [Roadmap](#roadmap) · [Documentation](#documentation) · [Русский](#русский)

### Why Patronus

Private communication should be easy enough to use for every conversation.
That principle guides both the design of the app and the way we build the protocol.

**Security.** We take Signal’s approach to private communication as a benchmark.
End-to-end encryption is the default for every conversation, including files and calls.
No extra setup is required.

**Ease of use.** A familiar layout makes it easy to get started.
Carefully chosen typography, consistent controls and smooth transitions give Patronus its own look and feel on both desktop and mobile.

**Independence.** You decide where your messages travel.
Run a server on infrastructure you control or connect to a server operated by someone you trust.
Patronus has no single central messaging service that every conversation must pass through.

### Features

#### Interface and appearance

The desktop and Android apps share the same visual design.
The desktop layout keeps the chat list and active conversation side by side.
On a phone, the conversation fills the screen and common actions are within reach of your thumb.

The interface combines rounded message bubbles, translucent panels and smooth scrolling.
You can adjust the appearance under **Settings → Appearance**.

- Themes, chat wallpapers and accent colors
- Optional **Liquid glass** effects for chat panels, message bubbles and context menus
- Adjustable blur, tint and border opacity
- Custom name styles, avatars and profile descriptions
- Separate font size and background settings for code blocks

[View desktop and mobile screenshots](#screenshots)

#### Messaging

- One-to-one chats with end-to-end encryption enabled by default
- Replies to individual messages and swipe-to-reply on mobile
- Reactions, emoji and built-in custom emotes
- Pinned conversations and multiple pinned messages within a chat
- Delivery and read indicators, unread counts and per-chat notification controls
- **Saved Messages** for notes and files stored on the current device
- Rich text, inline code and code blocks with syntax highlighting

#### Voice, video and files

- Voice messages and round video notes with playback inside the chat
- Photo and video albums, documents and other file attachments
- Automatic media downloads with separate controls for documents
- End-to-end encrypted voice and video calls
- Independent camera controls for each participant
- Separate connections for chat, audio and video traffic

[Compare features](docs/en/COMPARISON.md) · [Full comparison table](docs/COMPARISON.md)

<a id="quick-start"></a>

### Get started

[Download Patronus](#downloads) for Windows, Linux, macOS or Android.

#### Create an account

1. Create your identity on the device. You can sign up without a phone number, email address or real name.
2. Save your recovery phrase privately and keep the words in order.
3. Set a local password under **Settings → Security** to protect history on this device.

#### Join by invitation

1. Open **Scan QR** or paste the complete **Contact code** into the add-contact screen.
2. Check who sent the invitation and select **Start session**.

A new profile automatically adopts the invited server. An existing home server stays selected.

#### Connect to your own server

1. [Install the relay](#host-a-server) or use one you already operate.
2. Save its `host:port` address under **Settings → General → Server Address**.
3. Wait for **Connected**, then open **My QR** to invite a contact.

A contact code contains the public key, server address and invitation code.
Share it privately. Use **Rotate invite** to replace the code for future contacts.
Your recovery phrase must stay private.

[Getting started guide](docs/en/GETTING_STARTED.md) · [Account and device protection](#your-account-and-your-history)

<a id="self-hosted-server"></a>

### Host a server

The server is a core part of the Patronus architecture.
A single installation can serve everyone you invite. Your contacts only need the app and an invitation.

#### Requirements

- Debian or Ubuntu with systemd on AMD64 or ARM64
- `curl` and sudo access
- A public domain pointing to the host for automatic TLS, or an existing certificate and key
- Inbound TCP ports 80 and 443 for the default configuration

#### Installation

[Review the installer](server_install.sh) before running it with privileges.

```bash
curl -fsSL https://raw.githubusercontent.com/cathxrsys/patronus/main/server_install.sh -o server_install.sh &&
chmod +x server_install.sh &&
sudo ./server_install.sh
```

The installer selects the release for your architecture, checks its SHA-256 digest and configures PostgreSQL and TLS.
It starts the server under a dedicated system account and enables it at boot.
You can install it without Go or a local copy of the repository.

| Setting | Options |
| --- | --- |
| Address | Domain or IPv4, with HTTPS on port `443` by default |
| TLS | `auto` for Let’s Encrypt with a domain, `files` for your own certificate, `test` for temporary testing |
| PostgreSQL | `local` creates a database with a generated password. `existing` connects to a dedicated database you provide. |
| Access | **`open` is the default.** Choose `private` for membership by invitation. |

In open mode, any authenticated Patronus user receives full membership.
For private mode, copy your public key from **Settings → Profile** into the installer.
Existing members can then invite contacts.

#### Management

```bash
sudo patronus-server status
sudo patronus-server logs
```

The installer prints the address to enter in your client.
Open **Diagnostics** to check connectivity, authentication and synchronization.

Edit `/etc/patronus/config.json` and run `sudo patronus-server restart` to apply changes.
Use `sudo patronus-server update` to install a newer server release.

[Installation and management](docs/en/SELF_HOSTING.md) · [All settings](docs/en/SERVER_CONFIG.md) · [Configuration file](server/config.example.json)

### How the network works

Each Patronus server operates independently.
The operator chooses the hosting provider, access policy, storage limits and whether to enable Firebase notifications for Android.
An outage at one relay leaves other deployments running.

| Component | Responsibility |
| --- | --- |
| Client | Holds the account keys, encrypts and decrypts content, and maintains local history. |
| Relay | Routes encrypted messages and calls, queues pending deliveries and temporarily stores encrypted attachments. |
| PostgreSQL | Stores the relay’s operational data, including membership records and delivery queues. |

The default retention period for attachments on the relay is seven days.
Delivered conversations remain in the local profiles on the devices.

You can replace a relay by deploying a new instance and sharing its address and invitations.
Pending messages, files awaiting download and the membership list stay on the old relay.

<a id="security-model"></a>

### Security and privacy

Patronus prioritizes the confidentiality of what you say. The relay can see who communicates and when.

#### End-to-end encryption

Messages, voice and video notes, files, call media and profile information are encrypted between the two clients.
Encryption applies automatically to every one-to-one conversation.

| Layer | Implementation |
| --- | --- |
| Identity | An Ed25519 public key identifies the account. The client generates the key pair on the device. |
| Session setup | The project’s [hybrid key exchange](doubleratchet/pqdh.cpp) combines X25519 with a post-quantum component. |
| Message keys | [Double Ratchet](doubleratchet/doubleratchet.cpp) derives fresh keys as the conversation progresses. |
| Message content | [XChaCha20-Poly1305](corecrypto/corecrypto.cpp) encrypts and authenticates message content. |
| Verification | Each contact has a **Session fingerprint** that both participants can compare. |

To verify a session, open the contact details and compare the fingerprint in person or over another trusted channel.

#### What the relay can see

The operator can observe connection IPs, the public keys communicating with each other, timing and delivery information.
The relay stores membership records, queued ciphertext, encrypted files and registered push tokens.

Android push is optional.
When enabled, the server sends Firebase a generic notification without the message text.
System notifications also omit the contents of incoming messages.

#### Current limitations

Patronus is in beta. The repository does not include an independent security audit report.
The current client can accept TLS certificate errors, including during update downloads.
Review the [security notes](SECURITY.md) before deployment.

[Security model](docs/en/SECURITY_MODEL.md) · [Protocol and calls](docs/en/PROTOCOL.md) · [Report a vulnerability](SECURITY.md#reporting-a-vulnerability)

### Your account and your history

The recovery phrase and the local password have different jobs.

| Purpose | What you need |
| --- | --- |
| Recover your identity | The recovery phrase saved when creating the account. |
| Protect history on this device | A password under **Settings → Security**. The client uses SQLCipher for the local database. |
| Keep a copy of your conversations | The complete local profile, including the database and files directory. Keep the password for a protected profile. |

**Local password protection is off by default.**
Without a password, someone with a copy of the database can read your history and attachment keys.
The recovery phrase cannot reconstruct chat history or unlock a password-protected database.

You can lock Patronus manually or set an inactivity timer.

- **Full lock** closes the database and disconnects the client.
- **Lock interface only** keeps the database open so incoming messages and calls can still arrive. Unlock to answer.

### Project status

Patronus currently supports one-to-one conversations on Windows, Linux, macOS on Apple Silicon and Android.
Group chats, group calls and channels are unavailable. iOS remains a target platform.

The client and relay currently use **protocol 5**.
When the protocol changes, update both together.
If a reverse proxy handles TLS, route chat, audio and video WebSockets to the same relay process.

[Release notes](https://github.com/cathxrsys/patronus/releases) · [Updating Patronus](docs/en/UPDATES.md) · [Source and builds](#repository-layout)

### Roadmap

1. Improve usability without weakening privacy.
2. Reduce bug count and eliminate unstable behavior.
3. Refactor critical parts of the codebase.
4. Improve deployment ergonomics for self-hosted servers.
5. Keep moving toward the practical standards people expect from a high-quality messenger.

### License and support

The project is free of charge for non-commercial use. We do not charge subscription fees, we do not sell paid plans, and we want the code to remain open for independent security review and rapid improvement.

The source code is published under a restricted all-rights-reserved model for audit, source builds, and contributions to the official repository. See [LICENSE](LICENSE) and [CONTRIBUTING.md](CONTRIBUTING.md) for the exact rules.

Every contribution helps us spend more time on development, infrastructure, bug fixing, protocol hardening, and improving the reliability of a messenger whose primary purpose is to protect private communication.

We are also actively looking for foundations and institutions willing to sponsor the project and help move it into a more official and sustainable direction.

[Contribute](CONTRIBUTING.md) · [Support Patronus](DONATE.md) · [Contact @cathxrsys](https://github.com/cathxrsys) · [Disclaimer](#disclaimer) · [Русский](#русский)

## Русский

Patronus — это мессенджер с приоритетом на безопасность и тайну переписки.

Цель проекта — защитить переписку от перехвата, раскрытия её содержимого и давления на инфраструктуру.

Мы хотим, чтобы переход с Telegram на Patronus был почти незаметным.
У приложения свой дизайн, а навигация по чатам и привычные жесты устроены так, что переучиваться практически не придётся.

[Возможности](#возможности) · [Быстрый старт](#быстрый-старт) · [Свой сервер](#свой-сервер) · [Безопасность](#модель-безопасности) · [Дорожная карта](#дорожная-карта) · [Документация](#documentation) · [English](#english)

### Почему Patronus

Мы считаем, что защищённый мессенджер должен быть достаточно удобным, чтобы в нём хотелось вести всю повседневную переписку.
Этот принцип определяет и устройство протокола, и дизайн приложения.

**Безопасность.** В защите личного общения наш ориентир — Signal.
Сквозное шифрование работает с первого сообщения в каждом диалоге.
Оно распространяется на переписку, вложения и звонки и не требует отдельной настройки.

**Удобство.** Привычное расположение кнопок помогает быстро освоиться.
Особое внимание мы уделяем типографике, плавности анимаций и единому стилю приложения на телефоне и компьютере.

**Независимость.** Вы сами решаете, через какой сервер общаться.
Можно развернуть его на своей инфраструктуре или подключиться к серверу человека, которому вы доверяете.
У Patronus нет единого центра, через который проходит вся переписка.

### Возможности

#### Интерфейс и оформление

На компьютере список чатов и открытый диалог видны одновременно.
На телефоне переписка занимает весь экран, а основные действия доступны одной рукой.
Обе версии объединяет общий стиль оформления.

Скруглённые облачка сообщений, полупрозрачные панели и плавная прокрутка придают чатам характерный вид.
В разделе **Настройки → Внешний вид** можно подобрать оформление под себя.

- Темы, фон чата и акцентные цвета
- Эффект «Жидкое стекло» для панелей, сообщений и контекстных меню
- Настройка размытия, оттенка и прозрачности границ
- Аватары, описание профиля и стили отображения имени
- Отдельные настройки фона и размера шрифта в блоках кода

[Скриншоты на компьютере и телефоне](#screenshots)

#### Переписка

- Личные чаты со сквозным шифрованием по умолчанию
- Ответ на конкретное сообщение, в том числе свайпом на телефоне
- Реакции, эмодзи и встроенный набор дополнительных смайлов
- Закрепление чатов и нескольких сообщений внутри диалога
- Отметки доставки и прочтения, счётчики непрочитанных сообщений и отключение уведомлений для отдельных чатов
- «Избранное» для заметок и файлов на текущем устройстве
- Форматирование текста, моноширинный шрифт и блоки кода с подсветкой синтаксиса

#### Голос, видео и файлы

- Голосовые сообщения и «кружочки» с воспроизведением прямо в чате
- Альбомы из фотографий и видео, документы и другие вложения
- Автозагрузка медиа с отдельными настройками для документов
- Голосовые и видеозвонки один на один со сквозным шифрованием
- Независимое управление камерой у каждого участника звонка
- Отдельные соединения для переписки, аудио и видео

[Сравнение с другими мессенджерами](docs/ru/COMPARISON.md) · [Полная таблица](docs/COMPARISON.md)

### Быстрый старт

[Скачайте Patronus](#downloads) для Windows, Linux, macOS или Android.

#### Создание аккаунта

1. Создайте аккаунт на устройстве. Номер телефона и электронная почта не требуются. Имя и фамилию можно оставить пустыми.
2. Запишите слова фразы восстановления по порядку и сохраните их в доступном только вам месте.
3. Для защиты истории на устройстве задайте локальный пароль в разделе **Настройки → Безопасность**.

#### Подключение по приглашению

1. Нажмите **«Сканировать QR»** или вставьте **код контакта** целиком в форму добавления контакта.
2. Убедитесь, что получили приглашение от нужного человека, и нажмите **«Начать сессию»**.

Новый профиль автоматически выберет сервер из приглашения. Если вы уже выбрали домашний сервер, он останется прежним.

#### Подключение к своему серверу

1. [Установите сервер](#свой-сервер) или используйте уже работающий.
2. В разделе **Настройки → Общие → Адрес сервера** укажите адрес в формате `домен:порт` и сохраните изменения.
3. Дождитесь статуса «Подключено» и откройте **«Мой QR»**, чтобы пригласить собеседника.

Код контакта содержит публичный ключ, адрес сервера и код приглашения.
Передавайте его лично. Кнопка **«Обновить приглашение»** заменит код для новых контактов.
Фразу восстановления никому не сообщайте.

[Инструкция для первого запуска](docs/ru/GETTING_STARTED.md) · [Защита аккаунта и истории](#аккаунт-и-история-переписки)

<a id="собственный-сервер"></a>

### Свой сервер

Собственный сервер — ключевая часть архитектуры Patronus.
Вы можете развернуть один сервер для всего круга общения.
Собеседникам достаточно установить клиент и принять приглашение.

#### Что потребуется

- Debian или Ubuntu с systemd на AMD64 или ARM64
- `curl` и права sudo
- Домен, направленный на сервер, для автоматического TLS либо готовый сертификат и ключ
- Доступ извне к TCP-портам 80 и 443 при стандартных настройках

#### Установка

Перед запуском с правами администратора ознакомьтесь с [кодом установщика](server_install.sh).

```bash
curl -fsSL https://raw.githubusercontent.com/cathxrsys/patronus/main/server_install.sh -o server_install.sh &&
chmod +x server_install.sh &&
sudo ./server_install.sh
```

Установщик скачает сервер для вашей архитектуры, сверит контрольную сумму SHA-256 и настроит PostgreSQL и TLS.
Установщик запустит службу от отдельного системного пользователя и включит автозапуск.
Устанавливать Go и клонировать репозиторий не нужно.

| Настройка | Варианты |
| --- | --- |
| Адрес | Домен или IPv4. По умолчанию для HTTPS используется порт `443`. |
| TLS | `auto` для Let’s Encrypt с доменом, `files` для своего сертификата, `test` для временной проверки. |
| PostgreSQL | `local` создаёт базу со случайным паролем. `existing` подключает существующую выделенную базу. |
| Доступ | **По умолчанию выбран открытый режим `open`.** Для доступа по приглашениям выберите `private`. |

В открытом режиме полные права участника получает любой пользователь Patronus, подтвердивший свой ключ.
В приватном режиме скопируйте в установщик свой публичный ключ из раздела **Настройки → Профиль**.
Дальше участники смогут приглашать своих собеседников.

#### Управление

```bash
sudo patronus-server status
sudo patronus-server logs
```

В конце установки появится адрес для подключения клиента.
В разделе «Диагностика» можно проверить доступность сервера, вход и синхронизацию.

После изменения `/etc/patronus/config.json` выполните `sudo patronus-server restart`.
Для обновления сервера используйте `sudo patronus-server update`.

[Установка и управление](docs/ru/SELF_HOSTING.md) · [Все настройки](docs/ru/SERVER_CONFIG.md) · [Файл конфигурации](server/config.example.json)

### Как устроена сеть

Каждый сервер Patronus работает независимо.
Владелец выбирает хостинг, задаёт правила доступа и лимиты хранилища. Он также решает, подключать ли уведомления Android через Firebase.
Если один сервер недоступен, остальные продолжают работать.

| Компонент | Назначение |
| --- | --- |
| Клиент | Хранит ключи аккаунта и локальную историю, шифрует и расшифровывает данные. |
| Сервер | Передаёт зашифрованные сообщения и звонки, ставит сообщения в очередь и временно хранит зашифрованные вложения. |
| PostgreSQL | Хранит служебные данные сервера, включая список участников и очередь доставки. |

По умолчанию вложения хранятся на сервере семь дней.
История доставленных сообщений остаётся в локальных профилях на устройствах.

Для смены сервера можно развернуть новый и передать собеседникам его адрес и приглашения.
На старом сервере останутся недоставленные сообщения, ожидающие загрузки файлы и список участников.

<a id="модель-безопасности"></a>

### Безопасность и приватность

У Patronus собственный протокол и серверное ПО. В первую очередь мы защищаем содержание переписки. Серверу по-прежнему виден сам факт общения.

#### Сквозное шифрование

Текст, голосовые и видеосообщения, файлы, звонки и данные профиля шифруются между устройствами собеседников.
Сквозное шифрование включено во всех личных чатах с самого начала.

| Уровень | Реализация |
| --- | --- |
| Аккаунт | Клиент создаёт пару ключей на устройстве. Публичный ключ Ed25519 служит идентификатором аккаунта. |
| Начало сессии | [Гибридный обмен ключами](doubleratchet/pqdh.cpp) сочетает X25519 и постквантовый компонент. |
| Ключи сообщений | [Double Ratchet](doubleratchet/doubleratchet.cpp) вырабатывает новые ключи по ходу переписки. |
| Содержимое сообщений | [XChaCha20-Poly1305](corecrypto/corecrypto.cpp) обеспечивает шифрование и проверку целостности сообщений. |
| Проверка сессии | Собеседники могут сравнить **отпечаток сессии** на своих устройствах. |

Для проверки откройте карточку контакта и сверьте отпечаток с собеседником лично или по другому доверенному каналу связи.

#### Что видит сервер

Владельцу сервера доступны IP-адреса подключений, публичные ключи взаимодействующих аккаунтов, время активности и сведения о доставке.
Сервер хранит список участников, очередь зашифрованных сообщений, зашифрованные файлы и зарегистрированные токены уведомлений.

Push-уведомления на Android можно подключить по желанию.
Если они включены, сервер отправляет в Firebase общее уведомление без текста сообщения.
В системных уведомлениях содержимое входящих сообщений также скрыто.

#### Текущие ограничения

Patronus находится в бета-тестировании. В репозитории нет опубликованного отчёта о независимом аудите безопасности.
Текущий клиент может игнорировать ошибки сертификатов TLS, в том числе при загрузке обновлений.
Перед развёртыванием ознакомьтесь с [ограничениями безопасности](SECURITY.md).

[Модель безопасности](docs/ru/SECURITY_MODEL.md) · [Протокол и звонки](docs/ru/PROTOCOL.md) · [Сообщить об уязвимости](SECURITY.md#как-сообщить-об-уязвимости)

### Аккаунт и история переписки

Фраза восстановления и локальный пароль решают разные задачи.

| Задача | Что понадобится |
| --- | --- |
| Восстановить аккаунт | Фраза восстановления, сохранённая при создании аккаунта. |
| Защитить историю на устройстве | Пароль в разделе **Настройки → Безопасность**. Для шифрования локальной базы используется SQLCipher. |
| Сохранить копию переписки | Полный локальный профиль, включая базу и каталог с файлами. Для защищённого профиля сохраните и пароль. |

**По умолчанию локальный пароль не установлен.**
Без пароля человек, получивший копию базы, сможет прочитать историю и ключи вложений.
С помощью фразы восстановления нельзя вернуть историю чатов или открыть защищённую паролем базу.

Приложение можно заблокировать вручную или по таймеру бездействия.

- **Полная блокировка** закрывает базу и отключает клиент от сервера.
- **«Блокировать только интерфейс»** оставляет базу открытой для приёма сообщений и звонков. Чтобы ответить на звонок, разблокируйте приложение.

### Статус проекта

Личные чаты и звонки доступны на Windows, Linux, Android и компьютерах Mac с процессорами Apple Silicon.
Групповых чатов, групповых звонков и каналов пока нет. iOS остаётся целевой платформой.

Клиент и сервер используют **версию протокола 5**.
При смене протокола обновляйте обе стороны вместе.
Если TLS обрабатывает обратный прокси, направляйте WebSocket-соединения чата, аудио и видео одному процессу сервера.

[Релизы](https://github.com/cathxrsys/patronus/releases) · [Обновления](docs/ru/UPDATES.md) · [Исходники и сборка](#repository-layout)

### Дорожная карта

1. Повышать удобство использования без ослабления приватности.
2. Снижать количество багов и убирать нестабильное поведение.
3. Рефакторить критические части кодовой базы.
4. Упрощать эксплуатацию self-hosted серверов.
5. Продолжать приближать проект к практическим стандартам, которым должен соответствовать качественный мессенджер.

### Лицензия и поддержка

Проект полностью бесплатен для некоммерческого использования. Мы не продаём подписки, не берём оплату за использование и хотим, чтобы код оставался открытым для независимого аудита безопасности и быстрого исправления найденных проблем.

Исходный код опубликован по ограниченной модели all rights reserved для аудита, сборки из исходников и вклада в официальный репозиторий. Точные правила смотрите в [LICENSE](LICENSE) и [CONTRIBUTING.md](CONTRIBUTING.md).

Любая поддержка помогает нам тратить больше времени на разработку, инфраструктуру, исправление ошибок, усиление протокола и повышение надёжности мессенджера, основная цель которого — защита частной коммуникации.

Мы также активно ищем фонды и организации, готовые проспонсировать проект и помочь вывести его в более официальное и устойчивое русло.

[Вклад в проект](CONTRIBUTING.md) · [Поддержать Patronus](DONATE.md) · [Связаться с @cathxrsys](https://github.com/cathxrsys) · [Дисклеймер](#дисклеймер) · [English](#english)

<a id="repository-layout"></a>

## Source code · Исходный код

| Directory · Каталог | English | Русский |
| --- | --- | --- |
| [client/](client/) | Qt 6 and QML clients, translations and packaging | Клиенты на Qt 6 и QML, локализация и сборка пакетов |
| [server/](server/) | Go relay, storage, calls and push notifications | Сервер на Go, хранение данных, звонки и уведомления |
| [corecrypto/](corecrypto/) | Cryptographic operations and account recovery | Криптографические операции и восстановление аккаунта |
| [doubleratchet/](doubleratchet/) | Session establishment and message keys | Установка сессий и ключи сообщений |
| [coreutils/](coreutils/) | Shared utilities | Общие вспомогательные функции |
| [certgen/](certgen/) | Test identity generator | Генератор тестовых идентификаторов |
| [docs/](docs/) | Guides, screenshots and comparison tables | Инструкции, скриншоты и таблицы сравнения |

[Build from source · Сборка из исходников](BUILD.md) · [Contributing · Участие в разработке](CONTRIBUTING.md) · [Security · Безопасность](SECURITY.md)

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

<a id="comparison"></a>
<a id="сравнение"></a>

## Comparison · Сравнение

<details>
<summary>English · View the comparison</summary>

[![English comparison](docs/assets/comparison/table_en.png)](docs/en/COMPARISON.md)

[Sources and methodology](docs/en/COMPARISON.md)

</details>

<details>
<summary>Русский · Открыть сравнение</summary>

[![Сравнение на русском](docs/assets/comparison/table_ru.png)](docs/ru/COMPARISON.md)

[Источники и критерии](docs/ru/COMPARISON.md)

</details>

[Text table · Текстовая таблица](docs/COMPARISON.md)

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
<a href="docs/assets/screenshots/mobile-chat.png"><img src="docs/assets/screenshots/mobile-chat.png" width="150" title="Conversation · Переписка" alt="Mobile chat with video, a file and a voice message"></a>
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
