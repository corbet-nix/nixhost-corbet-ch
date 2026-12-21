# SPDX-License-Identifier: MIT OR Apache-2.0
# lib/nix-parallelism.nix -- `lib.nixParallelism`
#
# Compute Nix build/evaluation parallelism settings and jobserver token budgets from a host's
# hardware thread count.
#
# Fields:
#   cores = 0:
#     Allow each derivation build to use every available thread (NIX_BUILD_CORES = thread count),
#     so a single large build uses the full machine while concurrent builds share CPU through the
#     OS scheduler.
#   max-jobs = if threads >= 8 then threads / 8 else 1:
#     Cap concurrent derivations per Nix client to avoid multiplicative CPU oversubscription when
#     several clients build against the daemon simultaneously.
#   eval-cores = 1:
#     Default to single-threaded evaluation; parallel evaluation does not speed up single-host
#     module evaluation and adds extra threads. Multi-attribute evaluations can override via
#     NIX_CONFIG when beneficial.
#   bigEvalHeap = "16G":
#     Initial Boehm GC heap size (GC_INITIAL_HEAP_SIZE) for large multi-host or full-check
#     evaluations so they avoid repeated garbage collection cycles. This is not a memory limit;
#     the heap still grows if an evaluation needs more memory.
#   buildTokens = if threads >= 4 then threads - 2 else 1:
#     Jobserver token budget for foreground builds outside Nix, leaving two threads free on
#     machines with at least four threads.
#   buildTokensBackground = if threads >= 8 then threads / 4 else 1:
#     Jobserver token budget for background builds outside Nix (a quarter of hardware threads on
#     machines with at least eight threads).
{ threads }:
assert builtins.isInt threads && threads >= 1;
{
  cores = 0;
  max-jobs = if threads >= 8 then threads / 8 else 1;
  eval-cores = 1;
  bigEvalHeap = "16G";
  buildTokens = if threads >= 4 then threads - 2 else 1;
  buildTokensBackground = if threads >= 8 then threads / 4 else 1;
}
