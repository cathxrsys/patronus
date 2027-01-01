# Security · Безопасность

## Reporting a vulnerability

Contact the maintainer [@cathxrsys](https://github.com/cathxrsys) using the contact information on the profile. Arrange a private channel first. Keep sensitive details out of public issues and pull requests.

In private, include the affected version, platform, impact and minimal steps using disposable accounts. Redact logs. Never send real recovery phrases, passwords, private keys, session tokens or production configuration.

## Scope and limitations

- Patronus is in beta. Report the exact client and server builds. This repository does not specify a support window for older releases or provide an independent audit report.
- The [security model](docs/en/SECURITY_MODEL.md) covers message content, visible metadata and local storage. A compromised endpoint can expose unlocked data. Local database protection requires a password.
- The current [chat transport](client/src/connectiontransport.cpp) accepts certificate errors. New profiles also [enable](client/src/databaseschemaservice.cpp) `ignoreSslErrors`, which affects [update downloads](client/src/updatemanager.cpp). A successful connection alone does not establish server authenticity. Verify release files independently before installation.
- The relay is open unless `members` contains a public key. [Review access settings](docs/en/SERVER_CONFIG.md#membership) before sharing an address.

## Как сообщить об уязвимости

Свяжитесь с разработчиком [@cathxrsys](https://github.com/cathxrsys) по контактам из профиля. Сначала согласуйте закрытый канал. Не публикуйте детали уязвимости в открытых задачах и запросах на слияние.

В личной переписке укажите версию, платформу, последствия и минимальные шаги на тестовых аккаунтах. Удалите из журналов личные данные. Никогда не передавайте настоящие фразы восстановления, пароли, закрытые ключи, токены сессий или рабочую конфигурацию.

## Ограничения

- Patronus находится в бета-тестировании. Указывайте точные сборки клиента и сервера. В репозитории нет заявленного срока поддержки старых версий или опубликованного отчёта о независимом аудите.
- [Модель безопасности](docs/ru/SECURITY_MODEL.md) описывает защиту сообщений, видимые серверу метаданные и локальную базу. При компрометации устройства открытые данные могут стать доступны посторонним. Для шифрования локальной базы нужен пароль.
- В текущей версии [транспорт чата](client/src/connectiontransport.cpp) игнорирует ошибки сертификатов. В новых профилях [включён](client/src/databaseschemaservice.cpp) параметр `ignoreSslErrors`, влияющий и на [загрузку обновлений](client/src/updatemanager.cpp). Успешное подключение само по себе не подтверждает подлинность сервера. Отдельно проверяйте файлы релиза перед установкой.
- Сервер открыт, пока в `members` не указан публичный ключ. Перед распространением адреса [проверьте настройки доступа](docs/ru/SERVER_CONFIG.md#доступ).
