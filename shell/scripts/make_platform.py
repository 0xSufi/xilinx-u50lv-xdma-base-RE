#!/usr/bin/env python3
"""Assemble the U50LV development platform (the contents of the -dev package).

The dynamic-region side (block design, IP repository, link hooks, metadata) is the
one from AMD's plain-U50 2022.1 platform, retargeted to the U50LV part; the static
side is our own locked checkpoint.

  make_platform.py --ref <unzipped reference hw.xsa dir> --dcp <hw_bb_locked.dcp>
                   --bd-dir <dir with ulp.bd [+ ip/ ulp.bda]> --board <board repo dir>
                   --hooks <dir with adapted hooks, optional> --interface-uuid <32 hex>
                   --out <platform repo dir>
"""
import argparse, json, os, re, shutil, sys, time, zipfile

REF_NAME = 'xilinx_u50_gen3x16_xdma_5_202210_1'
VENDOR, BOARD, NAME, VERSION = 'xilinx', 'u50lv', 'gen3x4_xdma_cr', '202210.1'
PF_NAME = f'{VENDOR}_{BOARD}_{NAME}_{VERSION.replace(".", "_")}'
REF_IFACE_UUID = '16e2362f82d2feab35529da27134b76d'

# (old, new) text substitutions for the platform metadata; order matters
SUBS = [
    (REF_NAME, PF_NAME),
    ('xilinx:u50:gen3x16_xdma_5:202210.1', f'{VENDOR}:{BOARD}:{NAME}:{VERSION}'),
    ('virtexuplusHBM:xcu50:fsvh2104:-2:e', 'virtexuplusHBM:xcu50:fsvh2104:-2LV:e'),
    ('xcu50-fsvh2104-2-e', 'xcu50-fsvh2104-2LV-e'),
    ('xilinx.com:au50:part0:1.1', 'xilinx.com:au50lv:part0:1.0'),
    ('xilinx.com:au50:1.1', 'xilinx.com:au50lv:1.0'),
    ('xd:speedGrade="-2"', 'xd:speedGrade="-2LV"'),
    ('gen3x16_xdma_5', NAME),
    ('gen3x16', 'gen3x4'),
    ('BoardId="u50"', f'BoardId="{BOARD}"'),
    ('"boardId": "u50"', f'"boardId": "{BOARD}"'),
    ('sdx:library="u50"', f'sdx:library="{BOARD}"'),
    ('Frequency="450000000"', 'Frequency="400000000"'),
    ('"frequency": "450000000"', '"frequency": "400000000"'),
    ('Alveo U50 Data', 'Alveo U50LV Data'),
    ('PCIe Gen3 x16', 'PCIe Gen3 x4'),
]

# the subset that only renames the platform (used for the emulation archive)
NAME_SUBS = [x for x in SUBS if x[0] in (REF_NAME, 'xilinx:u50:gen3x16_xdma_5:202210.1', 'gen3x16_xdma_5',
                                         'gen3x16', 'BoardId="u50"', '"boardId": "u50"', 'sdx:library="u50"')]


