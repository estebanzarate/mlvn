#!/usr/bin/env bash

WHITE='\033[1;37m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
GREEN='\033[0;32m'
BOLD='\033[1m'
DIM='\033[2m'
RESET='\033[0m'

VERBOSE=false
OUTPUT_FILE=""
JSON_MODE=false

show_help() {
  echo -e "
${BOLD}${RED}┌────────┐
│  mlvn  │
└────────┘${RESET}

${BOLD}USAGE${RESET}
  mlvn -b <8-bit binary>
  mlvn -d <0-255>
  mlvn -ip <ip>[/<cidr>]
  mlvn -sn <network>/<cidr> --subnets <n>
  mlvn -sn <network>/<cidr> --hosts <n>
  mlvn -sn <network>/<cidr> --sizes <n1,n2,...>

${BOLD}FLAGS${RESET}
  -b <binary>      Break down an 8-bit binary number into its decimal value
  -d <0-255>       Convert a decimal number to binary
  -ip <ip[/cidr]>  Show binary breakdown and network info for an IP (default /24)
  -sn <net/cidr>   Subnet a network (requires one of the options below)
  -h               Show this help panel

${BOLD}SUBNETTING OPTIONS${RESET}
  --subnets <n>    Divide into n equal subnets
  --hosts <n>      Subnets sized for n hosts each
  --sizes <n,...>  VLSM: one subnet per size

${BOLD}OUTPUT FLAGS${RESET}
  -v               Show all subnets (default: first 4)
  -o <file>        Save full output to file (no colors)
  --json           Output as JSON

${BOLD}EXAMPLES${RESET}
  mlvn -b 10000001
  mlvn -d 129
  mlvn -ip 192.168.1.1/24
  mlvn -sn 192.168.1.0/24 --subnets 4
  mlvn -sn 192.168.1.0/24 --hosts 50
  mlvn -sn 192.168.1.0/24 --sizes 50,30,10,10
  mlvn -sn 10.0.0.0/8 --subnets 16 -v | less
  mlvn -sn 192.168.1.0/24 --subnets 4 -o report.txt
  mlvn -sn 192.168.1.0/24 --sizes 50,30,10 --json
"
}

# ── Validation ────────────────────────────────────────────────────

validate_binary() {
  if [[ ! "$1" =~ ^[01]{8}$ ]]; then
    echo -e "\n  ${RED}Error:${RESET} input must be exactly 8 bits"
    echo -e "  ${DIM}Example: mlvn -b 10110010${RESET}\n"; exit 1
  fi
}

validate_decimal() {
  if [[ ! "$1" =~ ^[0-9]+$ ]] || (( $1 > 255 )); then
    echo -e "\n  ${RED}Error:${RESET} -d requires a number between 0 and 255"
    echo -e "  ${DIM}Example: mlvn -d 192${RESET}\n"; exit 1
  fi
}

validate_ip_cidr() {
  local input="$1"
  if [[ ! "$input" =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})(/[0-9]{1,2})?$ ]]; then
    echo -e "\n  ${RED}Error:${RESET} invalid IP format"
    echo -e "  ${DIM}Example: mlvn -ip 10.10.10.10 or mlvn -ip 10.10.10.10/24${RESET}\n"; exit 1
  fi
  local ip="${input%/*}"
  IFS='.' read -r -a _o <<< "$ip"
  for oct in "${_o[@]}"; do
    (( oct > 255 )) && echo -e "\n  ${RED}Error:${RESET} each octet must be 0-255\n" && exit 1
  done
  if [[ "$input" == */* ]]; then
    local cidr="${input#*/}"
    (( cidr > 32 )) && echo -e "\n  ${RED}Error:${RESET} CIDR must be 0-32\n" && exit 1
  fi
}

# ── IP / binary utilities ─────────────────────────────────────────

decimal_to_binary() {
  local num="$1" bin=""
  for (( i=7; i>=0; i-- )); do bin+=$(( (num >> i) & 1 )); done
  echo "$bin"
}

