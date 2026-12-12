#!/usr/bin/env python3
"""Generate unit-test vectors for asu + bsmac with Python golden results.
Output: gen/tssc_unit_vectors.txt
Each line (space separated):
  vli(4hex) sign(2hex) colmask(1hex) col0 col1 col2 (2hex each)
  act0..act15 (2hex each) expected_res(8hex)
"""
import os, random

HERE = os.path.dirname(os.path.abspath(__file__))
GEN = os.path.abspath(os.path.join(HERE, "..", "gen"))
os.makedirs(GEN, exist_ok=True)

rng = random.Random(20261212)


def golden_bsmac(act, sign, colmask, colval):
    # Matches RTL bsmac.sv Case 2 exactly:
    #   term_act = sign ? (~a_ext) : a_ext   where a_ext = sign-extended 32-bit
    #   term_and = (col & sign) ? 1 : 0
    # All arithmetic is 32-bit signed with wraparound.
    def s32(x):
        x &= 0xFFFFFFFF
        return x - 0x100000000 if x >= 0x80000000 else x
    res = 0
    for j in range(3):
        if not (colmask >> j) & 1:
            continue
        psum = 0
        for i in range(8):
            if (colval[j] >> i) & 1:
                a = s32(act[i])
                if (sign >> i) & 1:
                    psum += s32(~a)   # ~A (no +1)
                    psum += 1         # SM_AND
                else:
                    psum += a
        res = s32(res + s32(psum << j))
    return res


# Parallel .mem files, one field per file, avoids manual string parsing.
N = 5000
vli_l, sign_l, cm_l = [], [], []
cv0_l, cv1_l, cv2_l = [], [], []
act_l = [[] for _ in range(16)]
exp_l = []

for t in range(N):
    positions = rng.sample(range(16), 8)
    vli = 0
    for i in range(16):
        if i not in positions:
            vli |= (1 << i)
    act = [rng.randint(-127, 127) for _ in range(16)]
    sel = [act[p] for p in sorted(positions)]
    sign = 0
    colval = [0, 0, 0]
    colmask = 0
    for slot in range(8):
        mag = rng.randint(0, 7)
        if rng.random() < 0.5:
            sign |= (1 << slot)
        for b in range(3):
            if (mag >> b) & 1:
                colval[b] |= (1 << slot)
                colmask |= (1 << b)
    exp = golden_bsmac(sel, sign, colmask, colval)
    vli_l.append(f"{vli:04x}")
    sign_l.append(f"{sign:02x}")
    cm_l.append(f"{colmask:x}")
    cv0_l.append(f"{colval[0]:02x}")
    cv1_l.append(f"{colval[1]:02x}")
    cv2_l.append(f"{colval[2]:02x}")
    for i in range(16):
        act_l[i].append(f"{act[i] & 0xFF:02x}")
    exp_l.append(f"{exp & 0xFFFFFFFF:08x}")


def wmem(name, lines):
    with open(os.path.join(GEN, name), "w") as f:
        f.write("\n".join(lines) + "\n")


wmem("u_vli.mem", vli_l)
wmem("u_sign.mem", sign_l)
wmem("u_cm.mem", cm_l)
wmem("u_cv0.mem", cv0_l)
wmem("u_cv1.mem", cv1_l)
wmem("u_cv2.mem", cv2_l)
for i in range(16):
    wmem(f"u_act{i}.mem", act_l[i])
wmem("u_exp.mem", exp_l)
print(f"wrote {N} vectors as parallel .mem files")