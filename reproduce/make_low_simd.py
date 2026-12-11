"""Generate a small AXPY-derived workload with a persistent 16-of-64 lane mask."""
from pathlib import Path
import sys

samples = Path(sys.argv[1])
output = Path(sys.argv[2])
header = Path("include/vf_common.h")
kernel = Path("elemwise/src/elemwise_axpy_baseline.asc")


def replace_once(text, before, after):
    if text.count(before) != 1:
        raise ValueError(f"Expected exactly one occurrence of {before!r}")
    return text.replace(before, after)


common = (samples / header).read_text()
common = replace_once(common, "D0 = 78", "D0 = 1")
common = replace_once(common, "D1 = 250", "D1 = 16")
common = replace_once(common, "VF_REPEAT = 5", "VF_REPEAT = 1")
common = replace_once(common, "namespace vf {", "static constexpr int kAdds = 128;\n\nnamespace vf {")
source = (samples / kernel).read_text()
source = replace_once(
    source,
    "        AscendC::Reg::Add(vt, vt, vy, mask);",
    "        for (int step = 0; step < kAdds; ++step) {\n"
    "            AscendC::Reg::Add(vt, vt, vy, mask);\n"
    "        }",
)
source = replace_once(
    source,
    "    for (uint32_t i = 0; i < N; i++) ref[i] = A * hX[i] + hX[i];",
    "    for (uint32_t i = 0; i < N; ++i) {\n"
    "        ref[i] = A * hX[i];\n"
    "        for (int step = 0; step < kAdds; ++step) ref[i] += hX[i];\n"
    "    }",
)
for path, content in ((header, common), (kernel, source)):
    target = output / path
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(content)
