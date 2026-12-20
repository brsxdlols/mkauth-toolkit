#!/usr/bin/env bash
# VPSCLOUD - MK AUTH CLOUD - instalador fixo
# Versao publicada: v3.0.2
set -Eeuo pipefail
umask 077
URL="https://raw.githubusercontent.com/brsxdlols/mkauth-toolkit/main/installers/vpscloud-mk-auth-cloud-v3.0.2.sh"
TMP="$(mktemp)"
trap 'rm -f "$TMP"' EXIT
command -v curl >/dev/null 2>&1 || { echo "[ERRO] curl nao encontrado"; exit 1; }
curl --proto '=https' --tlsv1.2 -fsSL --connect-timeout 10 --max-time 90 "$URL" -o "$TMP"
bash -n "$TMP"
bash "$TMP"
