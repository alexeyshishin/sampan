#!/usr/bin/env bash
set -euo pipefail

tag=${1:?usage: bump.sh <tag> <sha512sum file>}
sums=${2:?usage: bump.sh <tag> <sha512sum file>}
config=$(dirname "$0")/../../apps/sampan/config.blood

number='(0|[1-9][0-9]*)'
if [[ ! $tag =~ ^(image|containerd-image)/v($number\.$number\.$number)$ ]]; then
    echo "the tag must look like image/vX.Y.Z or containerd-image/vX.Y.Z" >&2
    exit 1
fi
version=${BASH_REMATCH[2]}
if [[ ${BASH_REMATCH[1]} == image ]]; then
    runtime=docker prefix=DOCKER
else
    runtime=containerd prefix=CONTAINERD
fi

current=$(sed -n "s/^priv const ${prefix}_IMAGE_VERSION: str = \"\(.*\)\"\$/\1/p" "$config")
if [[ -z $current ]]; then
    echo "no ${prefix}_IMAGE_VERSION in $config" >&2
    exit 1
fi
newest=$(printf '%s\n%s\n' "$current" "$version" | sort -V | tail -n 1)
if [[ $newest != "$version" ]]; then
    echo "config already has the $runtime image $current, nothing to do for $version"
    exit 0
fi

read -r digest file <"$sums"
if [[ ! $digest =~ ^[0-9a-f]{128}$ || $file != "sampan-$runtime-$version-arm64.raw.gz" ]]; then
    echo "$sums does not describe the $runtime image $version" >&2
    exit 1
fi
head=${digest:0:64}
tail=${digest:64}

updated=$(mktemp)
trap 'rm -f "$updated"' EXIT
sed -e "s/^\(priv const ${prefix}_IMAGE_VERSION: str = \)\".*\"\$/\1\"$version\"/" \
    -e "s/\"runb-$runtime-[\$]/\"sampan-$runtime-\$/" \
    -e "s/\([\$]${prefix}_IMAGE_VERSION-arm64\)\.qcow2\"/\1.raw.gz\"/" \
    -e "/^priv const ${prefix}_SHA512_HEAD: str =\$/{n;s/.*/\"$head\"/;}" \
    -e "/^priv const ${prefix}_SHA512_TAIL: str =\$/{n;s/.*/\"$tail\"/;}" \
    "$config" >"$updated"
if ! grep -qxF "\"$head\"" "$updated" || ! grep -qxF "\"$tail\"" "$updated"; then
    echo "could not set the ${prefix} checksum in $config" >&2
    exit 1
fi
if cmp -s "$updated" "$config"; then
    echo "config already has this $runtime image $version, nothing to do"
    exit 0
fi
cat "$updated" >"$config"
echo "config now has the $runtime image $version"
