#!/usr/bin/env bash

WHITE='\033[1;37m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
GREEN='\033[0;32m'
BOLD='\033[1m'
DIM='\033[2m'
RESET='\033[0m'

show_help() {
  echo -e "
${BOLD}${RED}┌────────┐
│  mlvn  │
└────────┘${RESET}

${BOLD}USAGE${RESET}
  mlvn -b <8-bit binary>
  mlvn -d <0-255>
  mlvn -ip <ip>/<cidr>

${BOLD}EXAMPLES${RESET}
  mlvn -b 10000001
  mlvn -d 129
  mlvn -ip 10.10.10.10/24
  mlvn -ip 192.168.1.1/24
"
}

validate_binary() {
  if [[ ! "$1" =~ ^[01]{8}$ ]]; then
    echo -e "\n  ${RED}Error:${RESET} input must be exactly 8 bits (0s and 1s only)"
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
  local cidr; [[ "$input" == */* ]] && cidr="${input#*/}" || cidr=24
  IFS='.' read -r -a _o <<< "$ip"
  for oct in "${_o[@]}"; do
    if (( oct > 255 )); then
      echo -e "\n  ${RED}Error:${RESET} each octet must be between 0 and 255\n"; exit 1
    fi
  done
  if (( cidr < 0 || cidr > 32 )); then
    echo -e "\n  ${RED}Error:${RESET} CIDR must be between 0 and 32\n"; exit 1
  fi
}

decimal_to_binary() {
  local num="$1" bin=""
  for (( i=7; i>=0; i-- )); do bin+=$(( (num >> i) & 1 )); done
  echo "$bin"
}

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

  echo -e "$top"
  echo -e "$w_row"
  echo -e "$mid"
  echo -e "$b_row"
  echo -e "$mid"
  echo -e "$v_row"
  echo -e "$bot"
  echo -e "$tot_row"
  echo -e "$end"
}

ip_class() {
  local f="$1"
  if   (( f >= 1   && f <= 127 )); then echo "A"
  elif (( f >= 128 && f <= 191 )); then echo "B"
  elif (( f >= 192 && f <= 223 )); then echo "C"
  elif (( f >= 224 && f <= 239 )); then echo "D"
  else echo "E"
  fi
}

# Build subnet mask from CIDR prefix length
cidr_to_mask() {
  local cidr="$1"
  local mask=()
  for octet in 0 1 2 3; do
    local bits=$(( cidr - octet * 8 ))
    if   (( bits >= 8 )); then mask+=(255)
    elif (( bits <= 0 )); then mask+=(0)
    else mask+=$(( 256 - (1 << (8 - bits)) ))
    fi
  done
  echo "${mask[0]}.${mask[1]}.${mask[2]}.${mask[3]}"
}

ip_info() {
  local ip="$1"
  local cidr="$2"
  IFS='.' read -r -a o <<< "$ip"
  local class; class=$(ip_class "${o[0]}")

  # Build mask octets from CIDR
  local m=()
  for octet in 0 1 2 3; do
    local bits=$(( cidr - octet * 8 ))
    if   (( bits >= 8 )); then m+=(255)
    elif (( bits <= 0 )); then m+=(0)
    else m+=( $(( 256 - (1 << (8 - bits)) )) )
    fi
  done
  local mask="${m[0]}.${m[1]}.${m[2]}.${m[3]}"

  # Network
  local n0=$(( o[0] & m[0] ))
  local n1=$(( o[1] & m[1] ))
  local n2=$(( o[2] & m[2] ))
  local n3=$(( o[3] & m[3] ))
  local network="${n0}.${n1}.${n2}.${n3}"

  # Broadcast = network OR (NOT mask) per octet
  local b0=$(( n0 | ((~m[0]) & 255) ))
  local b1=$(( n1 | ((~m[1]) & 255) ))
  local b2=$(( n2 | ((~m[2]) & 255) ))
  local b3=$(( n3 | ((~m[3]) & 255) ))
  local broadcast="${b0}.${b1}.${b2}.${b3}"

  # First usable = network + 1 (increment last octet, carry if needed)
  local f3=$(( n3 + 1 )) f2=$n2 f1=$n1 f0=$n0
  if (( f3 > 255 )); then f3=0; (( f2++ )); fi
  if (( f2 > 255 )); then f2=0; (( f1++ )); fi
  if (( f1 > 255 )); then f1=0; (( f0++ )); fi
  local first_ip="${f0}.${f1}.${f2}.${f3}"

  # Last usable = broadcast - 1
  local l3=$(( b3 - 1 )) l2=$b2 l1=$b1 l0=$b0
  if (( l3 < 0 )); then l3=255; (( l2-- )); fi
  if (( l2 < 0 )); then l2=255; (( l1-- )); fi
  if (( l1 < 0 )); then l1=255; (( l0-- )); fi
  local last_ip="${l0}.${l1}.${l2}.${l3}"

  # Available hosts = 2^(32-cidr) - 2
  local host_bits=$(( 32 - cidr ))
  local avail=$(( (1 << host_bits) - 2 ))
  if (( avail < 0 )); then avail=0; fi

  # Subnets based on class default prefix vs given CIDR
  local class_cidr
  case "$class" in
    A) class_cidr=8  ;;
    B) class_cidr=16 ;;
    C) class_cidr=24 ;;
    *)  class_cidr=$cidr ;;
  esac
  local subnet_bits=$(( cidr - class_cidr ))
  local subnets
  if (( subnet_bits > 0 )); then
    subnets=$(( 1 << subnet_bits ))
  else
    subnets=1
  fi

  local class_label="$class"
  if [[ "$class" == "D" ]]; then class_label="D (Multicast)"; fi
  if [[ "$class" == "E" ]]; then class_label="E (Reserved)"; fi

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

main() {
  if [[ $# -eq 0 ]]; then show_help; exit 0; fi

  case "$1" in
    -b)
      [[ -z "$2" ]] && echo -e "\n  ${RED}Error:${RESET} -b requires a binary value\n" && exit 1
      validate_binary "$2"
      echo ""; explain "$2"; echo ""
      ;;
    -d)
      [[ -z "$2" ]] && echo -e "\n  ${RED}Error:${RESET} -d requires a number\n" && exit 1
      validate_decimal "$2"
      echo ""; explain "$(decimal_to_binary "$2")"; echo ""
      ;;
    -ip)
      [[ -z "$2" ]] && echo -e "\n  ${RED}Error:${RESET} -ip requires an IP/CIDR\n" && exit 1
      validate_ip_cidr "$2"
      local ip="${2%/*}"
      local cidr; [[ "$2" == */* ]] && cidr="${2#*/}" || cidr=24
      IFS='.' read -r -a octets <<< "$ip"
      echo ""
      for octet in "${octets[@]}"; do
        explain "$(decimal_to_binary "$octet")"
      done
      echo ""
      ip_info "$ip" "$cidr"
      ;;
    *)
      echo -e "\n  ${RED}Error:${RESET} unknown flag '$1'"
      show_help; exit 1
      ;;
  esac
}

main "$@"
