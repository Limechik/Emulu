# Emulu

[English](#english) · [Русский](#русский)

## English

Emulu is a native Java ME emulator for jailbroken iPhone and iPad devices. It runs MIDlets locally with [Nano Java](Vendor/NanoJava/UPSTREAM.md). The release build targets **iOS 4.3** on **32-bit ARMv7**.

### Install and play

1. Download `com.lime.emulu_1.0.0.ipa` from the GitHub release, which also includes `Emulu-1.0.0-source.zip`. The IPA is signed with `ldid` and requires a compatible jailbreak installer. Emulu needs read and write access to `/var/mobile/Emulu/` for game imports.
2. Copy your `.jar` files to `/var/mobile/Emulu/` and refresh the library, or choose **Open in Emulu** from a file manager. Keep a game's `.jad` beside its JAR if you have one. Emulu also reads files in its `Documents`, `Documents/Emulu`, and `Documents/Inbox` directories.
3. Open an entry and tap **Launch**. **Demo Emulu** is included so you can check the display, controls, sound, and saves right away.

The **English** switch on the library screen changes the Emulu interface language. The **Boykisser** switch enables the falling-cat animation.

### Game settings and logs

- **Resolution** offers presets and custom widths and heights from 64 to 1024 pixels. Emulu preserves the game's aspect ratio in portrait and landscape.
- **Controls** lets you show the D-pad and number pad together, or either one on its own. Touch input and soft keys are available in all layouts. Resolution and controls are saved per game.
- **Logs** shows the last 12 runs of each game, including Java console output and error details. When a MIDlet crashes, Emulu opens its run log automatically. You can copy the log from the detail screen.

### Compatibility

| Area | Support |
| --- | --- |
| Java ME | CLDC 1.1 and common MIDP 2.0 APIs, including Canvas, GameCanvas, 2D graphics, PNG, forms, and RMS saves |
| Vendor APIs | Partial Nokia UI support and Mascot Capsule Micro3D v3 via [MascotME](Vendor/MascotME/UPSTREAM.md) |
| Audio | WAV, MIDI, and tones |
| Networking | HTTP, HTTPS, TCP client and server sockets, and UDP. HTTPS support depends on the system TLS stack and trusted certificates |

M3G, MP3 and AMR playback, Bluetooth, FileConnection, and direct `ssl://` sockets are outside the current API coverage. Game compatibility varies with the APIs and resources each JAR uses. MIDlets run inside the Emulu process.

### Build and test

Install Theos with a toolchain that can build and sign 32-bit ARM binaries. Place a copy of `iPhoneOS4.3.sdk` in `$THEOS/sdks`. The IPA build also uses `zip`. [Theos installation guide](https://theos.dev/docs/installation) · [Apple developer downloads](https://developer.apple.com/download/all/)

```sh
export THEOS="$HOME/theos"
make -j4 PACKAGE_FORMAT=ipa FINALPACKAGE=1 package
```

The IPA is written to `packages/`. The versioned Java libraries and demo JARs are ready to use. To rebuild both JARs from source and run the Linux host tests, use JDK 8, a C compiler, `make`, and Python 3.

```sh
export JAVA8_HOME=/path/to/jdk8
Scripts/classlib.sh
Scripts/demo.sh
Scripts/test.sh
Scripts/test-network.sh
```

GitHub Actions runs the host tests, including TCP and UDP over loopback. The release IPA is built locally with the legacy SDK. The IPA format, ARMv7 binary, signature, and deployment target are checked on Linux. Device testing of this release is pending.

### Reporting a game issue

Include the iPhone or iPad model, iOS version, MIDlet name and version, selected resolution, and the relevant excerpt from **Logs**.

### Credits and licenses

Emulu is licensed under the [GNU General Public License, version 3](LICENSE) (`GPL-3.0-only`). The bundled components listed below retain their respective licenses.

| Component | License |
| --- | --- |
| [Nano Java](Vendor/NanoJava/UPSTREAM.md) | [CC0 1.0](Vendor/NanoJava/LICENSE) |
| [MascotME](Vendor/MascotME/UPSTREAM.md) | [MIT](Vendor/MascotME/LICENSE) |
| DejaVu Sans bitmap glyphs | [Bitstream Vera notice](Vendor/NanoJava/FONT_LICENSE) |

---

## Русский

Emulu — нативный эмулятор Java ME для iPhone и iPad с джейлбрейком. Он запускает MIDlet локально на ядре [Nano Java](Vendor/NanoJava/UPSTREAM.md). Релизная сборка рассчитана на **iOS 4.3** и **32-битный ARMv7**.

### Установка и запуск

1. Скачайте `com.lime.emulu_1.0.0.ipa` из релиза на GitHub. Исходники этой сборки лежат там же в `Emulu-1.0.0-source.zip`. IPA подписан через `ldid` и требует совместимого установщика для устройств с джейлбрейком. Для импорта игр Emulu нужен доступ на чтение и запись в `/var/mobile/Emulu/`.
2. Скопируйте `.jar` в `/var/mobile/Emulu/` и обновите библиотеку или выберите **Открыть в Emulu** в файловом менеджере. Если у игры есть `.jad`, положите его рядом с JAR. Emulu также читает файлы из своих каталогов `Documents`, `Documents/Emulu` и `Documents/Inbox`.
3. Откройте карточку игры и нажмите **Запустить**. Встроенный **Demo Emulu** позволяет сразу проверить экран, управление, звук и сохранения.

Переключатель **English** в библиотеке меняет язык интерфейса Emulu. Переключатель **Boykisser** включает анимацию с падающими котами.

### Настройки игр и журналы

- В разделе **Разрешение** можно выбрать готовый размер или задать ширину и высоту от 64 до 1024 пикселей. Emulu сохраняет пропорции игрового экрана в книжной и альбомной ориентациях.
- В разделе **Управление** можно включить крестовину и цифровые клавиши вместе или по отдельности. Касания экрана и софт-клавиши доступны во всех раскладках. Разрешение и управление сохраняются для каждой игры.
- В разделе **Журналы** видны последние 12 запусков игры с выводом Java и информацией об ошибках. При вылете MIDlet Emulu сразу открывает журнал запуска. Текст журнала можно скопировать.

### Совместимость

| Возможность | Поддержка |
| --- | --- |
| Java ME | CLDC 1.1 и распространённые API MIDP 2.0, включая Canvas, GameCanvas, 2D-графику, PNG, формы и сохранения RMS |
| API производителей | Частичная поддержка Nokia UI и Mascot Capsule Micro3D v3 через [MascotME](Vendor/MascotME/UPSTREAM.md) |
| Звук | WAV, MIDI и тоны |
| Сеть | HTTP, HTTPS, клиентские и серверные TCP-сокеты и UDP. Работа HTTPS зависит от системной поддержки TLS и хранилища сертификатов |

Текущая сборка не поддерживает M3G, воспроизведение MP3 и AMR, Bluetooth, FileConnection и прямые сокеты `ssl://`. Совместимость игр зависит от API и ресурсов, которые использует каждый JAR. MIDlet работают в процессе Emulu.

### Сборка и тесты

Установите Theos с тулчейном, который умеет собирать и подписывать 32-битные ARM-бинарники. Поместите `iPhoneOS4.3.sdk` в `$THEOS/sdks`. Для упаковки IPA также нужен `zip`. [Установка Theos](https://theos.dev/docs/installation) · [Загрузки Apple Developer](https://developer.apple.com/download/all/)

```sh
export THEOS="$HOME/theos"
make -j4 PACKAGE_FORMAT=ipa FINALPACKAGE=1 package
```

Готовый IPA появится в `packages/`. Java-библиотека и демо уже входят в репозиторий в виде JAR. Для их пересборки из исходников и запуска тестов на Linux нужны JDK 8, C-компилятор, `make` и Python 3.

```sh
export JAVA8_HOME=/path/to/jdk8
Scripts/classlib.sh
Scripts/demo.sh
Scripts/test.sh
Scripts/test-network.sh
```

GitHub Actions запускает тесты на Linux, включая TCP и UDP через loopback. Релизный IPA собирается локально с SDK iOS 4.3. Формат IPA, ARMv7-бинарник, подпись и минимальная версия iOS проверены на Linux. Проверка этого релиза на физическом устройстве ещё предстоит.

### Как сообщить о проблеме с игрой

Укажите модель iPhone или iPad, версию iOS, название и версию MIDlet, выбранное разрешение и относящийся к ошибке фрагмент из раздела **Журналы**.

### Авторы и лицензии

Emulu распространяется по [GNU General Public License версии 3](LICENSE) (`GPL-3.0-only`). Для сторонних компонентов действуют их собственные лицензии.

| Компонент | Лицензия |
| --- | --- |
| [Nano Java](Vendor/NanoJava/UPSTREAM.md) | [CC0 1.0](Vendor/NanoJava/LICENSE) |
| [MascotME](Vendor/MascotME/UPSTREAM.md) | [MIT](Vendor/MascotME/LICENSE) |
| Растровые символы DejaVu Sans | [Условия Bitstream Vera](Vendor/NanoJava/FONT_LICENSE) |
