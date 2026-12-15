#!/usr/bin/env bash
set -e

workdir=$1
shift
project_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
if [[ ! -r "$project_dir/.nvmrc" ]]; then
	echo "Error: Cannot read $project_dir/.nvmrc." >&2
	exit 1
fi
required=$(<"$project_dir/.nvmrc")
required=${required%$'\r'}
required=${required#v}
active=$(node --version 2>/dev/null) || active=
active=${active#v}

if [[ -z "$active" || "$active" != "$required" ]]; then
	nvm_dir=${NVM_DIR:-${XDG_CONFIG_HOME:+$XDG_CONFIG_HOME/nvm}}
	nvm_dir=${nvm_dir:-$HOME/.nvm}
	if [[ -s "$nvm_dir/nvm.sh" ]]; then
		export NVM_DIR="$nvm_dir"
		start_dir=$PWD
		cd -- "$project_dir"
		if ! { . "$NVM_DIR/nvm.sh" --no-use && nvm use --silent; }; then
			echo "Error: Cannot use Node.js $required from $project_dir/.nvmrc. Run 'nvm install' in $project_dir." >&2
			exit 1
		fi
		cd -- "$start_dir"
	elif [[ ! "$required" =~ ^[0-9]+([.][0-9]+){0,2}$ || ! "$active" =~ ^[0-9]+[.] || "${active%%.*}" != "${required%%.*}" ]]; then
		echo "Error: $project_dir/.nvmrc requires Node.js $required; active Node.js: ${active:-not found}. Install the required version or use nvm." >&2
		exit 1
	fi
fi

cd -- "$workdir"
exec "$@"
