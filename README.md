# eyewatch

Особистий медіацентр для iPhone (SwiftUI, iOS 16+). Локальні відео, офлайн-перегляд, зовнішні субтитри SRT/VTT.

> **Статус:** вихідний код у стані «має збиратися», але його **ще жодного разу не компілювали** (у середовищі, де вносились зміни, не було macOS/Xcode). Перша збірка в CI покаже реальні помилки, якщо вони є. IPA-файлу поки що не існує. Деталі: [STATUS.md](STATUS.md).

## Як отримати застосунок на iPhone, маючи лише Windows

Потрібен безкоштовний акаунт GitHub і [Sideloadly](https://sideloadly.io/).

1. **Унікальний bundle ID.** Відкрийте `Config/eyewatch.xcconfig` і замініть `io.github.CHANGE-ME.eyewatch` на свій (наприклад `com.вашеім'я.eyewatch`, латиницею). Або задайте змінну репозиторію `EYEWATCH_BUNDLE_ID` (Settings → Secrets and variables → Actions → Variables).
2. Створіть **приватний** репозиторій на GitHub і завантажте туди вміст цієї папки (`git push`).
3. Вкладка **Actions → iOS → Run workflow**. Робота `test` проганяє юніт-тести на симуляторі; `unsigned-ipa` збирає `eyewatch-unsigned.ipa`.
4. Завантажте артефакт `eyewatch-unsigned-ipa` (zip, всередині `.ipa`).
5. У **Sideloadly** перетягніть `.ipa`, введіть свій Apple ID, натисніть Start. Sideloadly сам підписує застосунок вашим акаунтом, тому сертифікати в репозиторій класти **не потрібно**.
6. На iPhone: Налаштування → Загальні → VPN та керування пристроєм → довіряти розробнику. Для режиму розробника (iOS 16+): Налаштування → Конфіденційність і безпека → Режим розробника.

З безкоштовним Apple ID підпис діє 7 днів: потім застосунок треба знову встановити через Sideloadly. Пароль Apple ID ніде не зберігається в проєкті.

## Збірка на Mac (необов'язково)

Потрібен Xcode 15 або новіший.

```bash
# тести на симуляторі
xcodebuild test -project eyewatch.xcodeproj -scheme eyewatch \
  -destination 'platform=iOS Simulator,name=iPhone 15' CODE_SIGNING_ALLOWED=NO

# без підпису, для Sideloadly
xcodebuild archive -project eyewatch.xcodeproj -scheme eyewatch -configuration Release \
  -destination 'generic/platform=iOS' -archivePath build/eyewatch.xcarchive \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=""
```

Для власного підпису в Xcode: Signing & Capabilities → виберіть Team. Назву симулятора підставте ту, що є у вас (`xcrun simctl list devices available`).

## Структура

```
eyewatch/            вихідний код застосунку (SwiftUI)
eyewatchTests/       юніт-тести (парсер субтитрів, файли, бібліотека)
Config/              eyewatch.xcconfig – bundle ID
tools/               generate_xcodeproj.py – перегенерація файлу проєкту
.github/workflows/   CI на macOS
```

Нові Swift-файли треба додати в `tools/generate_xcodeproj.py` і запустити `python3 tools/generate_xcodeproj.py` (або додати в Xcode вручну).

## Що вміє

- Імпорт відео з «Файлів» (кілька одразу), копіювання в сховище застосунку, безпечна обробка однакових назв.
- Відео за прямим http(s)-посиланням: перегляд і завантаження для офлайну.
- Відтворення через AVPlayer, продовження з місця зупинки, повноекранний режим.
- Субтитри SRT і WebVTT із зовнішнього файлу (UTF-8, UTF-16, Windows-1251): розмір, колір, фон, відступ від низу, зсув за часом; налаштування запам'ятовуються.

## Посилання зі Stremio-сервера (127.0.0.1:11470)

Вставте посилання як є (кнопка «Add URL»). `127.0.0.1` на iPhone означає сам iPhone, тому в полі «Streaming server on your PC» вкажіть адресу ПК у локальній мережі, наприклад `192.168.1.50:11470` (на ПК: `ipconfig` → IPv4-адреса). Додаток підставить її автоматично, а кнопка «Test connection» перевірить зв'язок. iPhone і ПК мають бути в одній Wi-Fi мережі, Stremio має працювати, а iOS треба дозволити доступ до локальної мережі. Файли MKV та з аудіо AC3/DTS вбудований програвач, імовірно, не відтворить.

## Чого не вміє (поки що)

Google Drive, Stremio/Torrentio, вбудовані доріжки субтитрів, ASS/SSA, фонове завантаження. **MKV, AVI, WebM** вбудований програвач iOS зазвичай не відтворює. Торрентіо в iOS напряму не працює: можливий лише зв'язок із власним сумісним сервером, і це окремий етап.

## Google Drive

Інтеграції ще немає. Екран «Cloud» чесно про це повідомляє. План: Google Sign-In (OAuth з PKCE), мінімальні права, токени в Keychain, без секретів у застосунку. Дивіться специфікацію.
