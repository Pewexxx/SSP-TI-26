#!/usr/bin/env bash
# Generator automatycznych zapytan DNS (wget) dla hosta klienckiego h1 w Mininecie.
# - Wykorzystuje wget do generowania ruchu HTTP/DNS do serwera dnsmasq (h3).
# - Strony z listy powtarzaja sie zarowno w ramach cyklu, jak i w kolejnych iteracjach.
# - Czysci cache dnsmasq (SIGHUP) w trakcie dzialania, aby prawie kazde zapytanie
#   trafialo do serwerow upstream (8.8.8.8 / 1.1.1.1), a nie z cache.
# - Przygotowany pod obsluge whitelisty i blacklisty (na razie bez blokowania).

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WHITELIST_FILE="${WHITELIST_FILE:-$SCRIPT_DIR/whitelist.txt}"
BLACKLIST_FILE="${BLACKLIST_FILE:-$SCRIPT_DIR/blacklist.txt}"
DNSMASQ_PID_FILE="${DNSMASQ_PID_FILE:-/tmp/dnsmasq-h3.pid}"

INTERVAL="${INTERVAL:-3}"
# Co ktorym zapytaniem pominac czyszczenie cache (np. 5 = 4/5 zapytan czysci cache i idzie do upstreamu).
# Ustaw 0, aby czyscic cache przed KAZDYM zapytaniem.
SKIP_CACHE_CLEAR_EVERY="${SKIP_CACHE_CLEAR_EVERY:-5}"

# Przygotowanie pod przyszle blokowanie (0 = wylaczone, 1 = wlaczone w przyszlosci)
BLOCKING_ENABLED="${BLOCKING_ENABLED:-0}"

RUNNING=1
trap 'echo "[$(date "+%H:%M:%S")] Zatrzymywanie generatora DNS..."; RUNNING=0' INT TERM

load_list() {
    local file="$1"
    local -n out_arr="$2"
    out_arr=()
    if [ -f "$file" ]; then
        while IFS= read -r line || [ -n "$line" ]; do
            # Usun komentarze i biale znaki
            line="${line%%#*}"
            line="$(echo "$line" | tr -d '[:space:]')"
            if [ -n "$line" ]; then
                out_arr+=("$line")
            fi
        done < "$file"
    fi
}

is_in_list() {
    local target="$1"
    shift
    local item
    for item in "$@"; do
        if [ "$item" = "$target" ]; then
            return 0
        fi
    done
    return 1
}

clear_dns_cache() {
    if [ -f "$DNSMASQ_PID_FILE" ]; then
        local pid
        pid="$(cat "$DNSMASQ_PID_FILE" 2>/dev/null || true)"
        if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
            kill -HUP "$pid" 2>/dev/null && return 0
        fi
    fi
    return 1
}

check_policy() {
    local domain="$1"
    if [ "${#WHITELIST[@]}" -gt 0 ] && is_in_list "$domain" "${WHITELIST[@]}"; then
        echo "WHITELIST"
        return 0
    fi
    if [ "${#BLACKLIST[@]}" -gt 0 ] && is_in_list "$domain" "${BLACKLIST[@]}"; then
        if [ "$BLOCKING_ENABLED" -eq 1 ]; then
            echo "BLACKLIST_BLOCK"
            return 1
        else
            echo "BLACKLIST_MONITOR"
            return 0
        fi
    fi
    echo "UNLISTED"
    return 0
}

WHITELIST=()
BLACKLIST=()
load_list "$WHITELIST_FILE" WHITELIST
load_list "$BLACKLIST_FILE" BLACKLIST

# Budujemy liste domen do odpytywania (z powtorzeniami wybranych stron w cyklu)
DOMAINS=()
for d in "${WHITELIST[@]}"; do
    DOMAINS+=("$d")
done
for d in "${BLACKLIST[@]}"; do
    DOMAINS+=("$d")
done

# Dodatkowe powtorzenia w cyklu, aby czesc domen pojawiala sie czesciej
if [ "${#WHITELIST[@]}" -gt 0 ]; then
    DOMAINS+=("${WHITELIST[0]}")
fi
if [ "${#BLACKLIST[@]}" -gt 0 ]; then
    DOMAINS+=("${BLACKLIST[0]}")
fi

if [ "${#DOMAINS[@]}" -eq 0 ]; then
    DOMAINS=("example.com" "example.org" "example.com" "iana.org" "example.net")
fi

echo "[$(date "+%H:%M:%S")] Start generatora DNS (wget)"
echo "[$(date "+%H:%M:%S")] Whitelist (${#WHITELIST[@]}): ${WHITELIST[*]:-brak}"
echo "[$(date "+%H:%M:%S")] Blacklist (${#BLACKLIST[@]}): ${BLACKLIST[*]:-brak}"
echo "[$(date "+%H:%M:%S")] Tryb blokowania: $([ "$BLOCKING_ENABLED" -eq 1 ] && echo 'WLACZONY' || echo 'WYLACZONY (tylko monitorowanie)')"
echo "[$(date "+%H:%M:%S")] Liczba domen w cyklu (z powtorzeniami): ${#DOMAINS[@]}, interwal: ${INTERVAL}s"

query_num=0
cycle=0

while [ "$RUNNING" -eq 1 ]; do
    cycle=$((cycle + 1))
    echo "[$(date "+%H:%M:%S")] --- Cykl #$cycle ---"

    for domain in "${DOMAINS[@]}"; do
        [ "$RUNNING" -eq 0 ] && break
        query_num=$((query_num + 1))

        policy_tag="$(check_policy "$domain")"
        policy_rc=$?

        if [ "$policy_rc" -ne 0 ]; then
            echo "[$(date "+%H:%M:%S")] [#$query_num] [$policy_tag] Zablokowano zapytanie do: $domain"
            sleep "$INTERVAL"
            continue
        fi

        cache_status="cache_kept"
        if [ "$SKIP_CACHE_CLEAR_EVERY" -eq 0 ] || [ $((query_num % SKIP_CACHE_CLEAR_EVERY)) -ne 0 ]; then
            if clear_dns_cache; then
                cache_status="cache_cleared"
            else
                cache_status="cache_clear_skipped_no_pid"
            fi
        fi

        if wget -q -O /dev/null --timeout=5 --tries=1 "http://$domain"; then
            wget_status="OK"
        else
            wget_status="ERR($?)"
        fi

        echo "[$(date "+%H:%M:%S")] [#$query_num] [$policy_tag] [$cache_status] wget http://$domain -> $wget_status"
        sleep "$INTERVAL"
    done
done

echo "[$(date "+%H:%M:%S")] Generator DNS zakonczony."
