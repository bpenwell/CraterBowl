# Engine errors in a Godot log (#280). Source it.
# A run can exit 0 and pass every assertion while the engine logs an error: #250's freed lambda
# capture got into a visual case that way. So the runners fail on any `ERROR:` line, the matcher
# test.sh and smoke's boot already use. It covers `SCRIPT ERROR:`, `USER ERROR:` (push_error) and
# the dummy renderer's `Parameter "m" is null` (#92) too.

# engine_errors LOG [ALLOW]: print each `ERROR:` line in LOG with the `at:` line under it (the
# first 10) and succeed if there was one. Lines matching the extended regex ALLOW don't count;
# allow only errors that have an open issue (visual_test.sh). ALLOW defaults to $ENGINE_ALLOW, which
# export_boot.sh sets for net_test.sh and mm_test.sh on the release template (#949).
engine_errors() {
  awk -v allow="${2:-${ENGINE_ALLOW:-}}" '
    /ERROR:/ && !(allow != "" && $0 ~ allow) { n++; show = n <= 10; if (show) print; next }
    show && /^[[:space:]]*at: / { print }
    { show = 0 }
    END { if (n > 10) print "... " n - 10 " more ERROR: lines"; exit n == 0 }' "$1"
}
