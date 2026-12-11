# Как собраны отчёты NPUSim

Отчёты получены 11 декабря 2026 года свежими запусками CA-симулятора Ascend950. Для каждого запуска создан новый временный рабочий каталог. Оригинальные `.npu-rep` после `npusim record -g` лежат в папке `reports/` внутри [npu-reports.zip](npu-reports.zip). Имена файлов сокращены для сопоставления со скриншотами. `cs-launcher` в запуске не участвовал.

## Отчёты и результаты

| Отчёт | Сэмпл и размер | Записанные ядра | Проверка | Пиковый RSS процесса и потомков |
| --- | --- | --- | --- | ---: |
| `axpy.npu-rep` | Elementwise AXPY Baseline, 19 500 FP32 элементов | 0 | [PASSED](logs/axpy.log) | 5 358 МиБ |
| `reduce.npu-rep` | Reduce Sum AR Baseline, FP32 78×250 | 0 | [PASSED](logs/reduce.log) | 5 361 МиБ |
| `bank.npu-rep` | Gather/Scatter, два буфера по 512 FP32 элементов, 8 lanes | 0 | [PASSED](logs/bank.log) | 5 349 МиБ |
| `falite.npu-rep` | Flash Attention Lite v12, `--size 1 1 256` | 0, AIC + AIV0 + AIV1 | [Сверка с golden, 0 ошибок на 32 768 элементах](logs/falite.log) | 5 417 МиБ |
| `low_simd.npu-rep` | AXPY с 16 FP32 элементами и 128 сложениями с одной маской | 0 | [PASSED](logs/low_simd.log) | 5 350 МиБ |
| `mixed_sync.npu-rep` | MatMul + LeakyReLU, FP16, M=512, K=128, N=128, два блока | 0 | [Сверка с golden, error ratio 0,0000](logs/mixed_sync.log) | 5 394 МиБ |
| `mixed_sync_all.npu-rep` | Тот же MatMul + LeakyReLU с записью `-n all` | 0 и 16, AIC + AIV0 + AIV1 на каждом | [Сверка с golden, error ratio 0,0000](logs/mixed_sync_all.log) | 5 396 МиБ |

