# YMLiberty-iOS

![iOS 16+](https://img.shields.io/badge/platform-iOS%2016.0%2B-blue)
![Swift 5.9](https://img.shields.io/badge/Swift-5.9-orange)
![MIT](https://img.shields.io/badge/license-MIT-green)

Твик (`.dylib`) для Яндекс Музыки на iOS. Автоматически подменяет зацензуренные треки на оригинальные версии без цензуры.

## Что умеет

- Подменяет зацензуренные треки на оригиналы прямо во время проигрывания.
- Работает с базами [YM Liberty DB](https://github.com/gagayhhad-tech/ym-liberty-db), [FckCensorData](https://github.com/Hazzz895/FckCensorData) и своей базой [ym-custom-db](https://github.com/dmlch1/ym-custom-db).
- Обновляет базы сам (каждые 5 минут или по кнопке) и кэширует их локально.
- Имеет плавающую кнопку с индикатором статуса (зелёный — подменён, жёлтый — готов, серый — выключен) и простое меню с тремя вкладками: **Обзор**, **Базы**, **Логи**.
- Позволяет отправлять репорт о зацензуренном треке, добавлять исключения и подставлять свой MP3 по ссылке.

## Сборка

### Через GitHub Actions (без Mac)

1. Зайди в **Actions** → **Build YMLibertyTweak** → **Run workflow**.
2. Без ссылки на IPA соберётся `YMLibertyTweak.dylib`.
3. С прямой ссылкой на decrypted `.ipa` соберётся уже пропатченный `YMLiberty-Patched.ipa`.

### На macOS

```bash
brew install xcodegen
xcodegen generate
xcodebuild -project YMLibertyTweak.xcodeproj -scheme YMLibertyTweak -configuration Release -sdk iphoneos -arch arm64 CODE_SIGNING_ALLOWED=NO build
```

Готовый файл: `build/Release-iphoneos/YMLibertyTweak.dylib`.

## Установка

- **Sideloadly** — вшить `YMLibertyTweak.dylib` при установке (*Advanced Options → Inject dylibs*).
- **SideStore / AltStore** — установка пропатченного IPA (переподпись раз в 7 дней).
- **TrollStore** — без переподписи (если поддерживается твоя версия iOS).

## Благодарности

- [Hazzz895/FckCensor](https://github.com/Hazzz895/FckCensor) и [Hazzz895/FckCensorData](https://github.com/Hazzz895/FckCensorData)
- [gagayhhad-tech/YandexMusicLiberty](https://github.com/gagayhhad-tech/YandexMusicLiberty) и [ym-liberty-db](https://github.com/gagayhhad-tech/ym-liberty-db)

Лицензия MIT.
