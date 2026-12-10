# CompBar

[English](README.en.md)

CompBar скрывает значки приложений и системных меню в строке меню macOS, запоминает раскладку и открывает скрытые меню через поиск. Работает на **macOS 27 и новее, Apple silicon**.

| Поиск по меню | Системные значки |
| --- | --- |
| [![Поиск по меню приложений](docs/screenshots/search.png)](docs/screenshots/search.png) | [![Настройка системных значков](docs/screenshots/system.png)](docs/screenshots/system.png) |

## Установка

1. Скачайте `CompBar-0.0.1-macos-arm64.zip` из [GitHub Releases](https://github.com/ThePigeonKing/CompBar/releases), распакуйте и перенесите `CompBar.app` в **«Программы»**.
2. Откройте CompBar. Если macOS заблокирует первый запуск, используйте **«Всё равно открыть»** в разделе **«Конфиденциальность и безопасность»**, если настройки рабочего Mac это разрешают. Сборка подписана ad hoc и не нотарифицирована Apple. [Инструкция Apple](https://support.apple.com/102445)
3. Нажмите **«Разрешить доступ»** и включите CompBar в **Device Control and Data Access** или **«Универсальном доступе»**, в зависимости от версии macOS.

Клик по значку открывает поиск. Введите название приложения и нажмите **Enter**, чтобы открыть его меню. **⌃⌥⌘B** показывает все значки и открывает окно CompBar. Правый клик по значку открывает меню выхода.

## Сборка из исходников

Понадобятся Swift 6 и macOS SDK 27. Запустите `./scripts/build-app.sh` и перенесите `build/CompBar.app` в **«Программы»**.

[Лицензия MIT](LICENSE)
