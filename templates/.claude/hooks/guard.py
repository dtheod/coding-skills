#!/usr/bin/env python3
"""PreToolUse guard for shell commands in Claude Code and Grok Build."""

import json
import os
import re
import shlex
import subprocess
import sys


def decide(decision, reason):
	print(json.dumps({
		"decision": decision,
		"reason": reason,
		"hookSpecificOutput": {
			"hookEventName": "PreToolUse",
			"permissionDecision": decision,
			"permissionDecisionReason": reason,
		},
	}))
	sys.exit(0)


def fail_closed(reason):
	print(reason, file=sys.stderr)
	print(json.dumps({
		"decision": "deny",
		"reason": reason,
		"hookSpecificOutput": {
			"hookEventName": "PreToolUse",
			"permissionDecision": "deny",
			"permissionDecisionReason": reason,
		},
	}))
	sys.exit(2)


def git(root, *args):
	result = subprocess.run(
		["git", "-C", root, *args],
		capture_output=True,
		text=True,
		timeout=2,
	)
	return result.stdout.strip()


def check_git(tokens, cwd):
	# Skip global options before the git subcommand, such as git -C dir.
	i = 1
	directory = cwd
	while i < len(tokens) and tokens[i].startswith("-"):
		option = tokens[i]
		if option in ("-C", "-c", "--git-dir", "--work-tree") and i + 1 < len(tokens):
			if option == "-C":
				directory = os.path.join(directory, tokens[i + 1])
			i += 2
		else:
			i += 1
	if i >= len(tokens):
		return None

	action = tokens[i]
	args = tokens[i + 1:]
	protected = ("main", "master")

	if action in ("commit", "push", "merge"):
		if "--no-verify" in args:
			return ("deny", "Do not skip git checks with --no-verify.")
		if action == "commit" and any(
			re.fullmatch(r"-[A-Za-z]*n[A-Za-z]*", arg) for arg in args
		):
			return ("deny", "Do not skip commit checks with -n.")

	if action == "push":
		for arg in args:
			if (
				arg in ("-f", "--force", "--force-with-lease", "--force-if-includes", "--mirror")
				or arg.startswith("--force-with-lease=")
				or arg.startswith("+")
				or re.fullmatch(r"-[A-Za-z]*f[A-Za-z]*", arg)
			):
				return ("deny", "Do not force-push or mirror-push.")

		if any(
			arg in ("--all", "--branches", "--delete", "-d")
			for arg in args
		):
			return ("deny", "Do not push all branches or delete remote branches.")

		positional = [arg for arg in args if not arg.startswith("-")]
		refspecs = positional[1:]
		for ref in refspecs:
			target = ref.split(":")[-1].removeprefix("refs/heads/")
			if target in protected:
				return ("deny", "Do not push to main or master. Use a feature branch.")
			if ref.startswith(":"):
				return ("deny", "Do not delete remote branches.")

		branch = git(directory, "branch", "--show-current")
		if branch in protected and (
			not refspecs
			or any(ref in ("HEAD", "@") for ref in refspecs)
		):
			return ("deny", "The current branch is protected. Push a feature branch instead.")
		return ("ask", "Approve this push to a remote repository.")

	if action == "commit":
		branch = git(directory, "branch", "--show-current")
		if branch in protected:
			return ("deny", "Do not commit directly to main or master. Use a feature branch.")

	return None


def check(command, cwd):
	ask = None

	if re.search(r"\bSKIP=", command):
		return ("deny", "Do not skip pre-commit checks.")

	for segment in re.split(r"&&|\|\||[;&|\n]", command):
		try:
			tokens = shlex.split(segment, posix=True)
		except ValueError:
			ask = ("ask", "The guard could not parse this command. Review it before running.")
			continue

		while tokens and (
			re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", tokens[0])
			or tokens[0] in ("env", "command", "nohup", "time", "sudo", "exec")
		):
			tokens = tokens[1:]
		if not tokens:
			continue

		program = os.path.basename(tokens[0])
		result = None
		if program == "git":
			result = check_git(tokens, cwd)
		elif program == "gh" and len(tokens) > 2:
			if tokens[1:3] in (["pr", "merge"], ["repo", "delete"], ["release", "create"]):
				result = ("deny", "Leave merging, deleting repositories and publishing releases to the user.")
		elif program in ("bash", "sh", "zsh") and len(tokens) > 2 and tokens[1] in ("-c", "-lc"):
			result = check(tokens[2], cwd)

		if result and result[0] == "deny":
			return result
		if result:
			ask = result

	return ask


def main():
	try:
		event = json.load(sys.stdin)
		if event.get("toolInputTruncated"):
			fail_closed("The tool input is too large for the guard to check.")
		data = event.get("tool_input", event.get("toolInput", {}))
		command = data.get("command")
		if not isinstance(command, str):
			fail_closed("Guard could not read the shell command.")
		result = check(command, event.get("cwd") or os.getcwd())
	except Exception as error:
		fail_closed(f"Guard failed: {error}")

	if result:
		decide(*result)
	# No output: leave the call to the normal permission flow.


if __name__ == "__main__":
	main()
