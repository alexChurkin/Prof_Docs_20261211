# Возможности NPUSim в Profiling Report

Руководство описывает, для чего нужны представления [Profiling Report](https://profiling-report.vercel.app/), как интерпретировать метрики и откуда берутся данные. По ссылкам в конце каждого раздела можно открыть скриншоты и найти соответствующий отчёт.

Названия таблиц и представлений относятся к SQLite после анализа. В `.npu-rep` непустые наборы экспортируются в одноимённые CSV, а события Timeline — в `core_*_tracing_report_*.json`. На Timeline полоса обозначает интервал, вертикальная отметка — момент события, ступенчатый график — состояние счётчика во времени.

## Основные возможности

### 1. Source / Assembly Viewer

Вкладка **Source** → **Source and SASS** связывает исходный код с дизассемблированными инструкциями. Слева показан исходник, справа — assembly с адресами в hex. Выбор строки помогает найти соответствующие инструкции и определить, какой участок кода затратил больше времени.

**Instructions Executed** считает динамические выполнения. **Instruction Ticks** суммирует их длительности в тиках симулятора. **Relative Time** показывает логарифмически нормированный вес по длительности. Складывать эти веса как доли wall-clock времени нельзя.

Данные хранятся в `SourceFiles`, `SourceLines`, `SourceInstructions`, `DebugInfo` и `ExecutedInstructions`. Агрегаты доступны в `SourceLineMetrics` и `AsmMetrics`. Дополнительные столбцы используют `VectorUtilizations`, `UbBankConflictsCross` и данные SIMD stall sampling.

Пример — [Elementwise AXPY](REPORTS.md#axpy) · [скриншот Source и Assembly](screenshots/01-source-assembly.png).

### 2. Roofline

**Report statistics** → **Roofline** показывает, какой аппаратный предел ограничивает достижимую производительность. По X отложена арифметическая интенсивность в операциях на байт, по Y — производительность в TOPS. Обе шкалы логарифмические. Точка соответствует измеренной работе. Наклонный участок потолка задаётся пиковой пропускной способностью памяти, горизонтальный — пиком вычислителя. Сравнивайте точку с потолком того же вычислительного блока, формата данных и пути памяти.

Измеренные точки хранятся в `RooflinePoints`, частота и охват ядер — в `RooflineMetadata`, вычислительные и bandwidth-потолки — в `RooflineComputePeaks` и `RooflineBandwidthPeaks`.

Пример — [Elementwise AXPY](REPORTS.md#axpy) · [скриншот Roofline](screenshots/02-roofline.png).

### 3. Speed-of-Light

**Report statistics** → **Throughput** → **Speed Of Light (SOL) [%]** сводит показатели вычислительных блоков и памяти в процентную шкалу. Для формата `.npu-rep`, описанного здесь, текущий UI показывает долю активности Cube и Vector из `PipeUtilizationHist`. Для Memory он усредняет пропускную способность с весом по длительности для каждой пары «вычислительный блок — путь памяти» и показывает наибольшее отношение к пику. Источники этого расчёта — `RooflinePoints` и `RooflineBandwidthPeaks`.

NPUSim также экспортирует `SpeedOfLightData`. В ней Cube и Vector оцениваются по идеальному числу тактов для выполненной работы, а Memory — по собранным данным DDR и пиковому bandwidth. Разные методы расчёта могут давать разные проценты для одного отчёта.

Пример — [Elementwise AXPY](REPORTS.md#axpy) · [скриншот Speed Of Light](screenshots/03-speed-of-light.png).

## Дорожки и анализ Timeline

### 4. AICore Utilization

Группа **AICore utilization** на **Timeline** показывает окна активности AIC, AIV0 и AIV1. Полоса тянется от первой до последней записанной инструкции каждого субядра. Процент покрытия — отношение этого окна к интервалу от первой до последней инструкции по всем записанным ядрам и субядрам. Внутри окна возможны простои.

Представление `AiCoreOccupancy` берёт границы из `ExecutedInstructions` и использует справочник `CoreTypes`. UI также читает `aicore_utilization.json`.

Пример — [Flash Attention Lite v12](REPORTS.md#falite-v12) · [скриншот AICore utilization](screenshots/04-05-core-and-subcore-utilization.png).

### 5. Sub-core Utilization

Группа **Sub-Core utilization** на **Timeline** показывает, какая доля отслеживаемых pipeline активна одновременно в каждом субядре. Для AIC учитываются Cube, FixP, MTE1 и MTE2, так что 50% соответствует двум активным pipeline из четырёх. Для AIV учитываются MTE2, MTE3 и PUSHQ, так что одна активная очередь даёт около 33%.

Результат хранится в `UnitUtilization` (`Tick`, `Util`, `CoreId`, `CoreTypeId`). Расчёт использует начало и конец инструкций из `ExecutedInstructions`.

Пример — [Flash Attention Lite v12](REPORTS.md#falite-v12) · [скриншот Sub-Core utilization](screenshots/04-05-core-and-subcore-utilization.png).

### 6. Inter & Intra-core Pipe Dependencies

Стрелки на **Timeline** связывают инструкции, участвующие в синхронизации, и помогают проследить, какое событие должен дождаться pipeline-потребитель. Внутри ядра пара SET/WAIT связывает pipeline производителя и потребителя. Связи **FFTS Cross Core** соединяют выставление флага с его ожиданием. Разница временных отметок на концах стрелки показывает, сколько времени прошло между этими событиями. Чтобы отличить ребро между физическими ядрами от локальной пары событий глобального барьера, сравните `CoreId` на его концах.

Оба конца лежат в `PipeDependency` с общим `EventId`. `CategoryId` задаёт тип связи, а `FlowEnd` отмечает конец. Строки связываются с `ExecutedInstructions` по `ExecInstrId`.

Пример — [MatMul + LeakyReLU](REPORTS.md#matmul--leakyrelu) · [внутриядерная связь](screenshots/06-intra-core-dependency.png) · [события FFTS](screenshots/06-pipe-dependencies.png).

### 7. Instruction Dispatch Events

Дорожки **Dispatch** на **Timeline** отмечают, когда инструкции были выданы. Начало полосы исполнения показывает, когда pipeline приступил к инструкции. Разница двух отметок показывает задержку между выдачей и стартом исполнения.

`DispatchTime.DispatchTimeTick` и `ExecutedInstructions.ExecInstrTickStart` связываются по `ExecInstrId`. В trace связь помечена как `Dispatch time`.

Пример — [Elementwise AXPY](REPORTS.md#axpy) · [скриншот выдачи инструкции](screenshots/07-instruction-dispatch.png).

### 8. Instruction Cache Events

Дорожки **ICache Events** на **Timeline** показывают обращения к кэшу инструкций, в том числе `ICACHE_MISS`, и интервалы его заполнения. По маркеру можно посмотреть момент обращения, тип события, PC и размер запроса в байтах. По интервалу refill можно оценить время заполнения.

События чтения хранятся в `ICacheEvents`, интервалы заполнения — в `ICacheRefillEvents`, стартовые адреса — в `ICacheStartingPCs`.

Пример — [Elementwise AXPY](REPORTS.md#axpy) · [скриншот ICache miss](screenshots/08-instruction-cache.png).

### 9. MTE & Memory Utilization

В **Report statistics** раздел **Compute load analysis** показывает долю времени активности каждого MTE pipeline. В **Memory load analysis** топология показывает пропускную способность в GB/s для отдельных направлений передачи. При выборе **Bandwidth per operator** скорость усредняется за время оператора. Графики использования памяти на **Timeline** показывают объём выделенной памяти во времени.

Для активности MTE используются `PipesUtilization` и `PipeUtilizationHist`, для топологии — `ArchDiagramMetrics`, для размеров DMA передач — `DmaMovProcessedBytes`. График использования памяти использует `MemoryUtilizationStates` с временем, типом памяти и объёмом в байтах.

Пример — [Elementwise AXPY](REPORTS.md#axpy) · [скриншот MTE и топологии памяти](screenshots/09-mte-memory.png).

### 10. Instruction Queue Utilization

Дорожки **Issue Queue Utilization** и **Exec Queue Utilization** на **Timeline** показывают глубину очередей по pipeline. Высота ступени — количество инструкций в очереди. При выдаче инструкция попадает в issue, при старте переходит в exec, при завершении освобождает exec. По форме графика можно увидеть, когда инструкции накапливаются или очередь опустошается.

Состояния хранятся в `IssueQueueUtilization` и `ExecQueueUtilization`. Поле `Util` — глубина очереди. Входы расчёта — `DispatchTime` и `ExecutedInstructions`.

Пример — [Elementwise AXPY](REPORTS.md#axpy) · [скриншот очередей issue и exec](screenshots/10-instruction-queues.png).

## Performance hints

Откройте **Report statistics** → **Performance analysis**. Таблица показывает сообщение, строку исходника и адрес инструкции, если они доступны. Общие данные хранятся в `HintTypes` и `HintMessages`. Привязка подсказки хранится в `InstructionHints`, `SourceLineHints` или `KernelHints`.

### 11. Inefficient Data Copy

Подсказка **Inefficient memory copying detected** отмечает частые небольшие копирования. Правило срабатывает на инструкции с не менее чем 16 выполнениями, средним объёмом больше нуля и не выше 1 024 байт и весом `RelTime` не ниже 0,5. Подсказка помогает найти участки, где стоит оценить, можно ли объединить мелкие переносы в более крупные.

Подсказка хранится в `InstructionHints` под типом `mte_calls_hint`. Объём и повторения видны в `DmaMovProcessedBytes` и `AsmMetrics`.

Пример — [Reduce Sum](REPORTS.md#reduce-sum) · [скриншот подсказки](screenshots/11-inefficient-data-copy-hint.png).

### 12. SIMD UB Bank Conflicts

Подсказка **UB bank conflicts detected** указывает на обращения SIMD-инструкции, которые попадают в одну группу банков Unified Buffer и конкурируют за доступ. Счётчики чтения и записи показывают количество конфликтов на инструкцию. Привязка к строке исходника помогает найти схему адресации, которая вызывает коллизии.

`SourceLineHints` хранит подсказку типа `shared_bank_conflicts`. Счётчики чтения и записи лежат в `UBBankConflicts`, сырые адреса — в `SgUbRwAcesses`. Столбец **Cross-Instruction Bank Conflicts** на вкладке Source использует `UbBankConflictsCross`.

Пример — [Gather/Scatter](REPORTS.md#gatherscatter) · [скриншот подсказки](screenshots/12-bank-conflicts-hint.png).

### 13. Low SIMD Utilization

Подсказка **Low vector utilization detected** отмечает инструкции, у которых работает только часть SIMD lanes. Правило срабатывает при заполнении ≤50% и `RelTime` ≥0,5. Процент показывает долю активных lanes, зависящую от маски и ширины вектора для типа данных. IPC отдельно измеряет число инструкций за такт.

Входные данные лежат в `VectorUtilizations` и `AsmMetrics`. Подсказка хранится в `InstructionHints` под типом `vector_utilization_hint`.

Пример — [AXPY с частичной маской SIMD](REPORTS.md#axpy-low-simd) · [скриншот подсказки](screenshots/13-low-simd-utilization-hint.png).
