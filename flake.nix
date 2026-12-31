{
  description = "LLM-useful CLI tools and skills";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-parts.url = "github:hercules-ci/flake-parts";
    treefmt-nix.url = "github:numtide/treefmt-nix";
    treefmt-nix.inputs.nixpkgs.follows = "nixpkgs";

    # Google Workspace CLI — upstream flake ships binary + ~100 agent skills
    # (Gmail, Drive, Calendar, Sheets, Docs, Chat, Slides, Forms, Tasks, etc.)
    # Pinned to a release tag so Renovate can track it via github-releases.
    googleworkspace-cli.url = "github:googleworkspace/cli/v0.22.5";
    googleworkspace-cli.inputs.nixpkgs.follows = "nixpkgs";

    # msgvault — local email/chat archive (Gmail, IMAP, WhatsApp, MBOX,
    # Apple Mail) with DuckDB analytics + FTS5 + optional vector search +
    # MCP server. Source only: upstream ships no flake, so ./msgvault builds
    # the tag tree and ships its Claude Code skill as msgvault-query.
    #
    # NOTE: `msgvaultVersion` below must match the tag in this URL. Both are
    # tracked by one Renovate custom-manager entry, and the
    # `msgvault-version-matches` flake check fails the build on drift.
    msgvault.url = "github:kenn-io/msgvault/v0.26.0";
    msgvault.flake = false;

    # Atlassian's official Remote MCP server repo — we don't need the server
    # itself (our atlassian-cli wraps it remotely), but the repo ships 5
    # high-quality workflow skills (triage-issue, spec-to-backlog,
    # capture-tasks-from-meeting-notes, generate-status-report,
    # search-company-knowledge) under skills/. They are bundled INTO the
    # atlassian-cli package output under share/skills/atlassian-cli/workflows/
    # rather than registered as top-level skills — top-level registration
    # adds ~625 idle tokens of always-on context per session for the five
    # description frontmatters; nesting limits the cost to ours alone (~55
    # tokens). The agent loads a workflow body via Read only after deciding
    # the atlassian-cli skill is relevant.
    atlassian-mcp-skills.url = "github:atlassian/atlassian-mcp-server";
    atlassian-mcp-skills.flake = false;

    # pplx-agent-tools — agent toolkit for Perplexity (web-session cookie
    # auth, no API key). The flake ships a single `pplx` console script
    # and a SKILL.md at $out/share/skills/pplx-agent-tools/. We re-export
    # the package + register the skill via nix/registry.nix.
    # Pinned to a tag so Renovate's github-releases regex manager auto-bumps
    # us on every new pplx-agent-tools release.
    pplx-agent-tools.url = "github:ak2k/pplx-agent-tools/v0.11.2";
    pplx-agent-tools.inputs.nixpkgs.follows = "nixpkgs";

    # llm-agents.nix — source of the officecli package (iOfficeAI/OfficeCLI,
    # a .NET CLI for .docx/.xlsx/.pptx). Deliberately NO nixpkgs.follows:
    # llm-agents builds against its own locked nixpkgs and publishes to
    # cache.numtide.com — a follows would fork our derivations off that
    # cache and force local .NET rebuilds. Unpinned (tracks main); Renovate
    # lock-file maintenance bumps it weekly.
    llm-agents.url = "github:numtide/llm-agents.nix";

    # surefetch — verified web-access ladder (fetch/search/crawl/map/extract). Its own flake
    # exposes `packages.<system>.default` = the `surefetch` CLI (a uv2nix runtime venv). We
    # register it as a bundled CLI+skill: the binary lands on PATH and the SKILL.md ships from
    # this repo's `skills/surefetch/`. Private repo — resolved via the same GitHub token nix
    # uses for the other ak2k inputs. NOT `follows`-pinned to our nixpkgs: surefetch's uv2nix
    # closure pins its own, and overriding it risks the C-extension build.
    # Pinned by commit so Renovate opens a digest PR on each upstream merge; a bare branch URL
    # only moves in the weekly lock-file maintenance.
    surefetch.url = "github:ak2k/surefetch/1e8ef451e42b1cd597630a82ba757ab6a60281f8";

    # vale-ai-tells — the ai-tells style packages prose-gate lints with. Each
    # release adds error-level rules, so a bump needs prose-gate's tuning pass
    # before it merges: renovate.json turns off Renovate's automerge for it, and
    # .github/workflows/automerge.yml blocks any PR that moves its locked rev.
    vale-ai-tells.url = "github:tbhb/vale-ai-tells/v1.37.0";
    vale-ai-tells.flake = false;

    # Companion skills that prose-gate's rewrite step loads; each repo is a
    # SKILL.md tree with no flake.
    # humanizer: the general de-AI rewrite, registered straight from the input.
    humanizer.url = "github:blader/humanizer/v5.0.2";
    humanizer.flake = false;
    # asd-ste100: controlled-English rewrite for --ste findings. Upstream cuts
    # no tags, so it is pinned by commit for Renovate's digest PRs.
    asd-ste100.url = "github:danyuchn/asd-ste100-skill/5451321367cdf32dfaafb019bc26c911b0b11821";
    asd-ste100.flake = false;
    # ponytail: the code-minimalism skill and its diff review, which the
    # Ponytail cut points at. Nested inside prose-gate's skill output rather
    # than registered: ponytail's description claims every coding task.
    ponytail.url = "github:DietrichGebert/ponytail/v5.4.0";
    ponytail.flake = false;
  };

  outputs =
    inputs@{ flake-parts, nixpkgs, ... }:
    let
      inherit (nixpkgs) lib;

      # Keep in lockstep with `inputs.msgvault.url`'s tag. Renovate manages
      # both; the msgvault-version-matches check asserts they agree.
      msgvaultVersion = "0.26.0";

      # gws bundle membership is system-agnostic — derived from the upstream
      # source tree, the same list on every platform. nix/gws.nix partitions
      # the tree into top-level skills vs. verb-helpers nested under their
      # service parent (see gws-skills/); the bundle exposes only the former.
      gwsSkillsDir = "${inputs.googleworkspace-cli}/skills";
      gwsSkills = import ./nix/gws.nix { inherit lib gwsSkillsDir; };
    in
    flake-parts.lib.mkFlake { inherit inputs; } {
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
        "x86_64-darwin"
      ];

      imports = [
        inputs.treefmt-nix.flakeModule
      ];

      # Ergonomic helper for consumers: include a bundle in their skills list.
      #
      #     programs.ak2k-skills.skills =
      #       [ "claude-sessions" "msgvault-query" ]
      #         ++ inputs.ak2k-skills.lib.bundles.gws;
      flake.lib.bundles.gws = gwsSkills.topLevel;

      # Leaves out prose-gate itself: a consumer that builds its own prose-gate
      # would otherwise get a second bin/prose-gate and skill directory.
      flake.lib.bundles.prose-gate-companions = [
        "humanizer"
        "asd-ste100"
      ];

      flake.homeManagerModules.default =
        { pkgs, ... }:
        let
          system = pkgs.stdenv.hostPlatform.system;
          registry = import ./nix/registry.nix {
            inherit lib system inputs;
            self = inputs.self;
          };
        in
        {
          imports = [ ./home-manager.nix ];
          _module.args.registry = registry;
        };

      perSystem =
        {
          pkgs,
          self',
          lib,
          system,
          ...
        }:
        let
          # officecli's agent skills ship EMBEDDED in the .NET binary (upstream
          # CI keeps them byte-identical to the repo copies), and `officecli
          # skills claude` is pure local extraction — no network. Extracting at
          # build time guarantees the installed SKILL.md always matches the
          # installed binary. Only the umbrella skill is registered: its body
          # routes to the 10 specialized skills (pptx / word / excel /
          # pitch-deck / financial-model / morph-ppt / ...) via `officecli
          # load_skill <name>` at runtime, so one ~55-token description buys
          # the whole catalogue without 10 more always-on frontmatters (same
          # idle-context reasoning as the atlassian-cli workflow nesting).
          officecliSkill =
            pkgs.runCommand "officecli-skill"
              {
                nativeBuildInputs = [ inputs.llm-agents.packages.${system}.officecli ];
              }
              ''
                export HOME=$(mktemp -d)
                officecli skills claude
                src=$HOME/.claude/skills/officecli/SKILL.md

                # Drop the "## Install" section — a curl|bash bootstrap that is
                # wrong on Nix-managed hosts (the registry wires the binary
                # onto PATH). Deletes the heading through its closing "---".
                awk '
                  /^## Install$/ { skip=1; next }
                  skip && /^---$/ { skip=0; next }
                  !skip { print }
                ' "$src" > SKILL.md

                # Guard the patch against upstream restructuring: the section
                # must have existed, the curl URL must be gone, and the
                # load_skill routing table must still be present.
                grep -q '^## Install$' "$src" || {
                  echo "ERROR: '## Install' heading missing upstream; re-check the awk patch"
                  exit 1
                }
                if grep -q 'd\.officecli\.ai' SKILL.md; then
                  echo "ERROR: curl-install instructions survived the patch"
                  exit 1
                fi
                if ! grep -q '^## Specialized Skills$' SKILL.md; then
                  echo "ERROR: load_skill routing section missing from extracted SKILL.md"
                  exit 1
                fi

                install -Dm444 SKILL.md $out/share/skills/officecli/SKILL.md
              '';

          msgvaultPkg = pkgs.callPackage ./msgvault {
            src = inputs.msgvault;
            version = msgvaultVersion;
          };
        in
        {
          packages = {
            atlassian-cli = pkgs.python3.pkgs.callPackage ./atlassian-cli {
              atlassianMcpSkills = "${inputs.atlassian-mcp-skills}/skills";
            };
            claude-sessions = pkgs.python3.pkgs.callPackage ./claude-sessions { };
            gemtts = pkgs.callPackage ./gemtts { };
            kagi = pkgs.python3.pkgs.callPackage ./kagi { };
            krisp-cli = pkgs.python3.pkgs.callPackage ./krisp-cli { };
            gws = inputs.googleworkspace-cli.packages.${system}.default;
            gws-skills = pkgs.callPackage ./gws-skills {
              gwsSkillsSrc = "${inputs.googleworkspace-cli}/skills";
            };
            msgvault = msgvaultPkg;
            # Pure re-export — never overrideAttrs this one: any change forks
            # the derivation off cache.numtide.com and forces a local .NET
            # rebuild. The skill lives in the separate officecli-skill output.
            officecli = inputs.llm-agents.packages.${system}.officecli;
            officecli-skill = officecliSkill;
            pplx-agent-tools = inputs.pplx-agent-tools.packages.${system}.default;
            prose-gate = pkgs.callPackage ./prose-gate {
              valeAiTells = inputs.vale-ai-tells;
              ponytail = inputs.ponytail;
            };
          };

          # Renovate's post-upgrade task for msgvault bumps; see renovate.json.
          apps.msgvault-update-hashes = {
            type = "app";
            program = lib.getExe (
              pkgs.writers.writePython3Bin "msgvault-update-hashes" { } (
                builtins.readFile ./msgvault/update_hashes.py
              )
            );
            meta.description = "Refresh msgvault's web and Go module hashes after a tag bump";
          };

          # Debug handle. Inspect with:
          #   nix eval .#legacyPackages.<system>.skill-registry --apply builtins.attrNames
          legacyPackages.skill-registry = import ./nix/registry.nix {
            inherit lib system inputs;
            self = inputs.self;
          };

          checks =
            let
              packageChecks = lib.mapAttrs' (n: lib.nameValuePair "package-${n}") self'.packages;
            in
            packageChecks
            // {
              # Doc-drift guard: every `atlassian-cli call` example in
              # SKILL.md is checked against the MCP schema — tool exists, keys
              # are real parameters, value shapes match, enums are respected,
              # required params present — plus the `## The tools` list.
              #
              # Runs against the COMMITTED snapshot (atlassian-cli/
              # mcp-schemas.json), not the live server: `tools/list` is
              # authenticated, and a long-lived Atlassian OAuth token in repo
              # secrets is too high a price for linting markdown. The snapshot
              # keeps this hermetic so it runs on every PR; refresh it with
              # `atlassian-cli/validate_skill_doc.py --refresh` and upstream
              # drift shows up as a reviewable diff. The script fails if the
              # snapshot goes stale, so it cannot silently check nothing.
              skill-doc-atlassian-cli = pkgs.runCommand "skill-doc-atlassian-cli" { } ''
                cp -r ${./atlassian-cli} atlassian-cli
                cp -r ${./skills} skills
                chmod -R u+w atlassian-cli skills
                ${pkgs.python3}/bin/python3 atlassian-cli/validate_skill_doc.py
                touch $out
              '';
            }
            // {
              # The python suites, run in the repo layout they assume.
              #
              # NOT per-package `pytestCheckHook`: each package's `src` is its
              # own directory, and test_validate_skill_doc reaches up to
              # ../skills/atlassian-cli/SKILL.md — the shipped doc it validates
              # lives outside the package it belongs to. Copying the trees here
              # is the same trick skill-doc-atlassian-cli below plays, and it
              # keeps every suite under one runner.
              #
              # Without this the tests are inert: they are bare pytest
              # functions, so `unittest discover` collects zero of them, and
              # nothing else in the flake ever invoked pytest.
              #
              # kagi is here too: its suite imports the package, which pulls in
              # beautifulsoup4, so the runner env carries it.
              python-tests =
                let
                  py = pkgs.python3.withPackages (ps: [
                    ps.pytest
                    ps.click
                    ps.httpx
                    ps.beautifulsoup4
                  ]);
                in
                pkgs.runCommand "python-tests" { } ''
                  cp -r ${./atlassian-cli} atlassian-cli
                  cp -r ${./claude-sessions} claude-sessions
                  cp -r ${./krisp-cli} krisp-cli
                  cp -r ${./kagi} kagi
                  cp -r ${./skills} skills
                  chmod -R u+w atlassian-cli claude-sessions krisp-cli kagi skills
                  for d in atlassian-cli claude-sessions krisp-cli kagi; do
                    echo "== $d =="
                    (cd "$d" && ${py}/bin/pytest tests -q)
                  done
                  touch $out
                '';
            }
            // {
              # On its own locked nixpkgs, gws would keep the glibc and openssl
              # of the day upstream last updated its lock, so their security
              # fixes would never reach it.
              gws-follows-nixpkgs =
                let
                  sourceOf = input: builtins.unsafeDiscardStringContext input.outPath;
                in
                pkgs.runCommand "gws-follows-nixpkgs"
                  {
                    ours = sourceOf nixpkgs;
                    gws = sourceOf inputs.googleworkspace-cli.inputs.nixpkgs;
                  }
                  ''
                    if [ "$gws" != "$ours" ]; then
                      echo "ERROR: googleworkspace-cli does not use this flake's nixpkgs."
                      echo "  googleworkspace-cli: $gws"
                      echo "  this flake:          $ours"
                      echo 'Set googleworkspace-cli.inputs.nixpkgs.follows = "nixpkgs" in flake.nix.'
                      exit 1
                    fi
                    touch $out
                  '';
            }
            // {
              # Drift guard: Renovate manages the `inputs.msgvault.url` tag and
              # the `msgvaultVersion` literal in lockstep via one custom-manager
              # entry. If they somehow desynchronise, the binary's reported
              # version will not match the literal — and this check catches it
              # before the release goes out.
              msgvault-version-matches = pkgs.runCommand "msgvault-version-matches" { } ''
                got=$(${self'.packages.msgvault}/bin/msgvault version 2>&1 || true)
                echo "msgvault reports:"
                echo "$got"
                echo "$got" | grep -qF "v${msgvaultVersion}" || {
                  echo
                  echo "ERROR: 'msgvault version' does not report 'v${msgvaultVersion}'."
                  echo "This usually means the inputs.msgvault URL and the"
                  echo "msgvaultVersion literal in flake.nix have desynchronised."
                  echo "Fix both to match."
                  exit 1
                }
                touch $out
              '';

              # The package skips upstream's suite; this runs only the tests of
              # the local repair-attachments patch, against the same build.
              msgvault-repair-attachments = msgvaultPkg.overrideAttrs (_: {
                doCheck = true;
                checkPhase = ''
                  runHook preCheck
                  export HOME=$TMPDIR
                  go test -tags 'fts5 sqlite_vec' -run TestRepairAttachments -v ./cmd/msgvault/cmd/
                  runHook postCheck
                '';
              });
            };

          treefmt = {
            projectRootFile = "flake.nix";
            programs.nixfmt.enable = true;
            programs.ruff.format = true;
            programs.ruff.check = true;

            programs.mypy.enable = true;
            programs.mypy.directories = {
              "atlassian-cli" = {
                extraPythonPackages = with pkgs.python3.pkgs; [
                  click
                  httpx
                ];
              };
              "claude-sessions" = {
                extraPythonPackages = with pkgs.python3.pkgs; [
                  click
                ];
              };
              "kagi" = {
                extraPythonPackages = with pkgs.python3.pkgs; [
                  beautifulsoup4
                  types-beautifulsoup4
                ];
              };
              "krisp-cli" = {
                extraPythonPackages = with pkgs.python3.pkgs; [
                  click
                  httpx
                ];
              };
              "msgvault" = { };
            };

            settings.global.excludes = [
              "*.lock"
              "*.toml"
              "*.png"
              "*.svg"
            ];
          };
        };
    };
}
