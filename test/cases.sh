#!/bin/sh
# Every case is run against a real daukle, because this plugin's output is a
# real compiler's, and a stub of daukle.exec would be testing the stub.
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
work="$root/test/.work"

daukle=${DAUKLE:-}
if [ -z "$daukle" ]; then
  for candidate in \
    "$root/.daukle/build/daukle" \
    "$root/.daukle/build/daukle.exe" \
    "$root/.daukle/build/Release/daukle.exe" \
    "$root/.daukle/build/Debug/daukle.exe"
  do
    [ -x "$candidate" ] && daukle=$candidate && break
  done
fi
if [ -z "$daukle" ] || [ ! -x "$daukle" ]; then
  echo "no daukle binary: set DAUKLE, or check out daukle/daukle into .daukle and build it" >&2
  exit 1
fi

passed=0
failed=0
skipped=0

fail() {
  echo "FAIL $1: $2" >&2
  failed=$((failed + 1))
}

# The asset publish.yml releases, made by its own command, so that every case
# runs on what a consumer downloads and a file left out of it fails them.
package_plugin() {
  command=$(sed -n "s/^ *post_build: '\(.*\)'$/\1/p" "$root/.github/workflows/publish.yml")
  (cd "$root" && eval "$(echo "$command" | sed 's#dist#test/.work/dist#g')")
  mkdir -p "$work/plugin"
  tar -xf "$work/dist/plugin.lua" -C "$work/plugin"
}

# Core's example harness stages plugin.lua and lib/, the asset is a tar of its
# own, and a source checkout holds what is committed. One list for all three.
check_package() {
  (cd "$work/plugin" && find . -type f | sort) >"$work/published.txt"
  (cd "$root" && find ./plugin.lua ./lib -type f | sort) >"$work/staged.txt"
  if ! diff "$work/published.txt" "$work/staged.txt" >&2; then
    fail "package" "the published asset and the files the examples stage differ"
    return
  fi
  if ! git -C "$root" rev-parse --git-dir >/dev/null 2>&1; then
    echo "skip package: no git checkout to compare the committed files with" >&2
    skipped=$((skipped + 1))
    return
  fi
  git -C "$root" archive --worktree-attributes "$(git -C "$root" write-tree)" plugin.lua lib \
    | tar -tf - | sed -n 's#^\(.*[^/]\)$#./\1#p' | sort >"$work/committed.txt"
  if ! diff "$work/published.txt" "$work/committed.txt" >&2; then
    fail "package" "the published asset and the committed files differ"
    return
  fi
  passed=$((passed + 1))
}

stage_plugin() {
  mkdir -p "$1/plugins"
  cp -R "$work/plugin" "$1/plugins/java"
  if [ -d "$1/plugins/jdks-probe" ]; then
    cp -R "$root/tools/jdks/lib/." "$1/plugins/jdks-probe/lib"
  fi
  # A case's shipped/ replaces modules of the plugin, which is how a case has a
  # table with what the real one does not hold. The maintenance tasks run on a
  # project laid out as this repository, so such a case gets those files too.
  if [ -d "$1/shipped" ]; then
    cp -R "$1/shipped/." "$1/plugins/java"
  fi
  if [ -d "$1/tools" ]; then
    cp "$root/plugin.lua" "$1/plugin.lua"
    cp -R "$root/lib/." "$1/lib"
    cp -R "$root/tools/." "$1/tools"
    cp -R "$1/repository/." "$1"
  fi
}

# A case's env.txt holds NAME=value lines exported for its task only, which is
# how a case stands in for a developer's shell.
run_task() {
  (
    cd "$2"
    if [ -f "$1/env.txt" ]; then
      while IFS= read -r assignment || [ -n "$assignment" ]; do
        [ -n "$assignment" ] && export "$assignment"
      done < "$1/env.txt"
    fi
    "$daukle" "$3" >stdout.txt 2>stderr.txt
  )
}

