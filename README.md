# YMLiberty-iOS

![Platform](https://img.shields.io/badge/platform-iOS%2016.0%2B-blue)
![Swift](https://img.shields.io/badge/Swift-5.9-orange)
![License](https://img.shields.io/badge/license-MIT-green)

Нативный iOS-твик (`.dylib`) для автоматической подмены зацензуренных треков в Яндекс Музыке на оригинальные версии из открытых баз **YM Liberty DB** и **FckCensorData**.

---

## Возможности

- **Автоматический обход цензуры** — перехват аудиопотока на уровне `AVURLAsset` и `NSURLSession` с подменой на оригинальные треки.
- **Поддержка двух открытых баз**:
  - [YM Liberty DB](https://github.com/gagayhhad-tech/ym-liberty-db) (прямые MP3 с Hugging Face)
  - [FckCensorData](https://github.com/Hazzz895/FckCensorData) (GitHub Raw)
- **Локальное кэширование и автообновление** баз в фоне (раз в 5 минут или вручную).
- **Плавающий значок поверх интерфейса** — свободно перетаскивается по экрану, прилипает к краям и запоминает позицию.
- **Удобное меню настроек (SwiftUI)**:
  - Карточка текущего трека (`trackId` + статус подмены)
  - Автоматическая отправка репорта о цензуре в 1 тап
  - Локальный список исключений для отдельных треков
  - Встроенный просмотр и копирование логов прямо на iPhone
  - Очистка кэша баз и сброс позиции значка

---

## Сборка

### Через GitHub Actions (без Mac)

1. Сделайте форк этого репозитория или откройте вкладку **Actions** → **Build YMLibertyTweak**.
2. Нажмите **Run workflow**:
   - Если оставить поле `ipa_url` пустым — соберётся чистый `YMLibertyTweak.dylib`.
   - Если указать прямую ссылку на ваш decrypted `.ipa` — workflow автоматически вошьёт `YMLibertyTweak.dylib` через `cyan` и выгрузит готовый `YMLiberty-Patched.ipa` в **Artifacts**.

### Локально на macOS

```bash
brew install xcodegen
xcodegen generate
xcodebuild -project YMLibertyTweak.xcodeproj -scheme YMLibertyTweak -configuration Release -sdk iphoneos -arch arm64 CODE_SIGNING_ALLOWED=NO build
```

Готовый файл появится в `build/Release-iphoneos/YMLibertyTweak.dylib`.

---

## Установка на iPhone

Установите пропатченный `.ipa` любым удобным способом:

- **SideStore / AltStore** — бесплатный Apple ID (требуется переподпись раз в 7 дней, лимит 3 активных приложения).
- **Sideloadly** — можно вшить `YMLibertyTweak.dylib` прямо во время установки (вкладка *Advanced Options → Inject dylibs*).
- **TrollStore** — установка без переподписи (на поддерживаемых версиях iOS).
- **Сертификат Apple Developer** — подпись на 1 год без ограничений.

---

## Благодарности

- [Hazzz895/FckCensor](https://github.com/Hazzz895/FckCensor) и [Hazzz895/FckCensorData](https://github.com/Hazzz895/FckCensorData)
- [gagayhhad-tech/YandexMusicLiberty](https://github.com/gagayhhad-tech/YandexMusicLiberty) и [ym-liberty-db](https://github.com/gagayhhad-tech/ym-liberty-db)

---

## Отказ от ответственности

Проект создан исключительно в образовательных и исследовательских целях и распространяется под лицензией MIT. Репозиторий не содержит и не распространяет проприетарные бинарные файлы или `.ipa`-архивы.
