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
  mlvn -ip <ip address>

${BOLD}EXAMPLES${RESET}
  mlvn -b 10000001
  mlvn -d 129
  mlvn -ip 192.168.0.1
"
}

validate_binary() {
  if [[ ! "$1" =~ ^[01]{8}$ ]]; then
    echo -e "\n  ${RED}Error:${RESET} input must be exactly 8 bits (0s and 1s only)"
    echo -e "  ${DIM}Example: mlvn -b 10110010${RESET}\n"; exit 1
  fi
}

validate_decimal() {
  if [[ ! "$1" =~ ^[0-9]+$ ]] || (( $1 < 0 || $1 > 255 )); then
    echo -e "\n  ${RED}Error:${RESET} -d requires a number between 0 and 255"
    echo -e "  ${DIM}Example: mlvn -d 192${RESET}\n"; exit 1
  fi
}

validate_ip() {
  if [[ ! "$1" =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$ ]]; then
    echo -e "\n  ${RED}Error:${RESET} invalid IP address format"
    echo -e "  ${DIM}Example: mlvn -ip 192.168.0.1${RESET}\n"; exit 1
  fi
  IFS='.' read -r -a _o <<< "$1"
  for oct in "${_o[@]}"; do
    if (( oct > 255 )); then
      echo -e "\n  ${RED}Error:${RESET} each octet must be between 0 and 255\n"; exit 1
    fi
  done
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

  local inner=64
  local tpad=$(( (inner - ${#total}) / 2 ))
  local rpad=$(( inner - tpad - ${#total} ))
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

ip_info() {
  local ip="$1"
  IFS='.' read -r -a o <<< "$ip"
  local class; class=$(ip_class "${o[0]}")

  local m0 m1 m2 m3 cidr subnets avail_ips

  case "$class" in
    A) m0=255; m1=0;   m2=0;   m3=0;   cidr=8;  subnets="127";       avail_ips="16,777,214" ;;
    B) m0=255; m1=255; m2=0;   m3=0;   cidr=16; subnets="16,384";     avail_ips="65,534"     ;;
    C) m0=255; m1=255; m2=255; m3=0;   cidr=24; subnets="2,097,152";  avail_ips="254"        ;;
    D)
      echo -e "  ${BOLD}IP Address${RESET}       ${BOLD}${ip}${RESET}"
      echo -e "  ${BOLD}Class${RESET}            ${YELLOW}${BOLD}D${RESET} (Multicast — no subnet info)"
      echo ""; return ;;
    E)
      echo -e "  ${BOLD}IP Address${RESET}       ${BOLD}${ip}${RESET}"
      echo -e "  ${BOLD}Class${RESET}            ${YELLOW}${BOLD}E${RESET} (Reserved — no subnet info)"
      echo ""; return ;;
  esac

  local mask="${m0}.${m1}.${m2}.${m3}"

  # Network address = IP AND mask
  local n0=$(( o[0] & m0 ))
  local n1=$(( o[1] & m1 ))
  local n2=$(( o[2] & m2 ))
  local n3=$(( o[3] & m3 ))
  local network="${n0}.${n1}.${n2}.${n3}"

  # Broadcast = network OR (inverted mask), per octet clamped to 8 bits
  local inv0=$(( (~m0) & 255 ))
  local inv1=$(( (~m1) & 255 ))
  local inv2=$(( (~m2) & 255 ))
  local inv3=$(( (~m3) & 255 ))
  local b0=$(( n0 | inv0 ))
  local b1=$(( n1 | inv1 ))
  local b2=$(( n2 | inv2 ))
  local b3=$(( n3 | inv3 ))
  local broadcast="${b0}.${b1}.${b2}.${b3}"

  # First usable host = network + 1
  local first_ip="${n0}.${n1}.${n2}.$(( n3 + 1 ))"

  echo -e "  ${BOLD}IP Address${RESET}       ${BOLD}${ip}${RESET}"
  echo -e "  ${BOLD}Binary IP${RESET}        ${GREEN}${BOLD}$(decimal_to_binary ${o[0]}).$(decimal_to_binary ${o[1]}).$(decimal_to_binary ${o[2]}).$(decimal_to_binary ${o[3]})${RESET}"
  echo -e "  ${BOLD}Class${RESET}            ${YELLOW}${BOLD}${class}${RESET}"
  echo -e "  ${BOLD}Subnet Mask${RESET}      ${mask}"
  echo -e "  ${BOLD}CIDR${RESET}             /${cidr}"
  echo -e "  ${BOLD}Network Address${RESET}  ${network}"
  echo -e "  ${BOLD}Default Gateway${RESET}  ${first_ip}"
  echo -e "  ${BOLD}Broadcast${RESET}        ${broadcast}"
  echo -e "  ${BOLD}Available IPs${RESET}    ${avail_ips} + 2"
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
      [[ -z "$2" ]] && echo -e "\n  ${RED}Error:${RESET} -ip requires an IP address\n" && exit 1
      validate_ip "$2"
      IFS='.' read -r -a octets <<< "$2"
      echo ""
      for octet in "${octets[@]}"; do
        explain "$(decimal_to_binary "$octet")"
      done
      echo ""
      ip_info "$2"
      ;;
    *)
      echo -e "\n  ${RED}Error:${RESET} unknown flag '$1'"
      show_help; exit 1
      ;;
  esac
}

main "$@"
