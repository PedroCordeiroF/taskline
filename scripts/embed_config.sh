#!/usr/bin/env bash
# Coloca no Info.plist o endereço e a chave PUBLICÁVEL, se as duas variáveis existirem.
# Uso: embed_config.sh <Info.plist>. Só macOS (plutil). Nunca escreve os valores no log.
set -euo pipefail
plist="$1"
url="${TASKLINE_SUPABASE_URL:-}"
key="${TASKLINE_SUPABASE_PUBLISHABLE_KEY:-}"
if [[ -z "$url" || -z "$key" ]]; then
  echo "Sem configuração padrão: o app pede o endereço e a chave no login."
  exit 0
fi
[[ "$url" == https://* ]] || { echo "TASKLINE_SUPABASE_URL precisa começar com https://" >&2; exit 1; }

refuse() { echo "TASKLINE_SUPABASE_PUBLISHABLE_KEY não é uma chave pública. Nada foi embutido." >&2; exit 1; }
case "$key" in
  sb_publishable_*) ;;
  eyJ*.*.*)
    payload="$(printf '%s' "$key" | cut -d. -f2 | tr '_-' '/+')"
    while (( ${#payload} % 4 )); do payload+="="; done
    decoded="$(printf '%s' "$payload" | base64 --decode)" || refuse
    [[ "$decoded" == *service_role* ]] && refuse
    ;;
  *) refuse ;;
esac

plutil -replace TL_SUPABASE_URL -string "$url" "$plist"
plutil -replace TL_SUPABASE_PUBLISHABLE_KEY -string "$key" "$plist"
echo "Configuração padrão embutida."
