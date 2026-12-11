# Generating the NPUSim reports

The reports came from fresh cycle-accurate Ascend950 simulator runs on December 11, 2026. Each run used a new temporary working directory. The `reports/` directory inside [npu-reports.zip](npu-reports.zip) contains the original `.npu-rep` output from `npusim record -g`, with shorter filenames for use in the [feature guide](FEATURES.en.md). The runs invoked NPUSim directly. The [Russian reproduction guide](REPORTS.md) is also included.

## Reports and results

| Report | Sample and shape | Captured cores | Validation | Peak aggregate RSS |
| --- | --- | --- | --- | ---: |
| `axpy.npu-rep` | Elementwise AXPY Baseline, 19,500 FP32 elements | 0 | [PASSED](logs/axpy.log) | 5,358 MiB |
| `reduce.npu-rep` | Reduce Sum AR Baseline, FP32 78×250 | 0 | [PASSED](logs/reduce.log) | 5,361 MiB |
| `bank.npu-rep` | Gather/Scatter with two 512-element FP32 buffers and eight active lanes | 0 | [PASSED](logs/bank.log) | 5,349 MiB |
| `falite.npu-rep` | Flash Attention Lite v12, `--size 1 1 256` | 0, AIC + AIV0 + AIV1 | [Golden comparison passed for all 32,768 elements](logs/falite.log) | 5,417 MiB |
| `low_simd.npu-rep` | AXPY with 16 FP32 elements and 128 additions under the same mask | 0 | [PASSED](logs/low_simd.log) | 5,350 MiB |
| `mixed_sync.npu-rep` | MatMul + LeakyReLU, FP16, M=512, K=128, N=128, two blocks | 0 | [Golden comparison passed, error ratio 0.0000](logs/mixed_sync.log) | 5,394 MiB |
| `mixed_sync_all.npu-rep` | Same MatMul + LeakyReLU with `-n all` | 0 and 16, AIC + AIV0 + AIV1 on each | [Golden comparison passed, error ratio 0.0000](logs/mixed_sync_all.log) | 5,396 MiB |

The separate `sync_instruction_detection` analyzer flagged five events in FALite and seven and fourteen in the two MatMul runs. The numerical comparisons and report generation succeeded. See [Pipe Dependencies](FEATURES.en.md#6-inter--intra-core-pipe-dependencies) for the edges that the UI displayed.

## Versions and commands

- The runs sourced CANN from `/usr/local/Ascend/20261209000325022/cann/bin/setenv.bash` and compiled for `dav-3510`.
- The originally specified `/home/churkin/Projects/mydir_npureps_with_features/npu-simulator` path was unavailable. The runs used the clean checkout at `/home/churkin/Projects/mydir_npureps_describe_features/npu-simulator` at commit `ae61299826a436971b0c4ddc3983f95a6fe154b3`.
- The main samples came from `/home/churkin/Projects/cann-samples` at commit `9071fc58c8558b9eb2a49d2363e28c5245b17654`. Gather/Scatter came from `/home/churkin/Projects/bank-conflicts-samples` at commit `3d180b0689c5c59415f90da91fc9b2e6f4eb6eef`.
- The [run script](reproduce/run.sh) records the source paths, Bisheng commands with `-g`, input generation, core selection, and report collection. It leaves the source checkouts intact. The [Low SIMD generator](reproduce/make_low_simd.py) copies AXPY and sets a 16-of-64 lane mask. The run script creates a modified MatMul sample with `set_intra_block`, `wait_intra_block`, and a global `SyncAll<false>()`.

From the directory containing this guide, run the command below to reproduce all reports. To reproduce one report, pass its filename without the extension. Set `NPUSIM_SRC`, `CANN_SAMPLES`, and `BANK_SAMPLES` if the checkouts are in different locations.

```bash
bash reproduce/run.sh axpy reduce bank falite low_simd mixed_sync mixed_sync_all
```

Each case invokes `python3 -m npusim.main record <binary> -s Ascend950 -g -o <fresh-dir> --timeout 240`. The script prepends the simulator checkout to `PYTHONPATH`, compiles `dlopen_scope_filter.c`, and uses NPUSim's default collection categories except for the bank conflict case, which explicitly enables `instr,ccu,simt,spr,ub`.

The runs executed sequentially. The [resource monitor](reproduce/limited_run.py) sampled aggregate RSS for the simulator and its descendants every 100 ms, pinned the process tree to two available CPUs, and stopped a run if RSS exceeded 6,144 MiB, available host memory dropped below 2,048 MiB, or elapsed time exceeded 420 seconds. The table gives the peak RSS for each run.

The screenshots were taken after opening the corresponding files with **Open file…** in [Profiling Report](https://profiling-report.vercel.app/). To verify the [checksums](SHA256SUMS.txt), run `sha256sum -c SHA256SUMS.txt` from the directory containing this guide.
