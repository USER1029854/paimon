import json, sys

def extract_selectors(filename):
    d = json.load(open(filename))
    code = d['result'][2:]
    selectors = set()
    i = 0
    b = bytes.fromhex(code)
    while i < len(b):
        op = b[i]
        if op == 0x63:
            sel = b[i+1:i+5]
            lookahead = b[i+5:i+8]
            if 0x14 in lookahead:
                selectors.add('0x' + sel.hex())
            i += 5
        elif 0x60 <= op <= 0x7f:
            n = op - 0x5f
            i += 1 + n
        else:
            i += 1
    return sorted(selectors)

sels = extract_selectors('oracle_impl_code.json')
print(f'oracle_impl: {len(sels)} selectors')
print(' '.join(sels))
