# Обновления

[Patronus](../../README.md) · [English](../en/UPDATES.md)

## Публикация

Запустите [make_update.py](../../make_update.py) из корня той ревизии, из которой собраны пакеты. Нужен доступ к релизам через `gh auth login`, `GH_TOKEN` или `GITHUB_TOKEN`. Проверьте репозиторий и файлы перед подтверждением. Скрипт создаёт черновик, загружает файлы и манифест с версией протокола и публикует Latest. Для рабочих ссылок README сохраните все шесть имён файлов. Клиент и сервер должны поддерживать одну версию протокола.

```sh
python3 make_update.py --repo cathxrsys/patronus \
  --linux client/artifacts/appimage/release/patronus-x86_64.AppImage \
  --windows client/artifacts/windows/release/patronus.exe \
  --macos client/artifacts/macos/release/patronus-macos-arm64.pkg \
  --android client/artifacts/android/release/patronus_signed.apk \
  --server-linux server/artifacts/linux/release/patronus-server-linux-amd64 \
  --server-linux-arm64 server/artifacts/linux/release/patronus-server-linux-arm64
```

## Обзор

Механизм обновлений клиента управляется классом `UpdateManager` в десктопном и Android-клиенте.

Updater поддерживает два формата источника обновлений:

1. GitHub-репозиторий в виде `owner/repo`.
2. Прямой `http://` или `https://` URL на manifest JSON-файл.

В обоих случаях конечным источником истины является JSON manifest, в котором есть:

1. Последняя версия приложения.
2. Опциональная версия протокола для проверки совместимости.
3. Release notes.
4. Ссылка на скачиваемый артефакт для текущей платформы.

Если в manifest нет версии или нет артефакта для текущей платформы, проверка обновлений завершается ошибкой.

Клиент поддерживает обновления через Linux AppImage, переносимый Windows `.exe`, macOS Apple Silicon `.pkg` и Android `.apk`.

## Настройка репозитория

Клиент читает источник обновлений из текстовой настройки `updatesRepository`.

Примеры:

```text
your-org/patronus
```

```text
https://downloads.example.com/patronus/manifest.json
```

Поведение:

1. Если значение начинается с `http://` или `https://`, клиент считает, что это прямой URL на manifest.
2. Для записи `owner/repo` клиент формирует ссылку на манифест последнего релиза.

## Сценарий GitHub Release

Когда `updatesRepository` задан как `owner/repo`, клиент запрашивает:

```text
https://github.com/owner/repo/releases/latest/download/manifest.json
```

В latest release обязательно должен лежать asset с точным именем:

```text
manifest.json
```

Клиент следует перенаправлениям GitHub, читает манифест и выбирает файл для текущей платформы.

Что из этого следует:

1. Имя asset `manifest.json` обязательно, если вы используете GitHub releases.
2. Имена остальных файлов могут быть любыми, потому что manifest явно указывает URL артефакта.
3. Manifest может ссылаться как на GitHub release assets, так и на другой HTTPS-host или любой другой доступный download URL.

## Формат manifest

Manifest должен быть JSON-объектом.

### Обязательные данные

Updater принимает любое из этих полей как версию приложения:

1. `version`
2. `appVersion`
3. `latestVersion`

Хотя бы одно из них должно присутствовать и быть непустым.

### Опциональная версия протокола

Updater также понимает поля:

1. `protocolVersion`
2. `protocol_version`

Это поле необязательное.

Если оно присутствует и не совпадает со скомпилированной в клиент версии протокола, клиент помечает protocol mismatch. На момент написания текущая версия протокола в этом репозитории такая:

```text
5
```

### Опциональные release notes

Updater принимает release notes из:

1. `notes`
2. `releaseNotes`
3. `description`

Поле `notes` может быть:

1. Строкой.
2. Массивом строк или примитивных значений, которые можно преобразовать в строки.

### Выбор артефакта

Updater выбирает артефакт по ключу платформы.

Распознаваемые runtime-платформы:

1. `linux`
2. `windows`
3. `android`
4. `macos`

Для серверов AMD64 и ARM64 используйте `--server-linux` и `--server-linux-arm64` соответственно. Оба ключа игнорируются клиентами. Параметр `--linux` предназначен для AppImage.

Для Linux во время поиска manifest также принимается `appimage` как синоним.

Объект артефакта считается валидным, если в нём есть непустой download URL в одном из полей:

1. `url`
2. `browser_download_url`
3. `downloadUrl`

Опциональные поля имени файла:

1. `fileName`
2. `filename`
3. `name`

### Поддерживаемые layout manifest

Updater поддерживает три layout.

#### 1. `artifacts` как объект

```json
{
  "version": "1.2.0",
  "protocolVersion": "5",
  "notes": "Bug fixes and protocol hardening.",
  "artifacts": {
    "linux": {
      "url": "https://github.com/owner/repo/releases/download/v1.2.0/patronus-x86_64.AppImage",
      "fileName": "patronus-x86_64.AppImage"
    },
    "windows": {
      "url": "https://github.com/owner/repo/releases/download/v1.2.0/patronus.exe",
      "fileName": "patronus.exe"
    },
    "android": {
      "url": "https://github.com/owner/repo/releases/download/v1.2.0/patronus_signed.apk",
      "fileName": "patronus_signed.apk"
    }
  }
}
```

