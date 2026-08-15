import json

with open("code_raw.json") as f:
    data = json.load(f)
code_hex = data["result"]
assert code_hex.startswith("0x")
b = bytes.fromhex(code_hex[2:])
print(f"total bytecode length: {len(b)} bytes")

opcodes = {
0x00:"STOP", 0x01:"ADD", 0x02:"MUL", 0x03:"SUB",
0x10:"LT", 0x11:"GT", 0x14:"EQ", 0x15:"ISZERO", 0x16:"AND", 0x18:"XOR", 0x19:"NOT", 0x1a:"BYTE", 0x1b:"SHL", 0x1c:"SHR",
0x30:"ADDRESS", 0x33:"CALLER", 0x34:"CALLVALUE", 0x36:"CALLDATASIZE",
0x37:"CALLDATACOPY", 0x38:"CODESIZE", 0x39:"CODECOPY", 0x3b:"EXTCODESIZE",
0x3c:"EXTCODECOPY", 0x3d:"RETURNDATASIZE", 0x3e:"RETURNDATACOPY", 0x3f:"EXTCODEHASH",
0x50:"POP", 0x51:"MLOAD", 0x52:"MSTORE", 0x53:"MSTORE8", 0x54:"SLOAD", 0x55:"SSTORE",
0x56:"JUMP", 0x57:"JUMPI", 0x58:"PC", 0x59:"MSIZE", 0x5a:"GAS", 0x5b:"JUMPDEST", 0x5f:"PUSH0",
0xf1:"CALL", 0xf3:"RETURN", 0xf4:"DELEGATECALL", 0xfa:"STATICCALL", 0xfd:"REVERT", 0xfe:"INVALID",
0xa0:"LOG0",0xa1:"LOG1",0xa2:"LOG2",0xa3:"LOG3",0xa4:"LOG4",
}
for i in range(1,33):
    opcodes[0x5f+i] = f"PUSH{i}"
for i in range(0,16):
    opcodes[0x80+i] = f"DUP{i+1}"
for i in range(0,16):
    opcodes[0x90+i] = f"SWAP{i+1}"

i = 0
out = []
while i < len(b):
    op = b[i]
    pc = i
    if 0x60 <= op <= 0x7f:
        n = op - 0x5f
        imm = b[i+1:i+1+n]
        out.append(f"{pc:04x}: PUSH{n} 0x{imm.hex()}")
        i += 1+n
    else:
        name = opcodes.get(op, f"UNKNOWN(0x{op:02x})")
        out.append(f"{pc:04x}: {name}")
        i += 1

print("\n".join(out))