run_case() {
  case_dir=$1
  name=$(basename "$case_dir")

  if [ -f "$case_dir/not-on.txt" ] && grep -qxF "$(uname -sm)" "$case_dir/not-on.txt"; then
    echo "skip $name: no such JDK is published for $(uname -sm)" >&2
    skipped=$((skipped + 1))
    return
  fi

  # daukle.lua too, because a Lua manifest is the one shape that makes
  # daukle.manifest name a file daukle.parse refuses, and the entry tasks are
  # registered from a chunk that reads it.
  for manifest in "$case_dir"/daukle*.toml "$case_dir"/daukle.lua; do
    [ -f "$manifest" ] || continue
    manifest_name=$(basename "$manifest")
    sandbox="$work/$name-$manifest_name"
    rm -rf "$sandbox"
    mkdir -p "$(dirname "$sandbox")"
    cp -R "$case_dir" "$sandbox"
    rm -rf "$sandbox/expected" "$sandbox/expect-error.txt" \
           "$sandbox/task.txt" "$sandbox/produces.txt" "$sandbox/contains.txt" \
           "$sandbox/expect-task-error.txt" "$sandbox/expect-output.txt" \
           "$sandbox/expect-tasks.txt" "$sandbox/expect-no-tasks.txt" \
           "$sandbox/env.txt" "$sandbox/not-on.txt"
    stage_plugin "$sandbox"

    if [ -f "$case_dir/expect-error.txt" ]; then
      if (cd "$sandbox" && "$daukle" sync "$manifest_name" >stdout.txt 2>stderr.txt); then
        fail "$name/$manifest_name" "expected a failure, got success"
        continue
      fi
      clause=$(cat "$case_dir/expect-error.txt")
      if [ -z "$clause" ]; then
        fail "$name/$manifest_name" "the expected-clause file is empty, so this case asserts nothing"
        continue
      fi
      if ! grep -qF "$clause" "$sandbox/stderr.txt" "$sandbox/stdout.txt"; then
        fail "$name/$manifest_name" "message does not carry: $clause"
        continue
      fi
      passed=$((passed + 1))
      continue
    fi

    # Ungated on purpose, and that is the point of it: an entry's task is
    # registered when the chunk loads, long before anything is provisioned, so
    # gating this behind a 190 MB JDK would leave the registration proved only
    # where the whole toolchain already works.
    if [ -f "$case_dir/expect-tasks.txt" ]; then
      if ! (cd "$sandbox" && "$daukle" tasks >tasks.txt 2>tasks-stderr.txt); then
        cat "$sandbox/tasks-stderr.txt" >&2
        fail "$name/$manifest_name" "daukle tasks failed"
        continue
      fi
      missing=
      while IFS= read -r wanted; do
        [ -n "$wanted" ] || continue
        grep -qF "$wanted" "$sandbox/tasks.txt" || missing="$missing $wanted"
      done < "$case_dir/expect-tasks.txt"
      if [ -n "$missing" ]; then
        cat "$sandbox/tasks.txt" >&2
        fail "$name/$manifest_name" "daukle tasks does not name:$missing"
        continue
      fi
      # A presence-only assertion cannot catch a task that must NOT be there,
      # which is the whole claim a Lua manifest makes.
      if [ -f "$case_dir/expect-no-tasks.txt" ]; then
        present=
        while IFS= read -r unwanted; do
          [ -n "$unwanted" ] || continue
          grep -qF "$unwanted" "$sandbox/tasks.txt" && present="$present $unwanted"
        done < "$case_dir/expect-no-tasks.txt"
        if [ -n "$present" ]; then
          cat "$sandbox/tasks.txt" >&2
          fail "$name/$manifest_name" "daukle tasks names what it must not:$present"
          continue
        fi
      fi
      passed=$((passed + 1))
      continue
    fi

    if [ -f "$case_dir/task.txt" ]; then
      if [ "$manifest_name" != "daukle.toml" ]; then
        fail "$name/$manifest_name" "a task case's manifest must be daukle.toml"
        continue
      fi
      # A task provisions a real JDK, which is a large download, so a bare
      # local run on a developer's machine does not pay for it unasked. CI sets
      # DAUKLE_JAVA_E2E on every runner, because the per-platform JDK archives
      # are exercised by nothing else.
      if [ "$(uname -s)" != "Linux" ] && [ "${DAUKLE_JAVA_E2E:-}" != "1" ]; then
        echo "skip $name/$manifest_name: set DAUKLE_JAVA_E2E=1 to run it here" >&2
        skipped=$((skipped + 1))
        continue
      fi
      task=$(cat "$case_dir/task.txt")
      if [ -f "$case_dir/expect-task-error.txt" ] && [ -f "$case_dir/produces.txt" ]; then
        fail "$name/$manifest_name" "a case carries both expect-task-error.txt and produces.txt; they are mutually exclusive"
        continue
      fi
      if [ -f "$case_dir/expect-task-error.txt" ]; then
        if run_task "$case_dir" "$sandbox" "$task"; then
          fail "$name/$manifest_name" "expected task $task to fail, got success"
          continue
        fi
        clause=$(cat "$case_dir/expect-task-error.txt")
        if [ -z "$clause" ]; then
          fail "$name/$manifest_name" "the expected-clause file is empty, so this case asserts nothing"
          continue
        fi
        if ! grep -qF "$clause" "$sandbox/stderr.txt" "$sandbox/stdout.txt"; then
          fail "$name/$manifest_name" "message does not carry: $clause"
          continue
        fi
        passed=$((passed + 1))
        continue
      fi
      if ! run_task "$case_dir" "$sandbox" "$task"; then
        fail "$name/$manifest_name" "task $task failed"
        sed -n '1,40p' "$sandbox/stderr.txt" >&2
        continue
      fi
      # An example asserts on what the task PRINTED, which is what a reader
      # of the example came for. A test case asserts on the files produced.
      if [ -f "$case_dir/expect-output.txt" ]; then
        clause=$(cat "$case_dir/expect-output.txt")
        if [ -z "$clause" ]; then
          fail "$name/$manifest_name" "the expected-clause file is empty, so this case asserts nothing"
          continue
        fi
        if ! grep -qF "$clause" "$sandbox/stdout.txt" "$sandbox/stderr.txt"; then
          fail "$name/$manifest_name" "task $task printed no \"$clause\""
          continue
        fi
        passed=$((passed + 1))
        continue
      fi
      if ! grep -q . "$case_dir/produces.txt"; then
        fail "$name/$manifest_name" "produces.txt lists nothing, so this case asserts nothing"
        continue
      fi
      produced_ok=0
      while IFS= read -r produced || [ -n "$produced" ]; do
        [ -z "$produced" ] && continue
        if [ ! -s "$sandbox/$produced" ]; then
          fail "$name/$manifest_name" "$produced is missing or empty"
          produced_ok=1
        fi
      done < "$case_dir/produces.txt"
      # A zip stores entry NAMES uncompressed in its central directory, so
      # grepping an archive for an entry name is reliable and needs no unzip on
      # the runner. Its entry CONTENTS are deflated and are not greppable, which
      # is why nothing here asserts on a manifest. Measured both ways. D-81.
      if [ -f "$case_dir/contains.txt" ]; then
        if ! grep -q . "$case_dir/contains.txt"; then
          fail "$name/$manifest_name" "contains.txt lists nothing, so it asserts nothing"
          produced_ok=1
        fi
        while IFS= read -r line || [ -n "$line" ]; do
          [ -z "$line" ] && continue
          target=${line%% *}
          literal=${line#* }
          if ! grep -qF "$literal" "$sandbox/$target"; then
            fail "$name/$manifest_name" "$target does not carry \"$literal\""
            produced_ok=1
          fi
        done < "$case_dir/contains.txt"
      fi
      [ "$produced_ok" -eq 0 ] && passed=$((passed + 1))
      continue
    fi

    # Twice, because applying twice must equal applying once for every case,
    # not only for the one a test remembered to say it about.
    if ! (cd "$sandbox" && "$daukle" sync "$manifest_name" >/dev/null 2>&1); then
      fail "$name/$manifest_name" "sync failed"
      continue
    fi
    if ! compare_expected "$case_dir" "$sandbox" "$name/$manifest_name (first)"; then
      continue
    fi
    if ! (cd "$sandbox" && "$daukle" sync "$manifest_name" >/dev/null 2>&1); then
      fail "$name/$manifest_name" "second sync failed"
      continue
    fi
    if ! compare_expected "$case_dir" "$sandbox" "$name/$manifest_name (second)"; then
      continue
    fi
    passed=$((passed + 1))
  done
}

compare_expected() {
  expected_root=$1/expected
  actual_root=$2
  label=$3
  ok=0
  # An empty expected/ would compare nothing and pass, which is the one way a
  # case can look green while asserting nothing at all.
  if [ -z "$(cd "$expected_root" && find . -type f)" ]; then
    fail "$label" "expected/ holds no files, so this case asserts nothing"
    return 1
  fi
  for expected in $(cd "$expected_root" && find . -type f); do
    if ! cmp -s "$expected_root/$expected" "$actual_root/$expected"; then
      fail "$label" "$expected differs"
      diff -u "$expected_root/$expected" "$actual_root/$expected" >&2 || true
      ok=1
    fi
  done
  return $ok
}

rm -rf "$work"
package_plugin
check_package
for case_dir in "$root"/test/cases/*/; do
  [ -d "$case_dir" ] || continue
  run_case "${case_dir%/}"
done

if (cd "$root" && "$daukle" jdks:check >/dev/null); then
  passed=$((passed + 1))
else
  fail "jdks:check" "the list of supported JDKs does not say what the table holds"
fi

echo "$passed passed, $failed failed, $skipped skipped"
[ "$failed" -eq 0 ]
