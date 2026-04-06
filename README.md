# mlvn

A command-line tool for visualizing binary conversions. Designed to make it easy to understand how decimal values, IP addresses, and binary numbers relate to each other at the bit level.

## Installation

```bash
curl -fsSL https://raw.githubusercontent.com/estebanzarate/mlvn/refs/heads/main/mlvn.sh -o /usr/local/bin/mlvn && chmod +x /usr/local/bin/mlvn
# or
wget -qO /usr/local/bin/mlvn https://raw.githubusercontent.com/estebanzarate/mlvn/refs/heads/main/mlvn.sh && chmod +x /usr/local/bin/mlvn
```

## Usage

```
mlvn

 ┌────────┐
 │  mlvn  │
 └────────┘

USAGE
  mlvn <8-bit binary>
  mlvn -d <0-255>
  mlvn -ip <ip address>

EXAMPLES
  mlvn 10000001
  mlvn -d 129
  mlvn -ip 192.168.0.1
```

## Output

Each conversion is displayed as a table showing the weight of each bit position, the bit value, and the resulting decimal per position. Active bits are highlighted in the output.

```
  Input    192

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

The `-ip` flag displays one table per octet and outputs the full IP in binary notation at the end:

```
  Binary IP   11000000.10101000.00000000.00000001
```
