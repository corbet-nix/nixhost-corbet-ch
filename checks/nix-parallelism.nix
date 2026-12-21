# SPDX-License-Identifier: MIT OR Apache-2.0
# checks/nix-parallelism.nix
#
# `lib/nix-parallelism.nix` proven in both directions: boundary thread counts produce the exact
# expected settings and token budgets, and non-positive or non-integer inputs fail evaluation via
# the input assertion.
{ lib, nixParallelism }:

let
  check = name: ok: detail: { inherit name ok detail; };

  expectEq =
    name: threads: expected:
    let
      actual = nixParallelism { inherit threads; };
    in
    check name (actual == expected)
      "nixParallelism { threads = ${toString threads}; } returned ${builtins.toJSON actual}, expected ${builtins.toJSON expected}";

  expectFails =
    name: threads:
    let
      res = builtins.tryEval (builtins.deepSeq (nixParallelism { inherit threads; }) true);
    in
    check name (!res.success)
      "nixParallelism { threads = ${builtins.toJSON threads}; } unexpectedly succeeded with no assertion failure";

  results = [
    # ── POSITIVE BOUNDARY VALUES ───────────────────────────────────────────────────────────────
    (expectEq "nix-parallelism/threads-1" 1 {
      cores = 0;
      max-jobs = 1;
      eval-cores = 1;
      bigEvalHeap = "16G";
      buildTokens = 1;
      buildTokensBackground = 1;
    })

    (expectEq "nix-parallelism/threads-3" 3 {
      cores = 0;
      max-jobs = 1;
      eval-cores = 1;
      bigEvalHeap = "16G";
      buildTokens = 1;
      buildTokensBackground = 1;
    })

    (expectEq "nix-parallelism/threads-4" 4 {
      cores = 0;
      max-jobs = 1;
      eval-cores = 1;
      bigEvalHeap = "16G";
      buildTokens = 2;
      buildTokensBackground = 1;
    })

    (expectEq "nix-parallelism/threads-7" 7 {
      cores = 0;
      max-jobs = 1;
      eval-cores = 1;
      bigEvalHeap = "16G";
      buildTokens = 5;
      buildTokensBackground = 1;
    })

    (expectEq "nix-parallelism/threads-8" 8 {
      cores = 0;
      max-jobs = 1;
      eval-cores = 1;
      bigEvalHeap = "16G";
      buildTokens = 6;
      buildTokensBackground = 2;
    })

    (expectEq "nix-parallelism/threads-32" 32 {
      cores = 0;
      max-jobs = 4;
      eval-cores = 1;
      bigEvalHeap = "16G";
      buildTokens = 30;
      buildTokensBackground = 8;
    })

    # ── NEGATIVE ASSERTION REFUSALS ────────────────────────────────────────────────────────────
    (expectFails "nix-parallelism/rejects-zero" 0)
    (expectFails "nix-parallelism/rejects-negative" (-4))
    (expectFails "nix-parallelism/rejects-string" "8")
  ];
in
results
