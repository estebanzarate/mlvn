# mlvn

A command-line tool for visualizing binary conversions and IP subnetting. Built to make it easier to understand how binary, decimal, and IPv4 networking concepts relate to each other at the bit level.

## Installation

```bash
sudo curl -fsSL https://raw.githubusercontent.com/estebanzarate/mlvn/refs/heads/main/mlvn.sh -o /usr/local/bin/mlvn && sudo chmod +x /usr/local/bin/mlvn
```

Or with wget:

```bash
sudo wget -qO /usr/local/bin/mlvn https://raw.githubusercontent.com/estebanzarate/mlvn/refs/heads/main/mlvn.sh && sudo chmod +x /usr/local/bin/mlvn
```

## Usage

```
mlvn -b <8-bit binary>
mlvn -d <0-255>
mlvn -ip <ip>[/<cidr>]
mlvn -sn <network>/<cidr> --subnets <n>
mlvn -sn <network>/<cidr> --hosts <n>
mlvn -sn <network>/<cidr> --sizes <n1,n2,...>
```

## Flags

| Flag | Description |
|------|-------------|
| `-b <binary>` | Break down an 8-bit binary number into its decimal value |
| `-d <0-255>` | Convert a decimal number to binary |
| `-ip <ip[/cidr]>` | Show binary breakdown and network info for an IP (default /24) |
| `-sn <net/cidr>` | Subnet a network (requires one of the subnetting options) |
| `-h` | Show the help panel |

## Subnetting Options

| Option | Description |
|--------|-------------|
| `--subnets <n>` | Divide the network into n equal subnets |
| `--hosts <n>` | Create subnets sized to fit n hosts each |
| `--sizes <n,...>` | VLSM: allocate one subnet per size, sorted largest first |

## Output Flags

| Flag | Description |
|------|-------------|
| `-v` | Show all subnets (default shows first 4) |
| `-o <file>` | Save full output to a plain text file |
| `--json` | Output as JSON. Combined with `-o`, saves JSON to file |

When `--json` and `-o` are used together, the `.json` extension is added automatically if not provided.

## Examples

**Binary breakdown**
```
mlvn -b 11000000
```

**Decimal to binary**
```
mlvn -d 192
```

**IP network info**
```
mlvn -ip 192.168.1.1/24
```

**Divide into equal subnets**
```
mlvn -sn 192.168.1.0/24 --subnets 4
```

**Subnets by host count**
```
mlvn -sn 192.168.1.0/24 --hosts 50
```

**VLSM — variable size subnets**
```
mlvn -sn 192.168.1.0/24 --sizes 50,30,10,10
```

**Show all subnets, pipe to less**
```
mlvn -sn 10.0.0.0/8 --subnets 64 -v | less
```

**Save output to file**
```
mlvn -sn 192.168.1.0/24 --subnets 4 -o report.txt
```

**Export as JSON**
```
mlvn -sn 192.168.1.0/24 --sizes 50,30,10 -o report --json
```

## Output

Each conversion is displayed as a table showing the weight of each bit position, the bit value, and the resulting decimal per position.

```
  ┌────────┬──────┬──────┬──────┬──────┬──────┬──────┬──────┬──────┐
  │ Weight │  128 │   64 │   32 │   16 │    8 │    4 │    2 │    1 │
  ├────────┼──────┼──────┼──────┼──────┼──────┼──────┼──────┼──────┤
  │ Bit    │    1 │    1 │    0 │    0 │    0 │    0 │    0 │    0 │
  ├────────┼──────┼──────┼──────┼──────┼──────┼──────┼──────┼──────┤
  │ Value  │  128 │   64 │    0 │    0 │    0 │    0 │    0 │    0 │
  ├────────┴──────┴──────┴──────┴──────┴──────┴──────┴──────┴──────┤
  │                              192                               │
  └────────────────────────────────────────────────────────────────┘
```

The `-ip` flag displays one table per octet followed by full network information:

```
  IP Address       192.168.1.1/24
  Binary IP        11000000.10101000.00000001.00000001
  Class            C
  Subnet Mask      255.255.255.0
  CIDR             /24
  Network Address  192.168.1.0
  Default Gateway  192.168.1.1
  Last Host        192.168.1.254
  Broadcast        192.168.1.255
  Available IPs    254 + 2
  Possible Subnets 1
```

The `-sn` flag displays one entry per subnet:

```
  Network          192.168.1.0/24
  Mode             Fixed (4 subnets)
  Subnet CIDR      /26
  Hosts/Subnet     62
  Total Subnets    4

  -- Subnet 1
  Network Address  192.168.1.0/26
  Default Gateway  192.168.1.1
  Last Host        192.168.1.62
  Broadcast        192.168.1.63
  Hosts            62
```

## Notes

Subnet sizes in IPv4 must be powers of 2. When using `--hosts`, mlvn picks the smallest subnet that fits the requested host count. For example, requesting 10 hosts results in a /28 subnet (14 usable hosts), since that is the smallest block that accommodates 10.

VLSM allocation sorts sizes from largest to smallest and assigns subnets sequentially, aligning each block to its boundary.