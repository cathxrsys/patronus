# Протокол 5

[Patronus](../../README.md) · [English](../en/PROTOCOL.md) · [Настройки сервера](SERVER_CONFIG.md)

## Соединение

Клиент открывает WebSocket по TLS на `/` и передаёт версию в `X-Protocol-Version`. Сервер проверяет совпадение версии до входа. При смене протокола обновляйте обе стороны вместе.

Сервер проверяет владение ключом. На сервере с приглашениями новый контакт получает ограниченную сессию до приёма действующим участником. Для передачи файлов и получения клиентского конфига Firebase нужны полные права участника и токен сессии.

| Маршрут | Назначение |
| --- | --- |
| `/` | Чат, обмен ключами, приглашения и управление звонком |
| `POST /files` | Загрузка зашифрованного файла |
| `GET` или `HEAD /files/{fileID}` | Получение файла или его метаданных |
| `GET /fcm/client-config` | Публичные параметры Firebase для клиента |
| `/media/audio` и `/media/video` | Отдельные WebSocket-соединения для звука и видео |

## Звонки

Прокси должен передавать WebSocket Upgrade и заголовки `Authorization`, `X-Protocol-Version`, `X-Call-Video` одному процессу. Токены не должны попадать в журналы. Билеты и активные соединения хранятся в памяти.

Клиент запрашивает одноразовый билет на звук через запрос 13 и ответ 23, на видео — через запрос 14 и ответ 24. Билет действует десять секунд. Сервер сопоставляет участников по идентификатору звонка и взаимным адресам. После разрыва требуется новый билет.

Для звука используется Opus. Видео включается по желанию при поддержке `X-Call-Video: h264-v1` обеими сторонами. На Android используется MediaCodec, на компьютере — OpenH264. Аудио продолжает идти при задержках видео.

## Тесты

Нужны отладочная сборка, Go и Qt. Тесты используют локальные сессии и синтетические устройства.

```sh
cmake --build client/build-debug --target tst_mediatransport tst_callvideo
QT_QPA_PLATFORM=offscreen client/build-debug/tst_callvideo --expiry
(cd server && PATRONUS_MEDIA_TEST_CLIENT="$PWD/../client/build-debug/tst_mediatransport" \
  PATRONUS_VIDEO_TEST_CLIENT="$PWD/../client/build-debug/tst_callvideo" go test -race -count=1 ./...)
QT_QPA_PLATFORM=offscreen qmltestrunner -input client/tests/tst_callvideo.qml
```

[Типы запросов](../../server/internal/protocol/protocol.go) · [Маршруты](../../server/internal/server/routes.go) · [Форматы пакетов и таймауты](../en/PROTOCOL.md)
