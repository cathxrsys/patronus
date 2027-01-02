# Разработка и тесты

[Patronus](../../README.md) · [English](../en/DEVELOPMENT.md) · [Сборка](../../BUILD.md)

## Структура репозитория

| Каталог | Содержимое |
| --- | --- |
| [client](../../client) | Qt 6, интерфейс QML, локальная база, переводы и сборка для компьютеров и Android |
| [server](../../server) | Служба на Go, соединения с клиентами, PostgreSQL, файлы и push |
| [corecrypto](../../corecrypto) · [doubleratchet](../../doubleratchet) | Библиотеки клиента для работы с ключами и сессиями |
| [coreutils](../../coreutils) | Вспомогательный код |
| [certgen](../../certgen) | Утилита для экспериментов с идентификаторами аккаунтов |

## Быстрая проверка

Запускайте команды из корня репозитория. Тесты сервера работают без отдельного экземпляра PostgreSQL.

```sh
(cd server && go test ./...)
```

Для клиентских тестов нужны настроенная сборка и Qt Test. Используйте отдельный тестовый профиль. Не запускайте две версии приложения с одним профилем одновременно.

```sh
cmake -S client -B client/build-debug -DPATRONUS_SYNTAX_TESTS=ON -DPATRONUS_PRIVACY_TESTS=ON
cmake --build client/build-debug --target tst_syntax tst_profile
QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software client/build-debug/syntax_highlight/tst_syntax
ctest --test-dir client/build-debug -R '^profile$' --output-on-failure
```

## Мобильный интерфейс на macOS

В отладочной сборке с путём `client/build/patronus.app` можно открыть мобильный интерфейс в отдельном профиле.

```sh
profile_dir=$(mktemp -d)
open -n --env "APPIMAGE=$profile_dir/preview" client/build/patronus.app --args --mobile_preview
```

Окно 360 × 780 имитирует плотность 3×. Для системной клавиатуры и разрешений нужен эмулятор или устройство Android. Закройте окно через ⌘Q. В релизной сборке флаг не действует.

## Что проверить вручную

1. Создайте два тестовых профиля. Обменяйтесь кодами контактов, отправьте сообщения, документ, альбом и голосовую запись.
2. Задайте пароль, перезапустите клиент, проверьте ошибочный пароль и доступ к вложениям после разблокировки.
3. При полной блокировке соединение завершается. При блокировке интерфейса сообщения доставляются без отметки о прочтении. Проверьте оба режима, таймер, выход из сна и повторный запуск.
4. Выполните звонок в обе стороны. Проверьте передачу видео, смену камеры и восстановление соединения. [Автоматическая проверка звонков](PROTOCOL.md)

Подробные [проверки двух клиентов](../en/DEVELOPMENT.md#two-client-regression-checks) и спецификация форматов доступны на английском.

## Ресурсы и документация

- Шрифт эмодзи хранится в `client/resources/fonts/Emoji.ttf`. При замене обновите лицензию и каталог через `python3 client/tools/gen_emoji.py /path/to/emoji-test.txt`.
- Набор пользовательских эмодзи описан в `client/resources/emotes/catalog.json`. Сохраняйте связь между кодом и ID. Смещения в сообщениях измеряются в UTF-16.
- Для подсветки добавьте описание языка в `client/syntax_highlight/languages/` и пересоберите приложение. Проверьте уникальность псевдонимов.
- После правки [сравнения](../COMPARISON.md) выполните `./make_table.py`.
- Запустите `./make_screenshots.py` из корня проекта, чтобы обновить 12 снимков в `docs/assets/screenshots/`. На macOS нужна сборка Debug в `client/build` с `BUILD_MACOS_PKG=OFF`, на Linux — в `client/build-debug`. Скрипт создаёт временный профиль. Зависимости и параметры оформления перечислены в `./make_screenshots.py --help`.

### Настройки скриншотов для README

Скрипт показывает демо-контакты как верифицированные. На macOS он захватывает системные кнопки окна. Скруглённые углы окон macOS и мобильного превью сохраняются в PNG с прозрачным фоном.

```sh
./make_screenshots.py --oled --chat-bg-10 --lg-border-40 --lg-tint-60 --lg-highlight-0
```
