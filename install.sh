#!/usr/bin/env bash
# Install Danis's agent instructions and data science skills into a project.
# Usage: ./install.sh [--force] <target-project-dir>
#
# Copies templates/AGENTS.md, templates/CLAUDE.md, and the four skills into
# .claude/skills, .grok/skills, and .agents/skills. Existing files are not
# overwritten unless --force is set; --force backs each existing file up first.

set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
FORCE=0
TARGET=""

usage() {
	echo "Usage: $0 [--force] <target-project-dir>" >&2
	echo "Copies AGENTS.md, CLAUDE.md, and the data science skills into a project." >&2
	echo "Refuses to overwrite existing files unless --force is set." >&2
	echo "--force backs up each existing file, then replaces it." >&2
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

add_copy "$ROOT/templates/AGENTS.md" "$TARGET/AGENTS.md"
add_copy "$ROOT/templates/CLAUDE.md" "$TARGET/CLAUDE.md"

for skill in "${SKILLS[@]}"; do
	src="$ROOT/skills/$skill/SKILL.md"
	if [[ ! -f "$src" ]]; then
		echo "Missing skill source: $src" >&2
		exit 1
	fi
	for skill_root in "${SKILL_ROOTS[@]}"; do
		add_copy "$src" "$TARGET/$skill_root/$skill/SKILL.md"
	done
done

for src in "$ROOT/templates/AGENTS.md" "$ROOT/templates/CLAUDE.md"; do
	if [[ ! -f "$src" ]]; then
		echo "Missing template: $src" >&2
		exit 1
	fi
done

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

for i in "${!DESTS[@]}"; do
	src="${SOURCES[$i]}"
	dest="${DESTS[$i]}"
	mkdir -p "$(dirname "$dest")"
	if [[ -e "$dest" ]]; then
		backup_path "$dest"
	fi
	cp "$src" "$dest"
	echo "Installed $dest"
done

echo "Installed agent instructions and skills into $TARGET"