ip_to_int() {
  IFS='.' read -r a b c d <<< "$1"
  echo $(( (a << 24) | (b << 16) | (c << 8) | d ))
}

int_to_ip() {
  local n="$1"
  echo "$(( (n >> 24) & 255 )).$(( (n >> 16) & 255 )).$(( (n >> 8) & 255 )).$(( n & 255 ))"
}

cidr_to_mask_int() {
  local cidr="$1" mask=0 bit=2147483648
  for (( i=0; i<cidr; i++ )); do
    mask=$(( mask + bit ))
    bit=$(( bit / 2 ))
  done
  echo $mask
}

ceil_log2() {
  local n="$1" bits=0 val=1
  while (( val < n )); do (( bits++ )); (( val = val * 2 )); done
  echo $bits
}

network_address() {
  local ip="$1" cidr="$2"
  local ip_int; ip_int=$(ip_to_int "$ip")
  local mask_int; mask_int=$(cidr_to_mask_int "$cidr")
  int_to_ip $(( ip_int & mask_int ))
}

# ── Octet table ───────────────────────────────────────────────────

explain() {
  local input="$1"
  local weights=(128 64 32 16 8 4 2 1)
  local bits=() total=0
  for (( i=0; i<8; i++ )); do
    bits+=("${input:$i:1}")
    [[ "${input:$i:1}" == "1" ]] && total=$(( total + weights[$i] ))
  done
  local top="  ┌────────┬──────┬──────┬──────┬──────┬──────┬──────┬──────┬──────┐"
  local mid="  ├────────┼──────┼──────┼──────┼──────┼──────┼──────┼──────┼──────┤"
  local bot="  ├────────┴──────┴──────┴──────┴──────┴──────┴──────┴──────┴──────┤"
  local end="  └────────────────────────────────────────────────────────────────┘"
  local w_row="  │ Weight │"
  for w in "${weights[@]}"; do
    w_row+=$(printf "${BOLD}${RED}%5s ${RESET}" "$w"); w_row+="│"
  done
  local b_row="  │ Bit    │"
  for (( i=0; i<8; i++ )); do
    if [[ "${bits[$i]}" == "1" ]]; then
      b_row+=$(printf "${WHITE}%5s ${RESET}" "${bits[$i]}")
    else
      b_row+=$(printf "${DIM}%5s ${RESET}" "${bits[$i]}")
    fi
    b_row+="│"
  done
  local v_row="  │ Value  │"
  for (( i=0; i<8; i++ )); do
    if [[ "${bits[$i]}" == "1" ]]; then
      v_row+=$(printf "${YELLOW}${BOLD}%5s ${RESET}" "${weights[$i]}")
    else
      v_row+=$(printf "${DIM}%5s ${RESET}" "0")
    fi
    v_row+="│"
  done
  local tpad=$(( (64 - ${#total}) / 2 ))
  local rpad=$(( 64 - tpad - ${#total} ))
  local tot_row="  │"
  for (( j=0; j<tpad; j++ )); do tot_row+=" "; done
  tot_row+="${GREEN}${BOLD}${total}${RESET}"
  for (( j=0; j<rpad; j++ )); do tot_row+=" "; done
  tot_row+="│"
  echo -e "$top"; echo -e "$w_row"; echo -e "$mid"
  echo -e "$b_row"; echo -e "$mid"; echo -e "$v_row"
  echo -e "$bot"; echo -e "$tot_row"; echo -e "$end"
}

# ── IP info ───────────────────────────────────────────────────────

ip_class() {
  local f="$1"
  if   (( f >= 1   && f <= 127 )); then echo "A"
  elif (( f >= 128 && f <= 191 )); then echo "B"
  elif (( f >= 192 && f <= 223 )); then echo "C"
  elif (( f >= 224 && f <= 239 )); then echo "D"
  else echo "E"
  fi
}

ip_info() {
  local ip="$1" cidr="$2"
  IFS='.' read -r -a o <<< "$ip"
  local class; class=$(ip_class "${o[0]}")
  local m=()
  for octet in 0 1 2 3; do
    local bits=$(( cidr - octet * 8 ))
    if   (( bits >= 8 )); then m+=(255)
    elif (( bits <= 0 )); then m+=(0)
    else m+=( $(( 256 - (1 << (8 - bits)) )) )
    fi
  done
  local mask="${m[0]}.${m[1]}.${m[2]}.${m[3]}"
  local n0=$(( o[0] & m[0] )) n1=$(( o[1] & m[1] )) n2=$(( o[2] & m[2] )) n3=$(( o[3] & m[3] ))
  local b0=$(( n0 | ((~m[0]) & 255) )) b1=$(( n1 | ((~m[1]) & 255) ))
  local b2=$(( n2 | ((~m[2]) & 255) )) b3=$(( n3 | ((~m[3]) & 255) ))
  local network="${n0}.${n1}.${n2}.${n3}" broadcast="${b0}.${b1}.${b2}.${b3}"
  local f3=$(( n3 + 1 )) f2=$n2 f1=$n1 f0=$n0
  (( f3 > 255 )) && f3=0 && (( f2++ ))
  (( f2 > 255 )) && f2=0 && (( f1++ ))
  local first_ip="${f0}.${f1}.${f2}.${f3}"
  local l3=$(( b3 - 1 )) l2=$b2 l1=$b1 l0=$b0
  (( l3 < 0 )) && l3=255 && (( l2-- ))
  (( l2 < 0 )) && l2=255 && (( l1-- ))
  local last_ip="${l0}.${l1}.${l2}.${l3}"
  local host_bits=$(( 32 - cidr ))
  local avail=$(( (1 << host_bits) - 2 ))
  (( avail < 0 )) && avail=0
  local class_cidr; case "$class" in A) class_cidr=8;; B) class_cidr=16;; C) class_cidr=24;; *) class_cidr=$cidr;; esac
  local subnet_bits=$(( cidr - class_cidr ))
  local subnets=$(( subnet_bits > 0 ? (1 << subnet_bits) : 1 ))
  local class_label="$class"
  [[ "$class" == "D" ]] && class_label="D (Multicast)"
  [[ "$class" == "E" ]] && class_label="E (Reserved)"
  echo -e "  ${BOLD}IP Address${RESET}       ${BOLD}${ip}/${cidr}${RESET}"
  echo -e "  ${BOLD}Binary IP${RESET}        ${GREEN}${BOLD}$(decimal_to_binary ${o[0]}).$(decimal_to_binary ${o[1]}).$(decimal_to_binary ${o[2]}).$(decimal_to_binary ${o[3]})${RESET}"
  echo -e "  ${BOLD}Class${RESET}            ${YELLOW}${BOLD}${class_label}${RESET}"
  echo -e "  ${BOLD}Subnet Mask${RESET}      ${mask}"
  echo -e "  ${BOLD}CIDR${RESET}             /${cidr}"
  echo -e "  ${BOLD}Network Address${RESET}  ${network}"
  echo -e "  ${BOLD}Default Gateway${RESET}  ${first_ip}"
  echo -e "  ${BOLD}Last Host${RESET}        ${last_ip}"
  echo -e "  ${BOLD}Broadcast${RESET}        ${broadcast}"
  echo -e "  ${BOLD}Available IPs${RESET}    ${avail} + 2"
  echo -e "  ${BOLD}Possible Subnets${RESET} ${subnets}"
  echo ""
}

# ── Subnetting ────────────────────────────────────────────────────

print_subnet_terminal() {
  local num="$1" net="$2" prefix="$3" gw="$4" last="$5" bc="$6" hosts="$7" extra="$8"
  echo -e "  ${DIM}── Subnet ${num}${extra}${RESET}"
  printf "  ${BOLD}%-16s${RESET}  %s\n" "Network Address" "${net}/${prefix}"
  printf "  ${BOLD}%-16s${RESET}  %s\n" "Default Gateway" "$gw"
  printf "  ${BOLD}%-16s${RESET}  %s\n" "Last Host" "$last"
  printf "  ${BOLD}%-16s${RESET}  %s\n" "Broadcast" "$bc"
  printf "  ${BOLD}%-16s${RESET}  %s\n" "Hosts" "$hosts"
  echo ""
}

print_subnet_plain() {
  local num="$1" net="$2" prefix="$3" gw="$4" last="$5" bc="$6" hosts="$7" extra="$8"
  printf "Subnet %s%s\n" "$num" "$extra"
  printf "  Network:   %s/%s\n" "$net" "$prefix"
  printf "  Gateway:   %s\n" "$gw"
  printf "  Last Host: %s\n" "$last"
  printf "  Broadcast: %s\n" "$bc"
  printf "  Hosts:     %s\n\n" "$hosts"
}

subnet_to_json() {
  local num="$1" net="$2" prefix="$3" gw="$4" last="$5" bc="$6" hosts="$7"
  printf '    {"id":%d,"network":"%s/%s","gateway":"%s","last_host":"%s","broadcast":"%s","hosts":%s}' \
    "$num" "$net" "$prefix" "$gw" "$last" "$bc" "$hosts"
}

file_header() {
  local network="$1" mode="$2" extra="$3"
  printf "mlvn — Subnet Report\n"
  printf "Generated:     %s\n\n" "$(date '+%Y-%m-%d %H:%M:%S')"
  printf "Network:       %s\n" "$network"
  printf "Mode:          %s\n" "$mode"
  [[ -n "$extra" ]] && printf "%s\n" "$extra"
  printf "\n%s\n\n" "──────────────────────────────────────────────────────────────"
}

do_fixed() {
  local net_ip="$1" base_cidr="$2" sub_prefix="$3" n_requested="$4" mode_label="$5"
  local base_int; base_int=$(ip_to_int "$net_ip")
  local sub_size=$(( 1 << (32 - sub_prefix) ))
  local num_subnets=$(( 1 << (sub_prefix - base_cidr) ))
  local show_count=$(( n_requested < num_subnets ? n_requested : num_subnets ))
  local hosts=$(( sub_size - 2 ))
  (( hosts < 0 )) && hosts=0

  # Summary
  if ! $JSON_MODE; then
    echo -e "\n  ${BOLD}Network        ${RESET}  ${BOLD}${net_ip}/${base_cidr}${RESET}"
    echo -e "  ${BOLD}Mode           ${RESET}  ${mode_label}"
    echo -e "  ${BOLD}Subnet CIDR    ${RESET}  /${sub_prefix}"
    echo -e "  ${BOLD}Hosts/Subnet   ${RESET}  ${hosts}"
    echo -e "  ${BOLD}Total Subnets  ${RESET}  ${show_count}"
    if ! $VERBOSE && [[ -z "$OUTPUT_FILE" ]]; then
      local preview=$(( show_count < 4 ? show_count : 4 ))
      (( show_count > 4 )) && echo -e "  ${DIM}Showing ${preview} of ${show_count}. Use -v for all, -o <file> to save.${RESET}"
    fi
    echo ""
  fi

  [[ -n "$OUTPUT_FILE" ]] && file_header "${net_ip}/${base_cidr}" "$mode_label" \
    "$(printf 'Subnet CIDR:   /%s\nHosts/Subnet:  %s\nTotal Subnets: %s' "$sub_prefix" "$hosts" "$show_count")" \
    > "$OUTPUT_FILE"

  local json_entries=() current_int=$base_int

  for (( i=1; i<=show_count; i++ )); do
    local net; net=$(int_to_ip $current_int)
    local gw; gw=$(int_to_ip $(( current_int + 1 )))
    local bc; bc=$(int_to_ip $(( current_int + sub_size - 1 )))
    local last; last=$(int_to_ip $(( current_int + sub_size - 2 )))

    if $JSON_MODE; then
      json_entries+=("$(subnet_to_json "$i" "$net" "$sub_prefix" "$gw" "$last" "$bc" "$hosts")")
    elif [[ -n "$OUTPUT_FILE" ]]; then
      print_subnet_plain "$i" "$net" "$sub_prefix" "$gw" "$last" "$bc" "$hosts" "" >> "$OUTPUT_FILE"
    else
      if $VERBOSE || (( i <= 4 )); then
        print_subnet_terminal "$i" "$net" "$sub_prefix" "$gw" "$last" "$bc" "$hosts" ""
      fi
    fi
    current_int=$(( current_int + sub_size ))
  done

  if $JSON_MODE; then
    local json_out
    json_out=$(
      printf '{\n  "network":"%s/%s",\n  "mode":"%s",\n  "subnet_cidr":%s,\n  "hosts_per_subnet":%s,\n  "total_subnets":%s,\n  "subnets":[\n' \
        "$net_ip" "$base_cidr" "$mode_label" "$sub_prefix" "$hosts" "$show_count"
      local last_j=$(( ${#json_entries[@]} - 1 ))
      for (( j=0; j<${#json_entries[@]}; j++ )); do
        printf '%s' "${json_entries[$j]}"
        (( j < last_j )) && printf ','
        printf '\n'
      done
      printf '  ]\n}\n'
    )
    if [[ -n "$OUTPUT_FILE" ]]; then
      printf '%s' "$json_out" > "$OUTPUT_FILE"
      echo -e "\n  ${GREEN}Saved JSON to: ${OUTPUT_FILE}${RESET}\n"
    else
      printf '%s' "$json_out"
    fi
  elif [[ -n "$OUTPUT_FILE" ]]; then
    echo -e "\n  ${GREEN}Saved ${show_count} subnets to: ${OUTPUT_FILE}${RESET}\n"
  fi
}

do_vlsm() {
  local net_ip="$1" base_cidr="$2" sizes_str="$3"
  IFS=',' read -r -a sizes <<< "$sizes_str"

  for s in "${sizes[@]}"; do
    if [[ ! "$s" =~ ^[0-9]+$ ]] || (( s < 1 )); then
      echo -e "\n  ${RED}Error:${RESET} invalid size '${s}' — must be a positive integer\n"; exit 1
    fi
  done

  # Sort descending (VLSM best practice)
  IFS=$'\n' sorted=($(printf '%s\n' "${sizes[@]}" | sort -rn)); unset IFS

  local base_int; base_int=$(ip_to_int "$net_ip")
  local base_size=$(( 1 << (32 - base_cidr) ))
  local num_subnets=${#sorted[@]}

  # Validate total space
  local total_needed=0
  for s in "${sorted[@]}"; do
    local bits; bits=$(ceil_log2 $(( s + 2 )))
    total_needed=$(( total_needed + (1 << bits) ))
  done
  if (( total_needed > base_size )); then
    echo -e "\n  ${RED}Error:${RESET} requested sizes require ${total_needed} addresses but /${base_cidr} only has ${base_size}\n"; exit 1
  fi

  local sizes_display; sizes_display=$(IFS=', '; echo "${sizes[*]}")

  if ! $JSON_MODE; then
    echo -e "\n  ${BOLD}Network        ${RESET}  ${BOLD}${net_ip}/${base_cidr}${RESET}"
    echo -e "  ${BOLD}Mode           ${RESET}  VLSM"
    echo -e "  ${BOLD}Sizes          ${RESET}  ${sizes_display}"
    echo -e "  ${BOLD}Total Subnets  ${RESET}  ${num_subnets}"
    if ! $VERBOSE && [[ -z "$OUTPUT_FILE" ]] && (( num_subnets > 4 )); then
      echo -e "  ${DIM}Showing 4 of ${num_subnets}. Use -v for all, -o <file> to save.${RESET}"
    fi
    echo ""
  fi

  [[ -n "$OUTPUT_FILE" ]] && file_header "${net_ip}/${base_cidr}" "VLSM" \
    "$(printf 'Sizes:         %s\nTotal Subnets: %s' "$sizes_display" "$num_subnets")" \
    > "$OUTPUT_FILE"

  local json_entries=() current_int=$base_int

  for (( i=0; i<num_subnets; i++ )); do
    local size="${sorted[$i]}"
    local bits; bits=$(ceil_log2 $(( size + 2 )))
    local sub_prefix=$(( 32 - bits ))
    local sub_size=$(( 1 << bits ))
    local hosts=$(( sub_size - 2 ))
    local num=$(( i + 1 ))
    local extra=" ── /${sub_prefix} ── ${size} hosts needed"

    # Align to subnet boundary
    local remainder=$(( current_int % sub_size ))
    (( remainder != 0 )) && current_int=$(( current_int + sub_size - remainder ))

    local net; net=$(int_to_ip $current_int)
    local gw; gw=$(int_to_ip $(( current_int + 1 )))
    local bc; bc=$(int_to_ip $(( current_int + sub_size - 1 )))
    local last; last=$(int_to_ip $(( current_int + sub_size - 2 )))

    if $JSON_MODE; then
      json_entries+=("$(subnet_to_json "$num" "$net" "$sub_prefix" "$gw" "$last" "$bc" "$hosts")")
    elif [[ -n "$OUTPUT_FILE" ]]; then
      print_subnet_plain "$num" "$net" "$sub_prefix" "$gw" "$last" "$bc" "$hosts" " (${size} hosts needed)" >> "$OUTPUT_FILE"
    else
      if $VERBOSE || (( num <= 4 )); then
        print_subnet_terminal "$num" "$net" "$sub_prefix" "$gw" "$last" "$bc" "$hosts" "$extra"
      fi
    fi
    current_int=$(( current_int + sub_size ))
  done

  if $JSON_MODE; then
    local json_out
    json_out=$(
      printf '{\n  "network":"%s/%s",\n  "mode":"vlsm",\n  "sizes":[%s],\n  "total_subnets":%s,\n  "subnets":[\n' \
        "$net_ip" "$base_cidr" "$(IFS=','; echo "${sizes[*]}")" "$num_subnets"
      local last_j=$(( ${#json_entries[@]} - 1 ))
      for (( j=0; j<${#json_entries[@]}; j++ )); do
        printf '%s' "${json_entries[$j]}"
        (( j < last_j )) && printf ','
        printf '\n'
      done
      printf '  ]\n}\n'
    )
    if [[ -n "$OUTPUT_FILE" ]]; then
      printf '%s' "$json_out" > "$OUTPUT_FILE"
      echo -e "\n  ${GREEN}Saved JSON to: ${OUTPUT_FILE}${RESET}\n"
    else
      printf '%s' "$json_out"
    fi
  elif [[ -n "$OUTPUT_FILE" ]]; then
    echo -e "\n  ${GREEN}Saved ${num_subnets} subnets to: ${OUTPUT_FILE}${RESET}\n"
  fi
}

# ── Main ──────────────────────────────────────────────────────────

main() {
  if [[ $# -eq 0 ]]; then show_help; exit 0; fi

  # Parse global output flags first
  local args=()
  while [[ $# -gt 0 ]]; do
    case "$1" in
      -v) VERBOSE=true; shift ;;
      -o) OUTPUT_FILE="$2"; shift 2 ;;
      --json) JSON_MODE=true; shift ;;
      -h|--help) show_help; exit 0 ;;
      *) args+=("$1"); shift ;;
    esac
  done
  set -- "${args[@]}"

  # Auto-append .json extension when --json and -o are combined
  if $JSON_MODE && [[ -n "$OUTPUT_FILE" ]] && [[ "$OUTPUT_FILE" != *.json ]]; then
    OUTPUT_FILE="${OUTPUT_FILE}.json"
  fi

  case "$1" in
    -b)
      [[ -z "$2" ]] && echo -e "\n  ${RED}Error:${RESET} -b requires a binary value\n" && exit 1
      validate_binary "$2"; echo ""; explain "$2"; echo ""
      ;;
    -d)
      [[ -z "$2" ]] && echo -e "\n  ${RED}Error:${RESET} -d requires a number\n" && exit 1
      validate_decimal "$2"; echo ""; explain "$(decimal_to_binary "$2")"; echo ""
      ;;
    -ip)
      [[ -z "$2" ]] && echo -e "\n  ${RED}Error:${RESET} -ip requires an IP\n" && exit 1
      validate_ip_cidr "$2"
      local ip="${2%/*}"
      local cidr; [[ "$2" == */* ]] && cidr="${2#*/}" || cidr=24
      IFS='.' read -r -a octets <<< "$ip"
      echo ""
      for octet in "${octets[@]}"; do explain "$(decimal_to_binary "$octet")"; done
      echo ""; ip_info "$ip" "$cidr"
      ;;
    -sn)
      [[ -z "$2" ]] && echo -e "\n  ${RED}Error:${RESET} -sn requires a network/cidr\n" && exit 1
      validate_ip_cidr "$2"
      local raw_ip="${2%/*}"
      local base_cidr; [[ "$2" == */* ]] && base_cidr="${2#*/}" || base_cidr=24
      local net_ip; net_ip=$(network_address "$raw_ip" "$base_cidr")
      shift 2

      local sub_mode="" sub_val=""
      while [[ $# -gt 0 ]]; do
        case "$1" in
          --subnets) sub_mode="subnets"; sub_val="$2"; shift 2 ;;
          --hosts)   sub_mode="hosts";   sub_val="$2"; shift 2 ;;
          --sizes)   sub_mode="sizes";   sub_val="$2"; shift 2 ;;
          *) echo -e "\n  ${RED}Error:${RESET} unknown option '$1'\n"; exit 1 ;;
        esac
      done

      [[ -z "$sub_mode" ]] && echo -e "\n  ${RED}Error:${RESET} specify --subnets, --hosts, or --sizes\n" && exit 1

      case "$sub_mode" in
        subnets)
          [[ ! "$sub_val" =~ ^[0-9]+$ ]] || (( sub_val < 1 )) && \
            echo -e "\n  ${RED}Error:${RESET} --subnets requires a positive integer\n" && exit 1
          local bits; bits=$(ceil_log2 "$sub_val")
          local sub_prefix=$(( base_cidr + bits ))
          (( sub_prefix > 30 )) && echo -e "\n  ${RED}Error:${RESET} too many subnets for /${base_cidr}\n" && exit 1
          do_fixed "$net_ip" "$base_cidr" "$sub_prefix" "$sub_val" "Fixed (${sub_val} subnets)"
          ;;
        hosts)
          [[ ! "$sub_val" =~ ^[0-9]+$ ]] || (( sub_val < 1 )) && \
            echo -e "\n  ${RED}Error:${RESET} --hosts requires a positive integer\n" && exit 1
          local bits; bits=$(ceil_log2 $(( sub_val + 2 )))
          local sub_prefix=$(( 32 - bits ))
          (( sub_prefix <= base_cidr )) && echo -e "\n  ${RED}Error:${RESET} ${sub_val} hosts/subnet exceeds /${base_cidr} capacity\n" && exit 1
          local num_subnets=$(( 1 << (sub_prefix - base_cidr) ))
          local actual_hosts=$(( (1 << (32 - sub_prefix)) - 2 ))
          do_fixed "$net_ip" "$base_cidr" "$sub_prefix" "$num_subnets" "By hosts (${sub_val} requested → ${actual_hosts} available per /$(( sub_prefix )))"
          ;;
        sizes)
          do_vlsm "$net_ip" "$base_cidr" "$sub_val"
          ;;
      esac
      ;;
    *)
      echo -e "\n  ${RED}Error:${RESET} unknown flag '$1'"
      show_help; exit 1
      ;;
  esac
}

main "$@"