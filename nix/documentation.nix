# Finds documents that no longer match the repository. `DocumentationTests` compares them with the program.
{
  lib,
  runCommand,
  lychee,
  options,
}:

runCommand "cajon-documentation"
  {
    src = lib.fileset.toSource {
      root = ../.;
      fileset = lib.fileset.unions [
        ../.github/workflows
        ../AGENTS.md
        ../CONTRIBUTING.md
        ../COPYING
        ../README.md
        ../SECURITY.md
        ../Sources
        ../docs
        ../nix
        ../scripts
      ];
    };
    nativeBuildInputs = [ lychee ];
    options = lib.attrNames (lib.filterAttrs (_: option: !(option.internal or false)) options);
  }
  ''
    cd "$src"
    failed=0
    # requires <document> <text> <what it is>
    requires() {
      if ! grep -qF -- "$2" "$1"; then
        echo "error: $1 does not mention $2, which is $3" >&2
        failed=1
      fi
    }
    for option in $options; do requires docs/install.md "services.cajon.$option" "an option"; done
    for target in Sources/*/; do requires docs/design.md "\`$(basename "$target")\`" "a target"; done
    for decision in docs/decisions/0*.md; do
      requires docs/decisions/README.md "($(basename "$decision"))" "a decision"
    done
    for page in docs/*.md; do requires README.md "($page)" "a document"; done
    # The name is all lowercase. Research is history.
    if grep -rnw Cajon README.md AGENTS.md docs --include='*.md' --exclude-dir=research; then
      echo "error: write cajon in lowercase" >&2
      failed=1
    fi
    # A link to an old commit keeps alive what the repository no longer has.
    if grep -rnE 'anntnzrb/cajon/(blob|tree|commit)/[0-9a-f]{7,}' README.md AGENTS.md docs; then
      echo "error: link to what the repository has now" >&2
      failed=1
    fi
    lychee --offline --include-fragments --no-progress README.md AGENTS.md CONTRIBUTING.md SECURITY.md 'docs/**/*.md' || failed=1
    [ "$failed" = 0 ]
    touch "$out"
  ''
