# Локальный стенд TinyLID

Запускай из корня VoicePen на Apple Silicon. В приложении эти файлы не используются. Нужны rustc с edition 2024, Xcode, Python 3.12 с NumPy, Homebrew soxr и whisper.cpp с ggml, существующие локальные модели и архив. Стенд не скачивает модели. Сборка TinyLID использует std, c-api, один поток и NEON. Эксперимент не требует сборки TinyASR.

Все данные запуска, включая локальные пути, хеши PCM и журналы сторонних движков, должны оставаться в игнорируемой папке `.local/lid`. Не публикуй её содержимое. Для воспроизведения на той же выборке сохрани `sample.json` и исходные WAV. Повторный select откажется заменять выборку. Другие команды обновляют соответствующие результаты. Изменение истории может повлиять на статистику переключений и тег технических слов.

```sh
umask 077
mkdir -p .local/lid
# Только при отсутствии локального checkout нужной ревизии
git init -q .local/lid/pin
git -C .local/lid/pin fetch --depth=1 https://github.com/dkaraush/tinylid.git 68b7c9df54c457ace0e001d5edc4e6729984affa
git -C .local/lid/pin checkout --detach FETCH_HEAD

model=../my-tg/submodules/tinyasr/models/tinylid.bin.gz
other=../my-tg/submodules/telegram-ios/third-party/tinylid/tinylid
bash Tools/TinyLID/build.sh .local/lid/pin
gzip -dc "$model" | cmp - .local/lid/pin/tinylid.bin
rustc --edition 2024 --crate-type cdylib --cfg 'feature="std"' --cfg 'feature="c-api"' -C opt-level=3 -C codegen-units=1 -C panic=abort "$other/src/lib.rs" -o .local/lid/new.dylib
python3.12 Tools/TinyLID/bench.py select
python3.12 Tools/TinyLID/bench.py whisper 2>.local/lid/whisper.log
python3.12 Tools/TinyLID/bench.py run "$model" main
python3.12 Tools/TinyLID/bench.py trim "$model"
python3.12 Tools/TinyLID/bench.py run "$other/tinylid.bin.gz" newer new.dylib A
for i in {1..7}; do .local/lid/probe "$model"; done >.local/lid/probe.txt
python3.12 Tools/TinyLID/verify.py "$model"
python3.12 Tools/TinyLID/report.py >.local/lid/report.txt
```

В probe.txt колонки идут в порядке чтения с gzip и загрузки (мс), RSS до и после (МиБ), времени первого и повторного запуска на секунде, затем 2, 5, 10 и 30 секундах псевдослучайного сигнала (мс), RSS после серии и пикового RSS (МиБ). В report.txt top и hit идут в порядке RU, EN, ошибки в порядке RU → EN, EN → RU. Время вызова дано в мс, p50 и p95. Сравнение warm зависит от параллельной нагрузки.

Дополнительная проба использует уже собранные frameworks проекта, GigaAM v4 Q8 из VoicePen Dev и Nemotron GGUF из `.local/lid/ggml/en.gguf`. В switch.txt идут число сэмплов, затем для каждого движка загрузка и четыре последовательных распознавания в мс. Логи держи локально.

```sh
bash Tools/TinyLID/switch.sh
.local/lid/switch >.local/lid/switch.txt 2>.local/lid/switch.log
python3.12 Tools/TinyLID/stress.py "$model" --giga-only 2>.local/lid/stress.log
python3.12 Tools/TinyLID/stress.py "$model" --nemotron-only 2>.local/lid/nemotron-stress.log
```

Stress запускает GigaAM и отдельный Whisper LID на первых 12 записях, а в режиме --nemotron-only только Nemotron сначала без нагрузки, затем с постоянными вызовами TinyLID на двух секундах. Сравни idle.txt и stress.txt, idle-nemotron.txt и stress-nemotron.txt, compare-idle.jsonl и compare-stress.jsonl. Это заведомо более частые вызовы, чем в планируемой диктовке.

## Локальная маршрутизация в Debug

Для доверенного локального checkout ревизии 68b7c9d собери liblid.dylib по инструкции выше. Размести рядом несжатую модель из проверенного источника. Приложение загружает исполняемый код из указанного каталога. Указывай только собственную сборку. В Release эта возможность и загрузка TinyLID исключены.

```sh
umask 077
gzip -dc ../my-tg/submodules/tinyasr/models/tinylid.bin.gz > .local/lid/tinylid.bin
echo '36d47bdbbb0280e9eb2c73342445dd6b89707ee768d3edd32b5c07275698fd27  .local/lid/tinylid.bin' | shasum -a 256 -c -
make build
VOICEPEN_TINYLID_DIRECTORY="$PWD/.local/lid" /private/tmp/VoicePenDerivedData/Build/Products/Debug/VoicePen.app/Contents/MacOS/VoicePen
```

Переменная задаётся только для процесса. В Dev один раз выбери язык ru и его модель, затем en и его модель. Переключись на auto и выбери установленный многоязычный Whisper как запасную модель. При выборе фиксированного языка или другой модели можно вернуться к обычной диктовке, перезапустив без переменной. На узкой модели эксперимент отключён. Автоматический маршрут не изменяет настройки. При недоступном детекторе, короткой речи, неподдерживаемом языке или таймауте используется выбранная многоязычная модель с auto. Неустановленные предпочтения пропускаются.

Для проверки укажи VOICEPEN_TINYLID_FIXTURES с путём к локальной папке с двумя файлами ru.wav и en.wav, 16 кГц, и VOICEPEN_TINYLID_DIRECTORY с путём к библиотеке и модели при запуске make test. Нужны записи с уверенно определяемой речью в первые пять секунд. Не помещай их в Git.

При наличии локального индекса можно дополнительно задать `VOICEPEN_TINYLID_SAMPLE_INDEX="$PWD/.local/lid/sample.json"` для сверки со стендом. Запускай из корня репозитория, так как архивные записи могут иметь относительные пути. Тест сравнивает только коды языка и выводит суммарные счётчики.
