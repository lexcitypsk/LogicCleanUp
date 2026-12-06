# Logic CleanUp

[![Download](https://img.shields.io/badge/Download-LogicCleanUp-1.0-2.0A745D?style=flat-square)](https://github.com/lexcitypsk/LogicCleanUp/releases/latest)

**Logic CleanUp** — автоматическая macOS-утилита для Logic Pro. Она берёт на себя рутинную работу по очистке проектов: открывает `.logicx`-проекты, запускает встроенный в Logic Pro инструмент очистки (`File → Project Management → Clean Up…`) и подтверждает удаление.

Logic Pro умеет удалять неиспользуемые файлы из проекта. Но делать это вручную для каждого проекта — мучение. Logic CleanUp автоматизирует этот цикл и позволяет очистить проекты за один запуск.

## ✨ Что делает Logic CleanUp

1. Вы выбираете папку с проектами Logic Pro (`.logicx`).
2. Приложение запускает Logic Pro и открывает каждый проект.
3. Закрывает всплывающие окна и диалоги (в т.ч. об отсутствии плагинов).
4. Нажимает меню `File → Project Management → Clean Up…` через автоматизацию.
5. Считывает диалог очистки, отмечает все категории.
6. В боевом режиме нажимает `OK` и ждёт завершения очистки.
7. Закрывает проект без сохранения и сохраняет отчёт.

## 🚀 Возможности

- **Пакетная обработка** — все `.logicx`-проекты из выбранной папки за один запуск.
- **Пробный прогон** — посмотреть, что будет удалено, и в каком объёме, без реального удаления.
- **Резервные копии** — перед очисткой проект копируется в папку `_LogicCleanUpBackup`.
- **Автозавершение Logic Pro** — приложение может завершить Logic Pro после обработки.
- **Отчёт** — итоги в Markdown и CSV (`~/Documents/LogicCleanUp`).
- **Статистика и журнал** — сколько освобождено, сколько файлов удалено, ошибки.

## Скачать / Download

* **macOS:** [`LogicCleanUp-1.0.0.zip`](https://github.com/lexcitypsk/LogicCleanUp/releases/download/v1.0.0/LogicCleanUp-1.0.0.zip) — Logic CleanUp (`.app`) для macOS (требуется macOS 13 или новее и установленный Logic Pro).

## 📸 Скриншоты / Screenshots

### Главный экран Logic CleanUp

![Logic CleanUp — главный экран: панель управления, список проектов, журнал](docs/screenshots/logic-cleanup-main.png)

## 🛠 Как запустить

```bash
open LogicCleanUp.app
```

1. В приложении выберите папку с проектами `.logicx`.
2. Нажмите «Старт».
3. При необходимости включите режим «Пробный прогон» или «Резервные копии».

## 🔐 Требования и разрешения

Logic CleanUp управляет интерфейсом Logic Pro через автоматизацию macOS:

- **Accessibility** — чтобы взаимодействовать с интерфейсом;
- **Automation** — чтобы Logic Pro выполнял команды от имени Logic CleanUp.

Открываются они в настройках macOS: `System Settings → Privacy & Security → Accessibility / Automation`. При первом запуске приложение предложит проверить и запросить разрешения.

## ⌨️ Командная строка

В сборке также входят утилиты:

```bash
lcx check     # статус разрешений и Logic Pro
lcx menus    # пункты меню Logic Pro
lcx dump     # снимок окон, диалогов, кнопок
lcx run <папка> --dry-run [--limit N]   # прогон без интерфейса
```

## 🧑‍💻 Сборка из исходников

```bash
./build.sh            # сборка LogicCleanUp.app
swift build           # или через Swift Package Manager
```

## 📄 Отчёт

Отчёты сохраняются в `~/Documents/LogicCleanUp/` в формате `.md` и `.csv`.

## 🧰 Для разработчиков

- `Sources/LogicCleanUp/` — основной модуль приложения (SwiftUI).
- `Sources/LogicCleanUpKit/` — вспомогательные модули (очистка, UI-automation, отчёты).
- `Sources/lcx/` — CLI-утилита `lcx`.
- `LogicCleanUp.entitlements` — entitlements (Accessibility, Apple Events).

### Диагностика ошибки запуска

Если при запуске появляется ошибка:

```
a sealed resource is missing or invalid
```

**Решение:** Переподписать приложение:

```bash
codesign --force --sign - "LogicCleanUp.app"
```

После этого ошибка исчезнет, и приложение запустится normally.