#### 2. `artifacts` как массив

```json
{
  "version": "1.2.0",
  "protocol_version": "5",
  "releaseNotes": [
    "Improved delivery reliability",
    "Fixed update download edge cases"
  ],
  "artifacts": [
    {
      "platform": "linux",
      "url": "https://downloads.example.com/patronus/patronus-x86_64.AppImage",
      "name": "patronus-x86_64.AppImage"
    },
    {
      "platform": "windows",
      "url": "https://downloads.example.com/patronus/patronus.exe",
      "name": "patronus.exe"
    },
    {
      "platform": "android",
      "url": "https://downloads.example.com/patronus/patronus_signed.apk",
      "name": "patronus_signed.apk"
    }
  ]
}
```

#### 3. Платформенные ключи на верхнем уровне

```json
{
  "version": "1.2.0",
  "description": "Small maintenance release.",
  "appimage": {
    "url": "https://downloads.example.com/patronus/patronus-x86_64.AppImage",
    "fileName": "patronus-x86_64.AppImage"
  },
  "windows": {
    "url": "https://downloads.example.com/patronus/patronus.exe",
    "fileName": "patronus.exe"
  },
  "android": {
    "url": "https://downloads.example.com/patronus/patronus_signed.apk",
    "fileName": "patronus_signed.apk"
  }
}
```

## Примеры

### Минимальная структура GitHub release

Assets у latest GitHub release:

1. `manifest.json`
2. `patronus-x86_64.AppImage`
3. `patronus.exe`
4. `patronus_signed.apk`

Пример `manifest.json`, загруженного как asset релиза:

```json
{
  "version": "1.2.0",
  "protocolVersion": "5",
  "notes": [
    "New release channel build.",
    "Updated Linux and Android packages."
  ],
  "artifacts": {
    "linux": {
      "url": "https://github.com/owner/repo/releases/download/v1.2.0/patronus-x86_64.AppImage",
      "fileName": "patronus-x86_64.AppImage"
    },
    "windows": {
      "url": "https://github.com/owner/repo/releases/download/v1.2.0/patronus.exe",
      "fileName": "patronus.exe"
    },
    "android": {
      "url": "https://github.com/owner/repo/releases/download/v1.2.0/patronus_signed.apk",
      "fileName": "patronus_signed.apk"
    }
  }
}
```

### Сценарий с прямым URL на manifest

Если вы не хотите завязываться на GitHub releases, можно хостить manifest самостоятельно и указывать `updatesRepository` напрямую на него.

Пример:

```text
https://downloads.example.com/patronus/stable/manifest.json
```

В этом режиме файл не обязан называться `manifest.json`, но это имя всё равно делает схему проще и понятнее.

## Поведение установки по платформам

Клиент скачивает выбранный update artifact в application data area в директорию `updates`.

В переносимых сборках Linux и Windows application data хранится в portable directory рядом с executable или AppImage:

```text
PatronusData/files/updates/
```

Поведение установки по платформам:

1. Linux: клиент ожидает AppImage-подобный сценарий замены. Он пишет временный shell script, ждёт завершения старого процесса, копирует скачанный файл поверх целевого AppImage, делает его исполняемым, перезапускает его и удаляет вспомогательный скрипт.
2. Windows: клиент пишет временный `.cmd` helper, ждёт завершения текущего процесса, копирует скачанный файл поверх текущего `.exe`, перезапускает обновлённый executable и удаляет вспомогательный скрипт.
3. Android: клиент открывает системный package installer для скачанного APK.
4. На macOS клиент открывает скачанный `.pkg` в системном установщике. Пользователь завершает установку и заново открывает Patronus.

Практические последствия для релизов:

1. Для Linux публикуйте AppImage, если хотите, чтобы встроенный install flow работал гладко.
2. Для Windows публикуйте portable `.exe`, пригодный для прямой замены, потому что встроенный flow теперь подменяет текущий executable, а не запускает отдельный installer.
3. Для Android публикуйте installable `.apk`.
4. Для публичного распространения на macOS подготовьте подписанный пакет `.pkg` для Apple Silicon, прошедший нотариальную проверку Apple.

На Windows это также означает, что директория приложения должна быть доступна текущему пользователю на запись. Если executable установлен в защищённое место вроде `Program Files`, in-place замена может не получиться без повышения прав.

## Чеклист релиза

Для GitHub-based update channel:

1. Соберите платформенные артефакты, которые хотите раздавать.
2. Создайте новый GitHub release.
3. Загрузите артефакты.
4. Загрузите asset с точным именем `manifest.json`.
5. Проверьте, что manifest указывает на корректные download URL.
6. Убедитесь, что версия в manifest новее версии, скомпилированной в уже установленный клиент.
7. Если используете `protocolVersion`, держите его синхронизированным с реально требуемой версией протокола.

Операционные замечания:

1. Сравнение версий по возможности числовое, поэтому `1.10.0` считается новее, чем `1.2.0`.
2. Если числовые версии равны или не распарсились, updater использует fallback на неравенство строк.
3. Redirects разрешены только если они не менее безопасны, чем исходный запрос.
4. Для production раздавайте manifest и артефакты по валидному HTTPS.
