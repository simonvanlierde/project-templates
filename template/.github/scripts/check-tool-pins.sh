#!/bin/sh
# Fails when a workflow installs uv, pnpm or Node older than the project asks for:
# uv below tool.uv.required-version in a pyproject.toml, pnpm below packageManager in a
# package.json, Node below .node-version. A template update raises those floors and its
# own workflows, but not the workflows you added. Only `version:` and `node-version:` in
# the `with:` of a setup-uv, pnpm/action-setup or setup-node step count, block or
# one-line `{ ... }` form; a matrix value or an expression is not read. A pin with fewer
# parts than the floor (node-version: "24" or "24.x" against 24.11) is a range that can
# reach it, so it passes.
set -eu
# shellcheck disable=SC2016 # the awk program's $ fields are awk's, not the shell's
git ls-files -z -- '*pyproject.toml' '*package.json' .node-version '.github/workflows/*.yml' '.github/workflows/*.yaml' |
  xargs -0 awk '
function clean(v) {
  gsub(/["\047 \t\r]/, "", v)
  sub(/^v/, "", v)
  sub(/(\.[xX*])+$/, "", v)
  return v ~ /^[0-9]+(\.[0-9]+)*$/ ? v : ""
}
# 1 when a is below b, on the parts both have.
function below(a, b,   x, y, n, m, i) {
  n = split(a, x, ".")
  m = split(b, y, ".")
  for (i = 1; i <= n && i <= m; i++) if (x[i] + 0 != y[i] + 0) return x[i] + 0 < y[i] + 0
  return 0
}
function floor(tool, v) {
  if (v != "" && (floor_of[tool] == "" || below(floor_of[tool], v))) {
    floor_of[tool] = v
    from[tool] = FILENAME
  }
}
FILENAME ~ /pyproject\.toml$/ && /^required-version *= *"(>=|==)?[0-9]/ {
  v = $0
  sub(/^[^"]*"(>=|==)?/, "", v)
  sub(/[,"].*/, "", v)
  floor("uv", clean(v))
}
FILENAME ~ /package\.json$/ && /"packageManager": *"pnpm@/ {
  v = $0
  sub(/.*"pnpm@/, "", v)
  sub(/[+"].*/, "", v)
  floor("pnpm", clean(v))
}
FILENAME == ".node-version" && FNR == 1 { floor("node", clean($0)) }
function pin(key, v,   tool) {
  tool = ""
  if (action == "astral-sh/setup-uv" && key == "version") tool = "uv"
  if (action == "pnpm/action-setup" && key == "version") tool = "pnpm"
  if (action == "actions/setup-node" && key == "node-version") tool = "node"
  v = clean(v)
  if (tool != "" && v != "") { n++; pin_tool[n] = tool; pin_v[n] = v; at[n] = FILENAME ":" FNR }
}
FILENAME ~ /^\.github\/workflows\// {
  if (FNR == 1) { step = -1; with = -1; action = "" }
  line = $0
  # A pin kept on purpose, such as a job that tests an older Node, ends its line with this.
  if (line ~ /#[ \t]*check-tool-pins:[ \t]*allow/) next
  sub(/[ \t]+#.*/, "", line)
  if (line !~ /[^ \t\r]/) next
  match(line, /^[ \t]*/)
  indent = RLENGTH
  # A line at or left of the "- " of a step ends that step, and one at or left of `with:` ends that block.
  if (indent <= with) with = -1
  if (indent <= step) { step = -1; with = -1; action = "" }
  if (step < 0 && line ~ /^[ \t]*- /) step = indent
  if (step < 0) next
  if (match(line, /uses:[ \t]*/)) {
    action = substr(line, RSTART + RLENGTH)
    gsub(/["\047]/, "", action)
    sub(/@.*/, "", action)
  }
  if (with >= 0) {
    key = line
    sub(/^[ \t]*/, "", key)
    v = key
    sub(/:.*/, "", key)
    sub(/^[^:]*:/, "", v)
    pin(key, v)
  } else if (line ~ /^[ \t]*(- )?with:/) {
    with = indent
    if (line ~ /\{/) {
      flow = line
      sub(/^[^{]*\{/, "", flow)
      sub(/\}.*/, "", flow)
      m = split(flow, pairs, ",")
      for (i = 1; i <= m; i++) {
        key = pairs[i]
        gsub(/^[ \t]+/, "", key)
        v = key
        sub(/:.*/, "", key)
        sub(/^[^:]*:/, "", v)
        pin(key, v)
      }
    }
  }
}
BEGIN {
  # git ls-files lists a tracked file you deleted but have not committed yet.
  for (i = 1; i < ARGC; i++) if ((getline _ < ARGV[i]) < 0) ARGV[i] = ""; else close(ARGV[i])
}
END {
  for (i = 1; i <= n; i++) {
    t = pin_tool[i]
    if (floor_of[t] != "" && below(pin_v[i], floor_of[t])) {
      printf "%s: pins %s %s, below the %s that %s asks for. Raise it to %s or newer, lower the floor in %s, or end the line with # check-tool-pins: allow to keep an older pin on purpose.\n", at[i], t, pin_v[i], floor_of[t], from[t], floor_of[t], from[t]
      bad = 1
    }
  }
  exit bad
}' /dev/null
