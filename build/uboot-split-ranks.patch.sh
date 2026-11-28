#!/bin/bash
# ST-H313_V1.1 box: Samsung KMQN10006M-B318 eMCP = 8 GB eMMC + 12 Gb (1.5 GiB) LPDDR3,
# built from two 768 MiB dies (vendor boot0: "DRAM SIZE =1536 MBytes, para2 = 6001000").
# The mainline H616 DRAM driver maps each rank into its own 1 GiB window:
#   0x40000000-0x6fffffff  rank 0 (768 MiB)   0x70000000-0x7fffffff  hole
#   0x80000000-0xafffffff  rank 1 (768 MiB)   0xb0000000-0xbfffffff  hole
# Its "1.5 GiB" check only probes 0xa0000000 (which is real), so it reports 2 GiB.
#
# U-Boot itself stays single-bank with SUNXI_DRAM_MAX_SIZE=0x60000000 (it relocates to
# ~0x9f000000, inside rank 1; NR_DRAM_BANKS=2 hangs the SPL). Only the memory node handed
# to Linux is rewritten to the two real ranges, in ft_board_setup().
set -e
cd /root/tvbox/u-boot
F=board/sunxi/board.c

# remove the older dram_init_banksize() variant of this patch, if present
python3 - "$F" <<'PY'
import re, sys
p = sys.argv[1]; s = open(p).read()
s = re.sub(r'\n/\* tvbox: split ranks.*?#endif\n', '\n', s, flags=re.S)
open(p, 'w').write(s)
PY

if ! grep -q 'tvbox: split-rank memory node' $F; then
python3 - "$F" <<'PY'
import sys
p = sys.argv[1]; s = open(p).read()
anchor = "\tsetup_environment(blob);\n\tfdt_fixup_ethernet(blob);\n"
add = anchor + """
	/* tvbox: split-rank memory node (2 x 768 MiB, see uboot-split-ranks.patch.sh) */
	{
		u64 start[2] = { 0x40000000ULL, 0x80000000ULL };
		u64 size[2]  = { 0x30000000ULL, 0x30000000ULL };

		fdt_fixup_memory_banks(blob, start, size, 2);
	}
"""
assert anchor in s, "anchor not found"
s = s.replace(anchor, add, 1)
open(p, 'w').write(s)
PY
fi
echo "dram_init_banksize variants left: $(grep -c dram_init_banksize $F)"
grep -n -A8 'tvbox: split-rank memory node' $F
