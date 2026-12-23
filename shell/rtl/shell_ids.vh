// Identity and address constants shared by the shell RTL and the platform metadata.
// SHELL_LOGIC_UUID must equal LOGIC_UUID in ids.env (checked by scripts/check_ids.py).
`ifndef SHELL_IDS_VH
`define SHELL_IDS_VH
`define SHELL_LOGIC_UUID   128'hc412c6c71eac42e2b016be7aa0baf896
`define SHELL_BUILD_ID     32'h00000001
// BAR0 offsets, management function
`define MGMT_OFF_REGS      48'h0000_01F2_0000
`define MGMT_OFF_UUID      48'h0000_01F2_1000
`define MGMT_OFF_PLATINFO  48'h0000_01F2_5000
`define MGMT_OFF_FLASH     48'h0000_01F0_6000
`define MGMT_OFF_MAILBOX   48'h0000_01F1_0000
// BAR0 offsets, user function
`define USER_OFF_REGS      48'h0000_01F1_0000
`define USER_OFF_PLATINFO  48'h0000_01F1_5000
`define USER_OFF_MAILBOX   48'h0000_01F0_0000
`endif
