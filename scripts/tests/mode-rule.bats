#!/usr/bin/env bats

# The headless-mode detection rule is one rule in three plugins: their
# bin/lib/mode.sh files may differ only in the plugin name and the override
# variable name.

normalise() {
  sed -e 's/no-zombies mode/PLUGIN mode/; s/honest-estimates mode/PLUGIN mode/; s/no-homework mode/PLUGIN mode/' \
      -e 's/NZ_MODE/X_MODE/g; s/EST_MODE/X_MODE/g; s/HW_MODE/X_MODE/g' \
      -e 's/nz_mode/x_mode/g; s/est_mode/x_mode/g; s/hw_mode/x_mode/g' "$1"
}

@test "one detection rule in every plugin" {
  local root="$BATS_TEST_DIRNAME/../../plugins"
  local ref p
  ref="$(normalise "$root/no-zombies/bin/lib/mode.sh")"
  [ -n "$ref" ]
  for p in honest-estimates no-homework; do
    [ -f "$root/$p/bin/lib/mode.sh" ]
    [ "$(normalise "$root/$p/bin/lib/mode.sh")" = "$ref" ]
  done
}
