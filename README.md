# YMLiberty-iOS

![Platform](https://img.shields.io/badge/platform-iOS%2016.0%2B-blue)
![Swift](https://img.shields.io/badge/Swift-5.9-orange)
![UI](https://img.shields.io/badge/UI-Dark%20Liquid%20Glass-F5B700)
![License](https://img.shields.io/badge/license-MIT-green)

Нативный iOS-твик (`.dylib`) для автоматической подмены зацензуренных треков в Яндекс Музыке на оригинальные версии из открытых баз **YM Liberty DB**, **FckCensorData** и собственной базы **YMLibertyDB** (`GitHub + Hugging Face`).

---

## Возможности

- **Dark Liquid Glass интерфейс (iOS 16+):**
  - Полупрозрачные стеклянные карточки (`.ultraThinMaterial`) поверх мягких ambient-градиентов.
  - 3 компактные вкладки: **Обзор** | **Базы** | **Логи**.
  - Матовый плавающий значок с золотым градиентным кольцом, живым индикатором статуса (зелёный = трек подменён, жёлтый = готов, серый = пауза), haptic-отдачей и прилипанием к краю экрана.
- **Автоматический обход цензуры** — перехват аудиопотока на уровне `AVURLAsset` и `NSURLSession` с подменой на оригинальные треки.
- **3 источника баз:**
  - [YM Liberty DB](https://github.com/gagayhhad-tech/ym-liberty-db) (MP3 на Hugging Face)
  - [FckCensorData](https://github.com/Hazzz895/FckCensorData) (GitHub Raw)
  - **Своя база [ym-custom-db](https://github.com/dmlch1/ym-custom-db)** + [ym-custom-tracks](https://huggingface.co/datasets/dmlch/ym-custom-tracks) (Hugging Face Dataset)
- **Автосбор репортов о цензуре** — кнопка **Репорт** отправляет `trackId` на собственный сборщик репортов для последующего пополнения базы.
- **Локальное кэширование и автообновление** баз (каждые 5 минут или вручную).
- **Ручная подмена MP3 по URL**, список исключений для отдельных треков и встроенный тёмный экран логов с копированием в 1 тап.

---

## Сборка

### Через GitHub Actions (без Mac)

1. Открой вкладку **Actions** → **Build YMLibertyTweak**.
2. Нажми **Run workflow**:
   - Если оставить поле `ipa_url` пустым — соберётся чистый `YMLibertyTweak.dylib`.
   - Если указать прямую ссылку на decrypted `.ipa` — workflow автоматически вошьёт `YMLibertyTweak.dylib` через `cyan` и выгрузит готовый `YMLiberty-Patched.ipa` в **Artifacts**.

### Локально на macOS

```bash
brew install xcodegen
xcodegen generate
xcodebuild -project YMLibertyTweak.xcodeproj -scheme YMLibertyTweak -configuration Release -sdk iphoneos -arch arm64 CODE_SIGNING_ALLOWED=NO build
```

Готовый файл появится в `build/Release-iphoneos/YMLibertyTweak.dylib`.

---

## Установка на iPhone

- **SideStore / AltStore** — бесплатный Apple ID (переподпись раз в 7 дней).
- **Sideloadly** — вшить `YMLibertyTweak.dylib` при установке (*Advanced Options → Inject dylibs*).
- **TrollStore** — без переподписи (на поддерживаемых версиях iOS).
- **Сертификат Apple Developer** — подпись на 1 год.

---

## Благодарности

- [Hazzz895/FckCensor](https://github.com/Hazzz895/FckCensor) и [Hazzz895/FckCensorData](https://github.com/Hazzz895/FckCensorData)
- [gagayhhad-tech/YandexMusicLiberty](https://github.com/gagayhhad-tech/YandexMusicLiberty) и [ym-liberty-db](https://github.com/gagayhhad-tech/ym-liberty-db)

---

## Отказ от ответственности

Проект создан исключительно в образовательных и исследовательских целях и распространяется под лицензией MIT. Репозиторий не содержит и не распространяет проприетарные бинарные файлы или `.ipa`-архивы.
