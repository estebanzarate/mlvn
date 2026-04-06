#!/usr/bin/env bash

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
BOLD='\033[1m'
DIM='\033[2m'
RESET='\033[0m'

show_help() {
  echo -e "
${BOLD}${RED}┌────────┐
│  mlvn  │
└────────┘${RESET}

${BOLD}USAGE${RESET}
  mlvn <8-bit binary>
  mlvn -d <0-255>
  mlvn -ip <ip address>

${BOLD}EXAMPLES${RESET}
  mlvn 10000001
  mlvn -d 129
  mlvn -ip 192.168.0.1
"
}

validate_binary() {
  local input="$1"
  if [[ ! "$input" =~ ^[01]{8}$ ]]; then
    echo -e "\n  ${RED}Error:${RESET} input must be exactly 8 bits (0s and 1s only)"
    echo -e "  ${DIM}Example: mlvn 10110010${RESET}\n"
    exit 1
  fi
}

validate_decimal() {
  local input="$1"
  if [[ ! "$input" =~ ^[0-9]+$ ]] || (( input < 0 || input > 255 )); then
    echo -e "\n  ${RED}Error:${RESET} -d requires a number between 0 and 255"
    echo -e "  ${DIM}Example: mlvn -d 192${RESET}\n"
    exit 1
  fi
}

validate_ip() {
  local ip="$1"
  local octet
  if [[ ! "$ip" =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$ ]]; then
    echo -e "\n  ${RED}Error:${RESET} invalid IP address format"
    echo -e "  ${DIM}Example: mlvn -ip 192.168.0.1${RESET}\n"
    exit 1
  fi
  IFS='.' read -r -a octets <<< "$ip"
  for octet in "${octets[@]}"; do
    if (( octet < 0 || octet > 255 )); then
      echo -e "\n  ${RED}Error:${RESET} each octet must be between 0 and 255"
      echo -e "  ${DIM}Example: mlvn -ip 192.168.0.1${RESET}\n"
      exit 1
    fi
  done
}

decimal_to_binary() {
  local num="$1"
  local bin=""
  for (( i=7; i>=0; i-- )); do
    bin+=$(( (num >> i) & 1 ))
  done
  echo "$bin"
}

explain() {
  local input="$1"   # binary string
  local label="$2"   # what to show as Input

  local weights=(128 64 32 16 8 4 2 1)
  local bits=()
  local total=0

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
    w_row+=$(printf "${BOLD}${RED}%5s ${RESET}" "$w")
    w_row+="│"
  done

  local b_row="  │ Bit    │"
  for (( i=0; i<8; i++ )); do
    if [[ "${bits[$i]}" == "1" ]]; then
      b_row+=$(printf "${GREEN}${BOLD}%5s ${RESET}" "${bits[$i]}")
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
  local t_visible="${total}"
  local tpad=$(( (inner - ${#t_visible}) / 2 ))
  local rpad=$(( inner - tpad - ${#t_visible} ))
  local tot_row="  │"
  for (( j=0; j<tpad; j++ )); do tot_row+=" "; done
  tot_row+="${GREEN}${BOLD}${total}${RESET}"
  for (( j=0; j<rpad; j++ )); do tot_row+=" "; done
  tot_row+="│"

  echo ""
  echo -e "  ${BOLD}Input${RESET}    ${BOLD}${label}${RESET}"
  echo ""
  echo -e "$top"
  echo -e "$w_row"
  echo -e "$mid"
  echo -e "$b_row"
  echo -e "$mid"
  echo -e "$v_row"
  echo -e "$bot"
  echo -e "$tot_row"
  echo -e "$end"
  echo ""
}

main() {
  if [[ $# -eq 0 ]]; then
    show_help
    exit 0
  fi

  case "$1" in
    -d)
      [[ -z "$2" ]] && echo -e "\n  ${RED}Error:${RESET} -d requires a number\n" && exit 1
      validate_decimal "$2"
      local binary
      binary=$(decimal_to_binary "$2")
      explain "$binary" "$2"
      ;;
    -ip)
      [[ -z "$2" ]] && echo -e "\n  ${RED}Error:${RESET} -ip requires an IP address\n" && exit 1
      validate_ip "$2"
      IFS='.' read -r -a octets <<< "$2"
      local bin_parts=()
      for octet in "${octets[@]}"; do
        local bin
        bin=$(decimal_to_binary "$octet")
        bin_parts+=("$bin")
        explain "$bin" "$octet"
      done
      # Show full IP in binary
      local bin_ip="${bin_parts[0]}.${bin_parts[1]}.${bin_parts[2]}.${bin_parts[3]}"
      echo -e "  ${BOLD}Binary IP${RESET}   ${GREEN}${BOLD}${bin_ip}${RESET}"
      echo ""
      ;;
    *)
      validate_binary "$1"
      explain "$1" "$1"
      ;;
  esac
}

main "$@"
