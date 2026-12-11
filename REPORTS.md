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

Скриншоты сделаны после открытия файлов через **Open file…** на [Profiling Report](https://profiling-report.vercel.app/). [Контрольные суммы](SHA256SUMS.txt) проверяются из корня репозитория командой `sha256sum -c SHA256SUMS.txt`.
