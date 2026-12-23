#!/usr/bin/env python3
"""Fail if the UUID compiled into the RTL differs from ids.env."""
import re, sys, os
root = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
env = dict(l.strip().split('=', 1) for l in open(os.path.join(root, 'ids.env')) if '=' in l and not l.startswith('#'))
m = re.search(r"SHELL_LOGIC_UUID\s+128'h([0-9a-fA-F]+)", open(os.path.join(root, 'rtl', 'shell_ids.vh')).read())
if m.group(1).lower() != env['LOGIC_UUID']:
    sys.exit('rtl/shell_ids.vh and ids.env disagree on the logic UUID')
print('ids ok', env['LOGIC_UUID'])