def sub_text(text, extra=()):
    for old, new in list(SUBS) + list(extra):
        text = text.replace(old, new)
    return text


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--ref', required=True)
    ap.add_argument('--ref-platform', required=True, help='reference platform dir (for .xpfm, sw.spfm, license)')
    ap.add_argument('--dcp', required=True)
    ap.add_argument('--bd-dir', required=True)
    ap.add_argument('--board', required=True)
    ap.add_argument('--iprepo', required=True)
    ap.add_argument('--hooks')
    ap.add_argument('--interface-uuid', required=True)
    ap.add_argument('--out', required=True)
    a = ap.parse_args()
    if not re.fullmatch(r'[0-9a-f]{32}', a.interface_uuid):
        sys.exit('interface uuid must be 32 lower-case hex digits')

    stage = os.path.join(a.out, '.stage_hw')
    shutil.rmtree(stage, ignore_errors=True)
    os.makedirs(stage)
    extra = [(REF_IFACE_UUID, a.interface_uuid)]

    for f in ('xsa.xml', 'xsa.json', 'hw.hpfm', 'ext_metadata.json'):
        t = open(os.path.join(a.ref, f), encoding='utf-8').read()
        t2 = sub_text(t, extra)
        open(os.path.join(stage, f), 'w', encoding='utf-8').write(t2)
    for f in ('xsa.json', 'ext_metadata.json'):
        json.load(open(os.path.join(stage, f)))          # still valid JSON
    left = [f for f in os.listdir(stage) if 'gen3x16' in open(os.path.join(stage, f)).read()]
    if left:
        sys.exit(f'unsubstituted reference names left in {left}')

    hooks_src = a.hooks or os.path.join(a.ref, 'tcl_hooks')
    shutil.copytree(hooks_src, os.path.join(stage, 'tcl_hooks'))
    shutil.copytree(a.iprepo, os.path.join(stage, 'iprepo'))
    os.makedirs(os.path.join(stage, 'ipcache'))
    shutil.copytree(a.board, os.path.join(stage, 'board'))
    bd_dst = os.path.join(stage, 'bd', '202210_1_dev.srcs', 'sources_1', 'bd', 'ulp')
    shutil.copytree(a.bd_dir, bd_dst)
    shutil.copy(a.dcp, os.path.join(stage, 'hw_bb_locked.dcp'))

    pf = os.path.join(a.out, PF_NAME)
    shutil.rmtree(pf, ignore_errors=True)
    os.makedirs(os.path.join(pf, 'hw'))
    os.makedirs(os.path.join(pf, 'sw'))
    xsa = os.path.join(pf, 'hw', 'hw.xsa')
    with zipfile.ZipFile(xsa, 'w', zipfile.ZIP_DEFLATED) as z:
        for root, dirs, files in os.walk(stage):
            dirs.sort()
            rel = os.path.relpath(root, stage)
            if rel != '.' and not files and not dirs:
                z.writestr(rel + '/', '')
            for f in sorted(files):
                p = os.path.join(root, f)
                z.write(p, os.path.normpath(os.path.join(rel, f)))
    shutil.rmtree(stage)

    # Hardware emulation: the reference platform's simulation model of the same
    # dynamic-region interface, renamed. (It models the plain U50; the part is not
    # changed inside it because nothing in a behavioural model depends on it.)
    os.makedirs(os.path.join(pf, 'hw_emu'))
    emu_meta = ('xsa.xml', 'xsa.json', 'hw_emu.hpfm')
    with zipfile.ZipFile(os.path.join(a.ref_platform, 'hw_emu', 'hw_emu.xsa')) as zin, \
         zipfile.ZipFile(os.path.join(pf, 'hw_emu', 'hw_emu.xsa'), 'w', zipfile.ZIP_DEFLATED) as zout:
        for item in zin.infolist():
            data = zin.read(item.filename)
            if item.filename in emu_meta:
                t = data.decode('utf-8')
                for old, new in NAME_SUBS:
                    t = t.replace(old, new)
                data = t.encode('utf-8')
            zout.writestr(item, data)

    xpfm = open(os.path.join(a.ref_platform, REF_NAME + '.xpfm'), encoding='utf-8').read()
    open(os.path.join(pf, PF_NAME + '.xpfm'), 'w', encoding='utf-8').write(sub_text(xpfm))
    spfm = open(os.path.join(a.ref_platform, 'sw', 'sw.spfm'), encoding='utf-8').read()
    open(os.path.join(pf, 'sw', 'sw.spfm'), 'w', encoding='utf-8').write(sub_text(spfm))
    print(f'{pf}  hw.xsa {os.path.getsize(xsa)} bytes')


if __name__ == '__main__':
    main()
