# NPUSim in Profiling Report

Verified on December 11, 2026, in the English UI of [Profiling Report](https://profiling-report.vercel.app/). Download and extract [npu-reports.zip](npu-reports.zip). In Profiling Report, select **Open file…** and load the named `.npu-rep` from the `reports/` directory. See [report generation and logs](REPORTS.en.md) or the [Russian feature guide](FEATURES.md).

Table and view names refer to the SQLite database after analysis. The `.npu-rep` includes nonempty datasets as CSV files with the same names. Timeline events are also exported to `core_*_tracing_report_*.json`. A bar on the timeline shows an event's duration, a vertical marker shows an instantaneous event, and a step chart shows a counter over time.

## Major features

### 1. Source / Assembly Viewer

Open AXPY (`axpy.npu-rep`) and select **Source** → **Source and SASS**. The left pane shows the source code. The right pane shows disassembled instructions with hexadecimal addresses. Select a source line to locate the corresponding instructions. **Instructions Executed** counts dynamic executions. **Instruction Ticks** sums their durations in simulator ticks. **Relative Time** is a logarithmically normalized duration score. One group in the screenshot shows 1,833 executions, 16,858 ticks, and a score of 86%. This score is not an additive share of wall-clock time.

The base tables are `SourceFiles`, `SourceLines`, `SourceInstructions`, `DebugInfo`, and `ExecutedInstructions`. The `SourceLineMetrics` and `AsmMetrics` views provide the aggregates. Additional columns use `VectorUtilizations`, `UbBankConflictsCross`, and SIMD stall sampling data.

![Source and assembly for AXPY](screenshots/01-source-assembly.png)

### 2. Roofline

Open AXPY (`axpy.npu-rep`) and select **Report statistics** → **Roofline**. The horizontal axis shows arithmetic intensity in operations per byte. The vertical axis shows throughput in TOPS. Both axes are logarithmic. Peak memory bandwidth sets the slope of the rising segment, and peak compute throughput sets the horizontal ceiling. The AXPY SIMD/UB point represents 39,000 operations and 234,240 bytes, or 0.1665 operations per byte at 0.0935 TOPS. Compare the point with the ceiling for the same compute unit, data type, and memory path.

`RooflinePoints` stores the measured points. `RooflineMetadata` contains clock and core coverage information. `RooflineComputePeaks` and `RooflineBandwidthPeaks` store the ceilings.

![Roofline chart with the AXPY data point](screenshots/02-roofline.png)

### 3. Speed-of-Light

Open AXPY (`axpy.npu-rep`) and select **Report statistics** → **Throughput** → **Speed Of Light (SOL) [%]**. For this report format, the deployed UI uses compute pipeline activity for Cube and Vector. The AXPY Vector value is 10.12%, displayed as 10%. For Memory, the UI calculates duration-weighted bandwidth by compute unit and memory path, then shows the highest ratio to peak bandwidth. For AXPY SIMD/UB, 561.55 / 50,353.92 GB/s is about 1.12%, displayed as 1%.

The UI uses `PipeUtilizationHist` for Cube and Vector, and `RooflinePoints` and `RooflineBandwidthPeaks` for Memory. NPUSim's separate `SpeedOfLightData` table reports Cube at 0%, Vector at 7.57%, and Memory at 1.51% for AXPY. That analyzer uses ideal cycles for the work done on Cube and Vector, plus recorded DDR traffic relative to peak bandwidth for Memory. The deployed view derives its bars independently of `SpeedOfLightData.csv`.

![Speed of Light in the AXPY report](screenshots/03-speed-of-light.png)

## Timeline tracks and analysis

### 4. AICore Utilization

Open FALite v12 (`falite.npu-rep`) and scroll to **AICore utilization** near the bottom of **Timeline**. The AIC, AIV0, and AIV1 bars span the first through last recorded instruction on each sub-core. FALite shows all three. For example, AIC spans ticks 3,787–11,595. The event's coverage percentage divides that span by the interval from the first to the last instruction across all recorded cores and sub-cores. The span can include idle time.

The `AiCoreOccupancy` view draws on `ExecutedInstructions` and `CoreTypes`. The UI also reads `aicore_utilization.json`.

![AIC, AIV0, and AIV1 windows and sub-core utilization](screenshots/04-05-core-and-subcore-utilization.png)

### 5. Sub-core Utilization

Open FALite v12 (`falite.npu-rep`) and select **Timeline** → **Sub-Core utilization**. Each step shows the fraction of tracked pipelines active at that time on AIC, AIV0, or AIV1. The analyzer tracks Cube, FixP, MTE1, and MTE2 on AIC, so 50% means two of those four pipelines are active. On each AIV, it tracks MTE2, MTE3, and PUSHQ, so one active pipeline gives about 33%. See the screenshot in section 4.

`UnitUtilization` stores `Tick`, `Util`, `CoreId`, and `CoreTypeId`. The calculation uses instruction start and end times from `ExecutedInstructions`.

### 6. Inter & Intra-core Pipe Dependencies

Open MatMul + LeakyReLU, all-core capture (`mixed_sync_all.npu-rep`) and select an instruction in **Timeline** to see its dependency arrow. Within a core, a SET/WAIT pair connects producer and consumer pipelines, such as Cube → FixP. An **FFTS Cross Core** arrow connects a flag-setting event to a wait event. For global barrier #11 on Core 0, the FixP → Scalar events occur at 6.433 µs and 6.605 µs, about 172 ns apart. Core 16 has its own event pair for the same barrier.

`PipeDependency` stores both endpoints under a shared `EventId`. `CategoryId` identifies the dependency type and `FlowEnd` marks the destination. Join to `ExecutedInstructions` on `ExecInstrId`. Each FFTS edge in this capture has both endpoints on the same `CoreId`, so the screenshots show local events for the global barrier. The capture contains `SET_INTRA_BLOCKI` and `WAIT_INTRA_BLOCKI` without `sync_id`, which prevented the analyzer from generating separate edges for those instructions.

![Intra-core dependency from Cube to FixP](screenshots/06-intra-core-dependency.png)

![FFTS events for a global barrier](screenshots/06-pipe-dependencies.png)

### 7. Instruction Dispatch Events

Open AXPY (`axpy.npu-rep`) and select **Timeline** → `AIV0_PUSHQ_DISPATCH`. The marker shows when an instruction was dispatched. The start of its execution bar shows when the pipeline began executing it. VF was dispatched at 3.675 µs and started executing at 4.924 µs, about 1.25 µs later.

Join `DispatchTime.DispatchTimeTick` and `ExecutedInstructions.ExecInstrTickStart` via `ExecInstrId`. The trace labels the link `Dispatch time`.

![VF instruction dispatch marker](screenshots/07-instruction-dispatch.png)

### 8. Instruction Cache Events

Open AXPY (`axpy.npu-rep`) and select **Timeline** → `AIV0_ICACHE_EVENTS`. The `ICACHE_READ` track shows accesses such as `ICACHE_MISS`. The adjacent track shows refill intervals. Select a marker to see the event type, PC, and request size. The selected miss at about 0.452 µs shows a request size of `0x10` bytes.

`ICacheEvents` stores read events. `ICacheRefillEvents` stores refill intervals. `ICacheStartingPCs` stores starting addresses.

![Instruction cache miss in AXPY](screenshots/08-instruction-cache.png)

### 9. MTE & Memory Utilization

Open AXPY (`axpy.npu-rep`) and select **Report statistics**. In **Compute load analysis**, MTE2 is active for 43.71% of the measured interval and MTE3 for 17.65%. In **Memory load analysis**, each arrow shows bandwidth in GB/s for that direction. With **Bandwidth per operator** selected, GM → L2 and L2 → UB show 39.66 GB/s, while UB → L2 and L2 → GM show 19.83 GB/s. The `AIV0_UB_UTILIZATION` timeline track shows allocated UB over time.

MTE activity comes from `PipesUtilization` and `PipeUtilizationHist`. `ArchDiagramMetrics` provides the memory topology metrics, and `DmaMovProcessedBytes` stores DMA transfer sizes. `MemoryUtilizationStates` provides the chart with the time, memory type, and allocated bytes.

![MTE activity and memory bandwidth by direction in AXPY](screenshots/09-mte-memory.png)

### 10. Instruction Queue Utilization

Open AXPY (`axpy.npu-rep`) and locate `AIV0_PUSHQ_ISSUE_QUEUE_UTILIZATION` and `AIV0_PUSHQ_EXEC_QUEUE_UTILIZATION` in **Timeline**. Each step's height is the number of instructions in the queue. An instruction enters the issue queue at dispatch, moves to the exec queue at execution start, and leaves it at completion. The issue queue depth reaches 1 after the 3.675 µs dispatch. The exec queue becomes nonempty when VF starts at about 4.924 µs.

`IssueQueueUtilization` and `ExecQueueUtilization` store queue depth in `Util`. Both derive from `DispatchTime` and `ExecutedInstructions`.

![Issue and exec queue depth for AIV0 PUSHQ](screenshots/10-instruction-queues.png)

## Performance hints

Open **Report statistics** → **Performance analysis**. The table shows each hint and its source line or instruction address when available. `HintTypes` and `HintMessages` hold the shared metadata. `InstructionHints`, `SourceLineHints`, and `KernelHints` store hints at their respective levels.

### 11. Inefficient Data Copy

Reduce Sum (`reduce.npu-rep`) shows **Inefficient memory copying detected** at PC `0x398`. The instruction `MOV_OUT_TO_UB_ALIGN_V2.b32` executed 78 times with an average copy size of 1,000 bytes. The rule flags at least 16 executions with an average copy size above zero and at most 1,024 bytes, and a `RelTime` score of at least 0.5.

`InstructionHints` stores this hint as `mte_calls_hint`. Transfer size and execution count are available in `DmaMovProcessedBytes` and `AsmMetrics`.

![Inefficient data copy hint for Reduce Sum](screenshots/11-inefficient-data-copy-hint.png)

### 12. SIMD UB Bank Conflicts

Gather/Scatter (`bank.npu-rep`) shows **UB bank conflicts detected** for source line 33. Addresses 256 bytes apart map to the same group of UB banks. With eight active lanes, the contiguous Gather yields zero conflicts, the strided Gather yields seven read conflicts, and the strided Scatter yields seven write conflicts. These counters describe collisions between bank accesses for an instruction.

`SourceLineHints` stores this hint as `shared_bank_conflicts`. `UBBankConflicts` stores the read and write counts, and `SgUbRwAcesses` stores raw addresses. The Source tab's **Cross-Instruction Bank Conflicts** column uses `UbBankConflictsCross`.

![SIMD UB bank conflicts in Gather/Scatter](screenshots/12-bank-conflicts-hint.png)

### 13. Low SIMD Utilization

AXPY with 16 active lanes (`low_simd.npu-rep`) shows **Low vector utilization detected (25.0%)** at PC `0x558`. The FP32 instruction uses 16 of 64 lanes. The rule flags lane utilization of 50% or less when the instruction's `RelTime` score is at least 0.5. IPC is a separate metric that counts instructions per cycle.

`VectorUtilizations` and `AsmMetrics` supply the inputs. `InstructionHints` stores this hint as `vector_utilization_hint`.

![Low SIMD utilization of 25%](screenshots/13-low-simd-utilization-hint.png)
