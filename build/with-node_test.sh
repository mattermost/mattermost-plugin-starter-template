#!/usr/bin/env bash
set -euo pipefail

script="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/with-node.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
project="$tmp/plugin project"
utilities="$tmp/mattermost utilities"
mkdir -p "$project/build" "$utilities" "$tmp/nvm" "$tmp/active" "$tmp/pinned"
cp "$script" "$project/build/"
printf '24.13.1\n' > "$project/.nvmrc"
printf '22.0.0\n' > "$utilities/.nvmrc"
export ACTIVE_VERSION=22.0.0
export PINNED_BIN="$tmp/pinned"
export PATH="$tmp/active:$PATH"
cat > "$tmp/active/node" <<'EOF'
#!/usr/bin/env bash
printf 'v%s\n' "$ACTIVE_VERSION"
EOF
cat > "$tmp/pinned/node" <<'EOF'
#!/usr/bin/env bash
printf 'v24.13.1\n'
EOF
cat > "$tmp/active/npm" <<'EOF'
#!/usr/bin/env bash
printf '%s: %s (%s)\n' "$PWD" "$(node --version)" "$1"
EOF
cp "$tmp/active/npm" "$tmp/pinned/npm"
chmod +x "$tmp"/{active,pinned}/{node,npm}
cat > "$tmp/nvm/nvm.sh" <<'EOF'
nvm() {
	[[ "$1" == use && "$2" == --silent && $(<.nvmrc) == 24.13.1 && -d "$PINNED_BIN" ]] || return 1
	export PATH="$PINNED_BIN:$PATH"
}
EOF

cd "$tmp"
run() {
	bash "$project/build/with-node.sh" "mattermost utilities" "$@"
}
expect() {
	local expected=$1 actual
	shift
	actual=$("$@")
	if [[ "$expected" != "$actual" ]]; then
		printf 'Expected: %s\nActual:   %s\n' "$expected" "$actual" >&2
		exit 1
	fi
}

export NVM_DIR="$tmp/nvm"
expect "$utilities: v24.13.1 (argument with spaces)" run npm "argument with spaces"
[[ $(node --version) == v22.0.0 ]]
export PINNED_BIN="$tmp/not-installed"
if run node --version > "$tmp/error" 2>&1; then
	echo "Expected nvm to fail without the pinned version installed" >&2
	exit 1
fi
grep -Fq "Run 'nvm install'" "$tmp/error"
ACTIVE_VERSION=24.13.1 expect v24.13.1 run node --version

export NVM_DIR="$tmp/no-nvm"
ACTIVE_VERSION=24.22.3 expect "$utilities: v24.22.3 (test)" run npm test
if run npm test > "$tmp/error" 2>&1; then
	echo "Expected a different active major to fail without nvm" >&2
	exit 1
fi
grep -Fq "requires Node.js 24.13.1; active Node.js: 22.0.0" "$tmp/error"
echo "Node.js version selection tests passed."
