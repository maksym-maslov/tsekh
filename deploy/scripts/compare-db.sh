#!/usr/bin/env bash
set -euo pipefail
shopt -s inherit_errexit

get_tables_info() {
  table_names="$(psql -d "$1" -Atc "SELECT tablename FROM pg_tables WHERE schemaname = 'public' ORDER BY 1;")"

  for table in $table_names; do
    psql -d "$1" -Atc "SELECT '$table', count(*), md5(string_agg(t::text, E'\n' ORDER BY t::text)) FROM $table t;"
  done
}

tsekh_tables_info="$(get_tables_info "tsekh")"
tsekh_restore_tables_info="$(get_tables_info "tsekh_restore")"

if [[ -z "$tsekh_tables_info" || -z "$tsekh_restore_tables_info" ]]; then
  echo "The empty database was detected" >&2
  exit 1
fi

printf 'tsekh:\n%s\n\ntsekh_restore:\n%s\n\n' "$tsekh_tables_info" "$tsekh_restore_tables_info" >&2

if diff <(echo "$tsekh_tables_info") <(echo "$tsekh_restore_tables_info"); then
  echo "The databases are the same" >&2
else
  echo "The databases are different" >&2
  exit 1
fi
