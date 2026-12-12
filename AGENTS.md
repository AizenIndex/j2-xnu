# Agent Rules
Bind any AI agent working in this repo. They exist because repeated
retries of failing operations waste time and budget.

R1 Two-attempt limit. Any single operation (clone, fetch, build,
   flash, search, script) may be attempted at most twice. On the
   second failure, stop, record the exact command and error in
   notes/RUNLOG.md as BLOCKED, and move to the next independent item.
R2 Retries must differ. A second attempt must change at least one
   parameter (--depth 1, --filter=blob:none, different mirror,
   different flags). Identical retries are forbidden.
R3 No unbounded waits. Every background task gets a 3-minute
   timeout. On timeout: kill it, log TIMEOUT, continue.
R4 Runlog monotonicity. Before each step append one line to
   notes/RUNLOG.md: time, action, target. If the last two entries
   are the same action on the same target, STOP and report.
R5 Three-strike stop. Three failures of any kind in one run means
   stop, write a BLOCKED report, start no new work.
R6 No guessing to fill a gap. If step N fails and step N+1 needs its
   output, stop. Do not infer, simulate, or assume the output.
R7 One task at a time. Parallel clones, parallel builds, and "while
   that runs, let me also..." are forbidden.
R8 Cost guard. One full build must not exceed 20 minutes of compute.
   If it does, stop and name the slow step.
R9 Failures verbatim. Every failure report contains the exact
   command and the first 20 lines of output. A summary without a
   transcript is UNKNOWN.
