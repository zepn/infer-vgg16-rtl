#!/usr/bin/env python3
"""Compare per-layer RTL buffer dumps (gen/dbg_lN.mem) against golden
intermediates (gen/e2e_dbg_<name>.mem). Debug aid for tb_e2e bisect."""
names = ["conv0", "conv1", "pool0", "conv3", "pool1", "fc5", "fc6"]
for i, n in enumerate(names):
    try:
        rtl = [int(l, 16) for l in open(f"gen/dbg_l{i}.mem") if l.strip()]
        gld = [int(l, 16) for l in open(f"gen/e2e_dbg_{n}.mem") if l.strip()]
    except FileNotFoundError as e:
        print(f"L{i} {n}: MISSING ({e.filename})")
        continue
    if len(rtl) != len(gld):
        print(f"L{i} {n}: LEN rtl={len(rtl)} golden={len(gld)}")
    bad = [(j, rtl[j], gld[j]) for j in range(min(len(rtl), len(gld)))
           if rtl[j] != gld[j]]
    if not bad:
        print(f"L{i} {n}: OK ({len(gld)} words)")
    else:
        j, r, g = bad[0]
        print(f"L{i} {n}: {len(bad)}/{len(gld)} mismatch; first idx={j} "
              f"rtl={r:02x} exp={g:02x}")