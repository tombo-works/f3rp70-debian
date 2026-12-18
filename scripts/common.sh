#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Tombo Works
# SPDX-License-Identifier: Apache-2.0
#
# Shared helpers for f3rp70-debian build scripts:
# - load_versions: single source of truth from config/versions.mk
# - abspath_if_set: normalize relative paths before subshells change directories
# - verify_rt_consistency: guard against mixing RT/non-RT artifacts

load_versions() {
	local mkfile="$1"
	local line key raw val expanded ref
	if [ ! -f "$mkfile" ]; then
		echo "[common] ERROR: missing versions file: $mkfile" >&2
		return 1
	fi
	while IFS= read -r line || [ -n "$line" ]; do
		case "$line" in
			""|\#*) continue ;;
		esac
		if [[ "$line" =~ ^[[:space:]]*([A-Za-z_][A-Za-z0-9_]*)[[:space:]]*\?=[[:space:]]*(.*)$ ]]; then
			key="${BASH_REMATCH[1]}"
			raw="${BASH_REMATCH[2]}"
			# Trim trailing whitespace
			raw="${raw%"${raw##*[![:space:]]}"}"
			if [ -z "${!key:-}" ]; then
				expanded="$raw"
				while [[ "$expanded" =~ \$\(([A-Za-z_][A-Za-z0-9_]*)\) ]]; do
					ref="${BASH_REMATCH[1]}"
					expanded="${expanded//\$(${ref})/${!ref:-}}"
				done
				printf -v "$key" '%s' "$expanded"
				export "${key?}"
			fi
		fi
	done < "$mkfile"
}

abspath_if_set() {
	local var_name="$1"
	local val="${!var_name:-}"
	local abs=""
	[ -n "$val" ] || return 0
	if [ -d "$val" ]; then
		abs="$(cd "$val" && pwd)"
	elif [ -e "$val" ]; then
		abs="$(cd "$(dirname "$val")" && printf '%s/%s\n' "$(pwd)" "$(basename "$val")")"
	else
		return 0
	fi
	printf -v "$var_name" '%s' "$abs"
	export "${var_name?}"
}

verify_rt_consistency() {
	local artdir="$1"
	local expected_rt="$2"
	local cfg="$artdir/kernel.config"
	local actual_rt="0"
	if [ ! -f "$cfg" ]; then
		echo "[common] ERROR: missing kernel config artifact: $cfg (run 'make kernel' first)" >&2
		return 1
	fi
	if grep -Fxq 'CONFIG_PREEMPT_RT=y' "$cfg"; then
		actual_rt="1"
	fi
	if [ "$expected_rt" != "$actual_rt" ]; then
		echo "[common] ERROR: F3RP70_RT=${expected_rt} does not match built kernel (CONFIG_PREEMPT_RT=${actual_rt} in $cfg)." >&2
		echo "[common] Run 'make kernel F3RP70_RT=${expected_rt}' (or 'make clean && make image F3RP70_RT=${expected_rt}') first." >&2
		return 1
	fi
}
