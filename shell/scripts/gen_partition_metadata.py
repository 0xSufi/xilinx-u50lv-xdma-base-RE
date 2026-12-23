#!/usr/bin/env python3
"""Write partition_metadata.json for the base (static-region) package.

XRT reads this (as a device tree inside partition.xsabin) to find the static
region's register blocks. Offsets come from rtl/shell_ids.vh and the block
design's address map, so the three stay in step.

  gen_partition_metadata.py --ids rtl/shell_ids.vh --logic-uuid <32hex>
        --interface-uuid <32hex> --release <n> --out partition_metadata.json
"""
import argparse, json, re, sys

ap = argparse.ArgumentParser()
ap.add_argument('--ids', required=True)
ap.add_argument('--logic-uuid', required=True)
ap.add_argument('--interface-uuid', required=True)
ap.add_argument('--version', default='1')
ap.add_argument('--release', default='1')
ap.add_argument('--family', default='gen3x4-xdma-cr')
ap.add_argument('--out', required=True)
a = ap.parse_args()
for u in (a.logic_uuid, a.interface_uuid):
    if not re.fullmatch(r'[0-9a-f]{32}', u):
        sys.exit('uuids must be 32 lower-case hex digits')

ids = {}
for m in re.finditer(r"`define\s+(\w+)\s+48'h([0-9A-Fa-f_]+)", open(a.ids).read()):
    ids[m.group(1)] = int(m.group(2).replace('_', ''), 16)


def ep(offset, rng, abs_name, pf=0, bar=None):
    d = {'offset': '0x%016x' % offset, 'pcie_physical_function': '0x%x' % pf,
         'range': '0x%016x' % rng, 'register_abstraction_name': 'xilinx.com:reg_abs:%s:1.0' % abs_name}
    if bar is not None:
        d['pcie_base_address_register'] = '0x%x' % bar
    return d


R = ids['MGMT_OFF_REGS']
eps = {
    # management function, BAR0
    'ep_firewall_ctrl_mgmt_00':   ep(0x2000, 0x1000, 'axi_firewall'),
    'ep_firewall_ctrl_user_00':   ep(0x3000, 0x1000, 'axi_firewall'),
    'ep_firewall_ctrl_debug_00':  ep(0x4000, 0x1000, 'axi_firewall'),
    'ep_firewall_data_h2c_00':    ep(0x5000, 0x1000, 'axi_firewall'),
    'ep_fpga_configuration_00':   ep(0x1E88000, 0x8000, 'axi_hwicap'),
    'ep_card_flash_program_00':   ep(ids['MGMT_OFF_FLASH'], 0x1000, 'axi_quad_spi'),
    'ep_mailbox_mgmt_00':         ep(ids['MGMT_OFF_MAILBOX'], 0x10000, 'mailbox'),
    'ep_uuid_rom_00':             ep(R + 0x1000, 0x1000, 'axi_bram_ctrl'),
    'ep_pr_isolate_ulp_00':       ep(R + 0x2000, 0x1000, 'axi_gpio'),
    'ep_ddr_mem_calib_00':        ep(R + 0x3000, 0x1000, 'axi_gpio'),
    'ep_icap_reset_00':           ep(R + 0x4000, 0x1000, 'axi_gpio'),
    'ep_pcie_link_mon_00':        ep(R + 0x7000, 0x1000, 'axi_gpio'),
    # user function
    'ep_mailbox_user_00':         ep(ids['USER_OFF_MAILBOX'], 0x10000, 'mailbox', pf=1),
    'ep_xdma_00':                 ep(0, 0x10000, 'xdma', pf=1, bar=2),
}
assert ids['MGMT_OFF_UUID'] == R + 0x1000

meta = {
    'partition_info': {
        'installation': {
            'installed_package_dir': '/opt/xilinx/firmware/u50lv/%s/base' % a.family,
            'installed_package_name': 'xilinx-u50lv-%s-base' % a.family,
            'installed_package_release': a.release,
            'installed_package_version': a.version,
        },
        'partition_card': 'u50lv',
        'partition_family': a.family,
        'partition_features': {'pcie': {
            'device_ids': {'5060': {'role': 'management_pf'}, '5061': {'role': 'user_pf'}},
            'extended_capabilities': 'enabled',
            'max_link_speed': 'gen3x4',
            'subsystem_id': '000e',
            'vendor_id': '10ee',
        }},
        'partition_identifiers': {
            'interface_uuids': {a.interface_uuid: {'type': 'exposed'}},
            'logic_uuid': a.logic_uuid,
        },
        'partition_name': 'base',
        'partition_type': 'base',
        'partition_vendor': 'xilinx',
    },
    'partition_metadata': {
        'addressable_endpoints': dict(sorted(eps.items())),
        'interfaces': [{'interface_uuid': a.interface_uuid}],
        'logic_uuid': a.logic_uuid,
        'schema_version': {'major': '0x1', 'minor': '0x0'},
    },
}
json.dump(meta, open(a.out, 'w'), indent=2)
print('%s: %d endpoints' % (a.out, len(eps)))
