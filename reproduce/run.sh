#!/usr/bin/env bash
set -eo pipefail
out=$(cd "$(dirname "$0")/.." && pwd)
project=$(cd "$out/../.." && pwd)
sim=${NPUSIM_SRC:-"$out/../npu-simulator"}
samples=${CANN_SAMPLES:-"$project/cann-samples"}/Samples
bank_samples=${BANK_SAMPLES:-"$project/bank-conflicts-samples"}
work=$(mktemp -d "${TMPDIR:-/tmp}/npusim-features.XXXXXX")
printf 'Fresh working directory: %s\n' "$work"
source /usr/local/Ascend/20261209000325022/cann/bin/setenv.bash
set -u
unset CORE_ENABLE_MASK BIPROF_OPTS CANNSIM_COLLECT NPUSIM_TIMEOUT CAMODEL_SIM_RANK_SIZE ASCEND_RT_VISIBLE_DEVICES
export PYTHONPATH="$sim${PYTHONPATH:+:$PYTHONPATH}"
export NPUSIM_SCOPE_FILTER_LIB="$work/libdlopen_scope_filter.so"
cc -shared -fPIC -O2 "$sim/npusim/core/record/dlopen_scope_filter.c" -o "$NPUSIM_SCOPE_FILTER_LIB"
export CANNSIM_HELPER_REGISTER_DELAY_MS=1000
export OMP_NUM_THREADS=2 OPENBLAS_NUM_THREADS=1 MKL_NUM_THREADS=1
export CAMODEL_CONFIG_PATH="$work/camodel.json"
printf '{"sysconf":{"esl_top_thread_cnt":2}}\n' > "$CAMODEL_CONFIG_PATH"
export DEMO_MAX_RSS_MB=6144 DEMO_RESERVE_MB=2048 DEMO_TIMEOUT_SECONDS=420
mkdir -p "$out"/{logs,reports}
libs=(-lm -ldl -lplatform -ltiling_api -lascendcl -lruntime -lstdc++)
simd="$samples/2_Performance/simd_vf_story"
falite="$samples/2_Performance/flash_attn_lite_story"
build_asc() {
  "$ASCEND_HOME_PATH/bin/bisheng" -fPIC --npu-arch=dav-3510 -O3 -g -x asc "$@" "${libs[@]}" -o "./$name"
}
run_case() (
  name=$1
  mkdir "$work/$name"
  cd "$work/$name"
  mkdir acl-logs
  export ASCEND_PROCESS_LOG_PATH="$PWD/acl-logs"
  local -a options=(-n 0)
  case "$name" in
    axpy) build_asc "$simd/elemwise/src/elemwise_axpy_baseline.asc" || return ;;
    reduce) build_asc "$simd/reduce/src/reduce_sum_ar_baseline.asc" || return ;;
    low_simd)
      python3 "$out/reproduce/make_low_simd.py" "$simd" "$PWD/source" || return
      build_asc "$PWD/source/elemwise/src/elemwise_axpy_baseline.asc" || return
      ;;
    bank)
      export CANNSIM_COLLECT=instr,ccu,simt,spr,ub
      build_asc "$bank_samples/gather_scatter.asc" || return
      ;;
    mixed_sync|mixed_sync_all)
      local mix="$samples/0_Introduction/01_simd_cpp_api/03_fusion_operation/matmul_leakyrelu_basic_api"
      sed -e 's/AscendC::CrossCoreSetFlag<0x2, PIPE_FIX>(0);/set_intra_block(PIPE_FIX, 0); set_intra_block(PIPE_FIX, 16);/' \
        -e 's/AscendC::CrossCoreWaitFlag(0);/wait_intra_block(PIPE_S, 0);/' \
        -e '/^    op.Process();$/{n;s/AscendC::PipeBarrier<PIPE_ALL>();/AscendC::SyncAll<false>();/;}' \
        "$mix/matmul_leakyrelu_basic_api.asc" > matmul_leakyrelu_basic_api.asc
      build_asc -I"$mix" "$PWD/matmul_leakyrelu_basic_api.asc" || return
      python3 -c 'import numpy as np, runpy, sys; np.random.seed(42); runpy.run_path(sys.argv[1], run_name="__main__")' "$mix/scripts/gen_data.py" || return
      options=(-n 0-1)
      if [[ "$name" == mixed_sync_all ]]; then options=(-n all); fi
      ;;
    falite)
      local -a inc=(-I"$ASCEND_HOME_PATH/$(uname -m)-linux/include" -I"$ASCEND_HOME_PATH/$(uname -m)-linux/asc/include" -I"$falite/src")
      local bisheng="$ASCEND_HOME_PATH/bin/bisheng"
      cp "$falite/scripts/"{flash_attn_lite_gendata,flash_attn_lite_verify,thread_limit}.py .
      "$bisheng" -fPIC -std=gnu++17 -g -DFALITE_CAUSAL_MASK=1 "${inc[@]}" -c "$falite/src/flash_attn_lite_demo.cpp" -o demo.o || return
      "$bisheng" -fPIC -std=gnu++17 -g -DFALITE_CAUSAL_MASK=1 "${inc[@]}" -c "$falite/src/v12/host/flash_attn_lite_host.cpp" -o host.o || return
      "$bisheng" -fPIC --npu-arch=dav-3510 -O3 -g -DENABLE_CV_COMM_VIA_SSBUF=true --cce-auto-sync=off "${inc[@]}" -x asc -c "$falite/src/v12/kernel/flash_attn_lite_kernel.asc" -o kernel.o || return
      "$bisheng" demo.o host.o kernel.o "${libs[@]}" -o "$name" || return
      options=(-n 0-1 -u '--size 1 1 256')
      ;;
    *) printf 'Unknown sample %s\n' "$name" >&2; return 2 ;;
  esac
  python3 "$out/reproduce/limited_run.py" python3 -m npusim.main record "$PWD/$name" -s Ascend950 -g -o "$PWD" --timeout 240 "${options[@]}" || return
  if [[ "$name" == mixed_sync* ]]; then
    python3 "$mix/scripts/verify_result.py" output/output.bin output/golden.bin || return
  fi
  mapfile -d '' -t archives < <(find "$PWD" -type f -name '*.npu-rep' -print0)
  (( ${#archives[@]} == 1 )) || { printf 'Expected one report, got %s\n' "${#archives[@]}"; return 1; }
  cp "${archives[0]}" "$out/reports/$name.npu-rep"
)
if (( $# == 0 )); then set -- axpy reduce bank falite low_simd mixed_sync mixed_sync_all; fi
failed=0
for name; do
  printf 'Running %s\n' "$name"
  if run_case "$name" >"$out/logs/$name.log" 2>&1; then
    printf 'Saved %s\n' "$name"
  else
    tail -25 "$out/logs/$name.log" >&2
    failed=1
  fi
done
exit "$failed"
