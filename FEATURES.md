# NPUSim в Profiling Report

Проверено 11 декабря 2026 года на [Profiling Report](https://profiling-report.vercel.app/). Скачайте и распакуйте [npu-reports.zip](npu-reports.zip). В Profiling Report выберите **Open file…** и откройте указанный `.npu-rep` из папки `reports/`. Скриншоты сняты с английской локалью интерфейса. Команды, версии и логи приведены в [REPORTS.md](REPORTS.md).

В описаниях приведены имена таблиц и представлений SQLite после анализа. Внутри `.npu-rep` непустые наборы экспортируются в одноимённые CSV. События Timeline также экспортируются в `core_*_tracing_report_*.json`. Полоса на Timeline показывает интервал события, вертикальная отметка — момент события, ступенчатый график — состояние счётчика во времени.

## Основные возможности

### 1. Source / Assembly Viewer

AXPY (`axpy.npu-rep`) → **Source** → **Source and SASS**. Слева исходный код, справа дизассемблированные инструкции с адресами в hex. Выбор строки помогает перейти к связанным инструкциям. **Instructions Executed** — число динамических выполнений, **Instruction Ticks** — сумма их длительностей в тиках симулятора. **Relative Time** — логарифмически нормированный вес по длительности. Например, у тяжёлой группы на скриншоте видны 1 833 выполнения, 16 858 тиков и 86%. Складывать значения **Relative Time** как доли wall-clock времени нельзя.

Данные лежат в `SourceFiles`, `SourceLines`, `SourceInstructions`, `DebugInfo` и `ExecutedInstructions`. Агрегаты для столбцов доступны в `SourceLineMetrics` и `AsmMetrics`. Дополнительные столбцы используют `VectorUtilizations`, `UbBankConflictsCross` и данные SIMD stall sampling.

![Source и Assembly в AXPY](screenshots/01-source-assembly.png)

### 2. Roofline

AXPY (`axpy.npu-rep`) → **Report statistics** → **Roofline**. По X отложена арифметическая интенсивность в операциях на байт, по Y — производительность в TOPS. Обе шкалы логарифмические. Наклонный участок потолка задаётся пиковой пропускной способностью памяти, горизонтальный — пиком вычислителя. Точка AXPY для SIMD/UB соответствует 39 000 операциям и 234 240 байтам, то есть 0,1665 оп/Б при 0,0935 TOPS. Сравнивать её следует с потолком того же типа вычислений, формата данных и пути памяти.

Данные точки лежат в `RooflinePoints`, частота и охват ядер — в `RooflineMetadata`, вычислительные и bandwidth-потолки — в `RooflineComputePeaks` и `RooflineBandwidthPeaks`.

![Roofline и точка AXPY](screenshots/02-roofline.png)

### 3. Speed-of-Light

AXPY (`axpy.npu-rep`) → **Report statistics** → **Throughput** → **Speed Of Light (SOL) [%]**. В текущей сборке сайта для этого формата отчёта Cube и Vector берутся из доли активности вычислительных pipeline. Vector для AXPY равен 10,12% и подписан как 10%. Memory берётся из Roofline. Сайт усредняет пропускную способность с весом по длительности в пределах каждой пары «устройство–путь памяти» и показывает наибольшее отношение к пику. Для SIMD/UB AXPY это 561,55 / 50 353,92 GB/s ≈ 1,12%, на графике — 1%.

Сайт использует `PipeUtilizationHist` для Cube/Vector и `RooflinePoints` с `RooflineBandwidthPeaks` для Memory. В пакете есть и отдельная таблица анализатора `SpeedOfLightData`. Она содержит для AXPY Cube 0%, Vector 7,57% и Memory 1,51%. Анализатор считает Cube и Vector по идеальному числу тактов для выполненной работы, а Memory — по собранным данным DDR и пиковому bandwidth. Эти значения в данном виде сайта не читаются из `SpeedOfLightData.csv`.

![Speed Of Light в отчёте AXPY](screenshots/03-speed-of-light.png)

## Дорожки и анализ Timeline

### 4. AICore Utilization

FALite v12 (`falite.npu-rep`) → **Timeline**, внизу группа **AICore utilization**. Полосы AIC, AIV0 и AIV1 показывают окно от первой до последней записанной инструкции каждого субядра. В FALite видны все три. В AIC, например, границы 3 787–11 595 тиков. Процент в аргументах события нормирует длину окна на интервал от первой до последней инструкции по всем записанным ядрам и субядрам. Внутри окна возможны простои.

Данные берутся из `ExecutedInstructions` и `CoreTypes` через представление `AiCoreOccupancy`. UI читает также отдельный `aicore_utilization.json`.

![Окна AIC/AIV0/AIV1 и графики Sub-Core Utilization](screenshots/04-05-core-and-subcore-utilization.png)

### 5. Sub-core Utilization

FALite v12 (`falite.npu-rep`) → **Timeline** → **Sub-Core utilization**. Ступени показывают долю одновременно активных pipeline в AIC, AIV0 и AIV1. Для AIC анализатор учитывает Cube, FixP, MTE1 и MTE2, так что 50% соответствует двум активным pipeline из четырёх. Для AIV учитываются MTE2, MTE3 и PUSHQ, так что одна активная очередь даёт около 33%. Скриншот общий с AICore Utilization.

Данные лежат в `UnitUtilization` (`Tick`, `Util`, `CoreId`, `CoreTypeId`). При расчёте используются начало и конец инструкций из `ExecutedInstructions`.

### 6. Inter & Intra-core Pipe Dependencies

MatMul + LeakyReLU с записью всех ядер (`mixed_sync_all.npu-rep`) → **Timeline**. Выбор инструкции рисует стрелку к связанному событию. Внутри ядра пара SET/WAIT связывает pipeline производителя и потребителя, например Cube → FixP. В режиме **FFTS Cross Core** стрелка связывает выставление флага с его ожиданием. Для глобального барьера № 11 на Core 0 видна пара FixP → Scalar, от 6,433 до 6,605 мкс. Разница между отметками — около 172 нс. На Core 16 в записи есть своя пара событий этого же барьера.

Оба конца связи лежат в `PipeDependency` с общим `EventId`, типом связи в `CategoryId` и указателем конца в `FlowEnd`. Строки связываются с `ExecutedInstructions` по `ExecInstrId`. В трассе межъядерный барьер представлен локальными парами событий на Core 0 и Core 16. Выгрузка не содержит ребра между двумя разными `CoreId`: для обоих концов каждого из двух FFTS-рёбер идентификатор ядра совпадает. Инструкции `SET_INTRA_BLOCKI` и `WAIT_INTRA_BLOCKI` присутствуют в записи без `sync_id`, поэтому для них анализатор не построил отдельные рёбра.

![Внутриядерная связь Cube → FixP](screenshots/06-intra-core-dependency.png)

![Запись FFTS Cross Core для глобального барьера](screenshots/06-pipe-dependencies.png)

### 7. Instruction Dispatch Events

AXPY (`axpy.npu-rep`) → **Timeline** → `AIV0_PUSHQ_DISPATCH`. Маркер фиксирует момент выдачи инструкции. Начало полосы исполнения показывает, когда pipeline приступил к ней. Например, VF выдана на 3,675 мкс и начала исполняться на 4,924 мкс. Разница около 1,25 мкс включает ожидание до начала исполнения.

`DispatchTime.DispatchTimeTick` и `ExecutedInstructions.ExecInstrTickStart` связываются по `ExecInstrId`. В trace связь помечена как `Dispatch time`.

![Момент выдачи VF на дорожке dispatch](screenshots/07-instruction-dispatch.png)

### 8. Instruction Cache Events

AXPY (`axpy.npu-rep`) → **Timeline** → `AIV0_ICACHE_EVENTS`. В `ICACHE_READ` видны обращения, включая `ICACHE_MISS`. На соседней дорожке видны интервалы refill. У маркера можно посмотреть тип, PC и размер в байтах. Для выбранного промаха около 0,452 мкс размер запроса равен `0x10` байт.

События чтения лежат в `ICacheEvents`; интервалы заполнения — в `ICacheRefillEvents`. `ICacheStartingPCs` содержит стартовые адреса.

![ICache miss в AXPY](screenshots/08-instruction-cache.png)

### 9. MTE & Memory Utilization

AXPY (`axpy.npu-rep`) → **Report statistics**. В **Compute load analysis** MTE2 занимает 43,71%, MTE3 — 17,65%. Это доля времени активности соответствующего pipeline. В **Memory load analysis** значения GB/s на стрелках описывают пропускную способность конкретных направлений. При **Bandwidth per operator** GM → L2 и L2 → UB дают 39,66 GB/s, UB → L2 и L2 → GM — 19,83 GB/s. На Timeline есть отдельная дорожка `AIV0_UB_UTILIZATION` с выделенным объёмом UB во времени.

MTE использует `PipesUtilization` и `PipeUtilizationHist`. Для топологии экспортируется `ArchDiagramMetrics`, данные об объёмах DMA лежат в `DmaMovProcessedBytes`. График выделения памяти использует `MemoryUtilizationStates` с временем, типом памяти и объёмом в байтах.

![MTE и направления движения данных в AXPY](screenshots/09-mte-memory.png)

### 10. Instruction Queue Utilization

AXPY (`axpy.npu-rep`) → **Timeline** → `AIV0_PUSHQ_ISSUE_QUEUE_UTILIZATION` и `AIV0_PUSHQ_EXEC_QUEUE_UTILIZATION`. Высота ступени — количество инструкций в очереди. При выдаче инструкция попадает в issue, при старте переходит в exec, при завершении освобождает exec. На скриншоте глубина issue равна 1 после события в 3,675 мкс. Ненулевой участок exec начинается после старта VF около 4,924 мкс.

Состояния лежат в `IssueQueueUtilization` и `ExecQueueUtilization`, в обоих случаях `Util` — глубина очереди. Входы расчёта — `DispatchTime` и `ExecutedInstructions`.

![Очереди issue и exec для AIV0 PUSHQ](screenshots/10-instruction-queues.png)

## Performance hints

Откройте **Report statistics** → **Performance analysis**. Таблица показывает сообщение, строку исходника и адрес инструкции, если они доступны. Общие таблицы подсказок — `HintTypes`, `HintMessages` и `InstructionHints`, `SourceLineHints` или `KernelHints` по уровню привязки.

### 11. Inefficient Data Copy

Reduce Sum (`reduce.npu-rep`) показывает **Inefficient memory copying detected** на PC `0x398`. По этому адресу `MOV_OUT_TO_UB_ALIGN_V2.b32` выполнена 78 раз со средним размером 1 000 байт. Правило отмечает серию как минимум из 16 выполнений, где средний объём больше нуля и не превосходит 1 024 байта, а вес по `RelTime` не ниже 0,5.

Подсказка хранится в `InstructionHints` под типом `mte_calls_hint`. Объём и повторения видны в `DmaMovProcessedBytes` и `AsmMetrics`.

![Inefficient Data Copy для Reduce Sum](screenshots/11-inefficient-data-copy-hint.png)

### 12. SIMD UB Bank Conflicts

Gather/Scatter (`bank.npu-rep`) показывает **UB bank conflicts detected** со ссылкой на строку 33. Адреса с шагом 256 байт попадают в одну группу банков UB. При восьми активных lanes обычный Gather даёт 0 конфликтов, Gather с шагом — 7 конфликтов чтения, Scatter с шагом — 7 конфликтов записи. Эти счётчики отражают коллизии обращений к банкам за инструкцию.

`SourceLineHints` хранит подсказку типа `shared_bank_conflicts`. Счётчики чтения и записи лежат в `UBBankConflicts`. Сырые адреса находятся в `SgUbRwAcesses`. Столбец **Cross-Instruction Bank Conflicts** на вкладке Source использует отдельный набор `UbBankConflictsCross`.

![SIMD UB Bank Conflicts в Gather/Scatter](screenshots/12-bank-conflicts-hint.png)

### 13. Low SIMD Utilization

AXPY с 16 активными lanes (`low_simd.npu-rep`) показывает **Low vector utilization detected (25.0%)** на PC `0x558`. FP32-инструкция использует 16 из 64 lanes. Правило отмечает заполнение ≤50% у инструкции с `RelTime` ≥0,5. Это заполнение вектора. IPC измеряет число инструкций за такт и диагностируется отдельно.

Входные данные лежат в `VectorUtilizations` и `AsmMetrics`. Подсказка хранится в `InstructionHints` под типом `vector_utilization_hint`.

![Low SIMD Utilization 25%](screenshots/13-low-simd-utilization-hint.png)