Отдельный анализатор `sync_instruction_detection` отметил 5 срабатываний в FALite и 7/14 в двух запусках MatMul. Численная сверка и генерация отчётов завершились успешно. Подробности подсчёта связей в UI приведены в [описании возможностей](FEATURES.md#6-inter--intra-core-pipe-dependencies).

## Версии и команды

- CANN загружен из `/usr/local/Ascend/20261209000325022/cann/bin/setenv.bash`, целевая архитектура компиляции `dav-3510`.
- Путь `/home/churkin/Projects/mydir_npureps_with_features/npu-simulator` отсутствовал. Использован чистый соседний checkout `/home/churkin/Projects/mydir_npureps_describe_features/npu-simulator` на коммите `ae61299826a436971b0c4ddc3983f95a6fe154b3`.
- Основные сэмплы взяты из `/home/churkin/Projects/cann-samples` на коммите `9071fc58c8558b9eb2a49d2363e28c5245b17654`. Для Gather/Scatter использован небольшой сэмпл из `/home/churkin/Projects/bank-conflicts-samples` на коммите `3d180b0689c5c59415f90da91fc9b2e6f4eb6eef`.
- [Скрипт запуска](reproduce/run.sh) содержит точные пути к сэмплам, команды компиляции Bisheng с `-g`, параметры генерации данных, выбор ядер и упаковку результатов. Исходные checkout’ы для прогонов не редактировались. [Генератор Low SIMD](reproduce/make_low_simd.py) создаёт копию AXPY с маской 16 из 64. Для MatMul скрипт создаёт копию с парой `set_intra_block` / `wait_intra_block` и глобальным `SyncAll<false>()`.

Из папки с этим документом можно воспроизвести все прогоны следующей командой. Для отдельного прогона передайте имя из столбца «Отчёт» без расширения. После переноса каталога задайте `NPUSIM_SRC`, `CANN_SAMPLES` и `BANK_SAMPLES`, если checkout’ы находятся в другом месте.

```bash
bash reproduce/run.sh axpy reduce bank falite low_simd mixed_sync mixed_sync_all
```

В каждом случае вызывается `python3 -m npusim.main record <binary> -s Ascend950 -g -o <fresh-dir> --timeout 240`. PyPI-установка симулятора не нужна. Скрипт ставит checkout первым в `PYTHONPATH`, компилирует `dlopen_scope_filter.c` и использует обычный набор категорий NPUSim. Для Bank Conflicts явно включены `instr,ccu,simt,spr,ub`.

Запуски шли последовательно. [Контроль ресурсов](reproduce/limited_run.py) раз в 100 мс считал суммарный RSS процесса симулятора и потомков, ограничивал дерево двумя доступными CPU, останавливал его при RSS выше 6 144 МиБ или доступной памяти хоста ниже 2 048 МиБ и применял внешний тайм-аут 420 с. Пиковое значение из логов приведено в таблице.

[Контрольные суммы](SHA256SUMS.txt) проверяются из корня репозитория командой `sha256sum -c SHA256SUMS.txt`.

## Что видно в примерах

Скриншоты сняты 11 декабря 2026 года в английском интерфейсе. Откройте указанный файл через **Open file…**. Назначение фич и источники метрик описаны в [FEATURES.md](FEATURES.md).

### AXPY

Файл `axpy.npu-rep`.

- В Source одна из групп показывает 1 833 выполнения, 16 858 тиков и вес Relative Time 86%.
- Точка SIMD/UB на Roofline соответствует 39 000 операциям и 234 240 байтам, то есть 0,1665 оп/Б при 0,0935 TOPS.
- В SOL интерфейс показывает Vector 10% и Memory 1%. За ними стоят 10,12% активности Vector и отношение 561,55 / 50 353,92 GB/s ≈ 1,12% для SIMD/UB. Отдельная таблица `SpeedOfLightData` содержит Cube 0%, Vector 7,57% и Memory 1,51%.
- VF выдана на 3,675 мкс и начала исполняться на 4,924 мкс. После выдачи глубина очереди issue равна 1, а очередь exec становится непустой при старте VF. На дорожке ICache выбран промах около 0,452 мкс с запросом `0x10` байт.
- В Compute load analysis активность MTE2 равна 43,71%, MTE3 — 17,65%. В Memory load analysis GM → L2 и L2 → UB дают 39,66 GB/s, UB → L2 и L2 → GM — 19,83 GB/s.

### FALite v12

Файл `falite.npu-rep`. В группах AICore utilization и Sub-Core utilization видны AIC, AIV0 и AIV1. В AIC первая и последняя записанные инструкции ограничивают окно 3 787–11 595 тиков.

### MatMul + LeakyReLU

Файл `mixed_sync_all.npu-rep`. Внутри ядра показано ребро Cube → FixP. Для глобального барьера № 11 на Core 0 видна пара FixP → Scalar на 6,433 и 6,605 мкс, около 172 нс между событиями. На Core 16 есть своя пара событий этого же барьера. В выгрузке оба конца каждого FFTS-ребра имеют одинаковый `CoreId`, поэтому отдельная стрелка между ядрами 0 и 16 в этом примере отсутствует. У записанных `SET_INTRA_BLOCKI` и `WAIT_INTRA_BLOCKI` нет `sync_id`, поэтому анализатор не построил для них отдельные рёбра.

### Reduce Sum

Файл `reduce.npu-rep`. Подсказка Inefficient Data Copy на PC `0x398` относится к `MOV_OUT_TO_UB_ALIGN_V2.b32`. Инструкция выполнилась 78 раз со средним размером копирования 1 000 байт.

### Gather/Scatter

Файл `bank.npu-rep`. SIMD UB Bank Conflicts указывает на строку 33. Адреса с шагом 256 байт попадают в одну группу банков UB. При восьми активных lanes обычный Gather даёт 0 конфликтов, Gather с шагом — 7 конфликтов чтения, Scatter с шагом — 7 конфликтов записи.

### AXPY Low SIMD

Файл `low_simd.npu-rep`. Low SIMD Utilization показывает 25,0% на PC `0x558`, где FP32-инструкция использует 16 из 64 lanes.
