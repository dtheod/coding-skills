#!/usr/bin/env bash
# Install Danis's agent instructions, skills, and guardrails into a project.
# Usage: ./install.sh [--force] <target-project-dir>
#
# Existing files are not overwritten unless --force is set; --force backs each
# existing file up first. An existing .gitignore is never overwritten: missing
# guardrail lines are appended.

set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
FORCE=0
TARGET=""

usage() {
	echo "Usage: $0 [--force] <target-project-dir>" >&2
	echo "Copies AGENTS.md, CLAUDE.md, skills, and guardrail configs into a project." >&2
	echo "Refuses to overwrite existing files unless --force is set." >&2
	echo "--force backs up each existing file, then replaces it." >&2
	echo "Never overwrites .gitignore; appends missing guardrail lines." >&2
}

while [[ $# -gt 0 ]]; do
	case "$1" in
		--force)
			FORCE=1
			shift
			;;
		-h|--help)
			usage
			exit 0
			;;
		--)
			shift
			break
			;;
		-*)
			echo "Unknown option: $1" >&2
			usage
			exit 2
			;;
		*)
			if [[ -n "$TARGET" ]]; then
				echo "Pass exactly one target project directory." >&2
				usage
				exit 2
			fi
			TARGET="$1"
			shift
			;;
	esac
done

if [[ -z "$TARGET" ]]; then
	usage
	exit 2
fi

if [[ ! -d "$TARGET" ]]; then
	echo "Target directory does not exist: $TARGET" >&2
	exit 1
fi

TARGET="$(cd "$TARGET" && pwd)"
STAMP="$(date +%Y%m%d%H%M%S)"
HOME_DIR="${HOME:?HOME is not set}"

SKILLS=(
	ds-project-setup
	ds-data-processing
	ds-feature-engineering
	ds-model-training
)
SKILL_ROOTS=(
	.claude/skills
	.grok/skills
	.agents/skills
)

declare -a SOURCES=()
declare -a DESTS=()

add_copy() {
	SOURCES+=("$1")
	DESTS+=("$2")
}

require_file() {
	if [[ ! -f "$1" ]]; then
		echo "Missing template: $1" >&2
		exit 1
	fi
}

add_copy "$ROOT/templates/AGENTS.md" "$TARGET/AGENTS.md"
add_copy "$ROOT/templates/CLAUDE.md" "$TARGET/CLAUDE.md"
add_copy "$ROOT/templates/.claude/settings.json" "$TARGET/.claude/settings.json"
add_copy "$ROOT/templates/.claude/hooks/guard.py" "$TARGET/.claude/hooks/guard.py"
add_copy "$ROOT/templates/.claude/raw-data-paths.txt" "$TARGET/.claude/raw-data-paths.txt"
add_copy "$ROOT/templates/.grok/config.toml" "$TARGET/.grok/config.toml"
add_copy "$ROOT/templates/.grok/sandbox.toml" "$TARGET/.grok/sandbox.toml"
add_copy "$ROOT/templates/.grok/hooks/guard.json" "$TARGET/.grok/hooks/guard.json"
add_copy "$ROOT/templates/.pre-commit-config.yaml" "$TARGET/.pre-commit-config.yaml"
add_copy "$ROOT/templates/.github/workflows/guardrails.yml" "$TARGET/.github/workflows/guardrails.yml"

for skill in "${SKILLS[@]}"; do
	src="$ROOT/skills/$skill/SKILL.md"
	require_file "$src"
	for skill_root in "${SKILL_ROOTS[@]}"; do
		add_copy "$src" "$TARGET/$skill_root/$skill/SKILL.md"
	done
done

for src in "${SOURCES[@]}"; do
	require_file "$src"
done
require_file "$ROOT/templates/gitignore.guardrails"

conflicts=()
for dest in "${DESTS[@]}"; do
	if [[ -e "$dest" ]]; then
		conflicts+=("$dest")
	fi
done

if [[ ${#conflicts[@]} -gt 0 && "$FORCE" -eq 0 ]]; then
	echo "Refusing to overwrite existing files:" >&2
	for dest in "${conflicts[@]}"; do
		echo "  $dest" >&2
	done
	echo "Re-run with --force to back these files up and replace them." >&2
	exit 1
fi

backup_path() {
	local dest="$1"
	local backup="${dest}.bak.${STAMP}"
	local n=1
	while [[ -e "$backup" ]]; do
		backup="${dest}.bak.${STAMP}.${n}"
		n=$((n + 1))
	done
	mv "$dest" "$backup"
	echo "Backed up $dest -> $backup"
}

render_copy() {
	local src="$1"
	local dest="$2"
	python3 - "$src" "$dest" "$TARGET" "$HOME_DIR" <<'PY'
import pathlib
import sys

src, dest, project, home = sys.argv[1:]
text = pathlib.Path(src).read_text()
text = text.replace("__PROJECT_ROOT__", project).replace("__HOME__", home)
pathlib.Path(dest).write_text(text)
PY
}

for i in "${!DESTS[@]}"; do
	src="${SOURCES[$i]}"
	dest="${DESTS[$i]}"
	mkdir -p "$(dirname "$dest")"
	if [[ -e "$dest" ]]; then
		backup_path "$dest"
	fi
	render_copy "$src" "$dest"
	if [[ "$dest" == "$TARGET/.claude/hooks/guard.py" ]]; then
		chmod +x "$dest"
	fi
	echo "Installed $dest"
done

append_gitignore() {
	local dest="$TARGET/.gitignore"
	local snippet="$ROOT/templates/gitignore.guardrails"
	local line
	local added=0

	if [[ ! -f "$dest" ]]; then
		cp "$snippet" "$dest"
		echo "Installed $dest"
		return
	fi

	while IFS= read -r line || [[ -n "$line" ]]; do
		if [[ -z "$line" ]]; then
			continue
		fi
		if grep -Fxq -- "$line" "$dest"; then
			continue
		fi
		if [[ "$added" -eq 0 ]]; then
			if [[ -s "$dest" ]] && [[ "$(tail -c 1 "$dest" | wc -l)" -eq 0 ]]; then
				printf '\n' >> "$dest"
			fi
			printf '\n' >> "$dest"
		fi
		printf '%s\n' "$line" >> "$dest"
		added=1
	done < "$snippet"

	if [[ "$added" -eq 1 ]]; then
		echo "Appended missing guardrail lines to $dest"
	else
		echo "Left existing $dest unchanged; guardrail lines were already present"
	fi
}

append_gitignore

cat <<EOF

Installed agent instructions, skills, and guardrails into $TARGET

Do these steps by hand:
1. Review the raw-data paths. The default is data/raw/. If this project keeps original files elsewhere, edit AGENTS.md, .claude/settings.json, .claude/raw-data-paths.txt, .grok/config.toml, .grok/sandbox.toml, and .gitignore.
2. Create the raw-data directory if it does not exist.
3. Run: pre-commit install --hook-type pre-commit --hook-type pre-push
4. Run: pre-commit run --all-files
5. In Grok, trust the folder with /hooks-trust, then start with: grok --sandbox ds-guarded
6. On GitHub, add a ruleset or branch protection on main: require a pull request, require the guardrails CI check, and block force pushes and deletion.
7. Enable GitHub secret scanning and push protection.
8. Optional: merge docs/grok-user-config.toml from the coding-skills repo into ~/.grok/config.toml. Do not copy that file into the project.
EOF
