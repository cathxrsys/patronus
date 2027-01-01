# Contributing

## English

Thank you for your interest in improving Patronus.

At the current stage of the project, we accept pull requests mainly for:

1. Performance improvements.
2. Bug fixes.
3. Stability improvements.
4. Security hardening.
5. Build, tooling, CI, and packaging fixes.
6. Documentation improvements that stay consistent with the current project direction.

Please do not open pull requests that introduce new major features, new product concepts, new protocol directions, or broad architectural shifts without prior discussion with the project developers.

New features and new concepts are discussed personally with the project developers first.

Contribution rules:

1. Keep changes focused and minimal.
2. Avoid unrelated refactoring in the same pull request.
3. Explain the problem, the solution, and any tradeoffs clearly.
4. If the change affects security, protocol behavior, storage, networking, or update logic, describe that explicitly.
5. By submitting a contribution, you agree that the maintainers may review, edit, reject, or merge it into the official repository.

### Workflow

1. Start a focused branch from `dev`, for example `git switch -c dev-repo dev`. Use a new branch name for each task. The maintainers integrate work in `dev` and publish from `main`.
2. Follow the [build guide](BUILD.md) and [test instructions](docs/en/DEVELOPMENT.md). For Go changes run `(cd server && go test ./...)`. For C++ follow the root `.clang-format`.
3. Give commits a short, descriptive subject. Keep both language versions and links in sync when changing documentation.
4. Open a pull request against `dev` with the motivation and checks performed. Use [private reporting](SECURITY.md) for sensitive issues.

## Русский

Спасибо за интерес к развитию Patronus.

На текущем этапе проекта мы в основном принимаем pull request только на темы:

1. Повышения производительности.
2. Исправления багов.
3. Повышения стабильности.
4. Усиления безопасности.
5. Исправлений, связанных со сборкой, tooling, CI и packaging.
6. Улучшений документации, если они не противоречат текущему направлению проекта.

Пожалуйста, не открывайте pull request с новыми крупными функциями, новыми продуктовыми концептами, новыми направлениями протокола или широкими архитектурными изменениями без предварительного обсуждения с разработчиками проекта.

Новые функции и новые концепты обсуждаются лично с разработчиками проекта.

Правила контрибьютинга:

1. Делайте изменения точечными и минимальными.
2. Не смешивайте в одном pull request несвязанный рефакторинг.
3. Чётко описывайте проблему, решение и компромиссы.
4. Если изменение затрагивает безопасность, поведение протокола, хранилище, сеть или логику обновлений, указывайте это явно.
5. Отправляя вклад, вы соглашаетесь с тем, что сопровождающие проекта могут проверить, изменить, отклонить или включить его в официальный репозиторий.

### Порядок работы

1. Создайте отдельную ветку от `dev`, например `git switch -c dev-repo dev`. Выберите свободное имя под свою задачу. Изменения объединяются в `dev`, стабильная ветка — `main`.
2. Сверьтесь с [инструкцией по сборке](BUILD.md) и [тестами](docs/ru/DEVELOPMENT.md). Для Go выполните `(cd server && go test ./...)`. Для C++ используйте настройки `.clang-format` из корня.
3. Кратко опишите изменение в заголовке коммита. При правке документации проверьте обе языковые версии и ссылки.
4. Откройте запрос на слияние в `dev`. Укажите цель и результаты проверки. Об уязвимостях сообщайте [приватно](SECURITY.md).
