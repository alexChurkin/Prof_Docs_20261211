# NPUSim features in Profiling Report

This guide explains what each [Profiling Report](https://profiling-report.vercel.app/) view shows, how to read its metrics, and where the data comes from. The links at the end of each section open a screenshot or identify the report used to demonstrate the feature. See also the [Russian guide](FEATURES.md).

Table and view names refer to SQLite after analysis. The `.npu-rep` includes nonempty datasets as CSV files with the same names. Timeline events are exported to `core_*_tracing_report_*.json`. A bar shows an interval, a vertical marker shows an instantaneous event, and a step chart shows a counter over time.

## Major features

### 1. Source / Assembly Viewer

**Source** → **Source and SASS** maps source code to its disassembled instructions. The left pane shows the source. The right pane shows assembly with hexadecimal addresses. Select a line to find its instructions and see which parts of the code account for the most instruction time.

**Instructions Executed** counts dynamic executions. **Instruction Ticks** sums their durations in simulator ticks. **Relative Time** is a logarithmically normalized duration score. Adding scores does not give a share of wall-clock time.

The base tables are `SourceFiles`, `SourceLines`, `SourceInstructions`, `DebugInfo`, and `ExecutedInstructions`. `SourceLineMetrics` and `AsmMetrics` provide aggregates. Additional columns use `VectorUtilizations`, `UbBankConflictsCross`, and SIMD stall sampling data.

Example — [Elementwise AXPY](REPORTS.en.md#axpy) · [source and assembly screenshot](screenshots/01-source-assembly.png).

### 2. Roofline

**Report statistics** → **Roofline** shows the hardware ceilings for attainable throughput. The horizontal axis shows arithmetic intensity in operations per byte. The vertical axis shows achieved throughput in TOPS. Both axes are logarithmic. Peak memory bandwidth sets the slope of the rising segment, and peak compute throughput sets the horizontal ceiling. Compare measured points with the ceiling for the same compute unit, data type, and memory path.

`RooflinePoints` stores the measured points. `RooflineMetadata` contains clock and core coverage information. `RooflineComputePeaks` and `RooflineBandwidthPeaks` store the ceilings.

Example — [Elementwise AXPY](REPORTS.en.md#axpy) · [Roofline screenshot](screenshots/02-roofline.png).

### 3. Speed-of-Light

**Report statistics** → **Throughput** → **Speed Of Light (SOL) [%]** summarizes compute and memory metrics as percentages. For the `.npu-rep` format covered here, the deployed UI uses compute pipeline activity from `PipeUtilizationHist` for Cube and Vector. For Memory, it calculates duration-weighted bandwidth by compute unit and memory path, then shows the highest ratio to peak bandwidth. It uses `RooflinePoints` and `RooflineBandwidthPeaks` for that calculation.

NPUSim also exports `SpeedOfLightData`. That analyzer uses ideal cycles for the work done on Cube and Vector, and recorded DDR traffic relative to peak bandwidth for Memory. The two methods can yield different percentages for the same report.

Example — [Elementwise AXPY](REPORTS.en.md#axpy) · [Speed of Light screenshot](screenshots/03-speed-of-light.png).

## Timeline tracks and analysis

### 4. AICore Utilization

The **AICore utilization** group in **Timeline** shows activity windows for AIC, AIV0, and AIV1. A bar spans the first through last recorded instruction on its sub-core. Its coverage percentage divides that span by the interval from the first to last instruction across all recorded cores and sub-cores. The span can include idle time.

The `AiCoreOccupancy` view derives the boundaries from `ExecutedInstructions` and uses `CoreTypes`. The UI also reads `aicore_utilization.json`.

Example — [Flash Attention Lite v12](REPORTS.en.md#falite-v12) · [AICore utilization screenshot](screenshots/04-05-core-and-subcore-utilization.png).

### 5. Sub-core Utilization

The **Sub-Core utilization** group in **Timeline** shows the fraction of tracked pipelines active at the same time on each sub-core. AIC tracks Cube, FixP, MTE1, and MTE2, so 50% means two of those four pipelines are active. Each AIV tracks MTE2, MTE3, and PUSHQ, so one active pipeline gives about 33%.

`UnitUtilization` stores `Tick`, `Util`, `CoreId`, and `CoreTypeId`. The calculation uses instruction start and end times from `ExecutedInstructions`.

Example — [Flash Attention Lite v12](REPORTS.en.md#falite-v12) · [sub-core utilization screenshot](screenshots/04-05-core-and-subcore-utilization.png).

### 6. Inter & Intra-core Pipe Dependencies

Dependency arrows in **Timeline** connect synchronization instructions and show what event a consumer pipeline waits for. Within a core, a SET/WAIT pair connects the producer and consumer pipelines. **FFTS Cross Core** edges connect flag-setting and wait events. The gap between the endpoints gives the elapsed time between the events. Compare the endpoint `CoreId` values to distinguish an edge between physical cores from a local pair of events for a global barrier.

`PipeDependency` stores both endpoints under a shared `EventId`. `CategoryId` identifies the dependency type and `FlowEnd` marks the destination. Join to `ExecutedInstructions` on `ExecInstrId`.

Example — [MatMul + LeakyReLU](REPORTS.en.md#matmul--leakyrelu) · [intra-core dependency](screenshots/06-intra-core-dependency.png) · [FFTS events](screenshots/06-pipe-dependencies.png).

### 7. Instruction Dispatch Events

**Dispatch** tracks in **Timeline** mark when instructions are issued. The start of an execution bar shows when the pipeline begins executing the instruction. The gap between those two times is the delay from dispatch to execution start.

Join `DispatchTime.DispatchTimeTick` and `ExecutedInstructions.ExecInstrTickStart` via `ExecInstrId`. The trace labels the link `Dispatch time`.

Example — [Elementwise AXPY](REPORTS.en.md#axpy) · [dispatch marker screenshot](screenshots/07-instruction-dispatch.png).

### 8. Instruction Cache Events

**ICache Events** tracks in **Timeline** show instruction-cache accesses, including `ICACHE_MISS` events, and refill intervals. Select a marker to see its time, event type, PC, and request size in bytes. The refill interval shows how long the refill took.

`ICacheEvents` stores read events. `ICacheRefillEvents` stores refill intervals. `ICacheStartingPCs` stores starting addresses.

Example — [Elementwise AXPY](REPORTS.en.md#axpy) · [ICache miss screenshot](screenshots/08-instruction-cache.png).

### 9. MTE & Memory Utilization

In **Report statistics**, **Compute load analysis** shows the share of the measured interval during which each MTE pipeline is active. The topology in **Memory load analysis** shows bandwidth in GB/s for each transfer direction. **Bandwidth per operator** averages throughput over the operator's execution time. Memory utilization tracks in **Timeline** show allocated memory over time.

`PipesUtilization` and `PipeUtilizationHist` describe MTE activity. `ArchDiagramMetrics` provides topology metrics, and `DmaMovProcessedBytes` stores DMA transfer sizes. `MemoryUtilizationStates` provides the time, memory type, and allocated bytes for the timeline tracks.

Example — [Elementwise AXPY](REPORTS.en.md#axpy) · [MTE and memory topology screenshot](screenshots/09-mte-memory.png).

### 10. Instruction Queue Utilization

**Issue Queue Utilization** and **Exec Queue Utilization** tracks in **Timeline** show queue depth by pipeline. Each step's height is the number of instructions in the queue. An instruction enters the issue queue at dispatch, moves to the exec queue at execution start, and leaves it at completion. The steps show when instructions accumulate or a queue drains.

`IssueQueueUtilization` and `ExecQueueUtilization` store queue depth in `Util`. Both derive from `DispatchTime` and `ExecutedInstructions`.

Example — [Elementwise AXPY](REPORTS.en.md#axpy) · [issue and exec queue screenshot](screenshots/10-instruction-queues.png).

## Performance hints

Open **Report statistics** → **Performance analysis**. The table shows each hint and its source line or instruction address when available. `HintTypes` and `HintMessages` hold shared metadata. `InstructionHints`, `SourceLineHints`, and `KernelHints` store hints at their respective levels.

### 11. Inefficient Data Copy

**Inefficient memory copying detected** flags frequently executed small copies. The rule applies to an instruction with at least 16 executions, an average copy size greater than zero and at most 1,024 bytes, and a `RelTime` score of at least 0.5. The hint identifies locations where consolidating small transfers may help.

`InstructionHints` stores the hint as `mte_calls_hint`. Transfer size and execution count are available in `DmaMovProcessedBytes` and `AsmMetrics`.

Example — [Reduce Sum](REPORTS.en.md#reduce-sum) · [hint screenshot](screenshots/11-inefficient-data-copy-hint.png).

### 12. SIMD UB Bank Conflicts

**UB bank conflicts detected** flags SIMD accesses that map to the same group of Unified Buffer banks and compete for access. The read and write counts show how many conflicts occurred for an instruction. The source line helps identify the addressing pattern that produced them.

`SourceLineHints` stores the hint as `shared_bank_conflicts`. `UBBankConflicts` stores read and write counts, and `SgUbRwAcesses` stores raw addresses. The Source tab's **Cross-Instruction Bank Conflicts** column uses `UbBankConflictsCross`.

Example — [Gather/Scatter](REPORTS.en.md#gatherscatter) · [hint screenshot](screenshots/12-bank-conflicts-hint.png).

### 13. Low SIMD Utilization

**Low vector utilization detected** flags instructions that use only part of the SIMD lanes. The rule applies when lane utilization is 50% or less and the instruction's `RelTime` score is at least 0.5. The percentage is the fraction of lanes active under the mask for the instruction's data type. IPC separately counts instructions per cycle.

`VectorUtilizations` and `AsmMetrics` supply the inputs. `InstructionHints` stores the hint as `vector_utilization_hint`.

Example — [AXPY with a partial SIMD mask](REPORTS.en.md#axpy-low-simd) · [hint screenshot](screenshots/13-low-simd-utilization-hint.png).
